import AVFoundation
import Foundation

// Short Omni recordings, decoded once on demand. Volume follows only local
// preferences. Use the confirmed tool ID rather than playing on hover or drag.
@MainActor
final class SoundEffects {
  private static let poolSize = 4
  private static let cooldownSeconds: TimeInterval = 0.08
  private static let harborTimeConstant: TimeInterval = 0.5

  private(set) var volume: Double
  private(set) var ambient: Bool
  private(set) var isActive: Bool = true

  private var engine: AVAudioEngine?
  private var outputMixer: AVAudioMixerNode?
  private var pool: [AVAudioPlayerNode] = []
  private var poolFormats: [AVAudioFormat?] = Array(repeating: nil, count: SoundEffects.poolSize)
  private var poolGenerations: [UInt64] = Array(repeating: 0, count: SoundEffects.poolSize)
  private var activeSlots: [Int] = []

  private var harborNode: AVAudioPlayerNode?
  private var harborBuffer: AVAudioPCMBuffer?
  private var harborLoadAttempted: Bool = false
  private var harborLevel: Double = 0
  private var lastHarborUpdate: TimeInterval?

  private var buffers: [String: AVAudioPCMBuffer] = [:]
  private var failedClips: Set<String> = []
  private var lastPlayTime: TimeInterval = -.infinity
  private var configObserver: NSObjectProtocol?

  init(volume: Double? = nil, ambient: Bool = true) {
    if let volume = volume, volume.isFinite {
      self.volume = clamp(volume, 0.0, 1.0)
    } else {
      self.volume = 0.45
    }
    self.ambient = ambient
  }

  deinit {
    if let configObserver = configObserver {
      NotificationCenter.default.removeObserver(configObserver)
    }
  }

  // MARK: Tool Mapping

  static func soundFor(_ tool: Int) -> String {
    if tool == 0 { return "clear" }
    if tool == 1 || (tool >= 12 && tool <= 15) || tool == 47 { return "road" }
    if (tool >= 16 && tool <= 20) || tool == 36 || tool == 37 || tool == 46 { return "rail" }
    return "build"
  }

  func soundFor(_ tool: Int) -> String {
    Self.soundFor(tool)
  }

  // MARK: Controls

