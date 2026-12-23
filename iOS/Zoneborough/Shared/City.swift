import Foundation

// MARK: Public Simulation Types

struct UndoEntry: Equatable {
  var cost: Int
  var changes: [TileSnapshot]
}

struct QuoteResult: Equatable {
  var cost: Int
  var tiles: [Int]
  var error: String
  var cleared: [Int]
}

struct BuildResult: Equatable {
  var cost: Int
  var tiles: [Int]
  var error: String
}

struct CityStats: Equatable {
  var conditions: CivicConditions
  var regional: RegionalSummary
  var debtPayment: Int
  var pop: Int
  var jobs: Int
  var happy: Int
  var net: Int
  var income: Int
  var expenses: Int
  var demand: [Double]
  var power: Int
  var water: Int
  var cJobs: Int
  var iJobs: Int
  var roads: Int
  var bridges: Int
  var parks: Int
  var turbines: Int
  var seaports: Int
  var airports: Int
  var shippingYards: Int
  var beaches: Int
  var highSchools: Int
  var universities: Int
  var fastTrack: Int
  var civicCount: Int
  var elevatedRails: Int
  var coalPlants: Int
  var nuclearPlants: Int
  var overpasses: Int
  var waterTowers: Int
  var waterPumps: Int
  var pipes: Int
  var borderRoads: Int
  var schools: Int
  var transit: Int
  var traffic: Int
  var peakTrips: Int
  var hotspots: Int
  var worst: Int
  var riders: Int
  var railCommuters: Int
  var busStops: Int
  var trainStations: Int
  var subwayStations: Int
  var activeStops: Int
  var roadCapacity: Int

  static let empty = CityStats(
    conditions: .empty,
    regional: .empty,
    debtPayment: 0,
    pop: 0,
    jobs: 0,
    happy: 0,
    net: 0,
    income: 0,
    expenses: 0,
    demand: [50, 50, 50],
    power: 0,
    water: 0,
    cJobs: 0,
    iJobs: 0,
    roads: 0,
    bridges: 0,
    parks: 0,
    turbines: 0,
    seaports: 0,
    airports: 0,
    shippingYards: 0,
    beaches: 0,
    highSchools: 0,
    universities: 0,
    fastTrack: 0,
    civicCount: 0,
    elevatedRails: 0,
    coalPlants: 0,
    nuclearPlants: 0,
    overpasses: 0,
    waterTowers: 0,
    waterPumps: 0,
    pipes: 0,
    borderRoads: 0,
    schools: 0,
    transit: 0,
    traffic: 0,
    peakTrips: 0,
    hotspots: 0,
    worst: 0,
    riders: 0,
    railCommuters: 0,
    busStops: 0,
    trainStations: 0,
    subwayStations: 0,
    activeStops: 0,
    roadCapacity: 0
  )
}

// MARK: File-Local Cache Types and Helpers

private struct FacilityCounts {
  var seaports: Int = 0
  var airports: Int = 0
  var shippingYards: Int = 0
  var beaches: Int = 0
  var highSchools: Int = 0
  var universities: Int = 0
}

private struct CachedCounts {
  var facilities: FacilityCounts = FacilityCounts()
  var fastTrack: Int = 0
  var civicCount: Int = 0
  var extraPower: Int = 0
  var elevatedRails: Int = 0
  var roads: Int = 0
  var bridges: Int = 0
  var parks: Int = 0
  var turbines: Int = 0
  var coalPlants: Int = 0
  var nuclearPlants: Int = 0
  var overpasses: Int = 0
  var waterTowers: Int = 0
  var waterPumps: Int = 0
  var pipes: Int = 0
  var borderRoads: Int = 0
  var schools: Int = 0
  var transit: Int = 0
  var busStops: Int = 0
  var trainStations: Int = 0
  var subwayStations: Int = 0
  var activeStops: Int = 0
  var roadCapacity: Int = 0
  var rawBaseExpenses: Double = 0
  var badOneWay: Int = 0
  var oneWayCount: Int = 0
  var resTiles: Int = 0
  var resWithAccess: Int = 0
  var resNearPark: Int = 0
  var resNearSchool: Int = 0
  var resNearTransit: Int = 0
  var resNearBus: Int = 0
  var resNearTrain: Int = 0
  var resNearSubway: Int = 0
  var resNearInd: Int = 0
  var resRoutable: Int = 0
  var comTiles: Int = 0
  var comNearTransit: Int = 0
  var indTiles: Int = 0
}

private let kDX: [Int] = [1, 0, -1, 0]
private let kDZ: [Int] = [0, 1, 0, -1]
private let kSatLen: Int = kSatStride * kSatStride
private let kDefaultRng: UInt32 = 0x51a7_c0de
private let kMaxSafeInteger: Double = 9_007_199_254_740_991.0

@inline(__always)
private func jsRound(_ x: Double) -> Int {
  Int(floor(x + 0.5))
}

@inline(__always)
private func fillUInt8(_ arr: inout [UInt8], _ value: UInt8) {
  for i in 0..<arr.count { arr[i] = value }
}

@inline(__always)
private func fillInt32(_ arr: inout [Int32], _ value: Int32) {
  for i in 0..<arr.count { arr[i] = value }
}

private func formatDecimal(_ value: Int) -> String {
  NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
}

private func strictBool(_ value: Any) -> Bool? {
  if let num = value as? NSNumber {
    return CFGetTypeID(num) == CFBooleanGetTypeID() ? num.boolValue : nil
  }
  return value as? Bool
}

private func strictInt(_ value: Any) -> Int? {
  if let num = value as? NSNumber {
    if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
    let d = num.doubleValue
    guard d.isFinite, d == floor(d), d >= -kMaxSafeInteger, d <= kMaxSafeInteger else {
      return nil
    }
    return Int(d)
  }
  return nil
}

// An overpass keeps the surface road class/direction. A separate rail axis
// (1 = east-west, 2 = north-south) lets the two networks run independently.
private func crossingAxis(
  _ city: City,
  _ input: [Int],
  _ k: Int,
  _ addingTrack: Bool
) -> Int {
  let i = input[k]
  let x = i % kGridN

  func existing(_ j: Int) -> Bool {
    if addingTrack {
      return isRoadType(city.type.safe(j))
    }
    let t = city.type.safe(j)
    return t == TILE.RAIL || t == TILE.TRAIN_STATION || city.crossing.safe(j) != 0
  }

  let eastWest = (x > 0 && existing(i - 1)) || (x < kGridN - 1 && existing(i + 1))
  let northSouth = existing(i - kGridN) || existing(i + kGridN)

  func axis(_ j: Int?) -> Int {
    guard let j = j else { return 0 }
    if abs(j - i) == kGridN { return 2 }
    if abs(j - i) == 1 && j >= 0 && (i / kGridN) == (j / kGridN) { return 1 }
    return 0
  }

  let from = axis(k > 0 ? input[k - 1] : nil)
  let to = axis(k + 1 < input.count ? input[k + 1] : nil)
  if from != 0 && to != 0 && from != to { return 0 }
  let incoming: Int
  if from != 0 {
    incoming = from
  } else if to != 0 {
    incoming = to
  } else {
    incoming = eastWest ? 2 : 1
  }
  if incoming == 1 ? eastWest : northSouth { return 0 }
  return addingTrack ? incoming : 3 - incoming
}

@inline(__always)
private func queryBox(_ sat: [Int32], _ x: Int, _ z: Int, _ r: Int) -> Int {
  let x0 = x - r < 0 ? 0 : x - r
  let x1 = x + r >= kGridN ? kGridN : x + r + 1
  let z0 = z - r < 0 ? 0 : z - r
  let z1 = z + r >= kGridN ? kGridN : z + r + 1
  return Int(sat[z1 * kSatStride + x1])
    - Int(sat[z0 * kSatStride + x1])
    - Int(sat[z1 * kSatStride + x0])
    + Int(sat[z0 * kSatStride + x0])
}

private func buildSatPrefix(_ sat: inout [Int32]) {
  for z in 1...kGridN {
    let row = z * kSatStride
    let prev = (z - 1) * kSatStride
    var run: Int32 = 0
    for x in 1...kGridN {
      let idx = row + x
      run &+= sat[idx]
      sat[idx] = run &+ sat[prev + x]
    }
  }
}

private func isShorelineWater(_ terrain: Terrain, _ x: Int, _ z: Int) -> Bool {
  if !terrain.water(x, z) || terrain.bank(x, z) < -0.55 { return false }
  for d in 0..<4 {
    let nx = x + kDX[d]
    let nz = z + kDZ[d]
    if nx >= 0
      && nx < kGridN
      && nz >= 0
      && nz < kGridN
      && !terrain.water(nx, nz)
      && !terrain.rugged(nx, nz)
    {
      return true
    }
  }
  return false
}

// MARK: City Simulation

final class City: TileLayerHolder {
  // Persisted per-tile layers (TileLayerHolder).
  var type: [UInt8]
  var level: [UInt8]
  var buildMonths: [UInt8]
  var site: [UInt8]
  var viaduct: [UInt8]
  var fast: [UInt8]
  var crossing: [UInt8]
  var over: [UInt8]
  var bus: [UInt8]
  var under: [UInt8]
  var pipe: [UInt8]
  var dir: [UInt8]
  var bridgeStyle: [UInt8]
  var upperBridgeStyle: [UInt8]

  // Geography and regional links.
  var neighbors: [NeighborLink]
  var terrainId: String
  var terrain: Terrain
  var center: GridPoint?

  // Derived per-tile arrays.
  var traffic: [UInt8]
  var localTraffic: [UInt8]
  var elevatedTraffic: [UInt8]
  var trips: [Float]
  var railRamps: [Int16]
  var portals: [UInt8]
  var access: [UInt8]
  var pipeWet: [UInt8]
  var watered: [UInt8]

  // City metadata and economy.
  var name: String
  var month: Int
  var money: Int
  private var _tax: Int
  var funding: Policies
  var bondMonths: Int
  var history: [MonthlyRecord]
  var peak: Int
  private(set) var claimedMilestones: Set<Int>
  private(set) var lastEarnedMilestones: [PopulationMilestone]
  var revision: Int
  private var _rng: UInt32
  private var _undoStack: [UndoEntry]
  var civic: CivicCache?
  var railGraph: [Int: [Int]]?

  // Reusable work buffers (zero per-tick allocation).
  private var _tempRow: [UInt8]
  private var _satPark: [Int32]
  private var _satSchool: [Int32]
  private var _satTransit: [Int32]
  private var _satInd: [Int32]
  private var _satBus: [Int32]
  private var _satTrain: [Int32]
  private var _satSubway: [Int32]
  private var _satPop: [Int32]
  private var _satJobs: [Int32]

