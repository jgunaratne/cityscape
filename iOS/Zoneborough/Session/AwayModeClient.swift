import Combine
import Foundation
import Network

struct AwaySnapshot: Equatable {
  var save: String
  var speed: Int
}

struct PilotRejectedMessage: Equatable {
  var command: String?
  var error: String
  var deviceId: String?
  var hasDeviceId: Bool
}

struct PilotUpdateMessage: Equatable {
  var status: PilotStatus
  var save: String
  var speed: Int
  var command: String?
  var tool: Int?
  var cost: Int?
}

enum PilotMoveMessage: Equatable {
  case rejected(PilotRejectedMessage)
  case update(PilotUpdateMessage)
}

enum AwayOpenRequest {
  case start(mode: PilotMode, device: String?, token: String, save: String, speed: Int)
  case resume(device: String?, token: String)

  var isStarting: Bool {
    if case .start = self { return true }
    return false
  }

  func toPayload() -> [String: Any] {
    switch self {
    case .start(let mode, let device, let token, let save, let speed):
      var dict: [String: Any] = [
        "op": "awayStart",
        "mode": mode.rawValue,
        "token": token,
        "save": save,
        "speed": speed,
      ]
      if let device = device {
        dict["device"] = device
      }
      return dict
    case .resume(let device, let token):
      var dict: [String: Any] = [
        "op": "awayResume",
        "token": token,
      ]
      if let device = device {
        dict["device"] = device
      }
      return dict
    }
  }
}

private let kMaxAwayMessageBytes = 16 * 1024 * 1024
private let kInfoTimeoutNanoseconds: UInt64 = 8_000_000_000
private let kDeadlineNanoseconds: UInt64 = 12_000_000_000

private let kMaxSafeAwayInt: Double = 9_007_199_254_740_991.0

private func awayStrictInt(_ value: Any?) -> Int? {
  guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
    return nil
  }
  let d = number.doubleValue
  guard d.isFinite, d == floor(d), d >= -kMaxSafeAwayInt, d <= kMaxSafeAwayInt else {
    return nil
  }
  return Int(d)
}

private func awayStrictBool(_ value: Any?) -> Bool? {
  guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
    return nil
  }
  return number.boolValue
}

private func awayNowMs() -> Double {
  Date().timeIntervalSince1970 * 1000.0
}

private final class PathMonitorBox: @unchecked Sendable {
  let monitor = NWPathMonitor()
  let queue = DispatchQueue(label: "com.gunaratne.cityscape.away.network")

  func cancel() {
    monitor.cancel()
  }
}

// Keep the private player channel separate from public room links. The server
// serializes both players' moves, including when this app is in the background.
@MainActor
final class AwayModeClient: NSObject, ObservableObject, URLSessionWebSocketDelegate {
  static let storageKey: String = "cityscape.away.v1"

  static func plannerName(_ mode: PilotMode) -> String {
    mode == .gemini ? "Gemini 4 Neon" : "Local planner"
  }

  @Published var selectedMode: PilotMode = .gemini {
    didSet {
      if selectedMode != .gemini {
        approvalNotice = nil
      }
      if status == nil && !serverCheckFailed {
        infoMessage = idleInfoText
      }
    }
  }

  @Published private(set) var locked: Bool
  @Published private(set) var handoffText: String = ""
  @Published private(set) var canRetryHandoff: Bool = false
  @Published private(set) var status: PilotStatus? = nil
  @Published private(set) var online: Bool = false
  @Published private(set) var ready: Bool = false
  @Published private(set) var isCheckingServer: Bool = false
  @Published private(set) var serverCheckFailed: Bool = false
  @Published private(set) var infoMessage: String = ""
  @Published private(set) var resumeError: String = ""
  @Published private(set) var approvalNotice: DeviceIdentity.ApprovalNotice? = nil
  @Published private(set) var restartApprovalNotice: DeviceIdentity.ApprovalNotice? = nil
  @Published private(set) var isExpanding: Bool = false
  @Published private(set) var clock: TurnClockDisplay? = nil
  @Published private(set) var nextTurnAt: Double? = nil
  @Published private(set) var isAppActive: Bool = true
  @Published private(set) var hasToken: Bool = false