  func enable() {
    guard isActive, volume > 0 else { return }
    if engine == nil {
      let nextEngine = AVAudioEngine()
      let mixer = AVAudioMixerNode()
      mixer.outputVolume = Float(volume)
      nextEngine.attach(mixer)
      nextEngine.connect(mixer, to: nextEngine.mainMixerNode, format: nil)

      var nodes: [AVAudioPlayerNode] = []
      nodes.reserveCapacity(Self.poolSize)
      for _ in 0..<Self.poolSize {
        let node = AVAudioPlayerNode()
        nextEngine.attach(node)
        nodes.append(node)
      }

      self.engine = nextEngine
      self.outputMixer = mixer
      self.pool = nodes
      self.poolFormats = Array(repeating: nil, count: Self.poolSize)
      self.poolGenerations = Array(repeating: 0, count: Self.poolSize)
      self.activeSlots.removeAll()

      configObserver = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: nextEngine,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          self?.handleConfigurationChange()
        }
      }
    }
    guard let engine = engine else { return }
    if !engine.isRunning {
      do {
        try engine.start()
      } catch {
        // Audio hardware may be unavailable transiently during session transitions.
      }
    }
  }

  func setVolume(_ newVolume: Double) {
    let clamped = newVolume.isFinite ? clamp(newVolume, 0.0, 1.0) : volume
    volume = clamped
    if clamped > 0 {
      enable()
    }
    outputMixer?.outputVolume = Float(clamped)
    if clamped == 0 {
      harborLevel = 0
      harborNode?.volume = 0
    }
  }

  func setAmbient(_ enabled: Bool) {
    ambient = enabled
    if !enabled {
      harborLevel = 0
      harborNode?.volume = 0
    }
  }

  func setActive(_ active: Bool) {
    isActive = active
    guard let engine = engine else { return }
    if !active {
      engine.pause()
      lastHarborUpdate = nil
      return
    }
    guard volume > 0 else { return }
    enable()
    if engine.isRunning, let harbor = harborNode, !harbor.isPlaying, let buffer = harborBuffer {
      harbor.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
      harbor.play()
    }
  }

  // MARK: One-Shot Effects

  func play(tool: Int) {
    guard isActive, volume > 0 else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard now - lastPlayTime >= Self.cooldownSeconds else { return }
    enable()
    guard let engine = engine, engine.isRunning, let mixer = outputMixer else { return }
    lastPlayTime = now

    let name = Self.soundFor(tool)
    guard let buffer = loadBuffer(named: name) else { return }

    let slot: Int
    if activeSlots.count >= Self.poolSize {
      slot = activeSlots.removeFirst()
      pool[slot].stop()
    } else if let free = (0..<Self.poolSize).first(where: { !activeSlots.contains($0) }) {
      slot = free
    } else {
      slot = 0
      pool[slot].stop()
    }

    let node = pool[slot]
    if !Self.formatsMatch(poolFormats[slot], buffer.format) {
      node.stop()
      engine.connect(node, to: mixer, format: buffer.format)
      poolFormats[slot] = buffer.format
    }

    poolGenerations[slot] &+= 1
    let generation = poolGenerations[slot]
    activeSlots.append(slot)
    node.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
      Task { @MainActor in
        self?.slotDidFinish(slot, generation: generation)
      }
    }
    node.play()
  }

  // MARK: Harbor Ambience

  func update(city: City?, x: Double, z: Double, span: Double) {
    guard isActive else { return }
    let target: Double
    if ambient && volume > 0 && span > 0 && span.isFinite {
      let dist = max(0.0, terrainOf(city).bank(x, z))
      target = clamp(1.0 - dist / (span * 0.58), 0.0, 1.0) * 0.35
    } else {
      target = 0.0
    }

    if target > 0 {
      enable()
    }
    guard let engine = engine, engine.isRunning, let mixer = outputMixer else { return }

    if harborNode == nil && target > 0 && !harborLoadAttempted {
      harborLoadAttempted = true
      guard let buffer = loadBuffer(named: "harbor") else { return }
      let node = AVAudioPlayerNode()
      engine.attach(node)
      engine.connect(node, to: mixer, format: buffer.format)
      node.volume = 0
      node.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
      node.play()
      harborNode = node
      harborBuffer = buffer
      harborLevel = 0
      lastHarborUpdate = ProcessInfo.processInfo.systemUptime
    }

    guard let node = harborNode else { return }
    if target > 0 && !node.isPlaying, let buffer = harborBuffer {
      node.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
      node.play()
    }

    let now = ProcessInfo.processInfo.systemUptime
    let dt = lastHarborUpdate.map { clamp(now - $0, 0.0, 2.0) } ?? 0.05
    lastHarborUpdate = now

    let delta = target - harborLevel
    if abs(delta) > 0.001 {
      let alpha = 1.0 - exp(-dt / Self.harborTimeConstant)
      harborLevel += delta * alpha
      if abs(target - harborLevel) <= 0.001 {
        harborLevel = target
      }
      node.volume = Float(harborLevel)
    } else if harborLevel != target {
      harborLevel = target
      node.volume = Float(target)
    }
  }

  // MARK: Helpers

  private func slotDidFinish(_ slot: Int, generation: UInt64) {
    guard slot >= 0 && slot < poolGenerations.count, poolGenerations[slot] == generation else {
      return
    }
    if let idx = activeSlots.firstIndex(of: slot) {
      activeSlots.remove(at: idx)
    }
  }

  private func handleConfigurationChange() {
    guard let engine = engine, let mixer = outputMixer else { return }
    engine.connect(mixer, to: engine.mainMixerNode, format: nil)
    for idx in 0..<pool.count {
      if let format = poolFormats[idx] {
        engine.connect(pool[idx], to: mixer, format: format)
      }
    }
    if let harbor = harborNode, let buffer = harborBuffer {
      engine.connect(harbor, to: mixer, format: buffer.format)
    }
    activeSlots.removeAll()
    if isActive && volume > 0 {
      try? engine.start()
      if engine.isRunning, let harbor = harborNode, let buffer = harborBuffer {
        harbor.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        harbor.volume = Float(harborLevel)
        harbor.play()
      }
    }
  }

  private func loadBuffer(named name: String) -> AVAudioPCMBuffer? {
    if let cached = buffers[name] { return cached }
    guard !failedClips.contains(name), let url = Self.effectURL(for: name) else {
      failedClips.insert(name)
      return nil
    }
    do {
      let file = try AVAudioFile(forReading: url)
      guard file.length > 0 else {
        failedClips.insert(name)
        return nil
      }
      let frameCount = AVAudioFrameCount(file.length)
      guard
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount)
      else {
        failedClips.insert(name)
        return nil
      }
      try file.read(into: buffer)
      buffers[name] = buffer
      return buffer
    } catch {
      failedClips.insert(name)
      return nil
    }
  }

  private static func formatsMatch(_ lhs: AVAudioFormat?, _ rhs: AVAudioFormat) -> Bool {
    guard let lhs = lhs else { return false }
    return lhs.sampleRate == rhs.sampleRate
      && lhs.channelCount == rhs.channelCount
      && lhs.commonFormat == rhs.commonFormat
      && lhs.isInterleaved == rhs.isInterleaved
  }

  private static func effectURL(for name: String) -> URL? {
    if let assets = Bundle.main.url(forResource: "GameAssets", withExtension: nil) {
      let candidate =
        assets
        .appendingPathComponent("sfx", isDirectory: true)
        .appendingPathComponent("\(name).mp3")
      if FileManager.default.fileExists(atPath: candidate.path) {
        return candidate
      }
    }
    return Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "GameAssets/sfx")
  }
}