  private var _sccIndex: [Int32]
  private var _sccLow: [Int32]
  private var _sccId: [Int32]
  private var _sccOnStack: [UInt8]
  private var _sccStack: [Int32]
  private var _callNode: [Int32]
  private var _callEdge: [Int8]

  private var _compId: [Int32]
  private var _queue: [Int32]
  private var _reachMask: [UInt8]
  private var _routableRoad: [UInt8]
  private var _routableRes: [UInt8]

  private var _topoHash: Int
  private var _gridHash: Int

  private var _cachedCounts: CachedCounts
  private var _activeStopList: [ActiveStop]
  private var _compMeta: [CompMeta]
  private var _compPop: [Double]
  private var _compJobs: [Double]
  private var _trafficGraph: TrafficNetwork?
  private var _commuteModel: CommuteModel?

  var stats: CityStats

  // MARK: Initialization

  init(starter: Bool = true, terrainId: String = "azure") {
    let resolvedTerrain = terrainFor(terrainId)
    self.neighbors = []
    self.terrainId = terrainId
    self.terrain = resolvedTerrain
    self.center = resolvedTerrain.center ?? (starter ? GridPoint(79, 78) : nil)

    // A zone has a land use immediately, but no occupants until level one.
    self.type = [UInt8](repeating: 0, count: kGridLen)
    self.level = [UInt8](repeating: 0, count: kGridLen)
    self.buildMonths = [UInt8](repeating: 0, count: kGridLen)
    self.site = [UInt8](repeating: 0, count: kGridLen)
    self.viaduct = [UInt8](repeating: 0, count: kGridLen)
    self.fast = [UInt8](repeating: 0, count: kGridLen)
    self.crossing = [UInt8](repeating: 0, count: kGridLen)
    self.over = [UInt8](repeating: 0, count: kGridLen)
    self.bus = [UInt8](repeating: 0, count: kGridLen)
    self.under = [UInt8](repeating: 0, count: kGridLen)
    self.pipe = [UInt8](repeating: 0, count: kGridLen)
    self.dir = [UInt8](repeating: 0, count: kGridLen)
    self.bridgeStyle = [UInt8](repeating: 0, count: kGridLen)
    self.upperBridgeStyle = [UInt8](repeating: 0, count: kGridLen)

    self.traffic = [UInt8](repeating: 0, count: kGridLen)
    self.localTraffic = [UInt8](repeating: 0, count: kGridLen)
    self.elevatedTraffic = [UInt8](repeating: 0, count: kGridLen)
    self.trips = [Float](repeating: 0, count: kGridLen)
    self.railRamps = [Int16](repeating: 0, count: kGridLen)
    self.portals = [UInt8](repeating: 0, count: kGridLen)
    self.access = [UInt8](repeating: 0, count: kGridLen)
    self.pipeWet = [UInt8](repeating: 0, count: kGridLen)
    self.watered = [UInt8](repeating: 0, count: kGridLen)

    self.name = "Port Azure"
    self.month = 0
    self.money = 4500
    self._tax = 9
    self.funding = Municipal.newPolicies()
    self.bondMonths = 0
    self.history = []
    self.peak = 0
    self.claimedMilestones = []
    self.lastEarnedMilestones = []
    self.revision = 0
    self._rng = kDefaultRng
    self._undoStack = []
    self.civic = nil
    self.railGraph = nil

    self._tempRow = [UInt8](repeating: 0, count: kGridLen)
    self._satPark = [Int32](repeating: 0, count: kSatLen)
    self._satSchool = [Int32](repeating: 0, count: kSatLen)
    self._satTransit = [Int32](repeating: 0, count: kSatLen)
    self._satInd = [Int32](repeating: 0, count: kSatLen)
    self._satBus = [Int32](repeating: 0, count: kSatLen)
    self._satTrain = [Int32](repeating: 0, count: kSatLen)
    self._satSubway = [Int32](repeating: 0, count: kSatLen)
    self._satPop = [Int32](repeating: 0, count: kSatLen)
    self._satJobs = [Int32](repeating: 0, count: kSatLen)

    self._sccIndex = [Int32](repeating: 0, count: kGridLen)
    self._sccLow = [Int32](repeating: 0, count: kGridLen)
    self._sccId = [Int32](repeating: 0, count: kGridLen)
    self._sccOnStack = [UInt8](repeating: 0, count: kGridLen)
    self._sccStack = [Int32](repeating: 0, count: kGridLen)
    self._callNode = [Int32](repeating: 0, count: kGridLen)
    self._callEdge = [Int8](repeating: 0, count: kGridLen)

    self._compId = [Int32](repeating: 0, count: kGridLen)
    self._queue = [Int32](repeating: 0, count: kGridLen)
    self._reachMask = [UInt8](repeating: 0, count: kGridLen)
    self._routableRoad = [UInt8](repeating: 0, count: kGridLen)
    self._routableRes = [UInt8](repeating: 0, count: kGridLen)

    self._topoHash = -1
    self._gridHash = -1

    self._cachedCounts = CachedCounts()
    self._activeStopList = []
    self._compMeta = []
    self._compPop = [Double](repeating: 0, count: 256)
    self._compJobs = [Double](repeating: 0, count: 256)
    self._trafficGraph = nil
    self._commuteModel = nil

    self.stats = .empty

    if starter && terrainId == "azure" {
      seedCity(&self.type, &self.level)
    }

    self._gridHash = Int(gridSignature(self, false))
    self._recompute()
    syncBaselineMilestones()
  }

  convenience init(_ starter: Bool, _ terrainId: String = "azure") {
    self.init(starter: starter, terrainId: terrainId)
  }

  // MARK: Accessors

  var tax: Int {
    get { _tax }
    set { _tax = clamp(newValue, 0, 20) }
  }

  var canUndo: Bool {
    !_undoStack.isEmpty
  }

  var activeStops: [ActiveStop] {
    _activeStopList
  }

  var topoHash: Int {
    _topoHash
  }

  var satPop: [Int32] {
    _satPop
  }

  var satJobs: [Int32] {
    _satJobs
  }

  var satBus: [Int32] {
    _satBus
  }

  var satTrain: [Int32] {
    _satTrain
  }

  var satSubway: [Int32] {
    _satSubway
  }

  var satTransit: [Int32] {
    _satTransit
  }

  var compMeta: [CompMeta] {
    _compMeta
  }

  var routableRes: [UInt8] {
    _routableRes
  }

  var commuteModel: CommuteModel? {
    get { _commuteModel }
    set { _commuteModel = newValue }
  }

  func restoreClaimedMilestones(_ milestones: Set<Int>) {
    claimedMilestones = milestones
  }

  func syncBaselineMilestones() {
    for milestone in POPULATION_MILESTONES where peak >= milestone.pop {
      claimedMilestones.insert(milestone.pop)
    }
  }

  // MARK: Undo Stack Management

  @discardableResult
  func popUndo() -> UndoEntry? {
    _undoStack.popLast()
  }

  func pushUndo(_ entry: UndoEntry) {
    _undoStack.append(entry)
    if _undoStack.count > MAX_UNDO {
      _undoStack.removeFirst()
    }
  }

  func clearUndo() {
    _undoStack.removeAll()
  }

  func pruneUndoTouching(_ touched: Set<Int>) {
    _undoStack.removeAll { move in
      move.changes.contains { touched.contains($0.idx) }
    }
  }

  // MARK: Policies and Bonds

  // Same command for local play, Autopilot, and the room host.
  @discardableResult
  func setPolicy(_ key: String, _ value: Any) -> Bool {
    if key == "bond" {
      guard strictBool(value) == true, bondMonths == 0 else { return false }
      money += Municipal.bond.principal
      bondMonths = Municipal.bond.months
    } else {
      guard Municipal.validPolicy(key, value) else { return false }
      if key == "cleanAir" {
        guard let flag = strictBool(value) else { return false }
        if funding.cleanAir == flag { return true }
        funding.cleanAir = flag
      } else {
        guard let dept = DepartmentKey(rawValue: key), let level = strictInt(value) else {
          return false
        }
        if funding[dept] == level { return true }
        funding[dept] = level
      }
      civic = nil
    }
    revision += 1
    _recompute()
    return true
  }

  @discardableResult
  func issueBond() -> Bool {
    setPolicy("bond", true)
  }

  // MARK: PRNG

  private func _nextRand() -> Double {
    _rng &+= 0x6d2b_79f5
    var t = _rng
    t = (t ^ (t >> 15)) &* (t | 1)
    t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
    return Double(t ^ (t >> 14)) / 4_294_967_296.0
  }

  // MARK: Topology and Recompute

