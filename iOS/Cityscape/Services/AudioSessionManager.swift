import AVFoundation
import Foundation

/// Configures `AVAudioSession` for Cityscape's Lyria soundtrack and Web Audio SFX,
/// and forwards interruption endings so the web view can resume cleanly.
@MainActor
final class AudioSessionManager {
    private var observer: NSObjectProtocol?
    var onInterruptionEnded: (() -> Void)?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType),
                  type == .ended else {
                return
            }
            let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            if options.contains(.shouldResume) {
                Task { @MainActor in
                    try? AVAudioSession.sharedInstance().setActive(true)
                    self?.onInterruptionEnded?()
                }
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func configure(ignoreSilentSwitch: Bool) {
        let session = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category = ignoreSilentSwitch ? .playback : .ambient
        let options: AVAudioSession.CategoryOptions = [.mixWithOthers]
        do {
            try session.setCategory(category, mode: .default, options: options)
            try session.setActive(true)
        } catch {
            // Audio session configuration can fail briefly during transitions; non-fatal.
        }
    }
}
