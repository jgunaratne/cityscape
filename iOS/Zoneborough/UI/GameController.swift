import Combine
import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI
import UIKit

// MARK: Panel and Preview Types

enum CityPanel: String, CaseIterable, Equatable, Hashable, Identifiable {
  case cityMenu
  case newCity
  case sharedMenu
  case settings
  case budget
  case funding
  case trends
  case demandInfo
  case layers
  case centerPlan
  case milestones
  case help
  case inspect
  case services
  case multiplayer
  case away
  case growth
  case regions
  case regionGate
  case preparing
  case bridgeStyles

  var id: String { rawValue }
}

struct BuildPreviewState: Equatable {
  var text: String
  var cost: Int
  var error: String
  var cleared: [Int]
  var screenPoint: CGPoint
  var isTouch: Bool

  var isError: Bool { !error.isEmpty }
}

struct CityPlaceShortcut: Equatable, Identifiable {
  let index: Int
  let title: String
  let x: Float
  let z: Float
  let zoom: Float

  var id: Int { index }
}

// MARK: Shared Tool Palette Metadata

enum ToolPalette {
  static let shelves: [(name: String, tools: [Int])] = [
    ("Education", [8, 27, 28, 42, 57]),
    ("Civic", [38, 39, 40, 41, 55]),
    ("Attractions", [43, 44, 45, 52, 54]),
    ("Monuments", [58, 59, 60, 61]),
    ("Transport", [23, 24, 25, 9, 53]),
  ]

  static let serviceTools: [Int] = shelves.flatMap { $0.tools }
  /// Kept out of the player's menus. Saved cities that already use them still work.
  static let developerTools: Set<Int> = [TILE.WATER_PIPE, TILE.MAGLEV]

  static func isAvailable(_ id: Int) -> Bool {
    ZoneboroughFeatures.advanced || !developerTools.contains(id)
  }

  static let utilityTools: [Int] = [6, 56, 21, 22, 7, 50, 51].filter(isAvailable)
  static let roadTools: [Int] = [1, 12, 13, 14, 47, 15]
  static let transitTools: [Int] = [16, 17, 36, 62, 46, 18, 19, 20, 37].filter(isAvailable)
  static let parkTools: [Int] = [5, 49, 26, 48]
  static let bendableRailTools: Set<Int> = [17, 19, 36, 46, 62]
  static let undergroundTools: Set<Int> = [19, 20, 37]
  static let densityTitles: [String] = ["Low", "Medium", "High"]
  static let densitySymbols: [String] = ["house.fill", "building.2.fill", "building.columns.fill"]

  static let shortLabels: [Int: String] = [
    1: "Road",
    5: "Park",
    6: "Wind",
    7: "Water",
    8: "School",
    9: "Transit hub",
    12: "One-way",
    13: "Avenue",
    14: "Freeway",
    15: "Elevated",
    16: "Bus stop",
    17: "Tracks",
    18: "Train station",
    19: "Subway line",
    20: "Subway stop",
    21: "Coal",
    22: "Nuclear",
    25: "Freight yard",
    26: "Beach",
    36: "Fast rail",
    37: "Portal",
    40: "Fire",
    41: "Police",
    42: "Library",
    43: "Museum",
    46: "Elevated",
    47: "8-lane",
    48: "Pier",
    49: "Trees",
    50: "Pump",
    51: "Pipe",
    52: "Opera house",
    53: "Spaceport",
    54: "Botanical",
    55: "Convention",
    56: "Solar",
    57: "Observatory",
    58: "Arch",
    59: "Obelisk",
    60: "Clock tower",
    61: "Sky needle",
    62: "Maglev",
  ]

  static let symbols: [Int: String] = [
    1: "road.lanes",
    5: "tree.fill",
    6: "bolt.fill",
    7: "drop.fill",
    8: "book.closed.fill",
    9: "bus.doubledecker.fill",
    12: "arrow.right",
    13: "arrow.left.arrow.right",
    14: "signpost.right.fill",
    15: "road.lanes.curved.right",
    16: "bus.fill",
    17: "point.topleft.down.curvedto.point.bottomright.up",
    18: "tram.fill",
    19: "tram.fill.tunnel",
    20: "m.circle.fill",
    21: "smoke.fill",
    22: "atom",
    23: "ferry.fill",
    24: "airplane",
    25: "shippingbox.fill",
    26: "beach.umbrella.fill",
    27: "graduationcap.fill",
    28: "building.columns.fill",
    36: "speedometer",
    37: "arrow.down.to.line",
    38: "building.columns.fill",
    39: "cross.case.fill",
    40: "flame.fill",
    41: "shield.fill",
    42: "books.vertical.fill",
    43: "fossil.shell.fill",
    44: "trophy.fill",
    45: "pawprint.fill",
    46: "tram",
    47: "speedometer",
    48: "water.waves",
    49: "leaf.fill",
    50: "drop.circle.fill",
    51: "pipe.and.drop.fill",
    52: "theatermasks.fill",
    53: "airplane.departure",
    54: "leaf.circle.fill",
    55: "building.2.crop.circle.fill",
    56: "sun.max.fill",
    57: "moon.stars.fill",
    58: "building.columns",
    59: "pyramid.fill",
    60: "clock.fill",
    61: "antenna.radiowaves.left.and.right",
    62: "bolt.horizontal.fill",
  ]

  static func group(for tool: Int?) -> Int? {
    guard let tool = tool else { return nil }
    let zg = zoneGroup(tool)
    if zg != 0 { return zg }
    if roadTools.contains(tool) { return 1 }
    if transitTools.contains(tool) { return 16 }
    if utilityTools.contains(tool) { return 6 }
    if serviceTools.contains(tool) { return 8 }
    if parkTools.contains(tool) { return 5 }
    return tool
  }

  static func options(for activeTool: Int) -> [Int]? {
    guard let group = group(for: activeTool) else { return nil }
    switch group {
    case 1: return roadTools
    case 16: return transitTools
    case 5: return parkTools
    case 6: return utilityTools
    case 8: return shelves.first(where: { $0.tools.contains(activeTool) })?.tools
    default: return densities[group]
    }
  }

  static func displayTitle(for tool: Int) -> String {
    if let family = densities[zoneGroup(tool)],
      let idx = family.firstIndex(of: tool),
      idx < densityTitles.count
    {
      return densityTitles[idx]
    }
    if let short = shortLabels[tool] { return short }
    if tool >= 0 && tool < TOOLS.count { return TOOLS[tool].name }
    return "Tool"
  }

  static func symbolName(for tool: Int, locked: Bool = false) -> String {
    if locked { return "lock.fill" }
    if let family = densities[zoneGroup(tool)],
      let idx = family.firstIndex(of: tool),
      idx < densitySymbols.count
    {
      return densitySymbols[idx]
    }
    return symbols[tool] ?? "square.grid.2x2.fill"
  }
}

// MARK: File-Local Types and Constants

private let kSaveKey = "cityscape.city.v1"
private let kPrefsKey = "cityscape.prefs.v1"
private let kAutosaveIntervalSeconds: Double = 8.0
private let kAutosaveMaxWaitSeconds: Double = 30.0
private let kSpeedRates: [Double] = [0, 1, 4, 12]
private let kAnimSpeedRates: [Double] = [0, 1, 1.7, 2.5]
private let kMonthNames: [String] = [
  "Jan", "Feb", "Mar", "Apr", "May", "Jun",
  "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
]
private let kDefaultPlaces: [(String, Float, Float, Float)] = [
  ("City center", 79.85, 79.25, 1.0),
  ("North Ridge", 23.0, 35.0, 0.72),
  ("Pine Lake", 22.0, 66.0, 0.84),
  ("South Coast", 126.0, 125.0, 0.72),
]

@MainActor
final class DayProgress: ObservableObject {
  @Published fileprivate(set) var value: Double = 0
}

private struct StoredPrefs: Codable {
  var detail: DetailLevel?
  var reduced: Bool?
  var doBlur: Bool?
  var shortcuts: Bool?
  var musicVolume: Double?
  var lighting: LightMode?
  var effectsVolume: Double?
  var harbor: Bool?
}

private struct SoloSnapshot {
  let city: City
  let speed: Int
  let progress: Double
}

private struct AboveGroundCamera {
  let mode: ViewMode
  let yaw: Float
  let pitch: Float
}

private enum DragKind {
  case pan
  case build
}

private struct DragState {
  let kind: DragKind
  var last: CGPoint
  let wasOpen: Bool
  let startTile: Int
  var isTouch: Bool
}

private final class CityBox {
  var city: City
  init(_ city: City) { self.city = city }
}

private func safeToolDef(_ id: Int) -> ToolDef {
  (id >= 0 && id < TOOLS.count) ? TOOLS[id] : TOOLS[0]
}

private func safeZoneHex(_ id: Int) -> UInt32 {
  (id >= 0 && id < kZoneColors.count) ? kZoneColors[id] : 0xffffff
}

private func safeBridgeStyleName(_ style: Int) -> String {
  (style >= 0 && style < BridgeStyles.names.count)
    ? BridgeStyles.names[style]
    : BridgeStyles.names[0]
}

// MARK: GameController

/// Native SwiftUI/Metal port of `src/main.ts`.
/// Coordinates simulation ticks, Metal rendering, input gestures, audio,
/// persistence, regional atlas switching, multiplayer rooms, and AI Autopilot.
@MainActor
final class GameController: ObservableObject, CityInputDelegate {
  // MARK: Owned Subsystems

