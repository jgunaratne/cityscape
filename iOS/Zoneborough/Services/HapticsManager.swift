import GameController
import UIKit

/// Keyboard help and settings appear only on an iPad with a keyboard attached.
@MainActor
enum HardwareKeyboard {
    static var isConnected: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && GCKeyboard.coalesced != nil
    }
}

/// Safe haptic feedback wrapper. Gracefully no-ops on iPad models without
/// a Taptic Engine while supporting feedback-capable hardware and accessories.
@MainActor
final class HapticsManager {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let selection = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()

    func trigger(_ kind: String, enabled: Bool) {
        guard enabled else { return }
        switch kind {
        case "light":
            light.impactOccurred()
        case "medium":
            medium.impactOccurred()
        case "selection":
            selection.selectionChanged()
        case "success":
            notification.notificationOccurred(.success)
        case "warning":
            notification.notificationOccurred(.warning)
        default:
            light.impactOccurred()
        }
    }
}
