import Foundation

// MARK: Policy and Budget Types

enum DepartmentKey: String, CaseIterable, Codable, Equatable, Hashable {
  case education
  case health
  case safety
  case parks
}

enum PolicyKey: String, CaseIterable, Codable, Equatable, Hashable {
  case education
  case health
  case safety
  case parks
  case cleanAir
}

enum CityPolicyKey: String, CaseIterable, Codable, Equatable, Hashable {
  case education
  case health
  case safety
  case parks
  case cleanAir
  case bond
}

typealias FundingLevel = Int

struct BondSpec: Equatable, Hashable {
  let principal: Int
  let months: Int
  let payment: Int
}

struct Policies: Codable, Equatable, Hashable {
  var education: Int = 100
  var health: Int = 100
  var safety: Int = 100
  var parks: Int = 100
  var cleanAir: Bool = false

  subscript(_ key: DepartmentKey) -> Int {
    get {
      switch key {
      case .education: return education
      case .health: return health
      case .safety: return safety
      case .parks: return parks
      }
    }
    set {
      switch key {
      case .education: education = newValue
      case .health: health = newValue
      case .safety: safety = newValue
      case .parks: parks = newValue
      }
    }
  }

  func toDictionary() -> [String: Any] {
    [
      "education": education,
      "health": health,
      "safety": safety,
      "parks": parks,
      "cleanAir": cleanAir,
    ]
  }
}

// Six-element monthly snapshot: [month, pop, net, happy, traffic, riders].
typealias MonthlyRecord = [Int]

// MARK: Civic Coverage and Conditions

final class CivicBands {
  var smog: [UInt8]
  var health: [UInt8]
  var education: [UInt8]
  var fire: [UInt8]
  var police: [UInt8]
  var parks: [UInt8]
  var rail: [UInt8]
  var landValue: [UInt8]
  var pollution: [UInt8]
  var safety: [UInt8]

  init() {
    self.smog = makeField()
    self.health = makeField()
    self.education = makeField()
    self.fire = makeField()
    self.police = makeField()
    self.parks = makeField()
    self.rail = makeField()
    self.landValue = makeField()
    self.pollution = makeField()
    self.safety = makeField()
  }
}

final class CivicCache {
  var bands: CivicBands
  var lots: [Int]
  var costs: [DepartmentKey: Int]
  var adjustment: Double
  var cleanAirCost: Int
  var topology: Int

  init(
    bands: CivicBands,
    lots: [Int],
    costs: [DepartmentKey: Int],
    adjustment: Double,
    cleanAirCost: Int,
    topology: Int
  ) {
    self.bands = bands
    self.lots = lots
    self.costs = costs
    self.adjustment = adjustment
    self.cleanAirCost = cleanAirCost
    self.topology = topology
  }
}

struct CivicConditions: Equatable {
  var costs: [DepartmentKey: Int]
  var cleanAirCost: Int
  var adjustment: Double
  var wellbeing: Int
  var landValue: Int
  var pollution: Int
  var education: Int
  var health: Int
  var safety: Int
  var mix: [Int]
  var unserved: Int
  var construction: Int
  var worstAir: Int
  var leastSafe: Int
  var isolated: Int

  static let empty = CivicConditions(
    costs: [.education: 0, .health: 0, .safety: 0, .parks: 0],
    cleanAirCost: 0,
    adjustment: 0,
    wellbeing: 0,
    landValue: 0,
    pollution: 0,
    education: 0,
    health: 0,
    safety: 0,
    mix: [0, 0, 0],
    unserved: 0,
    construction: 0,
    worstAir: -1,
    leastSafe: -1,
    isolated: -1
  )
}

enum MunicipalError: LocalizedError, Equatable {
  case invalid(String)

  var errorDescription: String? {
    switch self {
    case .invalid(let message): return message
    }
  }
}

// MARK: File-Local Helpers

private let kMaxSafeInteger: Double = 9_007_199_254_740_991.0

@inline(__always)
private func makeField() -> [UInt8] {
  Array(repeating: 0, count: kGridLen)
}

@inline(__always)
private func jsRound(_ x: Double) -> Int {
  Int(floor(x + 0.5))
}

private func strictBool(_ value: Any?) -> Bool? {
  guard let value = value else { return nil }
  if let num = value as? NSNumber {
    return CFGetTypeID(num) == CFBooleanGetTypeID() ? num.boolValue : nil
  }
  return value as? Bool
}