  let settings: AppSettings
  let saveStore: SaveStore
  let renderer: CityRenderer?
  let rendererError: String?
  let undergroundRenderer = UndergroundRenderer(visible: false)
  let session: GameSession
  let room: MultiplayerClient
  let away: AwayModeClient
  let growth: GrowthClient
  let music: Soundtrack
  let effects: SoundEffects
  let audioSession: AudioSessionManager
  let haptics: HapticsManager

  let isFirstLaunch: Bool
  @Published var tutorialRequested = false
  @Published var isShowingWelcome = false

  // MARK: Published Game State

  @Published private(set) var city: City
  @Published private(set) var cityVersion: Int = 0
  @Published private(set) var saved: Bool = false
  @Published private(set) var atlas: Regions? = nil
  @Published private(set) var selectedSlot: String? = nil

  @Published private(set) var tool: Int? = nil
  @Published private(set) var panel: CityPanel? = nil
  @Published private(set) var inspectedTile: Int = -1
  @Published private(set) var speed: Int = 1
  @Published private(set) var priorSpeed: Int = 1
  // These change many times a second. Views observe them directly so the rest of the
  // interface doesn't rebuild each time.
  let dayProgress = DayProgress()
  let minimapCamera = MinimapCameraModel()

  @Published private(set) var handActive: Bool = false
  @Published private(set) var orbitMode: Bool = false
  @Published private(set) var bend: Int = 0
  @Published private(set) var siteSize: Int = 1
  @Published private(set) var bridgeStyle: Int = 0
  @Published private(set) var cutaway: Bool = false
  @Published private(set) var layer: String = ""
  @Published private(set) var densityDraft: CenterPlanDraft? = nil

  // Mirrored renderer and audio preferences for responsive SwiftUI controls.
  @Published private(set) var viewMode: ViewMode = .threeD
  @Published private(set) var lighting: LightMode = .day
  @Published private(set) var detail: DetailLevel = .auto
  @Published private(set) var doBlur: Bool = true
  @Published private(set) var reducedMotion: Bool = UIAccessibility.isReduceMotionEnabled
  @Published private(set) var shortcutsEnabled: Bool = true
  @Published private(set) var effectsVolume: Double = 0.45
  @Published private(set) var harborAmbient: Bool = true

  // Overlays, minimap, and underground snapshots.
  @Published private(set) var previewState: BuildPreviewState? = nil
  @Published private(set) var toast: String? = nil
  @Published private(set) var novaCursorPoint: CGPoint? = nil
  @Published private(set) var novaActivityText: String = ""
  @Published var isMinimapExpanded: Bool = false
  @Published private(set) var undergroundCamera = UndergroundCameraState()
  @Published private(set) var undergroundTime: Double = 0
  @Published private(set) var undergroundSelection: [Int] = []
  @Published private(set) var undergroundTrains: [UndergroundTrain] = []
  @Published private(set) var undergroundRoutes: [UndergroundRoute] = []

