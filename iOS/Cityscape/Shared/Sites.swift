import Foundation

// MARK: Types

struct CivicToolDef: Equatable, Hashable, Identifiable {
  let id: Int
  let name: String
  let cost: Int
  let unlock: Int
  let description: String
  let upkeep: Int
  let jobs: Int

  var asToolDef: ToolDef {
    ToolDef(
      id: id,
      name: name,
      cost: cost,
      unlock: unlock,
      description: description,
      upkeep: upkeep,
      jobs: jobs
    )
  }
}

struct DetailedQuoteResult: Equatable {
  var cost: Int
  var tiles: [Int]
  var dirs: [Int]
  var spans: [Int: Int]?
  var cleared: [Int]?
  var restyleSurface: Set<Int>?
  var restyleUpper: Set<Int>?
  var error: String

  init(
    cost: Int,
    tiles: [Int],
    dirs: [Int],
    spans: [Int: Int]? = nil,
    cleared: [Int]? = nil,
    restyleSurface: Set<Int>? = nil,
    restyleUpper: Set<Int>? = nil,
    error: String
  ) {
    self.cost = cost
    self.tiles = tiles
    self.dirs = dirs
    self.spans = spans
    self.cleared = cleared
    self.restyleSurface = restyleSurface
    self.restyleUpper = restyleUpper
    self.error = error
  }
}

enum SiteValidationError: Error, LocalizedError, Equatable {
  case missingCampusFootprint
  case incompleteCampusFootprint

  var errorDescription: String? {
    switch self {
    case .missingCampusFootprint:
      return "Missing campus footprint"
    case .incompleteCampusFootprint:
      return "Incomplete campus footprint"
    }
  }
}

// MARK: Sites Namespace

enum Sites {
  static let specialTools: [ToolDef] = [
    ToolDef(
      id: 23,
      name: "Seaport",
      cost: 1300,
      unlock: 0,
      description: "Freight docks · Build on water or along the shoreline. Creates shipping jobs."
    ),
    ToolDef(
      id: 24,
      name: "Airport",
      cost: 2600,
      unlock: 0,
      description: "Regional terminal and runway · Adds jobs and attracts businesses."
    ),
    ToolDef(
      id: 25,
      name: "Shipping yard",
      cost: 450,
      unlock: 0,
      description: "Freight warehouses and container storage · More jobs with a seaport."
    ),
    ToolDef(
      id: 26,
      name: "Public beach",
      cost: 120,
      unlock: 0,
      description: "Build next to water to attract visitors and improve happiness."
    ),
    ToolDef(
      id: 27,
      name: "High school",
      cost: 750,
      unlock: 0,
      description: "Secondary education · Helps nearby families and supports growth."
    ),
    ToolDef(
      id: 28,
      name: "University",
      cost: 2100,
      unlock: 0,
      description: "Higher education · Supports skilled jobs and commercial growth."
    ),
  ]

  static let civicTools: [CivicToolDef] = [
    CivicToolDef(
      id: 38,
      name: "City Hall",
      cost: 950,
      unlock: 0,
      description: "Coordinates services and improves civic happiness. $80/mo",
      upkeep: 80,
      jobs: 65
    ),
    CivicToolDef(
      id: 39,
      name: "Hospital",
      cost: 1150,
      unlock: 0,
      description: "Health coverage supports nearby homes. $190/mo",
      upkeep: 190,
      jobs: 180
    ),
    CivicToolDef(
      id: 40,
      name: "Fire station",
      cost: 550,
      unlock: 0,
      description: "Local fire protection improves livability. $80/mo",
      upkeep: 80,
      jobs: 28
    ),
    CivicToolDef(
      id: 41,
      name: "Police station",
      cost: 600,
      unlock: 0,
      description: "Safety coverage helps nearby neighborhoods. $85/mo",
      upkeep: 85,
      jobs: 38
    ),
    CivicToolDef(
      id: 42,
      name: "Public library",
      cost: 475,
      unlock: 0,
      description: "Local learning and education coverage. $55/mo",
      upkeep: 55,
      jobs: 20
    ),
    CivicToolDef(
      id: 43,
      name: "Science museum",
      cost: 1200,
      unlock: 0,
      description: "Education and tourism support jobs. $100/mo",
      upkeep: 100,
      jobs: 95
    ),
    CivicToolDef(
      id: 44,
      name: "Stadium",
      cost: 2100,
      unlock: 0,
      description: "Large recreation venue generating visitor trips. $175/mo",
      upkeep: 175,
      jobs: 330
    ),
    CivicToolDef(
      id: 45,
      name: "Zoo",
      cost: 1400,
      unlock: 0,
      description: "Family attraction providing green space and jobs. $130/mo",
      upkeep: 130,
      jobs: 110
    ),
  ]

