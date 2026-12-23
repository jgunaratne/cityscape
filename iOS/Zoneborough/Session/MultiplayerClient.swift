import Combine
import Foundation
import UIKit

struct DistrictMessage: Equatable {
  var op: String = "district"
  var plan: DistrictPlan?
  var built: Bool?
  var error: String?
  var deviceId: String?
  var hasDeviceId: Bool = false
}

private let kMaxRoomMessageBytes = 16 * 1024 * 1024

private func isStrictJSONBool(_ value: Any) -> Bool? {
  guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
    return nil
  }
  return number.boolValue
}

// Invite IDs stay in the URL fragment so sharing a room does not add them
// to HTTP access logs.
@MainActor
final class MultiplayerClient: NSObject, ObservableObject, URLSessionWebSocketDelegate {
  @Published var code: String = ""
  @Published var name: String = "Mayor"
  @Published var useGemini: Bool = false
  @Published private(set) var state: RoomState? = nil
  @Published private(set) var isConnecting: Bool = false
  @Published private(set) var approvalNotice: DeviceIdentity.ApprovalNotice? = nil

  var onReceive: ((RoomState, Bool) -> Void)?
  var onNotify: ((String) -> Void)?
  var onLeave: (() -> Void)?
  var onRedraw: (() -> Void)?
  var onDistrict: ((DistrictMessage) -> Void)?

  private let settings: AppSettings
  private let saveStore: SaveStore
  private var urlSession: URLSession?
  private var socket: URLSessionWebSocketTask?
  private var isSocketOpen: Bool = false
  private var pendingOpenPayload: [String: Any]?

  init(
    settings: AppSettings,
    saveStore: SaveStore,
    onReceive: ((RoomState, Bool) -> Void)? = nil,
    onNotify: ((String) -> Void)? = nil,
    onLeave: (() -> Void)? = nil,
    onRedraw: (() -> Void)? = nil
  ) {
    self.settings = settings
    self.saveStore = saveStore
    self.onReceive = onReceive
    self.onNotify = onNotify
    self.onLeave = onLeave
    self.onRedraw = onRedraw
    super.init()
  }

  // MARK: Derived State

  var leader: Bool {
    guard let state = state else { return true }
    return state.leader == state.you
  }

  var isConnected: Bool {
    state != nil && isSocketOpen
  }

  var onlineCount: Int {
    guard let state = state else { return 0 }
    return state.players.count + (state.bot ? 1 : 0)
  }

  var inviteURL: URL? {
    guard let roomCode = state?.code, !roomCode.isEmpty else { return nil }
    return inviteURL(for: roomCode)
  }

  var inviteURLString: String {
    inviteURL?.absoluteString ?? ""
  }

  func inviteURL(for roomCode: String) -> URL? {
    let trimmed = roomCode.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let base = settings.normalizedServerBaseURL,
      var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
    else {
      return nil
    }
    if components.path.isEmpty {
      components.path = "/"
    }
    var query = URLComponents()
    query.queryItems = [URLQueryItem(name: "room", value: trimmed)]
    components.percentEncodedFragment = query.percentEncodedQuery
    return components.url
  }

  static func extractRoomCode(from url: URL) -> String? {
    guard
      let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment,
      !fragment.isEmpty
    else {
      return nil
    }
    var components = URLComponents()
    components.percentEncodedQuery = fragment
    guard let value = components.queryItems?.first(where: { $0.name == "room" })?.value else {
      return nil
    }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  // MARK: Connection & Messaging

  func send(_ op: String, _ params: [String: Any] = [:]) {
    guard let socket = socket, isSocketOpen else {
      onNotify?("Connection lost. Join the room again.")
      return
    }
    var payload = params
    payload["op"] = op
    sendJSON(payload, on: socket)
  }

  func create(city: City, speed: Int, name: String? = nil, gemini: Bool? = nil) {
    connect(start: true, city: city, speed: speed, name: name, code: nil, gemini: gemini)
  }

  func join(city: City, speed: Int = 1, name: String? = nil, code: String? = nil) {
    connect(start: false, city: city, speed: speed, name: name, code: code, gemini: false)
  }

  func connect(
    start: Bool,
    city: City,
    speed: Int,
    name: String? = nil,
    code: String? = nil,
    gemini: Bool? = nil
  ) {
    guard socket == nil else { return }
    let trimmedName = (name ?? self.name).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
      onNotify?("Choose a display name first.")
      return
    }
    self.name = trimmedName

    let trimmedCode = (code ?? self.code).trimmingCharacters(in: .whitespacesAndNewlines)
    if !start && trimmedCode.isEmpty {
      onNotify?("Paste a room code or use an invite link.")
      return
    }
    if !start {
      self.code = trimmedCode
    }

    let enableGemini = start ? (gemini ?? self.useGemini) : false
    if start {
      self.useGemini = enableGemini
    }
    self.approvalNotice = nil

    guard let wsURL = settings.roomWebSocketURL else {
      onNotify?("Set a Cityscape server URL in Device Settings to play together.")
      return
    }

    var request = URLRequest(url: wsURL)
    if let origin = settings.roomOriginHeader {
      request.setValue(origin, forHTTPHeaderField: "Origin")
    }

    if start {
      var payload: [String: Any] = [
        "op": "create",
        "name": trimmedName,
        "save": city.save(),
        "speed": speed,
        "gemini": enableGemini,
      ]
      if enableGemini {
        payload["device"] = DeviceIdentity.browserProof(in: saveStore)
      }
      pendingOpenPayload = payload
    } else {
      pendingOpenPayload = [
        "op": "join",
        "name": trimmedName,
        "code": trimmedCode,
      ]
    }

    let task = ensureSession().webSocketTask(with: request)
    task.maximumMessageSize = kMaxRoomMessageBytes
    socket = task
    isSocketOpen = false
    isConnecting = true
    task.resume()
    receiveNext(on: task)
    onRedraw?()
  }

