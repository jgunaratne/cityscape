import AVFoundation
import Combine
import Foundation

// Original Lyria score. Long tracks stream on demand via AVAudioPlayer;
// keeping several decoded stereo PCM buffers would use more memory than the city.
@MainActor
final class Soundtrack: NSObject, ObservableObject, AVAudioPlayerDelegate {
  struct Track: Equatable, Hashable, Identifiable {
    let title: String
    let file: String

    var id: String { file }
  }

  enum Cue: String, CaseIterable, Equatable, Hashable {
    case day
    case sunset
    case night

    var offset: Int {
      switch self {
      case .day: return 0
      case .sunset: return 1
      case .night: return 2
      }
    }
  }

  static let score: [Track] = [
    Track(title: "Breakwater Boulevard", file: "breakwater-boulevard"),
    Track(title: "Promenade at Six", file: "promenade-at-six"),
    Track(title: "Lanterns on the Viaduct", file: "lanterns"),
    Track(title: "Tramway Gardens", file: "tramway-gardens"),
    Track(title: "Copper Horizon", file: "copper-horizon"),
    Track(title: "After the Rain", file: "after-the-rain"),
    Track(title: "Sunlit Crossings", file: "sunlit-crossings"),
    Track(title: "Westbound", file: "westbound"),
    Track(title: "Midnight Transfer", file: "midnight-transfer"),
    Track(title: "Market Street", file: "market-street"),
    Track(title: "Hilltop Waltz", file: "hilltop-waltz"),
    Track(title: "Lighthouse Hours", file: "lighthouse-hours"),
  ]

  @Published private(set) var volume: Double
  @Published private(set) var muted: Bool = false
  @Published private(set) var enabled: Bool = false
  @Published private(set) var index: Int
  @Published private(set) var activeIndex: Int? = nil
  @Published private(set) var isAppActive: Bool = true
  private(set) var userToggled: Bool = false

  var onChange: (() -> Void)?
  var onError: ((String) -> Void)?

  private let random: () -> Double
  private var sequence: Int = 0
  private var player: AVAudioPlayer?
  private var loadedIndex: Int?

  init(
    volume: Double? = nil,
    onChange: (() -> Void)? = nil,
    onError: ((String) -> Void)? = nil,
    random: @escaping () -> Double = { Double.random(in: 0..<1) }
  ) {
    if let volume = volume, volume.isFinite {
      self.volume = clamp(volume, 0.0, 1.0)
    } else {
      self.volume = 0.48
    }
    self.random = random
    let count = Self.score.count
    let drawn = Int(floor(random() * Double(count)))
    self.index = count > 0 ? clamp(drawn, 0, count - 1) : 0
    self.onChange = onChange
    self.onError = onError
    super.init()
  }

  var currentTrack: Track {
    Self.score[jsMod(index, Self.score.count)]
  }

  var isPlaying: Bool {
    enabled && isAppActive && (player?.isPlaying ?? false)
  }

  // MARK: Playback Controls

  func followLight(_ lighting: String) {
    guard let cue = Cue(rawValue: lighting) else { return }
    followLight(cue)
  }

  func followLight(_ cue: Cue) {
    // Initial lighting and changes while paused must not replace the opening
    // draw or reset a partially played song. Each trio is day/sunset/night.
    let count = Self.score.count
    guard enabled, count >= 3, jsMod(index, 3) != cue.offset else { return }
    let trios = count / 3
    let trio = clamp(Int(floor(random() * Double(trios))), 0, trios - 1)
    select(3 * trio + cue.offset)
  }

  func mix(volume: Double, muted: Bool = false) {
    let clamped = volume.isFinite ? clamp(volume, 0.0, 1.0) : self.volume
    self.volume = clamped
    self.muted = muted
    player?.volume = muted ? 0 : Float(clamped)
    onChange?()
  }

  func toggle() {
    userToggled = true
    enabled.toggle()
    visibility()
  }

  @discardableResult
  func autoplay() -> Bool {
    if enabled || userToggled { return enabled }
    enabled = true
    visibility(silentBlock: true)
    return enabled && activeIndex != nil
  }

  func select(_ newIndex: Int) {
    guard !Self.score.isEmpty else { return }
    index = jsMod(newIndex, Self.score.count)
    visibility()
  }

  func next() {
    guard !Self.score.isEmpty else { return }
    select((index + 1) % Self.score.count)
  }

  func setActive(_ active: Bool) {
    guard isAppActive != active else {
      if active && enabled && !(player?.isPlaying ?? false) {
        visibility()
      }
      return
    }
    isAppActive = active
    visibility()
  }

  func visibility(silentBlock: Bool = false) {
    sequence += 1
    let token = sequence
    if !enabled || !isAppActive {
      player?.pause()
      onChange?()
      return
    }
    let count = Self.score.count
    guard count > 0 else {
      failed()
      return
    }

    // Missing, corrupt, or unavailable tracks must not silence the entire
    // playlist. A pause, skip, or background transition cancels this attempt.
    var blocked = false
    for _ in 0..<count {
      guard token == sequence else { return }
      let candidate = jsMod(index, count)
      if loadedIndex != candidate || player == nil {
        activeIndex = nil
        loadedIndex = candidate
        player?.stop()
        player = nil
        let track = Self.score[candidate]
        guard let url = Self.trackURL(for: track.file),
          let nextPlayer = try? AVAudioPlayer(contentsOf: url)
        else {
          index = (candidate + 1) % count
          continue
        }
        nextPlayer.delegate = self
        nextPlayer.volume = muted ? 0 : Float(volume)
        nextPlayer.prepareToPlay()
        player = nextPlayer
      }
      onChange?()
      guard token == sequence else { return }
      if let currentPlayer = player, currentPlayer.play() {
        activeIndex = candidate
        onChange?()
        return
      }
      blocked = true
      player?.stop()
      player = nil
      loadedIndex = nil
      index = (candidate + 1) % count
    }
    if blocked && silentBlock {
      enabled = false
      activeIndex = nil
      player?.pause()
      onChange?()
      return
    }
    failed()
  }

  private func failed() {
    enabled = false
    activeIndex = nil
    player?.pause()
    onChange?()
    onError?("Music could not play. Try the music button again.")
  }

  private static func trackURL(for file: String) -> URL? {
    if let assets = Bundle.main.url(forResource: "GameAssets", withExtension: nil) {
      let candidate =
        assets
        .appendingPathComponent("music", isDirectory: true)
        .appendingPathComponent("\(file).mp3")
      if FileManager.default.fileExists(atPath: candidate.path) {
        return candidate
      }
    }
    return Bundle.main.url(forResource: file, withExtension: "mp3", subdirectory: "GameAssets/music")
  }

  // MARK: AVAudioPlayerDelegate

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor [weak self] in
      guard let self = self, self.player === player else { return }
      self.next()
    }
  }

  nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    Task { @MainActor [weak self] in
      guard let self = self, self.player === player else { return }
      self.player = nil
      self.loadedIndex = nil
      self.next()
    }
  }
}
