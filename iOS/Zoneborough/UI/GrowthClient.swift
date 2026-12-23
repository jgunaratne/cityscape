import Combine
import Foundation

private let kMaxGrowthMessageBytes = 16 * 1024 * 1024
private let kDistrictTimeoutNanoseconds: UInt64 = 16_000_000_000
private let kRecoveryTimeoutNanoseconds: UInt64 = 36_000_000_000

private func growthStrictBool(_ value: Any) -> Bool? {
  guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
    return nil
  }
  return number.boolValue
}

private func makeErrorMessage(_ text: String) -> DistrictMessage {
  DistrictMessage(
    op: "district",
    plan: nil,
    built: nil,
    error: text,
    deviceId: nil,
    hasDeviceId: false
  )
}

private func makeBuiltMessage() -> DistrictMessage {
  DistrictMessage(
    op: "district",
    plan: nil,
    built: true,
    error: nil,
    deviceId: nil,
    hasDeviceId: false
  )
}

// The preview has no authority over a shared city: only the host may return
// the server-issued plan ID. The server keeps the actual construction list.
@MainActor
final class GrowthClient: NSObject, ObservableObject, URLSessionWebSocketDelegate {
  static let defaultInfoText: String =
    "Preview first. No city funds are spent until you build."

  static let sourceLabels: [PlanSource: String] = [
    .gemini: "Gemini",
    .local: "Local planner",
    .fallback: "Local fallback",
    .template: "District blueprint",
  ]

  static let blockOptions: [Int] = [1, 2, 4]

  static let priorityOptions: [(id: String, label: String)] = [
    ("balanced", "Balanced growth"),
    ("homes", "More homes"),
    ("jobs", "More jobs"),
  ]

  @Published var blocks: Int = 2
  @Published var priority: String = "balanced"
  @Published var useGemini: Bool = false
  @Published private(set) var pending: Bool = false
  @Published private(set) var plan: DistrictPlan? = nil
  @Published private(set) var infoMessage: String = GrowthClient.defaultInfoText
  @Published private(set) var approvalNotice: DeviceIdentity.ApprovalNotice? = nil

  let room: MultiplayerClient
  var onShowDistrict: ((DistrictPlan?) -> Void)?
  var onDone: ((DistrictPlan) -> Void)?

  private let settings: AppSettings
  private let saveStore: SaveStore
  private var urlSession: URLSession?
  private var soloSocket: URLSessionWebSocketTask?
  private var pendingOpenPayload: [String: Any]?
  private var timerTask: Task<Void, Never>?

  init(
    settings: AppSettings,
    saveStore: SaveStore,
    room: MultiplayerClient,
    onShowDistrict: ((DistrictPlan?) -> Void)? = nil,
    onDone: ((DistrictPlan) -> Void)? = nil
  ) {
    self.settings = settings
    self.saveStore = saveStore
    self.room = room
    self.onShowDistrict = onShowDistrict
    self.onDone = onDone
    super.init()
    self.room.onDistrict = { [weak self] message in
      self?.receive(message)
    }
  }

  static func actionSummary(for plan: DistrictPlan) -> String {
    plan.actions.map { action in
      let name: String
      if action.tool >= 0, action.tool < TOOLS.count {
        name = TOOLS[action.tool].name.lowercased()
      } else {
        name = "tile"
      }
      return "\(fmt(action.indices.count)) \(name)"
    }
    .joined(separator: " · ")
  }

  // MARK: Lifecycle and Commands

  func reset() {
    timerTask?.cancel()
    timerTask = nil
    pending = false
    closeSoloSocket()
    plan = nil
    approvalNotice = nil
    infoMessage = Self.defaultInfoText
    onShowDistrict?(nil)
  }

  func invalidate() {
    reset()
    urlSession?.invalidateAndCancel()
    urlSession = nil
  }

