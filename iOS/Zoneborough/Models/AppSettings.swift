import Foundation
import SwiftUI

enum PencilGestureAction: String, CaseIterable, Identifiable {
    case togglePan = "pan"
    case undo = "undo"
    case toggleOrbit = "orbit"
    case none = "none"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .togglePan: return "Move the map"
        case .undo: return "Undo"
        case .toggleOrbit: return "Turn the camera"
        case .none: return "Off"
        }
    }
}

// No runtime preference or incoming link can enable online play in a store build.
enum ZoneboroughFeatures {
  static let advanced = ZoneboroughRules.advanced
  static let companion = advanced
}

@MainActor
final class AppSettings: ObservableObject {
    private enum Keys {
        static let serverURL = "cityscape.ios.serverURL"
        static let keepScreenAwake = "cityscape.ios.keepScreenAwake"
        static let ignoreSilentSwitch = "cityscape.ios.ignoreSilentSwitch"
        static let hapticsEnabled = "cityscape.ios.hapticsEnabled"
        static let showOrbitButton = "cityscape.ios.showOrbitButton"
        static let liftTouchPreview = "cityscape.ios.liftTouchPreview"
        static let pencilAction = "cityscape.ios.pencilAction"
        static let hideStatusBar = "cityscape.ios.hideStatusBar"
    }

    private let defaults: UserDefaults

    /// Optional Cityscape Node server URL (e.g. `https://city.example.com` or
    /// `http://192.mac.local:4186`) used for `/city-room` (Multiplayer,
    /// Grow city, Resolve growth, and AI Autopilot). Leave blank for offline solo play.
    @Published var serverURL: String {
        didSet { defaults.set(serverURL, forKey: Keys.serverURL) }
    }

    @Published var keepScreenAwake: Bool {
        didSet { defaults.set(keepScreenAwake, forKey: Keys.keepScreenAwake) }
    }

    @Published var ignoreSilentSwitch: Bool {
        didSet { defaults.set(ignoreSilentSwitch, forKey: Keys.ignoreSilentSwitch) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    @Published var showOrbitButton: Bool {
        didSet { defaults.set(showOrbitButton, forKey: Keys.showOrbitButton) }
    }

    @Published var liftTouchPreview: Bool {
        didSet { defaults.set(liftTouchPreview, forKey: Keys.liftTouchPreview) }
    }

    @Published var pencilAction: PencilGestureAction {
        didSet { defaults.set(pencilAction.rawValue, forKey: Keys.pencilAction) }
    }

    @Published var hideStatusBar: Bool {
        didSet { defaults.set(hideStatusBar, forKey: Keys.hideStatusBar) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.serverURL = ZoneboroughFeatures.companion ? (defaults.string(forKey: Keys.serverURL) ?? "") : ""
        self.keepScreenAwake = defaults.object(forKey: Keys.keepScreenAwake) as? Bool ?? false
        self.ignoreSilentSwitch = defaults.object(forKey: Keys.ignoreSilentSwitch) as? Bool ?? false
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        self.showOrbitButton = defaults.object(forKey: Keys.showOrbitButton) as? Bool ?? true
        self.liftTouchPreview = defaults.object(forKey: Keys.liftTouchPreview) as? Bool ?? true
        self.hideStatusBar = ZoneboroughFeatures.companion && (defaults.object(forKey: Keys.hideStatusBar) as? Bool ?? false)
        let rawPencil = defaults.string(forKey: Keys.pencilAction) ?? PencilGestureAction.togglePan.rawValue
        self.pencilAction = PencilGestureAction(rawValue: rawPencil) ?? .togglePan
    }

    /// Normalized `http(s)://host[:port]` base URL, or `nil` when offline or invalid.
    var normalizedServerBaseURL: URL? {
        guard ZoneboroughFeatures.companion else { return nil }
        return Self.normalizeServerURL(serverURL)
    }

    /// Normalized `ws(s)://host[:port]/city-room` URL for the companion server.
    var roomWebSocketURL: URL? {
        guard let base = normalizedServerBaseURL,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = (components.scheme?.lowercased() == "https") ? "wss" : "ws"
        let trimmedPath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = trimmedPath.isEmpty ? "/city-room" : "/\(trimmedPath)/city-room"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Matching `Origin` header value (`http(s)://host[:port]`) for `server/rooms`.
    var roomOriginHeader: String? {
        guard let base = normalizedServerBaseURL,
              let scheme = base.scheme?.lowercased(),
              let host = base.host else {
            return nil
        }
        let hostPart = host.contains(":") ? "[\(host)]" : host
        if let port = base.port,
           !((scheme == "http" && port == 80) || (scheme == "https" && port == 443)) {
            return "\(scheme)://\(hostPart):\(port)"
        }
        return "\(scheme)://\(hostPart)"
    }

    static func normalizeServerURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "https://\(trimmed)"
        }
        guard var components = URLComponents(string: trimmed),
              let rawScheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        switch rawScheme {
        case "http", "ws":
            components.scheme = "http"
        case "https", "wss":
            components.scheme = "https"
        default:
            return nil
        }
        components.query = nil
        components.fragment = nil
        if components.path == "/" {
            components.path = ""
        } else if components.path.hasSuffix("/city-room") {
            components.path = String(components.path.dropLast("/city-room".count))
        }
        return components.url
    }
}
