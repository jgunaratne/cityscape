import Foundation

// MARK: Layer Types

enum TileLayerKey: String, CaseIterable, Codable, Equatable, Hashable {
  case type
  case level
  case buildMonths
  case site
  case viaduct
  case fast
  case crossing
  case over
  case bus
  case under
  case pipe
  case dir
  case bridgeStyle
  case upperBridgeStyle
}

struct TileLayerDef: Equatable, Hashable {
  let key: TileLayerKey
  let conflictCheck: Bool
}

struct TileSnapshot: Equatable {
  var idx: Int
  var values: [UInt8]
}

protocol TileLayerHolder: AnyObject {
  var type: [UInt8] { get set }
  var level: [UInt8] { get set }
  var buildMonths: [UInt8] { get set }
  var site: [UInt8] { get set }
  var viaduct: [UInt8] { get set }
  var fast: [UInt8] { get set }
  var crossing: [UInt8] { get set }
  var over: [UInt8] { get set }
  var bus: [UInt8] { get set }
  var under: [UInt8] { get set }
  var pipe: [UInt8] { get set }
  var dir: [UInt8] { get set }
  var bridgeStyle: [UInt8] { get set }
  var upperBridgeStyle: [UInt8] { get set }
}

extension TileLayerHolder {
  subscript(layer key: TileLayerKey) -> [UInt8] {
    get {
      switch key {
      case .type: return type
      case .level: return level
      case .buildMonths: return buildMonths
      case .site: return site
      case .viaduct: return viaduct
      case .fast: return fast
      case .crossing: return crossing
      case .over: return over
      case .bus: return bus
      case .under: return under
      case .pipe: return pipe
      case .dir: return dir
      case .bridgeStyle: return bridgeStyle
      case .upperBridgeStyle: return upperBridgeStyle
      }
    }
    set {
      switch key {
      case .type: type = newValue
      case .level: level = newValue
      case .buildMonths: buildMonths = newValue
      case .site: site = newValue
      case .viaduct: viaduct = newValue
      case .fast: fast = newValue
      case .crossing: crossing = newValue
      case .over: over = newValue
      case .bus: bus = newValue
      case .under: under = newValue
      case .pipe: pipe = newValue
      case .dir: dir = newValue
      case .bridgeStyle: bridgeStyle = newValue
      case .upperBridgeStyle: upperBridgeStyle = newValue
      }
    }
  }

  @inline(__always)
  func layerValue(_ key: TileLayerKey, at idx: Int) -> UInt8 {
    switch key {
    case .type: return type[idx]
    case .level: return level[idx]
    case .buildMonths: return buildMonths[idx]
    case .site: return site[idx]
    case .viaduct: return viaduct[idx]
    case .fast: return fast[idx]
    case .crossing: return crossing[idx]
    case .over: return over[idx]
    case .bus: return bus[idx]
    case .under: return under[idx]
    case .pipe: return pipe[idx]
    case .dir: return dir[idx]
    case .bridgeStyle: return bridgeStyle[idx]
    case .upperBridgeStyle: return upperBridgeStyle[idx]
    }
  }

  @inline(__always)
  func setLayerValue(_ key: TileLayerKey, at idx: Int, _ value: UInt8) {
    switch key {
    case .type: type[idx] = value
    case .level: level[idx] = value
    case .buildMonths: buildMonths[idx] = value
    case .site: site[idx] = value
    case .viaduct: viaduct[idx] = value
    case .fast: fast[idx] = value
    case .crossing: crossing[idx] = value
    case .over: over[idx] = value
    case .bus: bus[idx] = value
    case .under: under[idx] = value
    case .pipe: pipe[idx] = value
    case .dir: dir[idx] = value
    case .bridgeStyle: bridgeStyle[idx] = value
    case .upperBridgeStyle: upperBridgeStyle[idx] = value
    }
  }
}

// MARK: Layer Registry