  var snapshot: (() -> AwaySnapshot)?
  var restore: ((String, Int) -> Bool)?
  var changed: ((Bool) -> Void)?
  var notice: ((String) -> Void)?
  var onMove: ((PilotMoveMessage) -> Void)?
  var onActivity: ((PilotStatus?) -> Void)?

  private let settings: AppSettings
  private let saveStore: SaveStore
  private let pathMonitorBox = PathMonitorBox()
  private var wasNetworkSatisfied: Bool?

  private var token: String? {
    didSet { hasToken = (token != nil) }
  }
  private var urlSession: URLSession?
  private var ws: URLSessionWebSocketTask?
  private var isSocketOpen: Bool = false
  private var isStartingRequest: Bool = false
  private var pendingOpenPayload: [String: Any]?
  private var deadlineTask: Task<Void, Never>?

  private var infoSocket: URLSessionWebSocketTask?
  private var infoTimerTask: Task<Void, Never>?

  private var nextRefresh: Double = 0
  private var clockTask: Task<Void, Never>?

  private static let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.timeStyle = .medium
    formatter.dateStyle = .none
    return formatter
  }()

  init(
    settings: AppSettings,
    saveStore: SaveStore,
    snapshot: (() -> AwaySnapshot)? = nil,
    restore: ((String, Int) -> Bool)? = nil,
    changed: ((Bool) -> Void)? = nil,
    notice: ((String) -> Void)? = nil,
    onMove: ((PilotMoveMessage) -> Void)? = nil,
    onActivity: ((PilotStatus?) -> Void)? = nil
  ) {
    self.settings = settings
    self.saveStore = saveStore
    self.snapshot = snapshot
    self.restore = restore
    self.changed = changed
    self.notice = notice
    self.onMove = onMove
    self.onActivity = onActivity
    let stored = ZoneboroughFeatures.companion ? saveStore.getItem(Self.storageKey) : nil
    let initialToken = (stored?.isEmpty == false) ? stored : nil
    self.token = initialToken
    self.hasToken = initialToken != nil
    self.locked = initialToken != nil
    super.init()

    guard ZoneboroughFeatures.companion else { return }
    pathMonitorBox.monitor.pathUpdateHandler = { [weak self] path in
      let satisfied = (path.status == .satisfied)
      Task { @MainActor in
        guard let self = self else { return }
        let previous = self.wasNetworkSatisfied
        self.wasNetworkSatisfied = satisfied
        if previous == false && satisfied && self.locked {
          self.resume()
        }
      }
    }
    pathMonitorBox.monitor.start(queue: pathMonitorBox.queue)
  }

  deinit {
    pathMonitorBox.cancel()
  }

  // MARK: Derived Display State

  var active: Bool {
    token != nil
  }

  var label: String {
    if let paused = status?.paused, !paused.isEmpty {
      return "Paused"
    }
    return active ? "On" : "Off"
  }

  var badgeLabel: String {
    if let clock = clock { return clock.text }
    if status?.stroke != nil { return "Building" }
    if status?.planning == true { return "Planning" }
    return label
  }

  var subtitle: String {
    if let paused = status?.paused, !paused.isEmpty {
      return PilotClock.pauseLabel(paused)
    }
    return clock != nil ? "Nova’s next turn" : "Play alongside Nova"
  }

  var novaTimerText: String? {
    guard let clock = clock else { return nil }
    return clock.seconds != 0 ? "Next in \(clock.text)" : clock.text
  }

  var canToggle: Bool {
    if locked { return false }
    if status != nil { return true }
    return online && (selectedMode != .gemini || ready)
  }

  var canExpand: Bool {
    guard let status = status else { return false }
    return !locked
      && !isExpanding
      && status.paused.isEmpty
      && !status.planning
      && status.stroke == nil
      && isSocketOpen
  }

  var canWatchNova: Bool {
    guard let status = status else { return false }
    return status.stroke != nil || status.site != nil
  }

  var usageText: String {
    guard let status = status else { return "" }
    let turnWord = status.turns == 1 ? "turn" : "turns"
    let base = "\(status.turns) \(turnWord)"
    if status.mode == .gemini {
      if let limit = status.limit, limit > 0 {
        return "\(base) · \(status.geminiCalls) of \(limit) API calls"
      }
      return "\(base) · \(status.geminiCalls) API calls · No turn cap"
    }
    return "\(base) · No API calls"
  }

  var statusInfoText: String {
    guard let status = status else { return infoMessage }
    if !status.paused.isEmpty {
      return "Paused · \(status.paused) No turn scheduled."
    }
    if let stroke = status.stroke {
      let labelText = stroke.label ?? "district"
      let idx = stroke.index ?? 0
      let total = stroke.total ?? 0
      return "Building \(labelText) · \(idx)/\(total)"
    }
    if status.planning {
      return "Nova is choosing a move…"
    }
    if let nextTurnAt = nextTurnAt {
      let date = Date(timeIntervalSince1970: nextTurnAt / 1000.0)
      return "Scheduled for \(Self.timeFormatter.string(from: date))"
    }
    return "Waiting for the server…"
  }

  var resumeHintText: String? {
    guard let status = status, status.canResume, status.mode == .gemini else { return nil }
    if let limit = status.limit, limit > 0 {
      return
        "Resume with \(limit - status.geminiCalls) Gemini requests left. Turn off and back on to start without a turn cap."
    }
    return
      "Resuming runs Gemini planning until you turn Autopilot off, even when the app is closed."
  }

  var expandHintText: String {
    let suffix = status?.mode == .gemini ? " Uses one Gemini request." : ""
    return "Build roads, homes, jobs and utilities together.\(suffix)"
  }

  var priceText: String {
    if selectedMode == .gemini {
      return
        "No turn cap. Gemini plans each turn, even with this app closed. Turn Autopilot off to stop it. Only city statistics and possible moves go to Gemini."
    }
    return "Local rules only. Runs entirely on the server without Gemini."
  }

  private var idleInfoText: String {
    if !online { return "Checking server…" }
    if selectedMode == .gemini && !ready {
      return
        "Gemini is not configured on this server. Set up gemini-4-neon or choose the local planner."
    }
    return "Off. Nothing will run until you turn this on."
  }

  // MARK: Handoff Lock

  func block(_ text: String, retry: Bool = false) {
    locked = true
    handoffText = text
    canRetryHandoff = retry
  }

  func unlock() {
    locked = false
    handoffText = ""
    canRetryHandoff = false
  }

  func syncTokenFromStorage() {
    guard ZoneboroughFeatures.companion else { return }
    let stored = ZoneboroughFeatures.companion ? saveStore.getItem(Self.storageKey) : nil
    let normalized = (stored?.isEmpty == false) ? stored : nil
    if normalized == nil && token != nil {
      let existing = ws
      ws = nil
      isSocketOpen = false
      pendingOpenPayload = nil
      deadlineTask?.cancel()
      deadlineTask = nil
      existing?.cancel(with: .normalClosure, reason: nil)
      token = nil
      accept(nil)
      unlock()
    } else if let normalized = normalized, normalized != token {
      token = normalized
      block("AI Autopilot was opened in another session. Reconnect to continue.", retry: true)
    }
  }

  // MARK: Countdown Clock

  // The simulation clock can be paused or accelerated. This clock follows
  // the server's wall-time schedule and never starts a request itself.
  func accept(_ nextStatus: PilotStatus?) {
    status = nextStatus
    nextTurnAt = PilotClock.deadlineFor(nextStatus, awayNowMs())
    if nextStatus != nil {
      infoMessage = statusInfoText
    }
    onActivity?(nextStatus)
    refreshClock(force: true)
  }

  func refreshClock(force: Bool = false) {
    let now = awayNowMs()
    if !force && (nextTurnAt == nil || now < nextRefresh) { return }

    let display: TurnClockDisplay?
    if let deadline = nextTurnAt, let state = status, let nextAt = state.nextAt {
      let duration = nextAt - (state.scheduledAt ?? state.serverNow)
      display = PilotClock.turnClock(deadline, now, duration)
    } else {
      display = nil
    }
    clock = display

    clockTask?.cancel()
    clockTask = nil

    if display != nil, let deadline = nextTurnAt {
      let remainder = (deadline - now).truncatingRemainder(dividingBy: 1000.0)
      let delayMs = max(30.0, remainder > 0 ? remainder : 1000.0)
      nextRefresh = now + delayMs
      if isAppActive && deadline > now {
        let nanos = UInt64(delayMs * 1_000_000.0)
        clockTask = Task { [weak self] in
          try? await Task.sleep(nanoseconds: nanos)
          guard !Task.isCancelled else { return }
          self?.refreshClock(force: true)
        }
      }
    } else {
      nextRefresh = .infinity
    }
  }

  // MARK: Server Capability Probe

  func checkServerInfo() {
    guard status == nil else {
      refreshClock(force: true)
      return
    }
    cancelInfoProbe()
    online = false
    ready = false
    serverCheckFailed = false
    isCheckingServer = true
    infoMessage = idleInfoText

    guard let task = makeWebSocketTask() else {
      isCheckingServer = false
      serverCheckFailed = true
      infoMessage = "Set a Cityscape server URL in Device Settings to use AI Autopilot."
      return
    }

    infoSocket = task
    infoTimerTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: kInfoTimeoutNanoseconds)
      guard !Task.isCancelled else { return }
      self?.finishInfoProbe(for: task)
    }
    task.resume()
    receiveInfo(on: task)
  }

  private func cancelInfoProbe() {
    infoTimerTask?.cancel()
    infoTimerTask = nil
    let existing = infoSocket
    infoSocket = nil
    existing?.cancel(with: .normalClosure, reason: nil)
  }

  private func receiveInfo(on task: URLSessionWebSocketTask) {
    task.receive { [weak self] result in
      Task { @MainActor in
        guard let self = self, self.infoSocket === task else { return }
        if case .success(let message) = result {
          let data: Data?
          switch message {
          case .string(let text): data = text.data(using: .utf8)
          case .data(let raw): data = raw
          @unknown default: data = nil
          }
          if let data = data,
            let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            dict["op"] as? String == "awayInfo"
          {
            self.ready = awayStrictBool(dict["gemini"]) ?? false
            self.online = true
            self.serverCheckFailed = false
            self.infoMessage = self.idleInfoText
          }
        }
        self.finishInfoProbe(for: task)
      }
    }
  }

  private func finishInfoProbe(for task: URLSessionWebSocketTask) {
    guard infoSocket === task else { return }
    infoTimerTask?.cancel()
    infoTimerTask = nil
    infoSocket = nil
    isCheckingServer = false
    task.cancel(with: .normalClosure, reason: nil)
    if !online && status == nil {
      serverCheckFailed = true
      infoMessage = "Server unavailable. Reopen AI Autopilot to try again."
    }
  }

  // MARK: Lifecycle & Commands

  func setActive(_ active: Bool) {
    isAppActive = active
    if active {
      if token != nil && ws == nil {
        resume()
      } else {
        refreshClock(force: true)
      }
    } else {
      clockTask?.cancel()
      clockTask = nil
      release()
    }
  }

  func toggle() {
    guard ZoneboroughFeatures.companion else { return }
    guard !locked else { return }
    if active {
      guard let socket = ws, isSocketOpen else {
        resume()
        return
      }
      block("Turning off Autopilot…")
      sendJSON(["op": "awayStop"], on: socket)
      startDeadline()
      return
    }
    if let existing = saveStore.getItem(Self.storageKey), !existing.isEmpty {
      notice?("AI Autopilot is already open. Reconnect to continue.")
      return
    }
    guard let snap = snapshot?() else { return }
    guard let newToken = DeviceIdentity.randomHex(byteCount: 32) else {
      notice?("Could not create a secure Autopilot session token.")
      return
    }
    let mode = selectedMode
    approvalNotice = nil
    saveStore.setItem(Self.storageKey, newToken)
    token = newToken
    let device = (mode == .gemini) ? DeviceIdentity.browserProof(in: saveStore) : nil
    open(
      .start(
        mode: mode,
        device: device,
        token: newToken,
        save: snap.save,
        speed: snap.speed
      )
    )
  }

  func resume() {
    guard let currentToken = token, ws == nil, isAppActive else { return }
    let stored = ZoneboroughFeatures.companion ? saveStore.getItem(Self.storageKey) : nil
    if stored != currentToken {
      syncTokenFromStorage()
      return
    }
    open(.resume(device: nil, token: currentToken))
  }

  func open(_ request: AwayOpenRequest) {
    let starting = request.isStarting
    guard let task = makeWebSocketTask() else {
      if starting {
        token = nil
        saveStore.removeItem(Self.storageKey)
        unlock()
        let message = "Set a Cityscape server URL in Device Settings to use AI Autopilot."
        infoMessage = message
        notice?(message)
      } else {
        block(
          "Set your Cityscape server URL in Device Settings to reconnect to AI Autopilot.",
          retry: true
        )
      }
      return
    }

    block(starting ? "Saving your city for Autopilot…" : "Recovering your city…")
    isStartingRequest = starting
    isSocketOpen = false
    pendingOpenPayload = request.toPayload()
    ws = task
    startDeadline()
    task.resume()
    receiveNext(on: task)
  }

  func continueAfterRestart() {
    guard let status = status, status.canResume, !locked, let socket = ws, isSocketOpen else {
      return
    }
    resumeError = ""
    restartApprovalNotice = nil
    block("Resuming Autopilot…")
    startDeadline()
    var payload: [String: Any] = ["op": "awayContinue"]
    if status.mode == .gemini {
      payload["device"] = DeviceIdentity.browserProof(in: saveStore)
    }
    sendJSON(payload, on: socket)
  }

  func expand() {
    guard !locked,
      status?.planning != true,
      (status?.paused.isEmpty ?? true),
      let socket = ws,
      isSocketOpen
    else {
      return
    }
    isExpanding = true
    sendJSON(["op": "awayExpand"], on: socket)
  }

  @discardableResult
  func edit(_ command: String, _ params: [String: Any] = [:]) -> Bool {
    guard let socket = ws, isSocketOpen, !locked else { return false }
    var payload = params
    payload["op"] = "pilotEdit"
    payload["command"] = command
    return sendJSON(payload, on: socket)
  }

  @discardableResult
  func editDistrict(_ plan: DistrictPlan) -> Bool {
    guard let data = try? JSONEncoder().encode(plan),
      let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else {
      return false
    }
    return edit("district", ["plan": dict])
  }

  func release() {
    guard token != nil, let socket = ws, !locked else { return }
    let wasOpen = isSocketOpen
    ws = nil
    isSocketOpen = false
    pendingOpenPayload = nil
    deadlineTask?.cancel()
    deadlineTask = nil
    locked = true
    if wasOpen {
      socket.send(.string("{\"op\":\"awayRelease\"}")) { _ in
        socket.cancel(with: .normalClosure, reason: nil)
      }
    } else {
      socket.cancel(with: .normalClosure, reason: nil)
    }
  }

  func invalidate() {
    cancelInfoProbe()
    clockTask?.cancel()
    clockTask = nil
    deadlineTask?.cancel()
    deadlineTask = nil
    let existing = ws
    ws = nil
    isSocketOpen = false
    pendingOpenPayload = nil
    existing?.cancel(with: .normalClosure, reason: nil)
    urlSession?.invalidateAndCancel()
    urlSession = nil
  }

  // MARK: Internal Socket Handling

  private func ensureSession() -> URLSession {
    if let existing = urlSession { return existing }
    let created = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    urlSession = created
    return created
  }

  private func makeWebSocketTask() -> URLSessionWebSocketTask? {
    guard let wsURL = settings.roomWebSocketURL else { return nil }
    var request = URLRequest(url: wsURL)
    if let origin = settings.roomOriginHeader {
      request.setValue(origin, forHTTPHeaderField: "Origin")
    }
    let task = ensureSession().webSocketTask(with: request)
    task.maximumMessageSize = kMaxAwayMessageBytes
    return task
  }

  private func startDeadline() {
    deadlineTask?.cancel()
    let current = ws
    deadlineTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: kDeadlineNanoseconds)
      guard !Task.isCancelled else { return }
      guard let self = self, let current = current, self.ws === current else { return }
      current.cancel(with: .goingAway, reason: nil)
      self.handleClose(for: current)
    }
  }

  @discardableResult
  private func sendJSON(_ payload: [String: Any], on task: URLSessionWebSocketTask) -> Bool {
    guard JSONSerialization.isValidJSONObject(payload),
      let data = try? JSONSerialization.data(withJSONObject: payload),
      let text = String(data: data, encoding: .utf8)
    else {
      return false
    }
    task.send(.string(text)) { [weak self] error in
      guard error != nil else { return }
      Task { @MainActor in
        self?.handleClose(for: task)
      }
    }
    return true
  }

  private func receiveNext(on task: URLSessionWebSocketTask) {
    task.receive { [weak self] result in
      Task { @MainActor in
        guard let self = self, self.ws === task else { return }
        switch result {
        case .success(let message):
          let data: Data?
          switch message {
          case .string(let text): data = text.data(using: .utf8)
          case .data(let raw): data = raw
          @unknown default: data = nil
          }
          if let data = data {
            self.handleMessage(data, from: task)
          }
          if self.ws === task {
            self.receiveNext(on: task)
          }
        case .failure:
          self.handleClose(for: task)
        }
      }
    }
  }

  private func handleOpen(for task: URLSessionWebSocketTask) {
    if infoSocket === task {
      sendJSON(["op": "awayInfo"], on: task)
      return
    }
    guard ws === task else { return }
    isSocketOpen = true
    if let payload = pendingOpenPayload {
      pendingOpenPayload = nil
      sendJSON(payload, on: task)
    }
  }

  private func handleMessage(_ data: Data, from task: URLSessionWebSocketTask) {
    guard ws === task,
      let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let op = dict["op"] as? String
    else {
      return
    }

    if op == "pilotPlanning" || op == "pilotStroke" {
      guard var current = status else { return }
      isExpanding = false
      current.planning = true
      if let strokeDict = dict["stroke"] as? [String: Any],
        JSONSerialization.isValidJSONObject(strokeDict),
        let strokeData = try? JSONSerialization.data(withJSONObject: strokeDict),
        let stroke = try? JSONDecoder().decode(PlanStroke.self, from: strokeData)
      {
        current.stroke = stroke
      } else {
        current.stroke = nil
      }
      accept(current)
      return
    }

    if op == "pilotRejected", let errorText = dict["error"] as? String {
      isExpanding = false
      let command = dict["command"] as? String
      let hasDeviceId = dict.keys.contains("deviceId")
      let deviceId = dict["deviceId"] as? String
      if command == "continue" {
        deadlineTask?.cancel()
        deadlineTask = nil
        unlock()
        resumeError = errorText
        if hasDeviceId {
          restartApprovalNotice = DeviceIdentity.notice(for: deviceId)
        }
        notice?(errorText)
        return
      }
      let rejected = PilotRejectedMessage(
        command: command,
        error: errorText,
        deviceId: deviceId,
        hasDeviceId: hasDeviceId
      )
      onMove?(.rejected(rejected))
      return
    }

    if op == "pilotUpdate",
      let save = dict["save"] as? String,
      let speed = awayStrictInt(dict["speed"]),
      var decoded = try? JSONDecoder().decode(PilotStatus.self, from: data)
    {
      isExpanding = false
      decoded.save = nil
      decoded.speed = nil
      accept(decoded)
      let update = PilotUpdateMessage(
        status: decoded,
        save: save,
        speed: speed,
        command: dict["command"] as? String,
        tool: awayStrictInt(dict["tool"]),
        cost: awayStrictInt(dict["cost"])
      )
      onMove?(.update(update))
      return
    }

    deadlineTask?.cancel()
    deadlineTask = nil
    let starting = isStartingRequest

    if op == "awayState",
      let save = dict["save"] as? String,
      let speed = awayStrictInt(dict["speed"]),
      var decoded = try? JSONDecoder().decode(PilotStatus.self, from: data)
    {
      decoded.save = nil
      decoded.speed = nil
      isExpanding = false
      resumeError = ""
      restartApprovalNotice = nil
      accept(decoded)
      unlock()
      let didChange = !starting && (restore?(save, speed) ?? false)
      let hasReportTurns = (decoded.report?.turns ?? 0) > 0
      changed?((didChange && hasReportTurns) || !decoded.paused.isEmpty)
      if !isAppActive {
        release()
      }
      return
    }

    let errorCode = dict["code"] as? String
    let isAwayError = (op == "awayError" && dict["message"] is String)
    if op == "awayStopped"
      || (isAwayError && (errorCode == "missing" || (starting && status == nil)))
    {
      ws = nil
      isSocketOpen = false
      pendingOpenPayload = nil
      isExpanding = false
      task.cancel(with: .normalClosure, reason: nil)
      token = nil
      accept(nil)
      if let save = dict["save"] as? String, let speed = awayStrictInt(dict["speed"]) {
        _ = restore?(save, speed)
      }
      saveStore.removeItem(Self.storageKey)
      unlock()
      if !starting || op == "awayStopped" {
        changed?(false)
      }
      let rawMessage = dict["message"] as? String
      let message =
        (rawMessage?.isEmpty == false ? rawMessage : nil)
        ?? "AI Autopilot is off. Your city is saved here."
      infoMessage = message
      if starting && op == "awayError" && errorCode == "access" {
        approvalNotice = DeviceIdentity.notice(for: dict["deviceId"] as? String)
      }
      notice?(message)
      return
    }

    if (isAwayError || op == "error"), let message = dict["message"] as? String {
      ws = nil
      isSocketOpen = false
      pendingOpenPayload = nil
      isExpanding = false
      task.cancel(with: .normalClosure, reason: nil)
      block(message, retry: true)
    }
  }

  private func handleClose(for task: URLSessionWebSocketTask) {
    if infoSocket === task {
      finishInfoProbe(for: task)
      return
    }
    guard ws === task else { return }
    ws = nil
    isSocketOpen = false
    pendingOpenPayload = nil
    isExpanding = false
    deadlineTask?.cancel()
    deadlineTask = nil
    if isAppActive {
      let retryActiveSession = !locked && status != nil
      block("Connection lost. Reconnect before editing to keep your progress.", retry: true)
      if retryActiveSession {
        resume()
      }
    }
  }

  // MARK: URLSessionWebSocketDelegate

  nonisolated func urlSession(
    _ session: URLSession,
    webSocketTask: URLSessionWebSocketTask,
    didOpenWithProtocol proto: String?
  ) {
    Task { @MainActor [weak self] in
      self?.handleOpen(for: webSocketTask)
    }
  }

  nonisolated func urlSession(
    _ session: URLSession,
    webSocketTask: URLSessionWebSocketTask,
    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
    reason: Data?
  ) {
    Task { @MainActor [weak self] in
      self?.handleClose(for: webSocketTask)
    }
  }

  nonisolated func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: Error?
  ) {
    guard let wsTask = task as? URLSessionWebSocketTask else { return }
    Task { @MainActor [weak self] in
      self?.handleClose(for: wsTask)
    }
  }
}