private func strictSafeInt(_ value: Any?) -> Int? {
  guard let value = value else { return nil }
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

private final class ShoreBox {
  let values: [UInt8]
  init(_ values: [UInt8]) {
    self.values = values
  }
}

private let shoresLock = NSLock()
private let shores = NSMapTable<Terrain, ShoreBox>.weakToStrongObjects()

private func shoreFor(_ terrain: Terrain) -> [UInt8] {
  shoresLock.lock()
  if let cached = shores.object(forKey: terrain) {
    shoresLock.unlock()
    return cached.values
  }
  shoresLock.unlock()

  var shore = makeField()
  for i in 0..<kGridLen {
    let distance = terrain.bank(i % kGridN, i / kGridN)
    if distance >= 0.39 && distance < 4.0 {
      shore[i] = UInt8(jsRound((4.0 - distance) * 3.0))
    }
  }

  shoresLock.lock()
  if let existing = shores.object(forKey: terrain) {
    shoresLock.unlock()
    return existing.values
  }
  shores.setObject(ShoreBox(shore), forKey: terrain)
  shoresLock.unlock()
  return shore
}

private enum InfluenceBand {
  case parks
  case education
  case health
  case fire
  case police

  var department: DepartmentKey {
    switch self {
    case .parks: return .parks
    case .education: return .education
    case .health: return .health
    case .fire, .police: return .safety
    }
  }
}

private let serviceSources: [Int: (InfluenceBand, Int)] = [
  5: (.parks, 6),
  8: (.education, 10),
  26: (.parks, 8),
  27: (.education, 13),
  28: (.education, 16),
  39: (.health, 13),
  40: (.fire, 10),
  41: (.police, 11),
  42: (.education, 7),
  43: (.education, 10),
  44: (.parks, 8),
  45: (.parks, 9),
  49: (.parks, 4),
  52: (.parks, 11),
  53: (.education, 14),
  54: (.parks, 12),
  55: (.parks, 8),
  57: (.education, 12),
  58: (.parks, 11),
  59: (.parks, 11),
  60: (.parks, 9),
  61: (.parks, 13),
]

private let airSources: [Int: Double] = [
  21: 78,
  23: 32,
  24: 44,
  25: 25,
  4: 16,
  31: 20,
  32: 26,
]

// Services reach nearby blocks most strongly. More funding increases both
// effective reach and quality, but multiple schools do not stack indefinitely.
private func influence(
  _ values: inout [UInt8],
  _ i: Int,
  _ size: Int,
  _ radius: Double,
  _ strength: Double,
  _ add: Bool = false
) {
  guard radius > 0 else { return }
  let x = Double(i % kGridN) + Double(size - 1) * 0.5
  let z = Double(i / kGridN) + Double(size - 1) * 0.5
  let bMin = max(0, Int(ceil(z - radius)))
  let bMax = min(kGridN - 1, Int(floor(z + radius)))
  let aMin = max(0, Int(ceil(x - radius)))
  let aMax = min(kGridN - 1, Int(floor(x + radius)))
  if bMin > bMax || aMin > aMax { return }
  let r2 = radius * radius
  for b in bMin...bMax {
    let dz = z - Double(b)
    let row = b * kGridN
    for a in aMin...aMax {
      let dx = x - Double(a)
      let d = (dx * dx + dz * dz) / r2
      if d >= 1.0 { continue }
      let j = row + a
      let k = jsRound(strength * (1.0 - d))
      let current = Int(values[j])
      let next = add ? min(160, current + k) : min(100, max(current, k))
      values[j] = UInt8(max(0, next))
    }
  }
}

private func applyInfluence(
  _ bands: CivicBands,
  _ kind: InfluenceBand,
  _ i: Int,
  _ size: Int,
  _ radius: Double,
  _ strength: Double
) {
  switch kind {
  case .parks:
    influence(&bands.parks, i, size, radius, strength)
  case .education:
    influence(&bands.education, i, size, radius, strength)
  case .health:
    influence(&bands.health, i, size, radius, strength)
  case .fire:
    influence(&bands.fire, i, size, radius, strength)
  case .police:
    influence(&bands.police, i, size, radius, strength)
  }
}

// Cache coverage when the street/building topology changes. The per-month
// work in assessCity only updates traffic exposure and occupied-lot averages.
private func prepare(_ city: City, _ upkeep: [Double], _ topology: Int) -> CivicCache {
  let policy = city.funding
  let bands = CivicBands()
  var rawCosts: [DepartmentKey: Double] = [
    .education: 0,
    .health: 0,
    .safety: 0,
    .parks: 0,
  ]
  var lots: [Int] = []
  var emitters = 0

  for i in 0..<kGridLen {
    let t = Int(city.type[i])
    if t == 0 { continue }
    if isZone(t) { lots.append(i) }
    let siteCode = Int(city.site[i])
    if !Sites.isAnchor(siteCode) { continue }
    let size = Sites.siteSize(siteCode)
    if let air = airSources[t], !isFactory(t) || city.level[i] != 0 {
      emitters += size * size
      influence(&bands.smog, i, size, Double(4 + size), air, true)
    }
    guard let (kind, base) = serviceSources[t] else { continue }
    let dept = kind.department
    let unitUpkeep = (t >= 0 && t < upkeep.count) ? upkeep[t] : 0.0
    let baseSize = max(1, Sites.sizesFor(t).first ?? 1)
    let scale = max(1.0, Double(size) / Double(baseSize))
    rawCosts[dept, default: 0] += unitUpkeep * scale
    let factor = Double(policy[dept]) / 100.0
    applyInfluence(bands, kind, i, size, Double(base + size - 1) * sqrt(factor), 100.0 * factor)
  }

  for stop in city.activeStops {
    if stop.kind == 18 || stop.kind == 20 {
      influence(&bands.rail, stop.idx, 1, 8.0, 100.0)
    }
  }

  var costs: [DepartmentKey: Int] = [:]
  var adjustment = 0.0
  for key in Municipal.departments {
    let base = rawCosts[key] ?? 0.0
    let rounded = jsRound((base * Double(policy[key])) / 100.0)
    costs[key] = rounded
    adjustment += Double(rounded) - base
  }
  let cleanAirCost = emitters * 2
  if policy.cleanAir {
    adjustment += Double(cleanAirCost)
  }
  return CivicCache(
    bands: bands,
    lots: lots,
    costs: costs,
    adjustment: adjustment,
    cleanAirCost: cleanAirCost,
    topology: topology
  )
}

// MARK: Municipal Namespace

enum Municipal {
  static let departments: [DepartmentKey] = [.education, .health, .safety, .parks]
  static let fundingLevels: [Int] = [50, 75, 100, 125, 150]
  static let bond = BondSpec(principal: 5000, months: 36, payment: 150)

  static func newPolicies() -> Policies {
    Policies(education: 100, health: 100, safety: 100, parks: 100, cleanAir: false)
  }

  static func validPolicy(_ key: String, _ value: Any?) -> Bool {
    if key == "cleanAir" {
      return strictBool(value) != nil
    }
    guard DepartmentKey(rawValue: key) != nil, let level = strictSafeInt(value) else {
      return false
    }
    return fundingLevels.contains(level)
  }

  static func restoreCivicData(_ city: City, _ data: [String: Any]) throws {
    if let rawFunding = data["funding"] {
      guard let fundingDict = rawFunding as? [String: Any] else {
        throw MunicipalError.invalid("Invalid funding settings")
      }
      for (key, value) in fundingDict {
        guard validPolicy(key, value) else {
          throw MunicipalError.invalid("Invalid funding level")
        }
        if key == "cleanAir" {
          if let flag = strictBool(value) {
            city.funding.cleanAir = flag
          }
        } else if let dept = DepartmentKey(rawValue: key), let level = strictSafeInt(value) {
          city.funding[dept] = level
        }
      }
    }

    if let rawBond = data["bondMonths"] {
      guard let months = strictSafeInt(rawBond), months >= 0, months <= bond.months else {
        throw MunicipalError.invalid("Invalid bond term")
      }
      city.bondMonths = months
    }

    if let rawHistory = data["history"] {
      guard let rows = rawHistory as? [Any], rows.count <= 24 else {
        throw MunicipalError.invalid("Invalid monthly records")
      }
      var parsed: [MonthlyRecord] = []
      parsed.reserveCapacity(rows.count)
      for (i, rawRow) in rows.enumerated() {
        guard let row = rawRow as? [Any], row.count == 6 else {
          throw MunicipalError.invalid("Invalid monthly records")
        }
        var record: MonthlyRecord = []
        record.reserveCapacity(6)
        for entry in row {
          guard let v = strictSafeInt(entry) else {
            throw MunicipalError.invalid("Invalid monthly records")
          }
          record.append(v)
        }
        guard record[0] == city.month - rows.count + i + 1 else {
          throw MunicipalError.invalid("Invalid monthly records")
        }
        parsed.append(record)
      }
      city.history = parsed
    }
  }

  static func assessCity(_ city: City, _ upkeep: [Double] = UPKEEP) -> CivicConditions {
    let shore = shoreFor(city.terrain)
    let topo = Int(city.topoHash)
    let civic: CivicCache
    if let existing = city.civic, existing.topology == topo {
      civic = existing
    } else {
      let prepared = prepare(city, upkeep, topo)
      city.civic = prepared
      civic = prepared
    }

    let b = civic.bands
    let lots = civic.lots
    let cleanAirFactor = city.funding.cleanAir ? 0.55 : 1.0

    var pop = 0
    var homeValue = 0
    var exposure = 0
    var educated = 0
    var care = 0
    var protectedHomes = 0
    var unserved = 0
    var construction = 0
    var worstAir = -1
    var leastSafe = -1
    var isolated = -1
    var mix = [0, 0, 0]

    for i in lots {
      let t = Int(city.type[i])
      if let family = densities[zoneGroup(t)], let tierIdx = family.firstIndex(of: t), tierIdx < 3 {
        mix[tierIdx] += 1
      }
      let traffic = Double(city.localTraffic[i])
      let smog = Double(b.smog[i]) * cleanAirFactor + traffic * 0.2 - Double(b.parks[i]) * 0.14
      let pollutionVal = clamp(jsRound(smog), 0, 100)
      b.pollution[i] = UInt8(pollutionVal)
      let safetyVal = jsRound(Double(Int(b.fire[i]) + Int(b.police[i])) * 0.5)
      b.safety[i] = UInt8(clamp(safetyVal, 0, 100))

      let hasAccess = city.access[i] != 0
      let value =
        32.0
        + (hasAccess ? 16.0 : -12.0)
        + Double(shore[i])
        + Double(b.parks[i]) * 0.18
        + Double(b.rail[i]) * 0.11
        + Double(b.health[i]) * 0.09
        + Double(b.education[i]) * 0.12
        + Double(b.safety[i]) * 0.1
        - Double(pollutionVal) * 0.37
        - traffic * 0.1
      let landVal = clamp(jsRound(value), 1, 100)
      b.landValue[i] = UInt8(landVal)

      if !hasAccess {
        unserved += 1
        if isolated < 0 { isolated = i }
      }
      let lvl = Int(city.level[i])
      if lvl == 0 { construction += 1 }
      let people: Int
      if let table = housing[t], lvl >= 0, lvl < table.count {
        people = table[lvl]
      } else {
        people = 0
      }
      if people == 0 { continue }

      pop += people
      homeValue += people * landVal
      exposure += people * pollutionVal
      if b.education[i] >= 40 { educated += people }
      if b.health[i] >= 40 { care += people }
      if b.fire[i] >= 40 && b.police[i] >= 40 { protectedHomes += people }
      if worstAir < 0 || b.pollution[i] > b.pollution[worstAir] { worstAir = i }
      if leastSafe < 0 || b.safety[i] < b.safety[leastSafe] { leastSafe = i }
    }

    func mean(_ x: Int) -> Int {
      pop != 0 ? jsRound(Double(x) / Double(pop)) : 0
    }

    let pollution = mean(exposure)
    let landValue = mean(homeValue)
    let education = mean(educated * 100)
    let health = mean(care * 100)
    let safety = mean(protectedHomes * 100)
    let wellbeing =
      pop != 0
      ? jsRound(
        Double(health + safety) * 0.025
          - Double(pollution) * 0.07
          + Double(education - 50) * 0.025
      )
      : 0

    return CivicConditions(
      costs: civic.costs,
      cleanAirCost: civic.cleanAirCost,
      adjustment: civic.adjustment,
      wellbeing: wellbeing,
      landValue: landValue,
      pollution: pollution,
      education: education,
      health: health,
      safety: safety,
      mix: mix,
      unserved: unserved,
      construction: construction,
      worstAir: worstAir,
      leastSafe: leastSafe,
      isolated: isolated
    )
  }

  static func recordMonth(_ city: City) {
    let s = city.stats
    city.history.append([city.month, s.pop, s.net, s.happy, s.traffic, s.riders])
    if city.history.count > 24 {
      city.history.removeFirst()
    }
  }
}