// Single source of truth for mutable per-tile layers persisted in saves and
// captured/restored by undo. `conflictCheck: false` skips fields that change
// naturally during simulation ticks (growth stage and construction progress)
// when validating multiplayer undo.
let TILE_LAYERS: [TileLayerDef] = [
  TileLayerDef(key: .type, conflictCheck: true),
  TileLayerDef(key: .level, conflictCheck: false),
  TileLayerDef(key: .buildMonths, conflictCheck: false),
  TileLayerDef(key: .site, conflictCheck: true),
  TileLayerDef(key: .viaduct, conflictCheck: true),
  TileLayerDef(key: .fast, conflictCheck: true),
  TileLayerDef(key: .crossing, conflictCheck: true),
  TileLayerDef(key: .over, conflictCheck: true),
  TileLayerDef(key: .bus, conflictCheck: true),
  TileLayerDef(key: .under, conflictCheck: true),
  TileLayerDef(key: .pipe, conflictCheck: true),
  TileLayerDef(key: .dir, conflictCheck: true),
  TileLayerDef(key: .bridgeStyle, conflictCheck: true),
  TileLayerDef(key: .upperBridgeStyle, conflictCheck: true),
]

// MARK: Layer Operations

func createTileLayers(_ target: TileLayerHolder) {
  for layer in TILE_LAYERS {
    target[layer: layer.key] = Array(repeating: 0, count: kGridLen)
  }
}

func captureTile(_ city: TileLayerHolder, _ idx: Int) -> TileSnapshot {
  var values = Array(repeating: UInt8(0), count: TILE_LAYERS.count)
  for k in 0..<TILE_LAYERS.count {
    values[k] = city.layerValue(TILE_LAYERS[k].key, at: idx)
  }
  return TileSnapshot(idx: idx, values: values)
}

func restoreTile(_ city: TileLayerHolder, _ snap: TileSnapshot) {
  let idx = snap.idx
  let values = snap.values
  for k in 0..<TILE_LAYERS.count {
    city.setLayerValue(TILE_LAYERS[k].key, at: idx, values[k])
  }
}

func matchesTile(_ city: TileLayerHolder, _ snap: TileSnapshot) -> Bool {
  let idx = snap.idx
  let values = snap.values
  for k in 0..<TILE_LAYERS.count {
    let layer = TILE_LAYERS[k]
    if !layer.conflictCheck { continue }
    if city.layerValue(layer.key, at: idx) != values[k] { return false }
  }
  return true
}

// Count occupied lots for routing, but include each development stage for
// rendering. Mix rail and site metadata separately so the fields fit without
// losing bits, even when a whole run of tracks changes at once.
func gridSignature(_ city: TileLayerHolder, _ topology: Bool) -> UInt32 {
  let type = city.type
  let level = city.level
  let over = city.over
  let bus = city.bus
  let under = city.under
  let pipe = city.pipe
  let dir = city.dir
  let crossing = city.crossing
  let site = city.site
  let fast = city.fast
  let viaduct = city.viaduct
  let bridgeStyle = city.bridgeStyle
  let upperBridgeStyle = city.upperBridgeStyle

  var h: UInt32 = 2_166_136_261
  for i in 0..<kGridLen {
    let lvl: UInt32 = topology ? (level[i] > 0 ? 1 : 0) : UInt32(level[i])
    let lot = UInt32(type[i]) | (lvl << 6)
    let network =
      lot
      | (UInt32(over[i]) << 9)
      | (UInt32(bus[i]) << 13)
      | (UInt32(under[i]) << 18)
      | (UInt32(dir[i]) << 24)
      | (UInt32(crossing[i]) << 26)
    let bridgeBits: UInt32 =
      topology ? 0 : ((UInt32(bridgeStyle[i]) << 15) | (UInt32(upperBridgeStyle[i]) << 18))
    let extra =
      (UInt32(viaduct[i]) << 1)
      | (UInt32(site[i]) << 7)
      | (UInt32(pipe[i]) << 21)
      | (UInt32(fast[i]) << 22)
      | bridgeBits
    h = (h ^ network) &* 16_777_619
    h = (h ^ extra) &* 16_777_619
  }
  return h >> 0
}