  private func _computeTopology() {
    let newTopoHash = Int(gridSignature(self, true))
    if newTopoHash == _topoHash { return }
    _topoHash = newTopoHash

    let type = self.type
    let over = self.over
    let bus = self.bus
    let under = self.under
    let dir = self.dir
    let terrain = self.terrain

    fillInt32(&_satPark, 0)
    fillInt32(&_satSchool, 0)
    fillInt32(&_satTransit, 0)
    fillInt32(&_satInd, 0)
    fillInt32(&_satBus, 0)
    fillInt32(&_satTrain, 0)
    fillInt32(&_satSubway, 0)

    var facilities = FacilityCounts()
    var elevatedRails = 0
    var civicCount = 0
    var extraPower = 0
    var fastTrack = 0
    var roads = 0
    var bridges = 0
    var parks = 0
    var turbines = 0
    var coalPlants = 0
    var nuclearPlants = 0
    var overpasses = 0
    var waterTowers = 0
    var waterPumps = 0
    var pipes = 0
    var borderRoads = 0
    var schools = 0
    var transit = 0
    var busStops = 0
    var trainStations = 0
    var subwayStations = 0
    var rawBaseExpenses = 0.0
    var roadCapacity = 0.0
    var oneWayCount = 0
    var badOneWay = 0

    for z in 0..<kGridN {
      let row = z * kGridN
      let sRow = (z + 1) * kSatStride + 1
      for x in 0..<kGridN {
        let idx = row + x
        let t = Int(type[idx])
        let ov = Int(over[idx])
        let bs = Int(bus[idx])
        let un = Int(under[idx])
        let via = Int(viaduct[idx])

        if via != 0 {
          elevatedRails += 1
          if via == TILE.MAGLEV { fastTrack += 1 }
          rawBaseExpenses += UPKEEP[via]
          if terrain.water(x, z) { bridges += 1 }
          if via == 18 { trainStations += 1 }
        }
        if fast[idx] != 0 {
          fastTrack += 1
          rawBaseExpenses += fast[idx] == 2 ? 2.8 : 1.5
        }
        if ZoneboroughRules.advanced
          && (x == 0 || x == kGridN - 1 || z == 0 || z == kGridN - 1)
          && (isRoadType(t) || ov == TILE.ELEVATED_FREEWAY)
        {
          borderRoads += 1
        }
        if pipe[idx] != 0 && ZoneboroughRules.advanced {
          pipes += 1
          rawBaseExpenses += UPKEEP[TILE.WATER_PIPE]
        }
        if t != 0 {
          let code = Int(site[idx])
          let anchor = Sites.isAnchor(code)
          let size = Sites.siteSize(code)
          if anchor {
            let baseSize = Sites.sizesFor(t)[0]
            rawBaseExpenses += UPKEEP[t] * max(1.0, Double(size) / Double(baseSize))
          }
          if crossing[idx] != 0 {
            overpasses += 1
            bridges += 1
            rawBaseExpenses += UPKEEP[TILE.RAIL]
          }
          if isRoadType(t) {
            roads += 1
            if terrain.water(x, z) { bridges += 1 }
            if t == TILE.ONE_WAY { oneWayCount += 1 }
          } else if t == TILE.PARK || t == TILE.PIER || t == TILE.TREES {
            if anchor { parks += 1 }
            _satPark[sRow + x] = 1
          } else if t == TILE.POWER {
            turbines += 1
          } else if t == TILE.COAL {
            if anchor {
              coalPlants += 1
              if size == 4 { extraPower += 8000 }
            }
            _satInd[sRow + x] = 1
          } else if t == TILE.NUCLEAR {
            if anchor {
              nuclearPlants += 1
              if size == 4 { extraPower += 35000 }
            }
          } else if t == TILE.WATER_PUMP {
            waterPumps += 1
          } else if t == TILE.SOLAR {
            if anchor { extraPower += POWER_PER_SOLAR }
          } else if t >= 38 {
            if anchor { civicCount += 1 }
            if t == 42 || t == 43 || t == 53 || t == 57 {
              _satSchool[sRow + x] = 1
            } else if t == 38 {
              _satTransit[sRow + x] = 1
            } else {
              _satPark[sRow + x] = 1
            }
          } else if t >= 23 && t <= 28 {
            if anchor {
              switch t {
              case 23: facilities.seaports += 1
              case 24: facilities.airports += 1
              case 25: facilities.shippingYards += 1
              case 26: facilities.beaches += 1
              case 27: facilities.highSchools += 1
              case 28: facilities.universities += 1
              default: break
              }
            }
            if t == TILE.BEACH { _satPark[sRow + x] = 1 }
            if t == TILE.HIGH_SCHOOL || t == TILE.UNIVERSITY { _satSchool[sRow + x] = 1 }
          } else if t == TILE.WATER {
            waterTowers += 1
          } else if t == TILE.SCHOOL {
            if anchor { schools += 1 }
            _satSchool[sRow + x] = 1
          } else if t == TILE.TRANSIT {
            if anchor { transit += 1 }
            _satTransit[sRow + x] = 1
          } else if isFactory(t) && level[idx] > 0 {
            _satInd[sRow + x] = 1
          } else if t == TILE.RAIL {
            if terrain.water(x, z) { bridges += 1 }
          } else if t == TILE.TRAIN_STATION {
            trainStations += 1
          }
        }

        if ov == TILE.ELEVATED_FREEWAY {
          rawBaseExpenses += UPKEEP[TILE.ELEVATED_FREEWAY]
          roadCapacity += ROAD_CAP[TILE.ELEVATED_FREEWAY]
        }
        if bs == TILE.BUS_STOP {
          rawBaseExpenses += UPKEEP[TILE.BUS_STOP]
          busStops += 1
        }
        if un != 0 {
          rawBaseExpenses += UPKEEP[un]
          if un == TILE.SUBWAY_STATION { subwayStations += 1 }
        }

        // Horizontal 2-cell road dilation.
        let x0 = x < 2 ? 0 : x - 2
        let x1 = x + 2 >= kGridN ? kGridN - 1 : x + 2
        var hit: UInt8 = 0
        for k in x0...x1 {
          if isRoadType(Int(type[row + k])) {
            hit = 1
            break
          }
        }
        _tempRow[idx] = hit
      }
    }

    // Vertical 2-cell road dilation -> access.
    for z in 0..<kGridN {
      let row = z * kGridN
      let z0 = z < 2 ? 0 : z - 2
      let z1 = z + 2 >= kGridN ? kGridN - 1 : z + 2
      for x in 0..<kGridN {
        var hit: UInt8 = 0
        for k in z0...z1 {
          if _tempRow[k * kGridN + x] != 0 {
            hit = 1
            break
          }
        }
        access[row + x] = hit
      }
    }

    buildSatPrefix(&_satPark)
    buildSatPrefix(&_satSchool)
    buildSatPrefix(&_satTransit)
    buildSatPrefix(&_satInd)

    // 1. Road Tarjan SCC (ground road graph with one-way edge semantics).
    fillInt32(&_sccIndex, -1)
    fillInt32(&_sccId, -1)
    fillUInt8(&_sccOnStack, 0)

    var timer: Int32 = 0
    var sccCount: Int32 = 0
    var sp = 0

    for start in 0..<kGridLen {
      if !isRoadType(Int(type[start])) || _sccIndex[start] != -1 { continue }

      var callLen = 0
      _sccIndex[start] = timer
      _sccLow[start] = timer
      timer += 1
      _sccStack[sp] = Int32(start)
      sp += 1
      _sccOnStack[start] = 1
      _callNode[callLen] = Int32(start)
      _callEdge[callLen] = 0
      callLen += 1

      while callLen > 0 {
        let top = callLen - 1
        let u = Int(_callNode[top])
        let d = Int(_callEdge[top])

        if d < 4 {
          _callEdge[top] = Int8(d + 1)
          if Int(type[u]) == TILE.ONE_WAY && Int(dir[u]) != d { continue }
          let ux = u % kGridN
          let uz = u / kGridN
          let vx = ux + kDX[d]
          let vz = uz + kDZ[d]
          if vx < 0 || vx >= kGridN || vz < 0 || vz >= kGridN { continue }
          let v = vz * kGridN + vx
          let vt = Int(type[v])
          if !isRoadType(vt) { continue }
          if vt == TILE.ONE_WAY && Int(dir[v]) == ((d + 2) & 3) { continue }

          if _sccIndex[v] == -1 {
            _sccIndex[v] = timer
            _sccLow[v] = timer
            timer += 1
            _sccStack[sp] = Int32(v)
            sp += 1
            _sccOnStack[v] = 1
            _callNode[callLen] = Int32(v)
            _callEdge[callLen] = 0
            callLen += 1
          } else if _sccOnStack[v] != 0 {
            if _sccIndex[v] < _sccLow[u] { _sccLow[u] = _sccIndex[v] }
          }
        } else {
          callLen -= 1
          if callLen > 0 {
            let parent = Int(_callNode[callLen - 1])
            if _sccLow[u] < _sccLow[parent] { _sccLow[parent] = _sccLow[u] }
          }
          if _sccLow[u] == _sccIndex[u] {
            while true {
              sp -= 1
              let w = Int(_sccStack[sp])
              _sccOnStack[w] = 0
              _sccId[w] = sccCount
              if w == u { break }
            }
            sccCount += 1
          }
        }
      }
    }

    // Count bus stops per SCC and check one-way in/out degree.
    let sccTotal = Int(sccCount)
    var sccBusCounts = [Int32](repeating: 0, count: sccTotal)
    var sccSize = [Int32](repeating: 0, count: sccTotal)
    for i in 0..<kGridLen {
      let t = Int(type[i])
      if !isRoadType(t) { continue }
      let cid = Int(_sccId[i])
      if cid >= 0 {
        sccSize[cid] += 1
        if Int(bus[i]) == TILE.BUS_STOP {
          sccBusCounts[cid] += 1
        }
      }
    }

    for i in 0..<kGridLen {
      let t = Int(type[i])
      if !isRoadType(t) { continue }

      if t == TILE.ONE_WAY {
        let x = i % kGridN
        let z = i / kGridN
        let d = Int(dir[i])
        let opp = (d + 2) & 3
        // Outgoing check along d.
        var hasOut = false
        let ox = x + kDX[d]
        let oz = z + kDZ[d]
        if ox >= 0 && ox < kGridN && oz >= 0 && oz < kGridN {
          let ov = oz * kGridN + ox
          let ovt = Int(type[ov])
          if isRoadType(ovt) && (ovt != TILE.ONE_WAY || Int(dir[ov]) != opp) {
            hasOut = true
          }
        }
        // Incoming check from any neighbor k != d (not facing away).
        var hasIn = false
        for k in 0..<4 {
          if k == d { continue }
          let ix = x + kDX[k]
          let iz = z + kDZ[k]
          if ix < 0 || ix >= kGridN || iz < 0 || iz >= kGridN { continue }
          let iv = iz * kGridN + ix
          let ivt = Int(type[iv])
          if !isRoadType(ivt) { continue }
          let intoDir = (k + 2) & 3
          if ivt != TILE.ONE_WAY || Int(dir[iv]) == intoDir {
            hasIn = true
            break
          }
        }
        let cid = Int(_sccId[i])
        if !hasIn || !hasOut || (cid >= 0 && sccSize[cid] <= 1) {
          badOneWay += 1
          roadCapacity += ROAD_CAP[t] * 0.4
        } else {
          roadCapacity += ROAD_CAP[t]
        }
      } else {
        roadCapacity += ROAD_CAP[t]
      }
    }

    var activeStopList: [ActiveStop] = []
    var compMeta: [CompMeta] = []
    var sccToCompIdx = [Int32](repeating: -1, count: sccTotal)
    var activeStops = 0

    for i in 0..<kGridLen {
      if Int(bus[i]) == TILE.BUS_STOP && isRoadType(Int(type[i])) {
        let cid = Int(_sccId[i])
        if cid >= 0 && sccBusCounts[cid] >= 2 {
          var cIdx = Int(sccToCompIdx[cid])
          if cIdx == -1 {
            cIdx = compMeta.count
            sccToCompIdx[cid] = Int32(cIdx)
            compMeta.append(CompMeta(kind: TILE.BUS_STOP, stopCount: Int(sccBusCounts[cid])))
          }
          activeStopList.append(ActiveStop(idx: i, kind: TILE.BUS_STOP, compIdx: cIdx))
          let x = i % kGridN
          let z = i / kGridN
          _satBus[(z + 1) * kSatStride + (x + 1)] = 1
          activeStops += 1
        }
      }
    }

    activeStops += Railway.collectRailService(
      self,
      &compMeta,
      &activeStopList,
      &_satTrain,
      &_satSubway
    )

    buildSatPrefix(&_satBus)
    buildSatPrefix(&_satTrain)
    buildSatPrefix(&_satSubway)

    // 4. Directional commute reachability (round-trip to job-adjacent roads).
    fillUInt8(&_reachMask, 0)
    fillUInt8(&_tempRow, 0)

    for z in 0..<kGridN {
      let row = z * kGridN
      for x in 0..<kGridN {
        let x0 = x < 2 ? 0 : x - 2
        let x1 = x + 2 >= kGridN ? kGridN - 1 : x + 2
        var hasJob: UInt8 = 0
        for k in x0...x1 {
          let t = Int(type[row + k])
          if level[row + k] > 0
            && (isShop(t) || isFactory(t) || t == 23 || t == 24 || t == 25 || t == 28 || t >= 38)
          {
            hasJob = 1
            break
          }
        }
        _tempRow[row + x] = hasJob
      }
    }

    var qHead = 0
    var qTail = 0
    for z in 0..<kGridN {
      let row = z * kGridN
      let z0 = z < 2 ? 0 : z - 2
      let z1 = z + 2 >= kGridN ? kGridN - 1 : z + 2
      for x in 0..<kGridN {
        let idx = row + x
        if !isRoadType(Int(type[idx])) && Int(over[idx]) != TILE.ELEVATED_FREEWAY { continue }
        var jobNear = false
        for k in z0...z1 {
          if _tempRow[k * kGridN + x] != 0 {
            jobNear = true
            break
          }
        }
        if jobNear {
          _reachMask[idx] = 3
          _queue[qTail] = Int32(idx)
          qTail += 1
        }
      }
    }

    // Backward BFS (find all drivable cells that can drive TO a job).
    let backTailStart = qTail
    while qHead < qTail {
      let v = Int(_queue[qHead])
      qHead += 1
      let vx = v % kGridN
      let vz = v / kGridN
      let vt = Int(type[v])
      let vRoad = isRoadType(vt)
      let vElev = Int(over[v]) == TILE.ELEVATED_FREEWAY

      for d in 0..<4 {
        let opp = (d + 2) & 3
        let ux = vx + kDX[opp]
        let uz = vz + kDZ[opp]
        if ux < 0 || ux >= kGridN || uz < 0 || uz >= kGridN { continue }
        let u = uz * kGridN + ux
        if (_reachMask[u] & 1) != 0 { continue }

        let ut = Int(type[u])
        let uRoad = isRoadType(ut)
        let uElev = Int(over[u]) == TILE.ELEVATED_FREEWAY
        if !uRoad && !uElev { continue }

        var canEdge = false
        if uElev && vElev {
          canEdge = true
        } else if uRoad && vRoad {
          if (ut != TILE.ONE_WAY || Int(dir[u]) == d)
            && (vt != TILE.ONE_WAY || Int(dir[v]) != opp)
          {
            canEdge = true
          }
        } else if uElev && (vt == TILE.FREEWAY || vt == TILE.MEGA_HIGHWAY) {
          canEdge = RoadTopology.freewayLink(self, u)?.target == v
        } else if vElev && (ut == TILE.FREEWAY || ut == TILE.MEGA_HIGHWAY) {
          canEdge = RoadTopology.freewayLink(self, v)?.target == u
        }

        if canEdge {
          _reachMask[u] |= 1
          _queue[qTail] = Int32(u)
          qTail += 1
        }
      }
    }

    // Forward BFS from job-adjacent roads (find all drivable cells reachable FROM jobs).
    qHead = 0
    qTail = backTailStart
    while qHead < qTail {
      let u = Int(_queue[qHead])
      qHead += 1
      let ux = u % kGridN
      let uz = u / kGridN
      let ut = Int(type[u])
      let uRoad = isRoadType(ut)
      let uElev = Int(over[u]) == TILE.ELEVATED_FREEWAY

      for d in 0..<4 {
        let vx = ux + kDX[d]
        let vz = uz + kDZ[d]
        if vx < 0 || vx >= kGridN || vz < 0 || vz >= kGridN { continue }
        let v = vz * kGridN + vx
        if (_reachMask[v] & 2) != 0 { continue }

        let vt = Int(type[v])
        let vRoad = isRoadType(vt)
        let vElev = Int(over[v]) == TILE.ELEVATED_FREEWAY
        if !vRoad && !vElev { continue }

        let opp = (d + 2) & 3
        var canEdge = false
        if uElev && vElev {
          canEdge = true
        } else if uRoad && vRoad {
          if (ut != TILE.ONE_WAY || Int(dir[u]) == d)
            && (vt != TILE.ONE_WAY || Int(dir[v]) != opp)
          {
            canEdge = true
          }
        } else if uElev && (vt == TILE.FREEWAY || vt == TILE.MEGA_HIGHWAY) {
          canEdge = RoadTopology.freewayLink(self, u)?.target == v
        } else if vElev && (ut == TILE.FREEWAY || ut == TILE.MEGA_HIGHWAY) {
          canEdge = RoadTopology.freewayLink(self, v)?.target == u
        }

        if canEdge {
          _reachMask[v] |= 2
          _queue[qTail] = Int32(v)
          qTail += 1
        }
      }
    }

    // Mark road cells with round-trip job commute (both bits 1 & 2), then dilate 2 cells.
    for i in 0..<kGridLen {
      _routableRoad[i] = (_reachMask[i] & 3) == 3 ? 1 : 0
    }
    for z in 0..<kGridN {
      let row = z * kGridN
      for x in 0..<kGridN {
        let x0 = x < 2 ? 0 : x - 2
        let x1 = x + 2 >= kGridN ? kGridN - 1 : x + 2
        var hit: UInt8 = 0
        for k in x0...x1 {
          if _routableRoad[row + k] != 0 {
            hit = 1
            break
          }
        }
        _tempRow[row + x] = hit
      }
    }
    for z in 0..<kGridN {
      let row = z * kGridN
      let z0 = z < 2 ? 0 : z - 2
      let z1 = z + 2 >= kGridN ? kGridN - 1 : z + 2
      for x in 0..<kGridN {
        var hit: UInt8 = 0
        for k in z0...z1 {
          if _tempRow[k * kGridN + x] != 0 {
            hit = 1
            break
          }
        }
        _routableRes[row + x] = hit
      }
    }

    // 5. Tally zone coverage counts (topology-dependent only).
    var resTiles = 0
    var resWithAccess = 0
    var resNearPark = 0
    var resNearSchool = 0
    var resNearTransit = 0
    var resNearBus = 0
    var resNearTrain = 0
    var resNearSubway = 0
    var resNearInd = 0
    var resRoutable = 0
    var comTiles = 0
    var comNearTransit = 0
    var indTiles = 0

    for z in 0..<kGridN {
      let row = z * kGridN
      for x in 0..<kGridN {
        let idx = row + x
        let t = Int(type[idx])
        if level[idx] == 0 { continue }
        if isHome(t) {
          resTiles += 1
          if access[idx] != 0 { resWithAccess += 1 }
          if queryBox(_satPark, x, z, 6) > 0 { resNearPark += 1 }
          if queryBox(_satSchool, x, z, 12) > 0 { resNearSchool += 1 }
          if queryBox(_satTransit, x, z, 10) > 0 { resNearTransit += 1 }
          let hasBus = queryBox(_satBus, x, z, 5) > 0
          let hasTrain = queryBox(_satTrain, x, z, 9) > 0
          let hasSub = queryBox(_satSubway, x, z, 8) > 0
          if hasBus { resNearBus += 1 }
          if hasTrain { resNearTrain += 1 }
          if hasSub { resNearSubway += 1 }
          if queryBox(_satInd, x, z, 4) > 0 { resNearInd += 1 }
          if _routableRes[idx] != 0 || hasTrain || hasSub { resRoutable += 1 }
        }
        if isShop(t) {
          comTiles += 1
          if queryBox(_satTransit, x, z, 10) > 0
            || queryBox(_satBus, x, z, 5) > 0
            || queryBox(_satTrain, x, z, 9) > 0
            || queryBox(_satSubway, x, z, 8) > 0
          {
            comNearTransit += 1
          }
        }
        if isFactory(t) {
          indTiles += 1
        }
      }
    }

    _activeStopList = activeStopList
    _compMeta = compMeta
    if _compPop.count < compMeta.count {
      _compPop = [Double](repeating: 0, count: compMeta.count * 2)
      _compJobs = [Double](repeating: 0, count: compMeta.count * 2)
    }

    // Compute pressurized underground water pipe network (BFS from towers & pumps)
    // and mark every tile within PIPE_RADIUS of a source or pressurized pipe.
    // In Zoneborough 1.0 (!ZoneboroughRules.advanced), any water source automatically
    // covers the entire city without requiring pipes (preserving legacy pipe data).
    fillUInt8(&pipeWet, 0)
    fillUInt8(&watered, 0)
    if waterTowers > 0 || waterPumps > 0 {
      if !ZoneboroughRules.advanced {
        fillUInt8(&watered, 1)
      } else {
        var head = 0
        var tail = 0
        func markHydrated(_ cx: Int, _ cz: Int) {
          let z0 = max(0, cz - PIPE_RADIUS)
          let z1 = min(kGridN - 1, cz + PIPE_RADIUS)
          let x0 = max(0, cx - PIPE_RADIUS)
          let x1 = min(kGridN - 1, cx + PIPE_RADIUS)
          for wz in z0...z1 {
            let r = wz * kGridN
            for wx in x0...x1 {
              watered[r + wx] = 1
            }
          }
        }
        func tryPushPipe(_ ni: Int) {
          if pipe[ni] != 0 && pipeWet[ni] == 0 {
            pipeWet[ni] = 1
            _queue[tail] = Int32(ni)
            tail += 1
          }
        }
        for i in 0..<kGridLen {
          let st = Int(type[i])
          if st != TILE.WATER && st != TILE.WATER_PUMP { continue }
          let sx = i % kGridN
          let sz = i / kGridN
          markHydrated(sx, sz)
          tryPushPipe(i)
          if sx > 0 { tryPushPipe(i - 1) }
          if sx + 1 < kGridN { tryPushPipe(i + 1) }
          if sz > 0 { tryPushPipe(i - kGridN) }
          if sz + 1 < kGridN { tryPushPipe(i + kGridN) }
        }
        while head < tail {
          let cur = Int(_queue[head])
          head += 1
          let px = cur % kGridN
          let pz = cur / kGridN
          markHydrated(px, pz)
          if px > 0 { tryPushPipe(cur - 1) }
          if px + 1 < kGridN { tryPushPipe(cur + 1) }
          if pz > 0 { tryPushPipe(cur - kGridN) }
          if pz + 1 < kGridN { tryPushPipe(cur + kGridN) }
        }
      }
    }

    _trafficGraph = TrafficSim.createTrafficNetwork(self, ROAD_CAP)
    _cachedCounts = CachedCounts(
      facilities: facilities,
      fastTrack: fastTrack,
      civicCount: civicCount,
      extraPower: extraPower,
      elevatedRails: elevatedRails,
      roads: roads,
      bridges: bridges,
      parks: parks,
      turbines: turbines,
      coalPlants: coalPlants,
      nuclearPlants: nuclearPlants,
      overpasses: overpasses,
      waterTowers: waterTowers,
      waterPumps: waterPumps,
      pipes: pipes,
      borderRoads: borderRoads,
      schools: schools,
      transit: transit,
      busStops: busStops,
      trainStations: trainStations,
      subwayStations: subwayStations,
      activeStops: activeStops,
      roadCapacity: jsRound(roadCapacity),
      rawBaseExpenses: rawBaseExpenses,
      badOneWay: badOneWay,
      oneWayCount: oneWayCount,
      resTiles: resTiles,
      resWithAccess: resWithAccess,
      resNearPark: resNearPark,
      resNearSchool: resNearSchool,
      resNearTransit: resNearTransit,
      resNearBus: resNearBus,
      resNearTrain: resNearTrain,
      resNearSubway: resNearSubway,
      resNearInd: resNearInd,
      resRoutable: resRoutable,
      comTiles: comTiles,
      comNearTransit: comNearTransit,
      indTiles: indTiles
    )
  }