  private static let sizes: [Int: [Int]] = [
    38: [2],
    39: [2],
    40: [2],
    41: [2],
    42: [2],
    43: [3],
    44: [4],
    45: [5, 6],
    5: [1, 2, 3],
    8: [2],
    9: [1, 2, 3],
    21: [3, 4],
    22: [3, 4],
    23: [4, 6],
    24: [8, 10],
    25: [1, 2, 3],
    26: [1, 2, 3],
    27: [2, 3],
    28: [3],
    52: [3],
    53: [4],
    54: [3],
    55: [4],
    56: [3],
    57: [2],
    58: [2],
    59: [2],
    60: [1],
    61: [2],
  ]

  private static let single: [Int] = [1]

  // Inclusive code ranges encode the footprint and row-major local offset (0..254).
  // Earlier ranges retain their original values for backward-compatible saves.
  private static let offsets: [Int: Int] = [
    1: 0,
    2: 1,
    3: 5,
    6: 14,
    8: 50,
    4: 114,
    5: 130,
    10: 155,
  ]

  @inline(__always)
  static func sizesFor(_ t: Int) -> [Int] {
    sizes[t] ?? single
  }

  static func siteDescription(_ tool: ToolDef, _ size: Int) -> String {
    if size == 4 && tool.id == 21 {
      return "Powers 32,000 residents · $160/month. Causes smog near homes."
    }
    if size == 4 && tool.id == 22 {
      return "Powers 135,000 residents · $467/month. No local smog."
    }
    return tool.description
  }

  static func siteCost(_ tool: ToolDef, _ size: Int) -> Int {
    let base = sizesFor(tool.id)[0]
    return Int(ceil(Double(tool.cost * size) / Double(base)))
  }

  @inline(__always)
  static func siteSize(_ code: Int) -> Int {
    if code >= 155 { return 10 }
    if code >= 130 { return 5 }
    if code >= 114 { return 4 }
    if code >= 50 { return 8 }
    if code >= 14 { return 6 }
    if code >= 5 { return 3 }
    if code > 0 { return 2 }
    return 1
  }

  @inline(__always)
  static func siteCode(_ size: Int, _ k: Int) -> Int {
    size == 1 ? 0 : (offsets[size] ?? 0) + k
  }

  @inline(__always)
  static func isAnchor(_ code: Int) -> Bool {
    code == (offsets[siteSize(code)] ?? 0)
  }

  static func siteTiles(_ anchor: Int, _ size: Int) -> [Int] {
    if anchor < 0 || size <= 0 { return [] }
    if (anchor % kGridN) + size > kGridN || (anchor / kGridN) + size > kGridN {
      return []
    }
    let count = size * size
    var result = [Int]()
    result.reserveCapacity(count)
    for k in 0..<count {
      result.append(anchor + (k % size) + kGridN * (k / size))
    }
    return result
  }

  static func wholeSite(_ city: City, _ i: Int) -> [Int] {
    let code = city.site.safe(i)
    let size = siteSize(code)
    let k = code - siteCode(size, 0)
    return siteTiles(i - (k % size) - kGridN * (k / size), size)
  }