  func preview(city: City, template: String? = nil, fix: String? = nil) {
    guard !pending else { return }
    let isRecovery = (fix != nil)
    let gemini: Bool
    if let fix = fix {
      gemini = (fix == "gemini")
    } else {
      gemini = (room.state == nil) && (template == nil) && useGemini
    }

    var params: [String: Any] = [
      "blocks": blocks,
      "priority": priority,
      "recovery": isRecovery,
      "gemini": gemini,
    ]
    if let template = template {
      params["template"] = template
    }

    pending = true
    approvalNotice = nil
    if isRecovery {
      infoMessage =
        gemini
        ? "Asking Gemini to choose a safe site…"
        : "Checking utility needs and clear sites…"
    } else {
      infoMessage = "Checking connections, costs and demand…"
    }

    let timeout = isRecovery ? kRecoveryTimeoutNanoseconds : kDistrictTimeoutNanoseconds
    timerTask?.cancel()
    timerTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: timeout)
      guard !Task.isCancelled else { return }
      self?.receive(makeErrorMessage("Preview timed out. Please try again."))
    }

    if room.state != nil {
      room.send("district", params)
      return
    }

    guard let wsURL = settings.roomWebSocketURL else {
      receive(
        makeErrorMessage("Set a Cityscape server URL in Device Settings to preview districts.")
      )
      return
    }

    var request = URLRequest(url: wsURL)
    if let origin = settings.roomOriginHeader {
      request.setValue(origin, forHTTPHeaderField: "Origin")
    }

    var payload = params
    payload["op"] = "district"
    payload["save"] = city.save()
    if gemini {
      payload["device"] = DeviceIdentity.browserProof(in: saveStore)
    }

    let task = ensureSession().webSocketTask(with: request)
    task.maximumMessageSize = kMaxGrowthMessageBytes
    soloSocket = task
    pendingOpenPayload = payload
    task.resume()
    receiveNext(on: task)
  }

  func receive(_ message: DistrictMessage) {
    guard pending else { return }
    pending = false
    timerTask?.cancel()
    timerTask = nil
    closeSoloSocket()

    if let error = message.error, !error.isEmpty {
      if message.hasDeviceId {
        approvalNotice = DeviceIdentity.notice(for: message.deviceId)
      }
      infoMessage = error
      return
    }

    if message.built == true {
      if let currentPlan = plan {
        onDone?(currentPlan)
      }
      return
    }

    guard let nextPlan = message.plan else { return }
    plan = nextPlan
    infoMessage = ""
    onShowDistrict?(nextPlan)
  }

  func approve(city: City, pilot: AwayModeClient? = nil) {
    guard let currentPlan = plan, !pending else { return }
    pending = true
    if room.state != nil {
      var params: [String: Any] = [:]
      if let id = currentPlan.id {
        params["id"] = id
      }
      room.send("approveDistrict", params)
    } else if let pilot = pilot, pilot.active {
      if !pilot.editDistrict(currentPlan) {
        receive(makeErrorMessage("Reconnect before building."))
      }
    } else {
      let result = city.buildDistrict(currentPlan)
      receive(result.error.isEmpty ? makeBuiltMessage() : makeErrorMessage(result.error))
    }
  }

  // MARK: Internal Solo Socket

  private func ensureSession() -> URLSession {
    if let existing = urlSession { return existing }
    let created = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    urlSession = created
    return created
  }

  private func closeSoloSocket() {
    let existing = soloSocket
    soloSocket = nil
    pendingOpenPayload = nil
    existing?.cancel(with: .normalClosure, reason: nil)
  }

  private func handleOpen(for task: URLSessionWebSocketTask) {
    guard soloSocket === task, let payload = pendingOpenPayload else { return }
    pendingOpenPayload = nil
    guard JSONSerialization.isValidJSONObject(payload),
      let data = try? JSONSerialization.data(withJSONObject: payload),
      let text = String(data: data, encoding: .utf8)
    else {
      receive(makeErrorMessage("Could not encode the district request."))
      return
    }
    task.send(.string(text)) { [weak self] error in
      guard error != nil else { return }
      Task { @MainActor in
        self?.handleClose(for: task)
      }
    }
  }

  private func receiveNext(on task: URLSessionWebSocketTask) {
    task.receive { [weak self] result in
      Task { @MainActor in
        guard let self = self, self.soloSocket === task else { return }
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
          if self.soloSocket === task {
            self.receiveNext(on: task)
          }
        case .failure:
          self.handleClose(for: task)
        }
      }
    }
  }

  private func handleMessage(_ data: Data, from task: URLSessionWebSocketTask) {
    guard soloSocket === task else { return }
    guard let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      receive(makeErrorMessage("Could not plan this district."))
      return
    }
    if dict["op"] as? String == "district" {
      if let parsed = Self.parseDistrictMessage(dict) {
        receive(parsed)
      } else {
        receive(makeErrorMessage("Could not plan this district."))
      }
    } else {
      let text = (dict["message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        ?? "Could not plan this district."
      receive(makeErrorMessage(text))
    }
  }

  private func handleClose(for task: URLSessionWebSocketTask) {
    guard soloSocket === task else { return }
    receive(makeErrorMessage("Could not reach the planning server."))
  }

  private static func parseDistrictMessage(_ dict: [String: Any]) -> DistrictMessage? {
    var built: Bool?
    if let rawBuilt = dict["built"] {
      guard let flag = growthStrictBool(rawBuilt) else { return nil }
      built = flag
    }
    var errorText: String?
    if let rawError = dict["error"] {
      guard let text = rawError as? String else { return nil }
      errorText = text
    }
    var plan: DistrictPlan?
    if let rawPlan = dict["plan"] {
      guard let planDict = rawPlan as? [String: Any],
        JSONSerialization.isValidJSONObject(planDict),
        let planData = try? JSONSerialization.data(withJSONObject: planDict),
        let decoded = try? JSONDecoder().decode(DistrictPlan.self, from: planData)
      else {
        return nil
      }
      plan = decoded
    }
    return DistrictMessage(
      op: "district",
      plan: plan,
      built: built,
      error: errorText,
      deviceId: dict["deviceId"] as? String,
      hasDeviceId: dict.keys.contains("deviceId")
    )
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