  private func _recompute() {
    _computeTopology()

    let c = _cachedCounts
    fillInt32(&_satPop, 0)
    fillInt32(&_satJobs, 0)

    var pop = 0
    var cJobs = 0
    var iJobs = 0
    let facilityBaseJobs = [600, 1450, c.facilities.seaports != 0 ? 430 : 260, 30, 65, 270]

    for z in 0..<kGridN {
      let row = z * kGridN
      let sRow = (z + 1) * kSatStride + 1
      for x in 0..<kGridN {
        let idx = row + x
        let t = Int(type[idx])
        if t == 0 { continue }

        let lv = clamp(Int(level[idx]), 0, 5)
        if isHome(t), let table = housing[t] {
          let cap = table[lv]
          pop += cap
          _satPop[sRow + x] = Int32(cap)
        }
        if isShop(t) || isFactory(t) {
          let lotJobs = employment[t]?[lv] ?? 0
          if isShop(t) {
            cJobs += lotJobs
          } else {
            iJobs += lotJobs
          }
          _satJobs[sRow + x] = Int32(lotJobs)
        } else if t >= 38 && Sites.isAnchor(Int(site[idx])) {
          let lotJobs = TOOLS[t].jobs ?? 0
          cJobs += lotJobs
          _satJobs[sRow + x] = Int32(lotJobs)
        } else if t >= 23 && t <= 28 && Sites.isAnchor(Int(site[idx])) {
          let base = facilityBaseJobs[t - 23]
          let size = Sites.siteSize(Int(site[idx]))
          let baseSize = Sites.sizesFor(t)[0]
          let lotJobs = jsRound(Double(base * size) / Double(baseSize))
          if t == 23 || t == 25 {
            iJobs += lotJobs
          } else {
            cJobs += lotJobs
          }
          _satJobs[sRow + x] = Int32(lotJobs)
        }
      }
    }

    buildSatPrefix(&_satPop)
    buildSatPrefix(&_satJobs)

    let trafficGraph: TrafficNetwork
    if let existing = _trafficGraph {
      trafficGraph = existing
    } else {
      let created = TrafficSim.createTrafficNetwork(self, ROAD_CAP)
      _trafficGraph = created
      trafficGraph = created
    }

    let model = _commuteModel ?? trafficGraph.commute
    _commuteModel = model
    let commuteSummary = CommuteSim.evaluateCommuteService(
      model,
      self,
      trafficGraph.addresses,
      _compMeta,
      _routableRes
    )
    let riders = commuteSummary.riders

    let jobs = cJobs + iJobs
    let power =
      c.extraPower
      + c.turbines * POWER_PER_TURBINE
      + c.coalPlants * POWER_PER_COAL
      + c.nuclearPlants * POWER_PER_NUCLEAR
    let waterCap = c.waterTowers * WATER_PER_TOWER + c.waterPumps * WATER_PER_PUMP

    if pop > peak {
      peak = pop
    }

    let trafficSummary = TrafficSim.assignTraffic(self, trafficGraph)
    let trafficScore = trafficSummary.traffic
    let unroutableRatio =
      (c.resTiles > 0 && jobs > 0)
      ? 1.0 - Double(commuteSummary.effResRoutable) / Double(c.resTiles)
      : 0.0

    let regional: RegionalSummary
    if ZoneboroughRules.advanced {
      var railStopCount = 0
      for stop in _activeStopList where stop.kind == 18 || stop.kind == 20 {
        railStopCount += 1
      }
      regional = Intercity.intercity(
        CityCensus(
          pop: pop,
          jobs: jobs,
          iJobs: iJobs,
          cJobs: cJobs,
          roads: c.roads,
          traffic: trafficScore,
          rail: railStopCount
        ),
        neighbors
      )
    } else {
      regional = .empty
    }

    let taxRate = Double(_tax)
    let borderTrade =
      (ZoneboroughRules.advanced && c.borderRoads > 0)
      ? min(8, c.borderRoads) * jsRound(35.0 + min(400.0, Double(pop + jobs) * 0.012))
      : 0
    let income =
      regional.revenue
      + borderTrade
      + jsRound(Double(pop) * (taxRate / 100.0) * 0.9 + Double(jobs) * (taxRate / 100.0) * 1.2)
    let conditions = Municipal.assessCity(self, UPKEEP)
    let debtPayment = bondMonths != 0 ? Municipal.bond.payment : 0
    let expenses =
      jsRound(c.rawBaseExpenses + conditions.adjustment) + debtPayment + regional.upkeep
    let net = income - expenses

    // Happiness (0..100%).
    var happy = 66.0 + Double(conditions.wellbeing)
    happy += (9.0 - taxRate) * 2.2

    let popD = Double(pop)
    let jobsD = Double(jobs)
    if pop == 0 {
      happy += 10.0
    } else {
      if power >= pop {
        happy += Double(power) >= popD * 1.15 ? 6.0 : 4.0
      } else {
        happy -= 35.0 * (1.0 - Double(power) / popD)
      }

      if waterCap >= pop {
        happy += Double(waterCap) >= popD * 1.15 ? 6.0 : 4.0
      } else {
        happy -= 35.0 * (1.0 - Double(waterCap) / popD)
      }

      let workers = popD * 0.58
      if jobsD >= workers * 0.9 {
        happy += 4.0
      } else {
        happy -= 18.0 * (1.0 - jobsD / max(1.0, workers * 0.9))
      }

      if c.resTiles > 0 {
        let resD = Double(c.resTiles)
        let accessCov = Double(c.resWithAccess) / resD
        let parkCov = Double(c.resNearPark) / resD
        let schoolCov = Double(c.resNearSchool) / resD
        let hubCov = Double(c.resNearTransit) / resD
        let busCov = commuteSummary.effResBusSum / resD
        let trainCov = commuteSummary.effResTrainSum / resD
        let subCov = commuteSummary.effResSubSum / resD
        let networkCov = min(1.0, busCov * 0.65 + trainCov * 0.85 + subCov * 1.0)
        let smogCov = Double(c.resNearInd) / resD

        happy -= (1.0 - accessCov) * 20.0
        happy -= unroutableRatio * 12.0
        happy += parkCov * 10.0
        happy += schoolCov * 8.0

        let crowding = clamp(popD / 150_000.0, 0.0, 1.0) * 10.0
        happy -= crowding
        happy += min(1.0, hubCov + networkCov * 0.7) * (6.0 + crowding)

        // Parks mitigate industrial smog.
        happy -= max(0.0, smogCov * 10.0 - parkCov * 4.0)
      }

      if trafficScore <= 20 {
        happy += 2.0
      } else if trafficScore > 35 {
        happy -= (Double(trafficScore - 35) / 65.0) * 16.0
      }
    }

    happy += Double(
      min(5, c.civicCount)
        + min(4, c.facilities.beaches)
        + min(5, c.facilities.highSchools * 2 + c.facilities.universities * 3)
    )
    let happyInt = jsRound(clamp(happy, 0.0, 100.0))

    // RCI Demand (0..100).
    let workers = popD * 0.58
    let jobBalance = (jobsD - workers) / max(200.0, popD * 0.25)
    let resTransitBonus: Double
    if c.resTiles > 0 {
      resTransitBonus = min(
        8.0,
        (commuteSummary.effResBusSum * 3.0
          + commuteSummary.effResTrainSum * 5.0
          + commuteSummary.effResSubSum * 6.0) / Double(c.resTiles)
      )
    } else {
      resTransitBonus = 0.0
    }
    var demandR =
      55.0
      + jobBalance * 35.0
      + Double(happyInt - 68) * 0.45
      + resTransitBonus
      + (9.0 - taxRate) * 2.4
      - Double(max(0, trafficScore - 60)) * 0.12
    if pop > 0 && (power < pop || waterCap < pop) {
      demandR -= 35.0
    }

    let targetC = popD * 0.38
    let cBalance = (targetC - Double(cJobs)) / max(150.0, targetC * 0.3)
    let comTransitBonus =
      c.comTiles > 0 ? (commuteSummary.effComTransitSum / Double(c.comTiles)) * 10.0 : 0.0
    let demandC =
      52.0
      + Double(min(15, c.facilities.airports * 5 + c.facilities.universities * 3))
      + cBalance * 35.0
      + comTransitBonus
      + (9.0 - taxRate) * 2.0

    let targetI = popD * 0.22 + Double(cJobs) * 0.12
    let iBalance = (targetI - Double(iJobs)) / max(150.0, targetI * 0.3)
    let indTransitBonus =
      c.indTiles > 0 ? (commuteSummary.effIndTransitSum / Double(c.indTiles)) * 5.0 : 0.0
    let demandI = 52.0 + iBalance * 35.0 + indTransitBonus + (9.0 - taxRate) * 2.2

    let demand: [Double] = [
      Double(
        jsRound(
          clamp(
            demandR + min(12.0, Double(regional.outbound * 100) / Double(max(1, pop))),
            0.0,
            100.0
          )
        )
      ),
      Double(
        jsRound(
          clamp(
            demandC + min(14.0, Double(regional.inbound * 100) / Double(max(1, jobs))),
            0.0,
            100.0
          )
        )
      ),
      Double(
        jsRound(
          clamp(
            demandI + min(12.0, Double(regional.freight * 100) / Double(max(1, iJobs))),
            0.0,
            100.0
          )
        )
      ),
    ]

    stats = CityStats(
      conditions: conditions,
      regional: regional,
      debtPayment: debtPayment,
      pop: pop,
      jobs: jobs,
      happy: happyInt,
      net: net,
      income: income,
      expenses: expenses,
      demand: demand,
      power: power,
      water: waterCap,
      cJobs: cJobs,
      iJobs: iJobs,
      roads: c.roads,
      bridges: c.bridges,
      parks: c.parks,
      turbines: c.turbines,
      seaports: c.facilities.seaports,
      airports: c.facilities.airports,
      shippingYards: c.facilities.shippingYards,
      beaches: c.facilities.beaches,
      highSchools: c.facilities.highSchools,
      universities: c.facilities.universities,
      fastTrack: c.fastTrack,
      civicCount: c.civicCount,
      elevatedRails: c.elevatedRails,
      coalPlants: c.coalPlants,
      nuclearPlants: c.nuclearPlants,
      overpasses: c.overpasses,
      waterTowers: c.waterTowers,
      waterPumps: c.waterPumps,
      pipes: c.pipes,
      borderRoads: c.borderRoads,
      schools: c.schools,
      transit: c.transit,
      traffic: trafficScore,
      peakTrips: trafficSummary.peakTrips,
      hotspots: trafficSummary.hotspots,
      worst: trafficSummary.worst,
      riders: riders,
      railCommuters: trafficSummary.railCommuters,
      busStops: c.busStops,
      trainStations: c.trainStations,
      subwayStations: c.subwayStations,
      activeStops: c.activeStops,
      roadCapacity: c.roadCapacity
    )
  }