  static func shoreDirection(
    _ anchor: Int,
    _ size: Int,
    _ isWater: (Int, Int) -> Bool = { x, z in terrainFor().water(x, z) }
  ) -> Int {
    let x = anchor % kGridN
    let z = anchor / kGridN
    var counts = [0, 0, 0, 0]
    for n in stride(from: 0, to: size, by: 1) {
      if x + size < kGridN && isWater(x + size, z + n) { counts[0] += 1 }
      if z + size < kGridN && isWater(x + n, z + size) { counts[1] += 1 }
      if x > 0 && isWater(x - 1, z + n) { counts[2] += 1 }
      if z > 0 && isWater(x + n, z - 1) { counts[3] += 1 }
    }
    let best = max(max(counts[0], counts[1]), max(counts[2], counts[3]))
    return best > 0 ? (counts.firstIndex(of: best) ?? -1) : -1
  }

  static func siteQuote(
    _ city: City,
    _ tool: ToolDef,
    _ anchor: Int,
    _ size: Int
  ) -> DetailedQuoteResult {
    func fail(_ error: String, _ tiles: [Int] = []) -> DetailedQuoteResult {
      DetailedQuoteResult(cost: 0, tiles: tiles, dirs: [], error: error)
    }

    if !sizesFor(tool.id).contains(size) {
      return fail("Choose a valid site size")
    }
    let tiles = siteTiles(anchor, size)
    if tiles.isEmpty {
      return fail("Keep the entire site on the map")
    }
    let terrain = city.terrain
    for i in tiles {
      let x = i % kGridN
      let z = i / kGridN
      if city.type[i] != 0
        || city.over[i] != 0
        || city.viaduct[i] != 0
        || Int(city.under[i]) == 20
        || (tool.id != 23 && terrain.water(x, z))
        || terrain.rugged(x, z)
      {
        return fail(
          tool.id == 23
            ? "Choose an empty site on water or shoreline"
            : "Choose an empty, flat site on land",
          tiles
        )
      }
    }
    if tool.id == 23
      && !tiles.contains(where: { terrain.water($0 % kGridN, $0 / kGridN) })
      && shoreDirection(anchor, size, { x, z in terrain.water(x, z) }) < 0
    {
      return fail("Choose water or dry land touching the water", tiles)
    }
    if tool.id == 26
      && shoreDirection(anchor, size, { x, z in terrain.water(x, z) }) < 0
    {
      return fail("Choose dry land touching the water", tiles)
    }
    let cost = siteCost(tool, size)
    let error: String
    if cost > city.money {
      let formatted = NumberFormatter.localizedString(
        from: NSNumber(value: cost),
        number: .decimal
      )
      error = "Insufficient funds (need $\(formatted))"
    } else {
      error = ""
    }
    return DetailedQuoteResult(
      cost: cost,
      tiles: tiles,
      dirs: [],
      spans: [:],
      error: error
    )
  }

  static func validateSites(_ city: City) throws {
    let count = city.type.count
    for i in 0..<count {
      let code = Int(city.site[i])
      let t = Int(city.type[i])
      if code == 0 {
        if t != 8 && t != 21 && t != 22 && sizesFor(t)[0] > 1 {
          throw SiteValidationError.missingCampusFootprint
        }
        continue
      }
      let size = siteSize(code)
      let tiles = wholeSite(city, i)
      let validSize =
        sizesFor(t).contains(size)
        || (t == 8 && size == 3)
        || (t == 23 && (size == 2 || size == 3))
        || (t == 24 && (size == 3 || size == 6))
        || (t == 45 && size == 3)
        || ((t == 21 || t == 22) && size == 2)
      if !validSize || tiles.isEmpty {
        throw SiteValidationError.incompleteCampusFootprint
      }
      for (k, j) in tiles.enumerated() {
        if Int(city.site[j]) != siteCode(size, k) || Int(city.type[j]) != t {
          throw SiteValidationError.incompleteCampusFootprint
        }
      }
    }
  }
}