  // Sheets, file dialogs, and alerts.
  @Published var isShowingIPadSettings: Bool = false
  @Published var isShowingExporter: Bool = false
  @Published var isShowingImporter: Bool = false
  struct PendingImport: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
  }
  @Published var pendingImport: PendingImport?
  @Published var exportDocument: CityBackupDocument? = nil
  @Published var exportFilename: String = "zoneborough.json"
  @Published var postcardImage: UIImage? = nil
  @Published var alertMessage: String? = nil
  @Published private(set) var isAppActive: Bool = true

  // MARK: Private Runtime State

  private let cityBox: CityBox
  private var rawProgress: Double = 0
  private var dirty: Bool = false
  private var lastSaveTime: Double = CACurrentMediaTime()
  private struct MapKey: Equatable {
    let x, z, yaw, pitch, zoom, width, height: Float
    let mode: ViewMode
    let revision: Int
  }
  private var mapKey: MapKey?
  private var lastMapUpdate: TimeInterval = 0
  private var solo: SoloSnapshot? = nil
  private var aboveGround: AboveGroundCamera? = nil
  private var layerBeforeTransit: String? = nil
  private var priorDensityLayer: String? = nil
  private var drag: DragState? = nil
  private var hoverTile: Int = -1
  private var keyboardTile: Int = -1
  private var lastMoneyWarningMonth: Int? = nil
  private var lastCameraMoveTime: Double = 0
  private var heldKeys = Set<String>()
  private var toastTask: Task<Void, Never>? = nil
  private var atlasTask: Task<Void, Never>? = nil
  private var pendingDeepLink: URL? = nil
  private var didStart: Bool = false
  private var pendingMusicAutoplay: Bool = false
  private var lastUndergroundRoutesRev: Int = -1

  // MARK: Initialization

  init(settings: AppSettings, saveStore: SaveStore) {
    self.settings = settings
    self.saveStore = saveStore

    self.isFirstLaunch = !saveStore.hasSavedCity
    var loadedCity: City?
    var hasSaved = false
    if let raw = saveStore.getItem(kSaveKey), !raw.isEmpty {
      if let decoded = try? City.load(raw) {
        loadedCity = decoded
        hasSaved = true
      }
    }
    let initialCity = loadedCity ?? City()

    var prefs = StoredPrefs()
    if let rawPrefs = saveStore.getItem(kPrefsKey),
      let data = rawPrefs.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(StoredPrefs.self, from: data)
    {
      prefs = decoded
    }

    let box = CityBox(initialCity)
    self.cityBox = box
    self.city = initialCity
    self.saved = hasSaved

    let createdRenderer = CityRenderer(city: initialCity)
    self.renderer = createdRenderer
    self.rendererError =
      createdRenderer == nil
      ? "This device can’t run the game’s 3D graphics."
      : nil

    let initialDetail: DetailLevel = ZoneboroughFeatures.advanced ? (prefs.detail ?? .auto) : .auto
    let initialReduced = prefs.reduced ?? UIAccessibility.isReduceMotionEnabled
    let initialBlur = prefs.doBlur ?? true
    let initialShortcuts = prefs.shortcuts ?? true
    let initialLighting = prefs.lighting ?? .day

    self.detail = initialDetail
    self.reducedMotion = initialReduced
    self.doBlur = initialBlur
    self.shortcutsEnabled = initialShortcuts
    self.lighting = initialLighting
    self.viewMode = createdRenderer?.mode ?? .threeD

    if let r = createdRenderer {
      r.detail = initialDetail
      r.reduced = initialReduced
      r.doBlur = initialBlur
      r.shortcuts = initialShortcuts
      r.setLighting(initialLighting)
    }

    let music = Soundtrack(volume: prefs.musicVolume)
    let effects = SoundEffects(volume: prefs.effectsVolume, ambient: prefs.harbor ?? true)
    let audioSession = AudioSessionManager()
    let haptics = HapticsManager()
    let room = MultiplayerClient(settings: settings, saveStore: saveStore)
    let away = AwayModeClient(settings: settings, saveStore: saveStore)
    let growth = GrowthClient(settings: settings, saveStore: saveStore, room: room)
    let session = GameSession(getCity: { box.city }, room: room, away: away)

    self.music = music
    self.effects = effects
    self.effectsVolume = effects.volume
    self.harborAmbient = effects.ambient
    self.audioSession = audioSession
    self.haptics = haptics
    self.room = room
    self.away = away
    self.growth = growth
    self.session = session

    wireCallbacks()
    saveStore.updateCityName(initialCity.name)
    music.followLight(initialLighting.rawValue)
    syncRendererSimulationFlags()
  }

  // MARK: Derived Properties

  var formattedDate: String {
    let m = jsMod(city.month, 12)
    let year = 2026 + (city.month / 12)
    return "\(kMonthNames[m]) \(year)"
  }

  var hasUtilityShortage: Bool {
    city.stats.pop > min(city.stats.power, city.stats.water)
  }

  var isRoomActive: Bool {
    room.state != nil || room.isConnecting
  }

  var activeGroup: Int? {
    handActive ? nil : ToolPalette.group(for: tool)
  }

  var isSingleSite: Bool {
    if siteSize > 1 { return true }
    if let tool = tool, tool >= 23 && tool <= 28 { return true }
    return false
  }

  var canBend: Bool {
    guard let tool = tool else { return false }
    return isRoadType(tool) || ToolPalette.bendableRailTools.contains(tool)
  }

  var isSimulationModalOpen: Bool {
    isShowingWelcome || panel == .regions || panel == .preparing || panel == .centerPlan
      || isShowingIPadSettings || isShowingImporter || isShowingExporter || pendingImport != nil
      || panel == .newCity
  }

  var isTextInputPanelOpen: Bool {
    panel == .cityMenu || panel == .multiplayer || panel == .regions
  }

  var placeShortcuts: [CityPlaceShortcut] {
    if let geo = geographies[city.terrainId], !geo.places.isEmpty {
      return geo.places.enumerated().map { idx, place in
        CityPlaceShortcut(
          index: idx,
          title: idx == 0 ? "City center" : place.name,
          x: Float(place.x),
          z: Float(place.z),
          zoom: Float(place.zoom)
        )
      }
    }
    return kDefaultPlaces.enumerated().map { idx, item in
      CityPlaceShortcut(index: idx, title: item.0, x: item.1, z: item.2, zoom: item.3)
    }
  }

  var activeToolHint: String {
    guard let activeTool = tool else { return "" }
    let def = safeToolDef(activeTool)
    if activeTool == 10 || activeTool == 11 || activeTool == 35 {
      return "\(def.description) Zone a 2×2 block for taller towers."
    }
    if isZone(activeTool) {
      return "\(def.description) Opens in 2–4 months."
    }
    if isSingleSite {
      return Sites.siteDescription(def, siteSize)
    }
    return def.description
  }

  // MARK: Callback Wiring

  private func wireCallbacks() {
    if let r = renderer {
      r.civicTintProvider = { [weak r] city, layer, index in
        CivicReports.civicTint(city: city, layer: layer, index: index, preview: r?.densityTypes)
      }
      r.onFrameTick = { [weak self] dt in
        if Thread.isMainThread {
          MainActor.assumeIsolated {
            self?.handleFrameTick(dt)
          }
        } else {
          Task { @MainActor [weak self] in
            self?.handleFrameTick(dt)
          }
        }
      }
    }

    music.onError = { [weak self] message in
      self?.showToast(message)
    }

    audioSession.onInterruptionEnded = { [weak self] in
      guard let self = self, self.isAppActive else { return }
      self.music.setActive(true)
      self.effects.setActive(true)
    }

    room.onReceive = { [weak self] state, first in
      self?.handleRoomReceive(state, first: first)
    }
    room.onNotify = { [weak self] message in
      self?.showToast(message)
    }
    room.onLeave = { [weak self] in
      self?.handleRoomLeave()
    }
    room.onRedraw = { [weak self] in
      self?.objectWillChange.send()
    }

    away.snapshot = { [weak self] in
      guard let self = self else { return AwaySnapshot(save: "", speed: 1) }
      return AwaySnapshot(save: self.city.save(), speed: self.speed)
    }
    away.onActivity = { [weak self] status in
      self?.handleAwayActivity(status)
    }
    away.onMove = { [weak self] msg in
      self?.handleAwayMove(msg)
    }
    away.restore = { [weak self] save, rate in
      self?.handleAwayRestore(save: save, rate: rate) ?? false
    }
    away.changed = { [weak self] showReport in
      self?.handleAwayChanged(showReport: showReport)
    }
    away.notice = { [weak self] message in
      self?.showToast(message)
    }

    growth.onShowDistrict = { [weak self] plan in
      self?.renderer?.showProposal(plan)
    }
    growth.onDone = { [weak self] plan in
      self?.handleGrowthDone(plan)
    }
  }

  // MARK: App Lifecycle

  func startIfNeeded() {
    guard !didStart else { return }
    didStart = true
    audioSession.configure(ignoreSilentSwitch: settings.ignoreSilentSwitch)
    if !music.autoplay() && !music.enabled && !music.userToggled {
      pendingMusicAutoplay = true
    }
    if away.active {
      away.resume()
    } else if !room.code.isEmpty {
      openPanel(.multiplayer)
    } else if let pending = pendingDeepLink {
      pendingDeepLink = nil
      processDeepLink(pending)
    }
    refreshMinimapAndAmbience(force: true)
  }

  func handleScenePhase(_ phase: ScenePhase) {
    switch phase {
    case .active:
      isAppActive = true
      audioSession.configure(ignoreSilentSwitch: settings.ignoreSilentSwitch)
      effects.setActive(true)
      music.setActive(true)
      away.setActive(true)
      syncRendererSimulationFlags()
      if let pending = pendingDeepLink, !away.locked {
        pendingDeepLink = nil
        processDeepLink(pending)
      }
    case .inactive:
      heldKeys.removeAll()
      flushSave(isBackgrounding: false)
    case .background:
      isAppActive = false
      heldKeys.removeAll()
      drag = nil
      hidePreview()
      effects.setActive(false)
      music.setActive(false)
      flushSave(isBackgrounding: true)
      syncRendererSimulationFlags()
    @unknown default:
      break
    }
  }

  func handleMemoryWarning() {
    flushSave(isBackgrounding: false)
    if panel != .regions {
      atlas = nil
    }
    if !cutaway {
      undergroundRenderer.invalidate()
    }
  }

  func flushSave(isBackgrounding: Bool) {
    if dirty {
      save(silent: true)
    }
    if isBackgrounding && away.active {
      heldKeys.removeAll()
      drag = nil
      if panel == .growth {
        closePanel()
      }
      away.setActive(false)
    }
    saveStore.flushNow()
  }

  func disconnectAllSockets() {
    room.disconnect(clear: true)
    growth.reset()
    if !away.active {
      away.invalidate()
    }
  }

  // MARK: Frame Loop and Simulation

  private func handleFrameTick(_ rawDt: Double) {
    let delta = max(0.0, min(0.5, rawDt))
    let now = CACurrentMediaTime()

    if !heldKeys.isEmpty, let r = renderer {
      let amount = r.span * Float(delta) * (handActive ? 0.94 : 0.52)
      let dx = Float((heldKeys.contains("d") ? 1 : 0) - (heldKeys.contains("a") ? 1 : 0))
      let dz = Float((heldKeys.contains("s") ? 1 : 0) - (heldKeys.contains("w") ? 1 : 0))
      if dx != 0 || dz != 0 {
        r.pan(dx * amount, dz * amount)
      }
    }

    syncRendererSimulationFlags()

    if isAppActive && !away.locked && !isSimulationModalOpen {
      if away.active {
        away.refreshClock()
      }
      let safeSpeed = clamp(speed, 0, kSpeedRates.count - 1)
      let rate = kSpeedRates[safeSpeed]
      if rate > 0 {
        rawProgress += (delta * rate) / 18.0
        if room.state != nil {
          rawProgress = min(1.0, rawProgress)
        } else if rawProgress >= 1.0 {
          rawProgress -= 1.0
          advance()
        }
        publishProgressIfNeeded()
      }
      // CityRenderer adds 1x dt when unpaused; add the extra factor for 4x/12x speeds.
      if let r = renderer, !r.reduced, safeSpeed > 1 {
        let extra = kAnimSpeedRates[safeSpeed] - 1.0
        if extra > 0 {
          r.animationTime += delta * extra
        }
      }
    }

    // Saving takes time, so wait for a still moment. Leaving the app always saves.
    let sinceSave = now - lastSaveTime
    let isBusy = drag != nil || now - lastCameraMoveTime < 0.6
    if dirty && sinceSave > (isBusy ? kAutosaveMaxWaitSeconds : kAutosaveIntervalSeconds) {
      save(silent: true)
      lastSaveTime = now
    }

    if let r = renderer {
      if r.stroke != nil {
        let pt = r.updateBuilderCursor(now: now)
        updateNovaCursor(pt)
      } else if novaCursorPoint != nil {
        novaCursorPoint = nil
      }

      if cutaway {
        syncUndergroundState(renderer: r)
      }
      refreshMinimapAndAmbience(force: false)
    }
  }

  private func publishProgressIfNeeded(force: Bool = false) {
    let clamped = clamp(rawProgress, 0.0, 1.0)
    if force || Int(floor(clamped * 100.0)) != Int(floor(dayProgress.value * 100.0)) {
      dayProgress.value = clamped
    }
  }

  private func syncRendererSimulationFlags() {
    guard let r = renderer else { return }
    r.speed = speed
    r.paused = (speed == 0) || !isAppActive || away.locked || isSimulationModalOpen
  }

  private func updateNovaCursor(_ next: CGPoint?) {
    switch (novaCursorPoint, next) {
    case (nil, nil):
      return
    case (let a?, let b?):
      if abs(a.x - b.x) > 0.5 || abs(a.y - b.y) > 0.5 {
        novaCursorPoint = b
      }
    default:
      novaCursorPoint = next
    }
  }

  private func syncUndergroundState(renderer r: CityRenderer) {
    let cam = UndergroundCameraState(
      x: Double(r.x),
      z: Double(r.z),
      zoom: Double(r.zoom),
      span: Double(r.span),
      width: Double(r.w),
      height: Double(r.h),
      yaw: Double(r.yaw),
      paused: speed == 0,
      reduced: r.reduced,
      speed: speed
    )
    if undergroundCamera != cam {
      undergroundCamera = cam
    }
    if undergroundSelection != r.selection {
      undergroundSelection = r.selection
    }
    if lastUndergroundRoutesRev != city.revision {
      lastUndergroundRoutesRev = city.revision
      undergroundRoutes = r.motion.routes.compactMap { route in
        if case .train(let line) = route {
          return UndergroundRoute(line: line)
        }
        return nil
      }
    }
    let trains = r.motion.undergroundTrains.map { tr in
      UndergroundTrain(
        x: Double(tr.x),
        z: Double(tr.z),
        heading: Double(tr.heading),
        fast: tr.fast,
        underground: tr.underground,
        metro: tr.underground
      )
    }
    if undergroundTrains != trains {
      undergroundTrains = trains
    }
    if !trains.isEmpty && speed != 0 && !r.reduced && undergroundTime != r.animationTime {
      undergroundTime = r.animationTime
    }
  }

  private func refreshMinimapAndAmbience(force: Bool) {
    guard let r = renderer else { return }
    let key = MapKey(
      x: r.x, z: r.z, yaw: r.yaw, pitch: r.pitch, zoom: r.zoom, width: r.w, height: r.h,
      mode: r.mode, revision: city.revision
    )
    guard force || key != mapKey else { return }
    lastCameraMoveTime = CACurrentMediaTime()
    // Keep continuous gestures smooth without rasterizing a minimap at the Metal frame rate.
    let now = CACurrentMediaTime()
    guard force || mapKey?.width != key.width || mapKey?.height != key.height
      || now - lastMapUpdate >= 1.0 / 15.0 else { return }
    lastMapUpdate = now
    mapKey = key

    var corners: [CGPoint] = []
    if r.w > 0 && r.h > 0 {
      let screenCorners: [(Float, Float)] = [
        (0, 0),
        (r.w, 0),
        (r.w, r.h),
        (0, r.h),
      ]
      for (sx, sy) in screenCorners {
        if let hit = r.pointIfHit(screenX: sx, screenY: sy) {
          corners.append(CGPoint(x: CGFloat(hit.x), y: CGFloat(hit.z)))
        }
      }
    }
    minimapCamera.state = MinimapCameraState(
      x: Double(r.x),
      z: Double(r.z),
      zoom: Double(r.zoom),
      viewportCorners: corners
    )
    effects.update(city: city, x: Double(r.x), z: Double(r.z), span: Double(r.span))
  }

  private func advance() {
    if away.active {
      away.edit("tick")
      return
    }
    let before = city.peak
    let old = city.stats
    let oldMoney = city.money
    city.tick()
    dirty = true
    if let milestone = city.lastEarnedMilestones.last {
      let grant = city.lastEarnedMilestones.reduce(0) { $0 + $1.grant }
      showToast("\(fmt(milestone.pop)) residents! You earned \(cash(grant)).")
      haptics.trigger("success", enabled: settings.hapticsEnabled)
    } else if let tool = TOOLS.last(where: {
      ToolPalette.isAvailable($0.id) && before < $0.unlock && city.peak >= $0.unlock
    }) {
      showToast("You unlocked the \(tool.name.lowercased())!")
      haptics.trigger("success", enabled: settings.hapticsEnabled)
    }
    if old.pop <= old.water && city.stats.pop > city.stats.water {
      showToast("Your city needs more water. Build a water tower.")
    } else if old.pop <= old.power && city.stats.pop > city.stats.power {
      showToast("Your city needs more power. Build a wind turbine.")
    } else {
      warnIfMoneyIsLow(oldMoney: oldMoney)
    }
    syncUI()
  }

  /// Months until the money runs out, or nil when the city isn't losing money.
  static func monthsOfMoneyLeft(money: Int, net: Int) -> Int? {
    guard net < 0 else { return nil }
    return max(0, money) / -net
  }

  private func warnIfMoneyIsLow(oldMoney: Int) {
    if oldMoney > 0 && city.money <= 0 {
      lastMoneyWarningMonth = city.month
      showToast("You’re out of money. Raise taxes in City overview.")
      return
    }
    guard city.money > 0,
      let left = Self.monthsOfMoneyLeft(money: city.money, net: city.stats.net), left <= 3
    else { return }
    // Loading an older save can move the calendar back.
    if let last = lastMoneyWarningMonth, last <= city.month, city.month - last < 6 { return }
    lastMoneyWarningMonth = city.month
    showToast("Money is running low. Raise taxes in City overview.")
  }

  private func syncUI() {
    if away.active && dirty && !away.locked && room.state == nil {
      saveSolo(silent: true)
    }
    cityVersion &+= 1
    saveStore.updateCityName(city.name)
    syncRendererSimulationFlags()
  }

  private func assignCity(_ next: City) {
    cityBox.city = next
    mapKey = nil
    city = next
    lastUndergroundRoutesRev = -1
  }

  private func replaceRendererCityPreservingCamera(_ next: City) {
    guard let r = renderer else { return }
    let savedX = r.x
    let savedZ = r.z
    let savedZoom = r.zoom
    let savedYaw = r.yaw
    let savedPitch = r.pitch
    let savedMode = r.mode
    let savedLayer = layer
    let savedStroke = away.status?.stroke
    r.setCity(next)
    if r.mode != savedMode {
      r.setMode(savedMode)
    }
    r.x = savedX
    r.z = savedZ
    r.zoom = savedZoom
    r.yaw = savedYaw
    r.pitch = savedPitch
    r.cameraDirty = true
    if !savedLayer.isEmpty {
      r.layers(savedLayer)
    }
    if let savedStroke = savedStroke {
      r.setBuilderStroke(savedStroke)
    }
    r.needsFrame = true
  }

  private func loadSession(_ next: City, rate: Int, day: Double) {
    assignCity(next)
    renderer?.setCity(next)
    layer = ""
    layerBeforeTransit = nil
    renderer?.layers("")
    mapKey = nil
    rawProgress = clamp(day, 0.0, 1.0)
    publishProgressIfNeeded(force: true)
    select(nil)
    speed = clamp(rate, 0, 3)
    if speed > 0 { priorSpeed = speed }
    if let r = renderer {
      viewMode = r.mode
    }
    syncUI()
    refreshMinimapAndAmbience(force: true)
  }

  // MARK: Notifications

  func showToast(_ message: String) {
    let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    toastTask?.cancel()
    toast = trimmed
    toastTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 3_100_000_000)
      guard !Task.isCancelled else { return }
      self?.toast = nil
    }
  }

  // MARK: Persistence and Backups

  func save(silent: Bool = false) {
    guard room.state == nil, !away.locked else { return }
    saveSolo(silent: silent)
  }

  private func saveSolo(silent: Bool = true) {
    let snapshot = city.save()
    saveStore.set(key: kSaveKey, value: snapshot)
    saved = true
    dirty = false
    lastSaveTime = CACurrentMediaTime()
    if !silent {
      guard saveStore.flushNow() else {
        saved = false
        dirty = true
        alertMessage = "Your city couldn’t be saved. Free up some storage, then try again."
        return
      }
      showToast("City saved")
      UIAccessibility.post(notification: .announcement, argument: "City saved")
      haptics.trigger("success", enabled: settings.hapticsEnabled)
    }
  }

  func savePreferences() {
    let prefs = StoredPrefs(
      detail: detail,
      reduced: reducedMotion,
      doBlur: doBlur,
      shortcuts: shortcutsEnabled,
      musicVolume: music.volume,
      lighting: lighting,
      effectsVolume: effects.volume,
      harbor: effects.ambient
    )
    if let data = try? JSONEncoder().encode(prefs),
      let json = String(data: data, encoding: .utf8)
    {
      saveStore.set(key: kPrefsKey, value: json)
    }
  }

  func requestExport() {
    if room.state == nil && !away.locked {
      saveSolo(silent: true)
      saveStore.flushNow()
    }
    do {
      let result = try saveStore.makeBackupDocument()
      exportDocument = result.document
      exportFilename = result.suggestedFilename
      isShowingExporter = true
    } catch {
      alertMessage = error.localizedDescription
    }
  }

  func previewImport(_ data: Data) {
    do {
      let name = try saveStore.previewBackupName(data: data)
      pendingImport = PendingImport(name: name, data: data)
    } catch {
      alertMessage = error.localizedDescription
    }
  }

  func applyImportedBackup(_ backup: PendingImport) {
    pendingImport = nil
    restoreCity { try saveStore.importBackup(data: backup.data) }
  }

  func restoreRecovery(_ data: Data) {
    restoreCity { try saveStore.restoreRecoveryBackup(data: data) }
  }

  private func restoreCity(_ restore: () throws -> [String: String]) {
    guard !isRoomActive, !away.active, !away.locked else {
      alertMessage = "Return to solo play before restoring a backup."
      return
    }
    do {
      if dirty { saveSolo() }
      let imported = try restore()
      guard let rawCity = imported[kSaveKey] else { throw SaveStore.SaveError.invalidBackup }
      let next = try City.load(rawCity)
      away.syncTokenFromStorage()

      if let rawPrefs = imported[kPrefsKey],
        let prefsData = rawPrefs.data(using: .utf8),
        let prefs = try? JSONDecoder().decode(StoredPrefs.self, from: prefsData)
      {
        if let d = prefs.detail { setDetail(d, persist: false) }
        if let r = prefs.reduced { setReducedMotion(r, persist: false) }
        if let b = prefs.doBlur { setBlur(b, persist: false) }
        if let s = prefs.shortcuts { setShortcutsEnabled(s, persist: false) }
        if let l = prefs.lighting { setLighting(l, persist: false) }
        if let mv = prefs.musicVolume { music.mix(volume: mv, muted: false) }
        if let ev = prefs.effectsVolume {
          effects.setVolume(ev)
          effectsVolume = effects.volume
        }
        if let h = prefs.harbor {
          effects.setAmbient(h)
          harborAmbient = effects.ambient
        }
      }

      isShowingIPadSettings = false
      closePanel()
      if cutaway { setCutaway(false) }
      loadSession(next, rate: 1, day: 0)
      saved = true
      dirty = false
      saveStore.flushNow()
      showToast("Restored \(next.name)")
      haptics.trigger("success", enabled: settings.hapticsEnabled)
    } catch {
      alertMessage = error.localizedDescription
    }
  }

  func capturePostcard() {
    guard let r = renderer else {
      showToast("The photo couldn’t be taken. Try again.")
      return
    }
    if isShowingIPadSettings {
      isShowingIPadSettings = false
    }
    r.captureSnapshot { [weak self] image in
      Task { @MainActor in
        guard let self = self else { return }
        if let image = image {
          self.postcardImage = image
          self.haptics.trigger("light", enabled: self.settings.hapticsEnabled)
        } else {
          self.showToast("The photo couldn’t be taken. Try again.")
        }
      }
    }
  }

  // MARK: Multiplayer, Away, and Growth Handlers

  private func handleRoomReceive(_ state: RoomState, first: Bool) {
    guard let next = try? City.load(state.save) else {
      showToast("Received an invalid city snapshot from the room.")
      return
    }
    if let soundTool = state.soundTool {
      effects.play(tool: soundTool)
    }
    if first {
      if dirty { saveSolo(silent: true) }
      solo = SoloSnapshot(city: city, speed: speed, progress: rawProgress)
      loadSession(next, rate: state.speed, day: state.progress)
      openPanel(.multiplayer)
      showToast("Shared city connected")
    } else {
      assignCity(next)
      replaceRendererCityPreservingCamera(next)
      rawProgress = clamp(state.progress, 0.0, 1.0)
      publishProgressIfNeeded(force: true)
      speed = clamp(state.speed, 0, 3)
      syncUI()
    }
  }

  private func handleRoomLeave() {
    if let savedSolo = solo {
      loadSession(savedSolo.city, rate: savedSolo.speed, day: savedSolo.progress)
    }
    solo = nil
    closePanel()
    syncUI()
  }

  func keepSharedAsSolo() {
    // The room is displayed, but the save store still holds the outgoing solo city.
    guard checkpointBeforeReplacement() else { return }
    solo = nil
    room.disconnect(clear: true)
    dirty = true
    save(silent: false)
  }

  private func handleAwayActivity(_ status: PilotStatus?) {
    renderer?.setBuilderStroke(status?.stroke)
    guard let status = status else {
      novaCursorPoint = nil
      novaActivityText = ""
      return
    }
    if !status.paused.isEmpty {
      novaActivityText = "Paused · \(PilotClock.pauseLabel(status.paused))"
    } else if let stroke = status.stroke {
      let label = stroke.label ?? "Building"
      let idx = stroke.index ?? 0
      let total = stroke.total ?? 0
      novaActivityText = "\(label) · \(idx)/\(total)"
    } else if status.planning {
      novaActivityText = "Planning…"
    } else {
      novaActivityText = ""
    }
  }

  private func handleAwayMove(_ msg: PilotMoveMessage) {
    switch msg {
    case .rejected(let rejected):
      if rejected.command == "district" {
        growth.receive(
          DistrictMessage(
            op: "district",
            plan: nil,
            built: nil,
            error: rejected.error,
            deviceId: rejected.deviceId,
            hasDeviceId: rejected.hasDeviceId
          )
        )
      } else {
        showToast(rejected.error)
      }

    case .update(let update):
      guard let next = try? City.load(update.save) else { return }
      assignCity(next)
      replaceRendererCityPreservingCamera(next)
      speed = clamp(update.speed, 0, 3)
      saveSolo(silent: true)
      syncUI()

      if update.command == "plan" {
        if !update.status.paused.isEmpty {
          showToast(update.status.paused)
        } else if let firstAction = update.status.report?.actions.first, !firstAction.isEmpty {
          showToast("Nova · \(firstAction)")
        }
      } else if update.command == "district" {
        growth.receive(DistrictMessage(op: "district", built: true))
      } else if update.command == "undo" {
        showToast("Undone. You got your money back.")
      } else if let toolId = update.tool {
        effects.play(tool: toolId)
        if update.command == "build" {
          showToast("\(safeToolDef(toolId).name) · −\(cash(update.cost ?? 0))")
        }
      }
    }
  }

  private func handleAwayRestore(save: String, rate: Int) -> Bool {
    guard let next = try? City.load(save) else { return false }
    let progressed =
      next.month != city.month || next.revision != city.revision || next.money != city.money
    if progressed || save != city.save() {
      closePanel()
      select(nil)
      assignCity(next)
      renderer?.setCity(next)
      mapKey = nil
      rawProgress = 0
      publishProgressIfNeeded(force: true)
    }
    speed = clamp(rate, 0, 3)
    if speed > 0 { priorSpeed = speed }
    syncUI()
    return progressed
  }

  private func handleAwayChanged(showReport: Bool) {
    saveSolo(silent: true)
    syncUI()
    if !away.active && panel == .regionGate {
      openPanel(.regions)
      return
    }
    if let pending = pendingDeepLink, !away.locked, isAppActive {
      pendingDeepLink = nil
      if processDeepLink(pending) { return }
    }
    if showReport && isAppActive {
      openPanel(.away)
    } else if panel == .away {
      away.checkServerInfo()
    }
  }

  private func handleGrowthDone(_ plan: DistrictPlan) {
    if room.state == nil {
      let soundTool =
        (plan.recovery != nil) ? (plan.actions.first?.tool ?? TILE.POWER) : TILE.RES
      effects.play(tool: soundTool)
      dirty = true
      save(silent: true)
    }
    closePanel()
    syncUI()
    let verb = plan.recovery != nil ? "built" : "zoned"
    showToast("\(plan.name) \(verb) · −\(cash(plan.cost)) · ⌘Z to undo")
    haptics.trigger("success", enabled: settings.hapticsEnabled)
  }

  func toggleAutopilot() {
    guard !isRoomActive else { return }
    saveSolo(silent: true)
    away.toggle()
  }

  func watchNova() {
    guard let idx = away.status?.stroke?.indices.first ?? away.status?.site,
      idx >= 0, idx < kGridLen,
      let r = renderer
    else {
      return
    }
    closePanel()
    r.move(Float(idx % kGridN), Float(idx / kGridN))
    r.zoom = max(r.zoom, 1.05)
    r.cameraDirty = true
    r.needsFrame = true
  }

  // MARK: Panels

  func openPanel(_ requested: CityPanel) {
    if !ZoneboroughFeatures.companion {
      switch requested {
      case .multiplayer, .sharedMenu, .away, .growth, .regionGate, .regions, .funding,
        .centerPlan, .preparing: return
      default: break
      }
    }
    if isMinimapExpanded { isMinimapExpanded = false }
    var target = requested
    if panel == .centerPlan && target != .centerPlan {
      clearDensityPreview()
    }
    if (target == .regions || target == .newCity || target == .centerPlan) && isRoomActive {
      showToast("Return to solo play to manage your region.")
      return
    }
    if target == .regions {
      if !away.active {
        showAtlas(starter: nil)
        return
      }
      target = .regionGate
    }
    if target == .away && isRoomActive {
      showToast("Leave the shared room to use Autopilot in your solo city.")
      return
    }
    if away.active
      && (target == .multiplayer || target == .newCity || target == .regions
        || target == .centerPlan)
    {
      target = .away
      showToast("Turn off Autopilot before switching cities or rezoning.")
    }
    if target == .centerPlan && !away.active {
      if priorDensityLayer == nil {
        priorDensityLayer = layer
      }
      planDowntownDensity(infill: false)
    }
    if panel == .growth && target != .growth {
      growth.reset()
    }
    if room.state != nil && target == .cityMenu {
      target = .sharedMenu
    }
    if target != .inspect && target != .bridgeStyles {
      select(nil)
      inspectedTile = -1
    }
    panel = target
    if target == .away {
      away.checkServerInfo()
    } else if target == .settings {
      away.refreshClock(force: true)
    } else if target == .regions {
      toast = nil
    }
    syncRendererSimulationFlags()
  }

  func togglePanel(_ target: CityPanel) {
    if panel == target || (target == .cityMenu && panel == .sharedMenu) {
      closePanel()
    } else {
      openPanel(target)
    }
  }

  func closePanel() {
    atlasTask?.cancel()
    atlasTask = nil
    clearDensityPreview()
    if panel == .growth {
      growth.reset()
    }
    if panel == .regions {
      atlas = nil
    }
    panel = nil
    if inspectedTile >= 0 {
      inspectedTile = -1
      renderer?.highlight([], color: 0)
    }
    syncRendererSimulationFlags()
  }

  // MARK: Regions and City Management

  private func checkpointBeforeReplacement() -> Bool {
    do {
      if dirty && !isRoomActive { saveSolo() }
      try saveStore.checkpointNow(reason: .beforeReplacement)
      return true
    } catch {
      alertMessage = "Your city couldn’t be backed up. " + error.localizedDescription
      return false
    }
  }

  func newCity(starter: Bool) {
    guard !away.active, !away.locked, !isRoomActive, checkpointBeforeReplacement() else { return }
    if ZoneboroughFeatures.advanced {
      showAtlas(starter: starter)
      return
    }
    closePanel()
    if cutaway { setCutaway(false) }
    let next = City(starter: starter)
    loadSession(next, rate: 1, day: 0)
    saveSolo()
    guard saveStore.flushNow() else {
      saved = false
      dirty = true
      alertMessage = "Your new city couldn’t be saved. Free up some storage, then save again."
      return
    }
    showToast(starter ? "Welcome to Port Azure" : "Start with a road, then add homes beside it.")
  }

  private func showAtlas(starter: Bool?) {
    guard !away.active, !isRoomActive else { return }
    atlasTask?.cancel()
    openPanel(.preparing)
    let currentCity = city
    let store = saveStore
    atlasTask = Task { [weak self] in
      do {
        let loaded = try AtlasLoader.loadAtlas(city: currentCity, storage: store)
        guard let self = self, !Task.isCancelled, self.panel == .preparing else { return }
        if let starter = starter {
          let name = "Region \(loaded.data.regions.count + 1)"
          let created = try loaded.addRegion(name, starter)
          self.switchCity(created)
          return
        }
        // Yield between terrains so opening the atlas stays responsive.
        for slot in loaded.slots {
          await Task.yield()
          guard !Task.isCancelled, self.panel == .preparing else { return }
          _ = try loaded.city(slot)
        }
        self.atlas = loaded
        self.selectedSlot = loaded.active
        self.panel = .regions
        self.toast = nil
        self.syncRendererSimulationFlags()
      } catch {
        guard let self = self, !Task.isCancelled else { return }
        self.closePanel()
        let msg = error.localizedDescription
        self.showToast(msg.isEmpty ? "Could not load city maps." : msg)
      }
    }
  }

  func switchCity(_ next: City) {
    closePanel()
    if cutaway { setCutaway(false) }
    loadSession(next, rate: 1, day: 0)
    saved = true
    dirty = false
    saveStore.flushNow()
    showToast("Now playing \(city.name)")
  }

  func handleAtlasCityChanged(_ updated: City) {
    assignCity(updated)
    replaceRendererCityPreservingCamera(updated)
    saved = true
    dirty = false
    saveStore.flushNow()
    syncUI()
  }

  func saveNamedCity(_ rawName: String) {
    let trimmed = String(rawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(22))
    guard !trimmed.isEmpty else {
      alertMessage = "Give your city a name first."
      return
    }
    if away.active {
      away.edit("name", ["value": trimmed])
      closePanel()
      return
    }
    city.name = trimmed
    dirty = true
    syncUI()
    save(silent: false)
    if saved { closePanel() }
  }

  // MARK: Downtown Density Plan

  func planDowntownDensity(infill: Bool = false) {
    let draft = CenterPlan.centerPlan(city, infill)
    densityDraft = draft
    renderer?.densityTypes = draft.types
    layer = "density"
    renderer?.layers("density")
  }

  func applyDowntownDensity() {
    let error = CenterPlan.applyCenterPlan(city, densityDraft)
    if !error.isEmpty {
      showToast(error)
      return
    }
    closePanel()
    dirty = true
    save(silent: true)
    syncUI()
    showToast("Density plan applied · ⌘Z to undo")
    haptics.trigger("success", enabled: settings.hapticsEnabled)
  }

  private func clearDensityPreview() {
    guard densityDraft != nil else { return }
    renderer?.densityTypes = nil
    let restore = priorDensityLayer ?? ""
    priorDensityLayer = nil
    densityDraft = nil
    layer = restore
    renderer?.layers(restore)
  }

  // MARK: Policies, Tax, and Speed

  func setSpeed(_ value: Int) {
    let clamped = clamp(value, 0, 3)
    let res = session.setSpeed(clamped)
    if !res.error.isEmpty {
      showToast(res.error)
      return
    }
    if res.rememberPrior && clamped != 0 {
      priorSpeed = clamped
    }
    if res.remote { return }
    speed = clamped
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
    syncUI()
  }

  func setTax(_ value: Int) {
    let clamped = clamp(value, 0, 20)
    let res = session.setTax(clamped)
    if res.remote { return }
    dirty = true
    syncUI()
  }

  func setPolicy(_ key: String, value: Any) {
    guard ZoneboroughFeatures.advanced else { return }
    let res = session.setPolicy(key, value)
    if res.remote { return }
    if !res.ok {
      showToast("Check the service level or outstanding bond.")
      return
    }
    dirty = true
    save(silent: true)
    syncUI()
  }

  func focusAdvice(layer targetLayer: String, index: Int) {
    closePanel()
    setCutaway(false)
    if index >= 0 && index < kGridLen, let r = renderer {
      r.move(Float(index % kGridN), Float(index / kGridN))
      r.zoom = 1.45
      r.cameraDirty = true
      r.highlight([index], color: 0xffcf57)
    }
    setLayer(targetLayer, closeOnUnderground: false)
  }

  // MARK: Camera, Lighting, Layers, and Settings

  func setLighting(_ mode: LightMode, persist: Bool = true) {
    lighting = mode
    renderer?.setLighting(mode)
    music.followLight(mode.rawValue)
    if persist { savePreferences() }
  }

  func cycleLighting() {
    let next: LightMode
    switch lighting {
    case .day: next = .sunset
    case .sunset: next = .night
    case .night: next = .day
    }
    setLighting(next, persist: true)
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func setMode(_ mode: ViewMode) {
    guard ZoneboroughFeatures.advanced || mode == .threeD else { return }
    if cutaway {
      setCutaway(false)
    }
    renderer?.setMode(mode)
    viewMode = mode
    if mode != .threeD && orbitMode {
      orbitMode = false
    }
    hidePreview()
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
    refreshMinimapAndAmbience(force: true)
  }

  func setCutaway(_ enable: Bool) {
    guard enable != cutaway else { return }
    if let r = renderer {
      if enable {
        aboveGround = AboveGroundCamera(mode: r.mode, yaw: r.yaw, pitch: r.pitch)
        r.setMode(.twoD)
        viewMode = .twoD
        orbitMode = false
      } else if let savedCam = aboveGround {
        r.setMode(savedCam.mode)
        r.pitch = savedCam.pitch
        r.yaw = savedCam.yaw
        r.cameraDirty = true
        viewMode = savedCam.mode
        aboveGround = nil
      }
      r.cutaway = enable
      r.needsFrame = true
    }
    cutaway = enable
    undergroundRenderer.show(enable)
    hidePreview()
    if enable, let r = renderer {
      lastUndergroundRoutesRev = -1
      syncUndergroundState(renderer: r)
    }
    refreshMinimapAndAmbience(force: true)
  }

  func setLayer(_ nextLayer: String, closeOnUnderground: Bool = true) {
    if nextLayer == "underground" {
      setCutaway(true)
      layer = ""
      renderer?.layers("")
      if closeOnUnderground { closePanel() }
      return
    }
    if cutaway {
      setCutaway(false)
    }
    layer = nextLayer
    renderer?.layers(nextLayer)
  }

  func jumpToPlace(_ place: CityPlaceShortcut) {
    guard let r = renderer else { return }
    r.home()
    r.zoom = place.zoom
    r.move(place.x, place.z)
    viewMode = r.mode
    closePanel()
    refreshMinimapAndAmbience(force: true)
  }

  func moveCamera(x: Double, z: Double) {
    renderer?.move(Float(x), Float(z))
    if isMinimapExpanded {
      isMinimapExpanded = false
    }
  }

  func zoomIn() {
    renderer?.scale(1.24)
  }

  func zoomOut() {
    renderer?.scale(1.0 / 1.24)
  }

  func rotateCamera(_ direction: Float) {
    guard let r = renderer, r.mode != .twoD else { return }
    let step: Float = r.mode == .iso ? (.pi * 0.5) : (.pi / 8.0)
    r.turn(direction * step)
  }

  func tiltCamera(_ delta: Float) {
    renderer?.turn(0, delta)
  }

  func centerCamera() {
    renderer?.home()
    if let r = renderer {
      viewMode = r.mode
    }
  }

  func setHandMode(_ enabled: Bool) {
    handActive = enabled
    if enabled { orbitMode = false }
    drag = nil
    keyboardTile = -1
    hidePreview()
    renderer?.showGrid = (tool != nil && !handActive)
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func toggleHand() {
    closePanel()
    setHandMode(!handActive)
  }

  func toggleOrbit() {
    guard viewMode == .threeD else {
      orbitMode = false
      showToast("Switch to 3D view to orbit.")
      return
    }
    orbitMode.toggle()
    if orbitMode {
      handActive = false
      drag = nil
      hidePreview()
    }
    renderer?.showGrid = (tool != nil && !handActive && !orbitMode)
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func setDetail(_ value: DetailLevel, persist: Bool = true) {
    detail = ZoneboroughFeatures.advanced ? value : .auto
    renderer?.detail = detail
    if persist { savePreferences() }
  }

  func setBlur(_ value: Bool, persist: Bool = true) {
    doBlur = value
    renderer?.doBlur = value
    if persist { savePreferences() }
  }

  func setReducedMotion(_ value: Bool, persist: Bool = true) {
    reducedMotion = value
    renderer?.reduced = value
    if persist { savePreferences() }
  }

  func setShortcutsEnabled(_ value: Bool, persist: Bool = true) {
    shortcutsEnabled = value
    renderer?.shortcuts = value
    if persist { savePreferences() }
  }

  func setMusicVolume(_ value: Double) {
    music.mix(volume: value, muted: false)
    savePreferences()
  }

  func toggleMusic() {
    music.toggle()
    if music.enabled && music.activeIndex != nil {
      if music.muted || music.volume <= 0 {
        showToast("Music is off. Turn it up in Settings.")
      } else {
        showToast("Now playing: \(music.currentTrack.title)")
      }
    }
  }

  func toggleMusicMute() {
    music.mix(volume: music.volume, muted: !music.muted)
    savePreferences()
  }

  func nextMusicTrack() {
    music.next()
    if !music.enabled {
      music.toggle()
    }
  }

  func setEffectsVolume(_ value: Double) {
    effects.setVolume(value)
    effectsVolume = effects.volume
    if let r = renderer {
      effects.update(city: city, x: Double(r.x), z: Double(r.z), span: Double(r.span))
    }
    savePreferences()
  }

  func setHarborAmbient(_ enabled: Bool) {
    effects.setAmbient(enabled)
    harborAmbient = effects.ambient
    if let r = renderer {
      effects.update(city: city, x: Double(r.x), z: Double(r.z), span: Double(r.span))
    }
    savePreferences()
  }

  private func enableEffects() {
    effects.enable()
    if let r = renderer {
      effects.update(city: city, x: Double(r.x), z: Double(r.z), span: Double(r.span))
    }
  }

  private func retryPendingMusicAutoplay() {
    guard pendingMusicAutoplay else { return }
    pendingMusicAutoplay = false
    if !music.enabled && !music.userToggled {
      music.autoplay()
    }
  }

  // MARK: Tools, Building, Undo, and Inspect

  func selectGroup(_ groupId: Int) {
    if activeGroup == groupId {
      select(nil)
    } else if groupId == 8 && city.peak < safeToolDef(8).unlock {
      togglePanel(.services)
    } else {
      select(groupId)
    }
  }

  func select(_ nextTool: Int?) {
    if let k = nextTool {
      guard TOOLS.indices.contains(k), ToolPalette.isAvailable(k) else { return }
      let def = TOOLS[k]
      if city.peak < def.unlock {
        showToast("\(def.name) opens at \(fmt(def.unlock)) residents.")
        return
      }
      if panel != nil {
        closePanel()
      }
      if ToolPalette.undergroundTools.contains(k) {
        setCutaway(true)
      } else if k != 0 && cutaway {
        setCutaway(false)
      }
      if ToolPalette.transitTools.contains(k) {
        if layerBeforeTransit == nil {
          layerBeforeTransit = layer
        }
        layer = "transit"
        renderer?.layers("transit")
      } else if ZoneboroughFeatures.advanced && (k == TILE.WATER_PIPE || k == TILE.WATER_PUMP) {
        if layerBeforeTransit == nil {
          layerBeforeTransit = layer
        }
        layer = "water"
        renderer?.layers("water")
      } else if let prior = layerBeforeTransit {
        layer = prior
        renderer?.layers(prior)
        layerBeforeTransit = nil
      }
    } else {
      if cutaway {
        setCutaway(false)
      }
      if let prior = layerBeforeTransit {
        layer = prior
        renderer?.layers(prior)
        layerBeforeTransit = nil
      }
    }

    handActive = false
    if nextTool != nil {
      orbitMode = false
    }
    tool = nextTool
    siteSize = Sites.sizesFor(nextTool ?? 0).first ?? 1
    drag = nil
    hoverTile = -1
    keyboardTile = -1
    hidePreview()
    renderer?.showGrid = (nextTool != nil)
    if nextTool != nil {
      haptics.trigger("selection", enabled: settings.hapticsEnabled)
    }
  }

  func setSiteSize(_ size: Int) {
    guard ZoneboroughFeatures.advanced else { return }
    siteSize = size
    hidePreview()
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func setBend(_ value: Int) {
    bend = value
    hidePreview()
    if let current = drag, current.kind == .build, let r = renderer {
      let t = r.tile(screenX: Float(current.last.x), screenY: Float(current.last.y))
      updatePreview(tile: t, at: current.last, isTouch: current.isTouch)
    }
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func setBridgeStyle(_ style: Int) {
    bridgeStyle = clamp(style, 0, max(0, BridgeStyles.names.count - 1))
    closePanel()
    hidePreview()
    haptics.trigger("selection", enabled: settings.hapticsEnabled)
  }

  func stroke(from start: Int, to end: Int) -> [Int] {
    if isSingleSite {
      return end >= 0 ? [end] : []
    }
    if bend != 0 && canBend {
      return RoadCurves.curvedFootprint(start, end, bend)
    }
    return MapFootprint.footprint(tool: tool ?? -1, start: start, end: end)
  }

  func build(_ target: Int, _ indices: [Int]) {
    guard target >= 0 && target < TOOLS.count else { return }
    let size = (target == tool) ? siteSize : (Sites.sizesFor(target).first ?? 1)
    let style = BridgeStyles.isBridgeTool(target) ? bridgeStyle : 0
    let upgrading =
      isRoadType(target)
      && indices.contains { i in
        let existing = city.type.safe(i)
        return isRoadType(existing) && target != existing
      }

    let result = session.build(tool: target, indices: indices, size: size, bridgeStyle: style)
    if result.remote {
      if !result.error.isEmpty {
        showToast(result.error)
        haptics.trigger("warning", enabled: settings.hapticsEnabled)
      }
      hidePreview()
      return
    }

    if !result.error.isEmpty {
      showToast(result.error)
      haptics.trigger("warning", enabled: settings.hapticsEnabled)
    } else {
      dirty = true
      syncUI()
      effects.play(tool: target)
      haptics.trigger(target == 0 ? "medium" : "light", enabled: settings.hapticsEnabled)

      let def = TOOLS[target]
      if style != 0 && result.cost == 0 {
        showToast("Bridge style changed")
      } else if ZoneboroughFeatures.advanced && (isRoadType(target) || target == TILE.ELEVATED_FREEWAY)
        && result.tiles.contains(where: { i in
          let x = i % kGridN
          let z = i / kGridN
          return x == 0 || x == kGridN - 1 || z == 0 || z == kGridN - 1
        })
      {
        showToast(
          "Neighbor road connected at map border · Regional trade active! Open Regions to link cities."
        )
      } else if upgrading {
        showToast("Upgraded for \(cash(result.cost))")
      } else if isZone(target) {
        let blocker = result.tiles
          .map { city.constructionBlocker($0) }
          .first(where: { !$0.isEmpty })
        let message =
          blocker
          ?? (speed != 0 ? "Buildings open in 2–4 months." : "Tap play to start building.")
        let noun = result.tiles.count == 1 ? "lot" : "lots"
        showToast("\(result.tiles.count) \(noun) zoned. \(message)")
      } else {
        let noun = result.tiles.count == 1 ? "tile" : "tiles"
        let verb = target == 0 ? "cleared" : "built"
        showToast("\(result.tiles.count) \(noun) \(verb) for \(cash(result.cost))")
      }
    }
    hidePreview()
  }

  func undo() {
    let res = session.undo()
    if !res.remote {
      if res.ok {
        dirty = true
        showToast("Undone. You got your money back.")
        haptics.trigger("light", enabled: settings.hapticsEnabled)
        syncUI()
      } else {
        showToast("Nothing to undo")
      }
    }
    hidePreview()
  }

  func inspect(_ index: Int) {
    guard index >= 0 && index < kGridLen else { return }
    inspectedTile = index
    openPanel(.inspect)
    let parcels = TowerParcels.towerParcels(city)
    let tiles = TowerParcels.towerSite(parcels, index)?.tiles ?? Sites.wholeSite(city, index)
    renderer?.highlight(tiles, color: 0xffce47)
  }

  func clearInspectedTile() {
    let idx = inspectedTile
    guard idx >= 0 && idx < kGridLen else { return }
    build(TILE.CLEAR, [idx])
    closePanel()
  }

  // MARK: Build Preview

  func hidePreview() {
    if previewState != nil {
      previewState = nil
    }
    if inspectedTile < 0 {
      renderer?.highlight([], color: 0)
    }
    hoverTile = -1
  }

  private func updatePreview(tile i: Int, at point: CGPoint, isTouch: Bool) {
    guard !handActive, !orbitMode, let activeTool = tool, i >= 0, i < kGridLen else {
      hidePreview()
      return
    }
    if i != hoverTile || previewState == nil {
      let start = (drag?.kind == .build) ? (drag?.startTile ?? i) : i
      let ids = stroke(from: start, to: i)
      let style = BridgeStyles.isBridgeTool(activeTool) ? bridgeStyle : 0
      let result = city.quote(activeTool, ids, siteSize, style)
      hoverTile = i

      let bridgeCount =
        BridgeStyles.isBridgeTool(activeTool)
        ? result.tiles.filter { idx in
          city.terrain.water(idx % kGridN, idx / kGridN)
        }.count
        : 0
      let crossings = result.tiles.filter { idx in
        let t = city.type.safe(idx)
        if activeTool == TILE.RAIL || activeTool == TILE.HIGH_SPEED {
          return isRoadType(t)
        }
        return isRoadType(activeTool) && t == TILE.RAIL
      }.count
      let upgrading =
        isRoadType(activeTool)
        && result.tiles.contains { j in
          let t = city.type.safe(j)
          return isRoadType(t) && t != activeTool
        }
      let rezone =
        isZone(activeTool) && result.tiles.contains { j in isZone(city.type.safe(j)) }

      let def = safeToolDef(activeTool)
      let label: String
      if !result.cleared.isEmpty {
        label =
          "Clears \(result.cleared.count) building\(result.cleared.count == 1 ? "" : "s")"
      } else if rezone {
        label = "Rezone \(result.tiles.count) lot\(result.tiles.count == 1 ? "" : "s")"
      } else if upgrading {
        label = "Upgrade to \(def.name.lowercased())"
      } else if crossings > 0 {
        label = "\(crossings) rail crossing\(crossings == 1 ? "" : "s")"
      } else if bridgeCount > 0 {
        label = "\(def.name) with bridge"
      } else {
        label = def.name
      }
      let finish =
        (bridgeCount > 0 && bridgeStyle != 0) ? " (\(safeBridgeStyleName(bridgeStyle)))" : ""
      let text = !result.error.isEmpty ? result.error : "\(label)\(finish), \(cash(result.cost))"

      let highlightIds = result.tiles.isEmpty ? ids : result.tiles
      let highlightColor: UInt32 =
        !result.error.isEmpty ? 0xff4c39 : safeZoneHex(activeTool)
      renderer?.highlight(highlightIds, color: highlightColor, clearing: result.cleared)

      previewState = BuildPreviewState(
        text: text,
        cost: result.cost,
        error: result.error,
        cleared: result.cleared,
        screenPoint: point,
        isTouch: isTouch
      )
    } else if var existing = previewState {
      existing.screenPoint = point
      existing.isTouch = isTouch
      previewState = existing
    }
  }

  // MARK: CityInputDelegate

  func cityInputDidBeginPointer(at point: CGPoint, isTouch: Bool) {
    enableEffects()
    retryPendingMusicAutoplay()
    guard !away.locked else { return }
    let wasOpen = panel != nil
    let choosingStyle = panel == .bridgeStyles
    if wasOpen {
      closePanel()
    }
    if choosingStyle { return }
    keyboardTile = -1
    let kind: DragKind = (tool == nil || handActive) ? .pan : .build
    let start = renderer?.tile(screenX: Float(point.x), screenY: Float(point.y)) ?? -1
    drag = DragState(kind: kind, last: point, wasOpen: wasOpen, startTile: start, isTouch: isTouch)
    if kind == .build {
      updatePreview(tile: start, at: point, isTouch: isTouch)
    }
  }

  func cityInputDidMovePointer(at point: CGPoint, delta: CGPoint, isTouch: Bool) {
    guard var current = drag, let r = renderer else { return }
    if current.kind == .pan {
      let panSpeed: Float = handActive ? 1.55 : 1.0
      let prev = r.pointIfHit(screenX: Float(current.last.x), screenY: Float(current.last.y))
      let next = r.pointIfHit(screenX: Float(point.x), screenY: Float(point.y))
      if let prev = prev, let next = next {
        r.move(r.x + (prev.x - next.x) * panSpeed, r.z + (prev.z - next.z) * panSpeed)
      } else {
        r.panScreen(deltaX: Float(delta.x) * panSpeed, deltaY: Float(delta.y) * panSpeed)
      }
    }
    current.last = point
    current.isTouch = isTouch
    drag = current
    if current.kind == .build && tool != nil {
      let t = r.tile(screenX: Float(point.x), screenY: Float(point.y))
      updatePreview(tile: t, at: point, isTouch: isTouch)
    }
  }

  func cityInputDidEndPointer(at point: CGPoint, isTouch: Bool, wasTap: Bool) {
    guard let current = drag else { return }
    drag = nil
    guard let r = renderer else { return }
    if current.kind == .build, let activeTool = tool {
      let endTile = r.tile(
        screenX: Float(point.x),
        screenY: Float(point.y),
        pickBuildings: activeTool == 0 && wasTap
      )
      build(activeTool, stroke(from: current.startTile, to: endTile))
    } else if current.kind == .pan && wasTap && !current.wasOpen && tool == nil && !handActive {
      let hit = r.tile(screenX: Float(point.x), screenY: Float(point.y), pickBuildings: true)
      inspect(hit)
    }
  }

  func cityInputDidCancelPointer() {
    drag = nil
    hidePreview()
  }

  func cityInputDidHover(at point: CGPoint?) {
    guard drag == nil else { return }
    guard let point = point, tool != nil, !handActive, !orbitMode, let r = renderer else {
      if tool != nil { hidePreview() }
      return
    }
    let t = r.tile(screenX: Float(point.x), screenY: Float(point.y))
    updatePreview(tile: t, at: point, isTouch: false)
  }

  func cityInputDidPan(delta: CGPoint) {
    renderer?.panScreen(deltaX: Float(delta.x), deltaY: Float(delta.y))
  }

  func cityInputDidZoom(scale: CGFloat, at anchor: CGPoint) {
    renderer?.scale(Float(scale), screenX: Float(anchor.x), screenY: Float(anchor.y))
  }

  func cityInputDidOrbit(deltaYaw: Float, deltaPitch: Float) {
    guard let r = renderer, r.mode != .twoD else { return }
    r.turn(deltaYaw, r.mode == .threeD ? deltaPitch : 0, direct: true)
  }

  func cityInputDidPencilDoubleTap() {
    switch settings.pencilAction {
    case .togglePan:
      toggleHand()
    case .undo:
      undo()
    case .toggleOrbit:
      toggleOrbit()
    case .none:
      break
    }
  }

  // MARK: Hardware Keyboard

  func handleKey(_ press: KeyPress) -> KeyPress.Result {
    let lower = press.characters.lowercased()
    if press.phase == .up {
      if lower.count == 1 && "wasd".contains(lower) {
        heldKeys.remove(lower)
      }
      return .ignored
    }

    guard !away.locked, !isShowingIPadSettings else { return .ignored }
    if lower != "m" {
      retryPendingMusicAutoplay()
    }
    let isRepeat = (press.phase == .repeat)

    if isMinimapExpanded {
      if press.key == .escape {
        isMinimapExpanded = false
        return .handled
      }
      return .ignored
    }
    if press.key == .escape {
      if panel != nil {
        closePanel()
      } else if orbitMode {
        orbitMode = false
        renderer?.showGrid = (tool != nil && !handActive)
      } else if handActive {
        setHandMode(false)
      } else {
        select(nil)
      }
      return .handled
    }

    if isTextInputPanelOpen
      || panel == .preparing
      || panel == .centerPlan
      || panel == .bridgeStyles
    {
      return .ignored
    }

    let mods = press.modifiers
    if (mods.contains(.command) || mods.contains(.control)) && lower == "z" {
      undo()
      return .handled
    }
    if mods.contains(.command) || mods.contains(.control) || mods.contains(.option) {
      return .ignored
    }
    guard shortcutsEnabled else { return .ignored }

    if ZoneboroughFeatures.advanced && lower == "r" && !isRepeat {
      togglePanel(.regions)
      return .handled
    }
    if lower == "p" && !isRepeat {
      toggleHand()
      return .handled
    }
    if lower == "u" && !isRepeat {
      closePanel()
      setCutaway(!cutaway)
      return .handled
    }
    if lower == "c" && canBend && !isRepeat {
      setBend(bend != 0 ? 0 : 1)
      return .handled
    }
    if lower == "f" && bend != 0 && canBend && !isRepeat {
      setBend(-bend)
      return .handled
    }
    if press.key == .space {
      if !isRepeat {
        setSpeed(speed != 0 ? 0 : priorSpeed)
      }
      return .handled
    }
    if lower.count == 1, let digit = Int(lower), digit >= 0, digit <= 9 {
      let idx = (digit + 9) % 10
      if idx < CityTheme.dockGroups.count {
        selectGroup(CityTheme.dockGroups[idx])
        return .handled
      }
    }
    if lower == "+" || lower == "=" {
      zoomIn()
      return .handled
    }
    if lower == "-" {
      zoomOut()
      return .handled
    }
    if lower == "q" {
      rotateCamera(-1)
      return .handled
    }
    if lower == "e" {
      rotateCamera(1)
      return .handled
    }
    if lower == "m" && !isRepeat {
      toggleMusic()
      return .handled
    }
    if lower == "l" && !isRepeat {
      cycleLighting()
      return .handled
    }
    if lower == "h" {
      centerCamera()
      return .handled
    }
    if press.key == .pageUp {
      tiltCamera(-0.12)
      return .handled
    }
    if press.key == .pageDown {
      tiltCamera(0.12)
      return .handled
    }
    if lower.count == 1 && "wasd".contains(lower) {
      heldKeys.insert(lower)
      return .handled
    }
    if press.key == .leftArrow
      || press.key == .rightArrow
      || press.key == .upArrow
      || press.key == .downArrow
    {
      guard let r = renderer else { return .ignored }
      let dx = (press.key == .rightArrow ? 1 : 0) - (press.key == .leftArrow ? 1 : 0)
      let dz = (press.key == .downArrow ? 1 : 0) - (press.key == .upArrow ? 1 : 0)
      if keyboardTile < 0 {
        keyboardTile = Int(r.z.rounded()) * kGridN + Int(r.x.rounded())
      }
      let nx = clamp((keyboardTile % kGridN) + dx, 0, kGridN - 1)
      let nz = clamp((keyboardTile / kGridN) + dz, 0, kGridN - 1)
      keyboardTile = nz * kGridN + nx
      r.move(Float(nx), Float(nz))
      if tool != nil {
        updatePreview(
          tile: keyboardTile,
          at: CGPoint(x: CGFloat(r.w * 0.5), y: CGFloat(r.h * 0.5)),
          isTouch: false
        )
      } else {
        r.highlight([keyboardTile], color: 0xffcc55)
      }
      return .handled
    }
    if press.key == .return, panel == nil, let r = renderer {
      enableEffects()
      if handActive { return .handled }
      let idx =
        keyboardTile >= 0
        ? keyboardTile
        : r.tile(screenX: r.w * 0.5, screenY: r.h * 0.5)
      if let activeTool = tool {
        build(activeTool, [idx])
      } else {
        inspect(idx)
      }
      return .handled
    }
    return .ignored
  }

  // MARK: Deep Links

  func handleDeepLink(_ url: URL) {
    if url.isFileURL {
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed { url.stopAccessingSecurityScopedResource() }
      }
      do {
        let data = try Data(contentsOf: url)
        previewImport(data)
      } catch {
        alertMessage = error.localizedDescription
      }
      return
    }
    if !didStart || away.locked || !isAppActive {
      pendingDeepLink = url
      return
    }
    _ = processDeepLink(url)
  }

  @discardableResult
  private func processDeepLink(_ url: URL) -> Bool {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      return false
    }
    let host = components.host?.lowercased() ?? ""
    let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let fragment = components.fragment ?? ""

    var fragmentItems: [URLQueryItem] = []
    if let encodedFrag = components.percentEncodedFragment, !encodedFrag.isEmpty {
      var fragComp = URLComponents()
      fragComp.percentEncodedQuery = encodedFrag
      fragmentItems = fragComp.queryItems ?? []
    }
    let queryItems = components.queryItems ?? []

    let roomCode =
      MultiplayerClient.extractRoomCode(from: url)
      ?? queryItems.first(where: { $0.name == "room" })?.value
      ?? (host == "room" && !path.isEmpty ? path : nil)

    if ZoneboroughFeatures.companion, let code = roomCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
      room.code = code
      openPanel(.multiplayer)
      return true
    }

    if fragment == "regions" || host == "regions" || path == "regions" {
      guard ZoneboroughFeatures.advanced, !isRoomActive else { return false }
      openPanel(.regions)
      return true
    }

    let district =
      fragmentItems.first(where: { $0.name == "district" })?.value
      ?? queryItems.first(where: { $0.name == "district" })?.value
      ?? (host == "district" && !path.isEmpty ? path : nil)

    if ZoneboroughFeatures.companion, let layout = district,
      ["market", "garden", "mixed"].contains(layout),
      !isRoomActive
    {
      openPanel(.growth)
      growth.preview(city: city, template: layout)
      return true
    }
    return false
  }
}