  func refresh() {
    let newHash = Int(gridSignature(self, false))
    if newHash != _gridHash {
      _gridHash = newHash
      revision += 1
    }
    _recompute()
  }

  // MARK: Quoting and Building

  private func _quoteDetailed(
    _ rawTool: Int,
    _ indices: [Int]?,
    _ requestedSize: Int?,
    _ bridgeStyle: Int = 0
  ) -> DetailedQuoteResult {
    if rawTool < 0 || rawTool >= TOOLS.count {
      return DetailedQuoteResult(cost: 0, tiles: [], dirs: [], error: "Unknown tool")
    }
    if bridgeStyle < 0 || bridgeStyle >= BridgeStyles.names.count {
      return DetailedQuoteResult(cost: 0, tiles: [], dirs: [], error: "Invalid bridge style")
    }
    let size = requestedSize ?? Sites.sizesFor(rawTool)[0]
    let spec = TOOLS[rawTool]
    if !ZoneboroughRules.advanced && (rawTool == TILE.WATER_PIPE || rawTool == TILE.MAGLEV) {
      return DetailedQuoteResult(
        cost: 0,
        tiles: [],
        dirs: [],
        error: "\(spec.name) isn’t available"
      )
    }
    let railTier = rawTool == TILE.HIGH_SPEED ? 1 : 0
    let railBridgeCost = railTier == 1 ? 170 : RAIL_BRIDGE_COST
    let tool = railTier > 0 ? TILE.RAIL : rawTool
    if peak < spec.unlock {
      return DetailedQuoteResult(
        cost: 0,
        tiles: [],
        dirs: [],
        error: "Opens at \(formatDecimal(spec.unlock)) residents"
      )
    }

    var input = indices ?? []

    if size != 1 || Sites.sizesFor(tool)[0] > 1 || (tool >= 21 && tool <= 28) {
      return Sites.siteQuote(self, spec, input.first ?? -1, size)
    }

    var hasSiteInput = false
    if tool == TILE.CLEAR {
      for idx in input {
        if site.safe(idx) != 0 {
          hasSiteInput = true
          break
        }
      }
    }
    if hasSiteInput {
      var allSet = Set<Int>()
      var expanded: [Int] = []
      for i in input {
        if i >= 0 && i < kGridLen {
          for j in Sites.wholeSite(self, i) where !allSet.contains(j) {
            allSet.insert(j)
            expanded.append(j)
          }
        }
      }
      input = expanded
    }

    // Precompute drag directions for one-way road from ordered input.
    var dragDirs: [Int]?
    if tool == TILE.ONE_WAY {
      var computed = [Int](repeating: 0, count: input.count)
      var lastDir = 0
      for k in 0..<input.count {
        let curIdx = input[k]
        if curIdx < 0 || curIdx >= kGridLen {
          computed[k] = lastDir
          continue
        }
        var nextIdx = -1
        for m in (k + 1)..<input.count {
          let cand = input[m]
          if cand >= 0 && cand < kGridLen && cand != curIdx {
            nextIdx = cand
            break
          }
        }
        if nextIdx != -1 {
          let dx = (nextIdx % kGridN) - (curIdx % kGridN)
          let dz = (nextIdx / kGridN) - (curIdx / kGridN)
          lastDir = abs(dx) >= abs(dz) ? (dx >= 0 ? 0 : 2) : (dz >= 0 ? 1 : 3)
        }
        computed[k] = lastDir
      }
      dragDirs = computed
    }

    var seen = Set<Int>()
    var tiles: [Int] = []
    var dirs: [Int] = []
    var spans: [Int: Int] = [:]
    var clearedSet = Set<Int>()
    var clearedList: [Int] = []
    var restyleSurface = Set<Int>()
    var restyleUpper = Set<Int>()
    var cost = 0
    var sawWater = false
    var sawRugged = false
    var sawOccupied = false
    var sawEmptyDemolish = false
    var sawNeedRoad = false
    var sawNeedWater = false
    var sawNeedShore = false

    for k in 0..<input.count {
      let idx = input[k]
      if idx < 0 || idx >= kGridLen { continue }
      if seen.contains(idx) { continue }
      seen.insert(idx)

      let x = idx % kGridN
      let z = idx / kGridN
      let cur = Int(type[idx])
      let isWater = terrain.water(x, z)
      let isRugged = terrain.rugged(x, z)
      let vacant = isZone(cur) && level[idx] == 0
      let via = Int(viaduct[idx])
      let ov = Int(over[idx])
      let bs = Int(bus[idx])
      let un = Int(under[idx])
      let cross = Int(crossing[idx])

      if tool == TILE.CLEAR {
        if via != 0
          || ov != 0
          || bs != 0
          || un != 0
          || cur != TILE.CLEAR
          || (ZoneboroughRules.advanced && pipe[idx] != 0)
        {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawEmptyDemolish = true
        }
      } else if tool == TILE.WATER_PIPE {
        if pipe[idx] == 0 {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.SUBWAY_TUNNEL {
        if un == 0 {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if isRugged {
        sawRugged = true
      } else if tool == TILE.ELEVATED_RAIL || tool == TILE.MAGLEV {
        let isMaglev = tool == TILE.MAGLEV
        let canUpgradeToMaglev = isMaglev && via == TILE.ELEVATED_RAIL
        if (via == 0 || canUpgradeToMaglev)
          && ov == 0
          && cross == 0
          && site[idx] == 0
          && (cur == 0 || isRoadType(cur) || cur == 17 || vacant)
        {
          tiles.append(idx)
          dirs.append(0)
          cost += (isMaglev && isWater) ? 260 : spec.cost
        } else if via == tool
          && isWater
          && bridgeStyle > 0
          && Int(upperBridgeStyle[idx]) != bridgeStyle
        {
          restyleUpper.insert(idx)
          tiles.append(idx)
          dirs.append(0)
        } else {
          sawOccupied = true
        }
      } else if via != 0 && tool == TILE.TRAIN_STATION {
        if isWater {
          sawWater = true
        } else if (via == 46 || via == 62) && railRamps[idx] == 0 {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if via != 0
        && !isRoadType(tool)
        && tool != TILE.RAIL
        && tool != TILE.BUS_STOP
        && tool != TILE.SUBWAY_STATION
      {
        sawOccupied = true
      } else if tool == TILE.PORTAL {
        if isWater {
          sawWater = true
        } else if (cur == 0 || cur == TILE.RAIL)
          && ov == 0
          && (un == 0 || un == TILE.SUBWAY_TUNNEL)
        {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.RAIL
        && (cur == TILE.RAIL || cur == TILE.TRAIN_STATION || cross != 0)
      {
        // Extending slower tracks from an express/maglev line must not downgrade it.
        if railTier > Int(fast[idx]) {
          tiles.append(idx)
          dirs.append(0)
          cost += isWater ? railBridgeCost : spec.cost
        } else if cur != TILE.TRAIN_STATION
          && isWater
          && bridgeStyle > 0
          && Int(self.bridgeStyle[idx]) != bridgeStyle
          && railTier == Int(fast[idx])
        {
          restyleSurface.insert(idx)
          tiles.append(idx)
          dirs.append(0)
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.SUBWAY_STATION {
        if isWater {
          sawWater = true
        } else if portals[idx] == 0 && (un == 0 || un == TILE.SUBWAY_TUNNEL) {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if (tool == TILE.RAIL && isRoadType(cur)) || (isRoadType(tool) && cur == TILE.RAIL) {
        let railDirection = crossingAxis(self, input, k, tool == TILE.RAIL)
        if railDirection == 0
          || ov != 0
          || cross != 0
          || bs != 0
          || via != 0
          || un == 37
        {
          sawOccupied = true
          continue
        }
        spans[idx] = railDirection
        tiles.append(idx)
        dirs.append(dragDirs?[k] ?? 0)
        let baseCost: Int
        if isWater {
          if tool == TILE.RAIL {
            baseCost = railBridgeCost
          } else {
            baseCost = bridgeCostForRoad(tool)
          }
        } else {
          baseCost = spec.cost
        }
        cost += OVERPASS_COST + baseCost
      } else if (isRoadType(tool) || tool == TILE.ELEVATED_FREEWAY)
        && cur != 0
        && !vacant
        && !isRoadType(cur)
        && cur != TILE.RAIL
        && !(tool == TILE.ELEVATED_FREEWAY && (ov != 0 || (cur == TILE.PARK && site[idx] == 0)))
      {
        for tile in Sites.wholeSite(self, idx) where !clearedSet.contains(tile) {
          clearedSet.insert(tile)
          clearedList.append(tile)
        }
        tiles.append(idx)
        dirs.append(dragDirs?[k] ?? 0)
        cost += spec.cost
      } else if tool == TILE.ELEVATED_FREEWAY {
        if ov == TILE.ELEVATED_FREEWAY && cross == 0 && site[idx] == 0 {
          if isWater && bridgeStyle > 0 && Int(upperBridgeStyle[idx]) != bridgeStyle {
            restyleUpper.insert(idx)
            tiles.append(idx)
            dirs.append(0)
          } else {
            sawOccupied = true
          }
        } else if ov != 0 || cross != 0 || site[idx] != 0 {
          sawOccupied = true
        } else if cur == TILE.CLEAR
          || vacant
          || isRoadType(cur)
          || cur == TILE.RAIL
          || cur == TILE.PARK
        {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.BUS_STOP {
        if !isRoadType(cur) {
          sawNeedRoad = true
        } else if bs != 0 || cross != 0 {
          sawOccupied = true
        } else {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        }
      } else if isRoadType(tool) {
        let d = tool == TILE.ONE_WAY ? (dragDirs?[k] ?? 0) : 0
        let canReorientOneWay =
          tool == TILE.ONE_WAY
          && cur == TILE.ONE_WAY
          && input.count >= 2
          && d != Int(dir[idx])
        if cur == TILE.CLEAR
          || vacant
          || (isRoadType(cur) && cur != tool)
          || canReorientOneWay
        {
          tiles.append(idx)
          dirs.append(d)
          cost += isWater ? bridgeCostForRoad(tool) : spec.cost
        } else if cur == tool
          && isWater
          && bridgeStyle > 0
          && Int(self.bridgeStyle[idx]) != bridgeStyle
        {
          restyleSurface.insert(idx)
          tiles.append(idx)
          dirs.append(Int(dir[idx]))
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.TRAIN_STATION {
        if isWater {
          sawWater = true
        } else if ov != 0 || portals[idx] != 0 {
          sawOccupied = true
        } else if cur == TILE.CLEAR || cur == TILE.RAIL {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if isZone(tool) {
        if isWater && !(tool == TILE.RES && isShorelineWater(terrain, x, z)) {
          sawWater = true
        } else if ov != 0 || (cur != TILE.CLEAR && !canRezone(cur, tool)) {
          sawOccupied = true
        } else {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        }
      } else if tool == TILE.RAIL {
        if cur == TILE.CLEAR || vacant {
          tiles.append(idx)
          dirs.append(0)
          cost += isWater ? railBridgeCost : spec.cost
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.PARK || tool == TILE.TREES {
        if isWater {
          sawWater = true
        } else if cur == TILE.CLEAR {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      } else if tool == TILE.WATER_PUMP {
        if isWater {
          sawWater = true
        } else if Sites.shoreDirection(idx, 1, { wx, wz in terrain.water(wx, wz) }) < 0 {
          sawNeedShore = true
        } else if ov != 0 || cur != TILE.CLEAR {
          sawOccupied = true
        } else {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        }
      } else if tool == TILE.PIER {
        if !isWater {
          sawNeedWater = true
        } else if ov != 0 || via != 0 || cur != TILE.CLEAR {
          sawOccupied = true
        } else {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        }
      } else {
        // RES, COM, IND, POWER, WATER, SCHOOL, TRANSIT cannot sit under elevated freeway.
        if isWater {
          sawWater = true
        } else if ov != 0 {
          sawOccupied = true
        } else if cur == TILE.CLEAR {
          tiles.append(idx)
          dirs.append(0)
          cost += spec.cost
        } else {
          sawOccupied = true
        }
      }
    }

    if tiles.isEmpty {
      let error: String
      if sawRugged && !sawOccupied && !sawWater {
        error = "This land is too steep"
      } else if sawWater && !sawOccupied && !sawRugged {
        error = "You can’t build this on water"
      } else if sawNeedRoad && !sawOccupied {
        error = "Place bus stops on a road"
      } else if sawNeedWater && !sawOccupied {
        error = "Build piers on water"
      } else if sawNeedShore && !sawOccupied {
        error = "Build pumps beside water"
      } else if sawOccupied {
        error = "Something is already here"
      } else if sawEmptyDemolish {
        error = "Nothing to bulldoze here"
      } else {
        error = "You can’t build here"
      }
      return DetailedQuoteResult(cost: 0, tiles: [], dirs: [], error: error)
    }

    cost += clearedSet.count * TOOLS[0].cost
    if cost > money {
      return DetailedQuoteResult(
        cost: cost,
        tiles: tiles,
        dirs: dirs,
        cleared: clearedList,
        error: "You need $\(formatDecimal(cost))"
      )
    }

    return DetailedQuoteResult(
      cost: cost,
      tiles: tiles,
      dirs: dirs,
      spans: spans,
      cleared: clearedList,
      restyleSurface: restyleSurface,
      restyleUpper: restyleUpper,
      error: ""
    )
  }

  func quote(
    _ tool: Int,
    _ indices: [Int]? = nil,
    _ size: Int? = nil,
    _ bridgeStyle: Int = 0
  ) -> QuoteResult {
    let res = _quoteDetailed(tool, indices, size, bridgeStyle)
    return QuoteResult(
      cost: res.cost,
      tiles: res.tiles,
      error: res.error,
      cleared: res.cleared ?? []
    )
  }

  func quote(
    _ tool: Int,
    _ index: Int,
    _ size: Int? = nil,
    _ bridgeStyle: Int = 0
  ) -> QuoteResult {
    quote(tool, [index], size, bridgeStyle)
  }

  private func _placeSurface(_ idx: Int, _ tool: Int) {
    type[idx] = UInt8(tool)
    level[idx] = isZone(tool) ? 0 : 1
    buildMonths[idx] = 0
    if isZone(tool) {
      // Stagger neighbors and guarantee a complete month before occupancy,
      // even for land zoned just before the clock rolls over.
      let x = idx % kGridN
      let z = idx / kGridN
      let lowDemand = zoneDemand(tool, stats.demand) < 30.0 ? 1 : 0
      buildMonths[idx] = UInt8(2 + jsMod(x + z + month, 2) + lowDemand)
    }
  }

  func constructionBlocker(_ idx: Int, _ population: Int? = nil) -> String {
    if access.safe(idx) == 0 { return "Needs a road within two tiles" }
    let pop = population ?? stats.pop
    let t = type.safe(idx)
    let residents = housing[t]?[1] ?? 0
    let need = max(1, pop + residents)
    if stats.power < need { return "Needs more power" }
    if stats.water < need { return "Needs more water" }
    if ZoneboroughRules.advanced && stats.pipes > 0 && watered.safe(idx) == 0 {
      return "Needs a water pipe nearby"
    }
    if stats.happy < 38 { return "People need to be happier" }
    return ""
  }

  func zoneStatus(_ idx: Int) -> String {
    let lv = level.safe(idx)
    if lv != 0 { return "Level \(lv) of 5" }
    let blocker = constructionBlocker(idx)
    if !blocker.isEmpty { return blocker }
    let months = buildMonths.safe(idx)
    return months > 1
      ? "Opens in \(months) months"
      : "Opens next month"
  }

  @discardableResult
  func build(
    _ rawTool: Int,
    _ indices: [Int]? = nil,
    _ requestedSize: Int? = nil,
    _ bridgeStyle: Int = 0
  ) -> BuildResult {
    let size = requestedSize ?? Sites.sizesFor(rawTool)[0]
    let res = _quoteDetailed(rawTool, indices, size, bridgeStyle)
    if !res.error.isEmpty {
      return BuildResult(cost: res.cost, tiles: res.tiles, error: res.error)
    }

    let railTier = rawTool == TILE.HIGH_SPEED ? 1 : 0
    let bridgeTool = BridgeStyles.isBridgeTool(rawTool)
    let tool = railTier > 0 ? TILE.RAIL : rawTool
    let clearedList = res.cleared ?? []
    let clearedSet = Set(clearedList)
    let restyleSurface = res.restyleSurface ?? Set<Int>()
    let restyleUpper = res.restyleUpper ?? Set<Int>()
    let styleByte = UInt8(bridgeStyle)

    var affected = res.tiles
    if !clearedSet.isEmpty {
      var inAffected = Set(res.tiles)
      for tile in clearedList where !inAffected.contains(tile) {
        inAffected.insert(tile)
        affected.append(tile)
      }
    }

    var changes: [TileSnapshot] = []
    changes.reserveCapacity(affected.count)
    let tileCount = res.tiles.count

    for i in 0..<affected.count {
      let idx = affected[i]
      let isWater = terrain.water(idx % kGridN, idx / kGridN)
      changes.append(captureTile(self, idx))

      if clearedSet.contains(idx) {
        type[idx] = 0
        level[idx] = 0
        site[idx] = 0
        fast[idx] = 0
        buildMonths[idx] = 0
        self.bridgeStyle[idx] = 0
        if i >= tileCount { continue }
      }
      if restyleUpper.contains(idx) {
        upperBridgeStyle[idx] = styleByte
        continue
      }
      if restyleSurface.contains(idx) {
        self.bridgeStyle[idx] = styleByte
        continue
      }
      if tool == TILE.ELEVATED_RAIL || tool == TILE.MAGLEV {
        if isZone(Int(type[idx])) && level[idx] == 0 {
          type[idx] = 0
          buildMonths[idx] = 0
        }
        viaduct[idx] = UInt8(tool)
        if isWater && bridgeStyle > 0 { upperBridgeStyle[idx] = styleByte }
        continue
      }
      if tool == TILE.TRAIN_STATION && viaduct[idx] != 0 {
        viaduct[idx] = 18
        continue
      }
      if tool == TILE.PORTAL {
        type[idx] = UInt8(TILE.RAIL)
        level[idx] = 1
        under[idx] = UInt8(TILE.PORTAL)
        continue
      }
      if tool == TILE.RAIL {
        fast[idx] = max(fast[idx], UInt8(railTier))
        if isWater && bridgeStyle > 0 { self.bridgeStyle[idx] = styleByte }
        let curT = Int(type[idx])
        if curT == TILE.RAIL || curT == TILE.TRAIN_STATION || crossing[idx] != 0 {
          continue
        }
      }
      if tool == TILE.CLEAR {
        // Clear top layer first (viaduct -> site -> over -> bus -> crossing -> under -> surface).
        if viaduct[idx] != 0 {
          viaduct[idx] = 0
          upperBridgeStyle[idx] = 0
        } else if site[idx] != 0 {
          site[idx] = 0
          level[idx] = 0
          type[idx] = 0
          self.bridgeStyle[idx] = 0
        } else if over[idx] != 0 {
          over[idx] = 0
          upperBridgeStyle[idx] = 0
        } else if bus[idx] != 0 {
          bus[idx] = 0
        } else if crossing[idx] != 0 {
          crossing[idx] = 0
          type[idx] = UInt8(TILE.RAIL)
          dir[idx] = 0
        } else if under[idx] != 0 {
          under[idx] = 0
        } else if type[idx] != 0 {
          type[idx] = 0
          level[idx] = 0
          buildMonths[idx] = 0
          dir[idx] = 0
          fast[idx] = 0
          self.bridgeStyle[idx] = 0
        } else if ZoneboroughRules.advanced {
          pipe[idx] = 0
        }
      } else if let spanAxis = res.spans?[idx] {
        crossing[idx] = UInt8(spanAxis)
        if tool != TILE.RAIL {
          type[idx] = UInt8(tool)
          dir[idx] = UInt8(res.dirs[i])
        }
        if isWater && bridgeStyle > 0 { self.bridgeStyle[idx] = styleByte }
      } else if tool == TILE.ELEVATED_FREEWAY {
        if isZone(Int(type[idx])) && level[idx] == 0 {
          type[idx] = 0
          buildMonths[idx] = 0
        }
        over[idx] = UInt8(TILE.ELEVATED_FREEWAY)
        if isWater && bridgeStyle > 0 { upperBridgeStyle[idx] = styleByte }
      } else if tool == TILE.BUS_STOP {
        bus[idx] = UInt8(TILE.BUS_STOP)
      } else if tool == TILE.WATER_PIPE {
        pipe[idx] = 1
      } else if tool == TILE.SUBWAY_TUNNEL || tool == TILE.SUBWAY_STATION {
        under[idx] = UInt8(tool)
      } else {
        _placeSurface(idx, tool)
        site[idx] = UInt8(Sites.siteCode(size, i))
        dir[idx] = tool == TILE.ONE_WAY ? UInt8(res.dirs[i]) : 0
        if bridgeTool && isWater && bridgeStyle > 0 { self.bridgeStyle[idx] = styleByte }
      }
    }

    money -= res.cost
    pushUndo(UndoEntry(cost: res.cost, changes: changes))

    _gridHash = Int(gridSignature(self, false))
    revision += 1
    _recompute()
    return BuildResult(cost: res.cost, tiles: res.tiles, error: "")
  }

  @discardableResult
  func build(
    _ tool: Int,
    _ index: Int,
    _ size: Int? = nil,
    _ bridgeStyle: Int = 0
  ) -> BuildResult {
    build(tool, [index], size, bridgeStyle)
  }

  // An expansion is one purchase, not a series of possibly partial builds.
  // Recheck every lot and the road connection after the preview, since the
  // city may have changed during planning or while another player was building.
  @discardableResult
  func buildDistrict(_ plan: DistrictBuildPlan) -> BuildResult {
    let failed = BuildResult(
      cost: 0,
      tiles: [],
      error: plan.recovery != nil
        ? "Conditions changed. Preview a new fix."
        : "This site changed. Preview a new district."
    )
    if let recovery = plan.recovery {
      if Capacity.growthNeeds(self)?.issue != recovery
        || plan.priorPower != stats.power
        || plan.priorWater != stats.water
      {
        return failed
      }
    }
    var seen = Set<Int>()
    var tiles: [Int] = []
    var cost = 0
    if !plan.anchors.isEmpty && !plan.anchors.contains(where: { isRoadType(type.safe($0)) }) {
      return failed
    }
    for action in plan.actions {
      let tool = action.tool
      let indices = action.indices
      if !isZone(tool) && tool != 1 && !(tool >= 5 && tool <= 9) {
        return failed
      }
      let defaultSize = Sites.sizesFor(tool)[0]
      let q: QuoteResult
      if defaultSize > 1 {
        guard let first = indices.first else { return failed }
        q = quote(tool, [first], defaultSize)
      } else {
        q = quote(tool, indices)
      }
      if !q.error.isEmpty || q.tiles.count != indices.count {
        return failed
      }
      if defaultSize > 1 {
        for k in 0..<q.tiles.count where indices[k] != q.tiles[k] {
          return failed
        }
      }
      cost += q.cost
      for i in indices {
        if i < 0
          || i >= kGridLen
          || seen.contains(i)
          || type[i] != 0
          || under[i] != 0
          || over[i] != 0
          || bus[i] != 0
          || viaduct[i] != 0
        {
          return failed
        }
        seen.insert(i)
        tiles.append(i)
      }
    }
    if seen.isEmpty || cost != plan.cost { return failed }
    if money - cost < plan.reserve {
      return BuildResult(
        cost: 0,
        tiles: [],
        error: "Not enough funds left after the city reserve."
      )
    }
    let changes = tiles.map { captureTile(self, $0) }
    for action in plan.actions {
      let defaultSize = Sites.sizesFor(action.tool)[0]
      for k in 0..<action.indices.count {
        let i = action.indices[k]
        _placeSurface(i, action.tool)
        if defaultSize > 1 {
          site[i] = UInt8(Sites.siteCode(defaultSize, k))
        }
      }
    }
    money -= cost
    pushUndo(UndoEntry(cost: cost, changes: changes))
    refresh()
    return BuildResult(cost: cost, tiles: tiles, error: "")
  }

  @discardableResult
  func buildDistrict(_ plan: DistrictPlan) -> BuildResult {
    buildDistrict(
      DistrictBuildPlan(
        actions: plan.actions,
        anchors: plan.anchors,
        cost: plan.cost,
        reserve: plan.reserve,
        recovery: plan.recovery,
        priorPower: plan.priorPower,
        priorWater: plan.priorWater
      )
    )
  }

  @discardableResult
  func undo() -> Bool {
    guard let entry = _undoStack.popLast() else { return false }
    for change in entry.changes {
      restoreTile(self, change)
    }
    money += entry.cost
    _gridHash = Int(gridSignature(self, false))
    revision += 1
    _recompute()
    return true
  }

  // MARK: Monthly Simulation Tick

  func tick() {
    lastEarnedMilestones.removeAll(keepingCapacity: true)
    month += 1
    money += stats.net
    if bondMonths > 0 { bondMonths -= 1 }

    let currentStats = stats
    let hasPower = currentStats.power >= currentStats.pop
    let hasWater = currentStats.water >= currentStats.pop
    let canGrowGlobal = hasPower && hasWater && currentStats.happy >= 38
    let severeDecline = currentStats.happy < 28 || (!hasPower && !hasWater)

    let model = _commuteModel
    let hasAnyJobs = currentStats.jobs > 0
    let hasAnyPop = currentStats.pop > 0

    var changed = false
    var openingPop = currentStats.pop

    for z in 0..<kGridN {
      let row = z * kGridN
      for x in 0..<kGridN {
        let idx = row + x
        let t = Int(type[idx])
        if !isZone(t) { continue }
        let lv = Int(level[idx])
        if lv == 0 {
          if !constructionBlocker(idx, openingPop).isEmpty { continue }
          if buildMonths[idx] > 0 { buildMonths[idx] -= 1 }
          if buildMonths[idx] == 0 {
            level[idx] = 1
            openingPop += housing[t]?[1] ?? 0
          }
          changed = true
          continue
        }

        let hasAccess = access[idx] == 1
        if !hasAccess || severeDecline {
          if lv > 1 && _nextRand() < 0.04 {
            level[idx] = UInt8(lv - 1)
            changed = true
          }
          continue
        }

        if !canGrowGlobal || lv >= 5 { continue }

        let demand = zoneDemand(t, currentStats.demand)
        if demand < 25.0 { continue }

        let hasPark = queryBox(_satPark, x, z, 6) > 0
        let hasSchool = queryBox(_satSchool, x, z, 12) > 0
        let hasHub = queryBox(_satTransit, x, z, 10) > 0
        let slot = model.map { Int($0.lotSlot[idx]) } ?? -1
        let effBus: Double
        let effTrain: Double
        let effSub: Double
        let effCom: Double
        let hasRailFit: Bool
        if let model = model, slot >= 0 {
          effBus = model.lotEffBus[slot]
          effTrain = model.lotEffTrain[slot]
          effSub = model.lotEffSub[slot]
          effCom = model.lotEffCom[slot]
          hasRailFit = model.lotRailFit[slot] > 0
        } else {
          effBus = 0
          effTrain = 0
          effSub = 0
          effCom = 0
          hasRailFit = false
        }
        let nearInd = queryBox(_satInd, x, z, 4) > 0
        let hasAnyTransit =
          (hasHub && hasAnyJobs) || effBus > 0 || effTrain > 0 || effSub > 0 || effCom > 0

        if lv >= 4 && currentStats.happy < 65 && !hasPark && !hasSchool && !hasAnyTransit {
          continue
        }

        var rate = 0.06 * ((demand - 20.0) / 80.0)
        rate *= 0.65 + Double(currentStats.happy - 40) / 100.0
        // A congested district need not stall an unrelated neighborhood.
        // Transit-served sites are less sensitive to local road delay.
        let congestion = Double(localTraffic[idx])
        let transitShield =
          hasHub
          ? 0.75
          : min(0.75, 0.45 * effBus + 0.65 * effTrain + 0.75 * effSub + 0.45 * effCom)
        rate *= 1.0 - clamp((congestion - 35.0) / 130.0, 0.0, 0.5) * (1.0 - transitShield)
        rate *=
          1.0
          + (hasPark ? 0.3 : 0.0)
          + (hasSchool ? 0.35 : 0.0)
          + ((hasHub && (hasAnyJobs || hasAnyPop)) ? 0.25 : 0.0)
          + 0.2 * effBus
          + 0.3 * effTrain
          + 0.35 * effSub

        if isHome(t) {
          if nearInd && !hasPark { rate *= 0.65 }
          if hasAnyJobs && _routableRes[idx] == 0 && !hasRailFit { rate *= 0.4 }
        } else if isShop(t) {
          rate *= 1.0 + ((hasHub && hasAnyPop) ? 0.25 : 0.0) + 0.35 * effCom
        }

        // Desirable blocks improve faster. An industrial site has little
        // incentive to pay a premium for waterfront or park access.
        if !isFactory(t), let civic = civic {
          rate *= 0.66 + Double(civic.bands.landValue[idx]) * 0.0068
        }
        rate /= Double(lv) * 0.55 + 0.45

        if _nextRand() < rate {
          level[idx] = UInt8(lv + 1)
          changed = true
        }
      }
    }

    if changed {
      _gridHash = Int(gridSignature(self, false))
      revision += 1
    }
    _recompute()
    _awardPopulationMilestones()
    Municipal.recordMonth(self)
  }

  private func _awardPopulationMilestones() {
    for milestone in POPULATION_MILESTONES where peak >= milestone.pop {
      if claimedMilestones.contains(milestone.pop) { continue }
      claimedMilestones.insert(milestone.pop)
      if !ZoneboroughRules.advanced {
        money += milestone.grant
        lastEarnedMilestones.append(milestone)
      }
    }
  }

  // MARK: Persistence

  func save() -> String {
    CityCodec.encodeCity(self, _rng)
  }

  static func load(_ jsonString: String) throws -> City {
    let decoded = try CityCodec.decodeCity(jsonString)
    let city = decoded.city
    city._rng = decoded.rng
    city._gridHash = Int(gridSignature(city, false))
    city._recompute()
    city.syncBaselineMilestones()
    return city
  }

  static func load(dictionary: [String: Any]) throws -> City {
    let decoded = try CityCodec.decodeCity(dictionary: dictionary)
    let city = decoded.city
    city._rng = decoded.rng
    city._gridHash = Int(gridSignature(city, false))
    city._recompute()
    city.syncBaselineMilestones()
    return city
  }
}