  func disconnect(clear: Bool = true) {
    let existing = socket
    socket = nil
    isSocketOpen = false
    isConnecting = false
    pendingOpenPayload = nil
    existing?.cancel(with: .normalClosure, reason: nil)

    let joined = state != nil
    state = nil
    if clear {
      code = ""
      approvalNotice = nil
    }
    if joined {
      onLeave?()
    }
    onRedraw?()
  }

  func invalidate() {
    disconnect(clear: false)
    urlSession?.invalidateAndCancel()
    urlSession = nil
  }

  // MARK: Clipboard

  func copyInviteLink() {
    let link = inviteURLString
    guard !link.isEmpty else {
      onNotify?("No invite link is available yet.")
      return
    }
    UIPasteboard.general.string = link
    onNotify?("Invite link copied")
  }

  func copyRoomCode() {
    guard let roomCode = state?.code, !roomCode.isEmpty else { return }
    UIPasteboard.general.string = roomCode
    onNotify?("Room code copied")
  }

  // MARK: Internal Socket Handling

  private func ensureSession() -> URLSession {
    if let existing = urlSession { return existing }
    let created = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    urlSession = created
    return created
  }

  private func sendJSON(_ payload: [String: Any], on task: URLSessionWebSocketTask) {
    guard JSONSerialization.isValidJSONObject(payload),
      let data = try? JSONSerialization.data(withJSONObject: payload),
      let text = String(data: data, encoding: .utf8)
    else {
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
        guard let self = self, self.socket === task else { return }
        switch result {
        case .success(let message):
          let data: Data?
          switch message {
          case .string(let text):
            data = text.data(using: .utf8)
          case .data(let raw):
            data = raw
          @unknown default:
            data = nil
          }
          if let data = data {
            self.handleMessage(data, from: task)
          }
          if self.socket === task {
            self.receiveNext(on: task)
          }
        case .failure:
          self.handleClose(for: task)
        }
      }
    }
  }

  private func handleOpen(for task: URLSessionWebSocketTask) {
    guard socket === task else { return }
    isSocketOpen = true
    if let payload = pendingOpenPayload {
      pendingOpenPayload = nil
      sendJSON(payload, on: task)
    }
  }

  private func handleMessage(_ data: Data, from task: URLSessionWebSocketTask) {
    guard socket === task,
      let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let op = dict["op"] as? String
    else {
      return
    }

    switch op {
    case "deviceRequired":
      disconnect(clear: false)
      approvalNotice = DeviceIdentity.notice(for: dict["deviceId"] as? String)
      useGemini = true

    case "district":
      guard let message = Self.parseDistrictMessage(dict) else { return }
      onDistrict?(message)

    case "error":
      let text = dict["message"] as? String ?? ""
      onNotify?(text)
      if state == nil {
        disconnect(clear: false)
      }

    case "state":
      guard let decoded = try? JSONDecoder().decode(RoomState.self, from: data) else { return }
      let first = (state == nil)
      if !first, let previous = state, previous.activity != decoded.activity,
        !decoded.activity.isEmpty
      {
        onNotify?(decoded.activity)
      }
      state = decoded
      code = decoded.code
      isConnecting = false
      onReceive?(decoded, first)

    default:
      break
    }
  }

  private func handleClose(for task: URLSessionWebSocketTask) {
    guard socket === task else { return }
    onNotify?(
      state != nil
        ? "Room disconnected. Your solo city is restored."
        : "Could not join. Check the game server and room code."
    )
    disconnect(clear: false)
  }

  private static func parseDistrictMessage(_ dict: [String: Any]) -> DistrictMessage? {
    var built: Bool?
    if let rawBuilt = dict["built"] {
      guard let flag = isStrictJSONBool(rawBuilt) else { return nil }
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
    let hasDeviceId = dict.keys.contains("deviceId")
    let deviceId = dict["deviceId"] as? String
    return DistrictMessage(
      op: "district",
      plan: plan,
      built: built,
      error: errorText,
      deviceId: deviceId,
      hasDeviceId: hasDeviceId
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
