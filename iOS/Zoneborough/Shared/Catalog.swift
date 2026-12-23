import Foundation

// MARK: Zoneborough Compile-Time Rules

enum ZoneboroughRules {
  #if DEBUG && ZONEBOROUGH_DEV
  static let advanced: Bool = true
  #else
  static let advanced: Bool = false
  #endif
}

// MARK: Population Milestones

struct PopulationMilestone: Equatable, Hashable, Identifiable {
  let pop: Int
  let title: String
  let grant: Int
  let unlockToolId: Int?
  let summary: String

  var id: Int { pop }
}

let POPULATION_MILESTONES: [PopulationMilestone] = [
  PopulationMilestone(
    pop: 500,
    title: "Village charter",
    grant: 500,
    unlockToolId: TILE.CLOCK_TOWER,
    summary: "+$500 and the clock tower"
  ),
  PopulationMilestone(
    pop: 1_000,
    title: "Town charter",
    grant: 1_000,
    unlockToolId: TILE.OBELISK,
    summary: "+$1,000 and the grand obelisk"
  ),
  PopulationMilestone(
    pop: 5_000,
    title: "Cultural grant",
    grant: 2_500,
    unlockToolId: TILE.OPERA_HOUSE,
    summary: "+$2,500 and the opera house"
  ),
  PopulationMilestone(
    pop: 10_000,
    title: "Skyline charter",
    grant: 5_000,
    unlockToolId: TILE.SKY_NEEDLE,
    summary: "+$5,000 and the sky needle"
  ),
]

// MARK: Tool Definition

struct ToolDef: Equatable, Hashable, Identifiable {
  let id: Int
  let name: String
  let cost: Int
  let unlock: Int
  let description: String
  let upkeep: Int?
  let jobs: Int?

  init(
    id: Int,
    name: String,
    cost: Int,
    unlock: Int,
    description: String,
    upkeep: Int? = nil,
    jobs: Int? = nil
  ) {
    self.id = id
    self.name = name
    self.cost = cost
    self.unlock = unlock
    self.description = description
    self.upkeep = upkeep
    self.jobs = jobs
  }
}

// MARK: Tile Identifiers

enum TILE {
  static let CLEAR: Int = 0
  static let ROAD: Int = 1
  static let RES: Int = 2
  static let COM: Int = 3
  static let IND: Int = 4
  static let PARK: Int = 5
  static let POWER: Int = 6
  static let WATER: Int = 7
  static let SCHOOL: Int = 8
  static let TRANSIT: Int = 9
  static let DENSE_RES: Int = 10
  static let DENSE_COM: Int = 11
  static let ONE_WAY: Int = 12
  static let AVENUE: Int = 13
  static let FREEWAY: Int = 14
  static let ELEVATED_FREEWAY: Int = 15
  static let BUS_STOP: Int = 16
  static let RAIL: Int = 17
  static let TRAIN_STATION: Int = 18
  static let SUBWAY_TUNNEL: Int = 19
  static let SUBWAY_STATION: Int = 20
  static let COAL: Int = 21
  static let NUCLEAR: Int = 22
  static let SEAPORT: Int = 23
  static let AIRPORT: Int = 24
  static let SHIPPING: Int = 25
  static let BEACH: Int = 26
  static let HIGH_SCHOOL: Int = 27
  static let UNIVERSITY: Int = 28
  static let MED_RES: Int = 29
  static let MED_COM: Int = 30
  static let MED_IND: Int = 31
  static let DENSE_IND: Int = 32
  static let MIXED: Int = 33
  static let MED_MIXED: Int = 34
  static let DENSE_MIXED: Int = 35
  static let HIGH_SPEED: Int = 36
  static let PORTAL: Int = 37
  static let CITY_HALL: Int = 38
  static let HOSPITAL: Int = 39
  static let FIRE: Int = 40
  static let POLICE: Int = 41
  static let LIBRARY: Int = 42
  static let MUSEUM: Int = 43
  static let STADIUM: Int = 44
  static let ZOO: Int = 45
  static let ELEVATED_RAIL: Int = 46
  static let MEGA_HIGHWAY: Int = 47
  static let PIER: Int = 48
  static let TREES: Int = 49
  static let WATER_PUMP: Int = 50
  static let WATER_PIPE: Int = 51
  static let OPERA_HOUSE: Int = 52
  static let SPACEPORT: Int = 53
  static let BOTANICAL_DOME: Int = 54
  static let CONVENTION_CENTER: Int = 55
  static let SOLAR: Int = 56
  static let OBSERVATORY: Int = 57
  static let TRIUMPHAL_ARCH: Int = 58
  static let OBELISK: Int = 59
  static let CLOCK_TOWER: Int = 60
  static let SKY_NEEDLE: Int = 61
  static let MAGLEV: Int = 62
}

typealias TileId = Int

// MARK: Site Tool Entries

// Mirrors specialTools and civicTools from src/shared/sites.ts to avoid
// cross-file initialization ordering or symbol coupling with Sites.swift.
private let catalogSpecialTools: [ToolDef] = [
  ToolDef(
    id: 23,
    name: "Seaport",
    cost: 1300,
    unlock: 0,
    description: "Adds shipping jobs. Build on water or the shoreline."
  ),
  ToolDef(
    id: 24,
    name: "Airport",
    cost: 2600,
    unlock: 0,
    description: "Adds jobs and attracts businesses."
  ),
  ToolDef(
    id: 25,
    name: "Shipping yard",
    cost: 450,
    unlock: 0,
    description: "Adds freight jobs, and more with a seaport."
  ),
  ToolDef(
    id: 26,
    name: "Public beach",
    cost: 120,
    unlock: 0,
    description: "Makes people happier. Build beside water."
  ),
  ToolDef(
    id: 27,
    name: "High school",
    cost: 750,
    unlock: 0,
    description: "Serves nearby families and helps the city grow."
  ),
  ToolDef(
    id: 28,
    name: "University",
    cost: 2100,
    unlock: 0,
    description: "Supports skilled jobs and shops."
  ),
]

private let catalogCivicTools: [ToolDef] = [
  ToolDef(
    id: 38,
    name: "City hall",
    cost: 950,
    unlock: 0,
    description: "Makes people happier. $80 a month.",
    upkeep: 80,
    jobs: 65
  ),
  ToolDef(
    id: 39,
    name: "Hospital",
    cost: 1150,
    unlock: 0,
    description: "Health care for nearby homes. $190 a month.",
    upkeep: 190,
    jobs: 180
  ),
  ToolDef(
    id: 40,
    name: "Fire station",
    cost: 550,
    unlock: 0,
    description: "Makes nearby homes safer. $80 a month.",
    upkeep: 80,
    jobs: 28
  ),
  ToolDef(
    id: 41,
    name: "Police station",
    cost: 600,
    unlock: 0,
    description: "Makes nearby homes safer. $85 a month.",
    upkeep: 85,
    jobs: 38
  ),
  ToolDef(
    id: 42,
    name: "Public library",
    cost: 475,
    unlock: 0,
    description: "Education for nearby homes. $55 a month.",
    upkeep: 55,
    jobs: 20
  ),
  ToolDef(
    id: 43,
    name: "Science museum",
    cost: 1200,
    unlock: 0,
    description: "Adds education, visitors and jobs. $100 a month.",
    upkeep: 100,
    jobs: 95
  ),
  ToolDef(
    id: 44,
    name: "Stadium",
    cost: 2100,
    unlock: 0,
    description: "Draws visitors and adds jobs. $175 a month.",
    upkeep: 175,
    jobs: 330
  ),
  ToolDef(
    id: 45,
    name: "Zoo",
    cost: 1400,
    unlock: 0,
    description: "Adds green space and jobs. $130 a month.",
    upkeep: 130,
    jobs: 110
  ),
]

// MARK: Tool Catalog

let TOOLS: [ToolDef] = {
  var list: [ToolDef] = [
    ToolDef(
      id: 0,
      name: "Bulldoze",
      cost: 5,
      unlock: 0,
      description: "Clears a lot. Stacked roads and tracks come off one layer at a time."
    ),
    ToolDef(
      id: 1,
      name: "Road",
      cost: 10,
      unlock: 0,
      description: "Zones grow within two tiles of a road. Bridges cost $25 a tile."
    ),
    ToolDef(
      id: 2,
      name: "Homes: low",
      cost: 20,
      unlock: 0,
      description: "2–6 residents per lot."
    ),
    ToolDef(
      id: 3,
      name: "Shops: low",
      cost: 25,
      unlock: 0,
      description: "14–100 jobs per lot."
    ),
    ToolDef(
      id: 4,
      name: "Industry: low",
      cost: 25,
      unlock: 0,
      description: "22–140 jobs per lot. Some smog nearby."
    ),
    ToolDef(
      id: 5,
      name: "Park",
      cost: 30,
      unlock: 0,
      description: "Makes nearby homes happier."
    ),
    ToolDef(
      id: 6,
      name: "Wind turbine",
      cost: 200,
      unlock: 0,
      description: "Powers 4,000 residents. $20 a month."
    ),
    ToolDef(
      id: 7,
      name: "Water tower",
      cost: 180,
      unlock: 0,
      description: "Supplies 7,000 residents. $20 a month."
    ),
    ToolDef(
      id: 8,
      name: "School",
      cost: 450,
      unlock: 0,
      description: "Makes nearby homes happier and helps zones grow. $80 a month."
    ),
    ToolDef(
      id: 9,
      name: "Transit hub",
      cost: 400,
      unlock: 16000,
      description: "Eases crowding and helps nearby homes and shops grow. $70 a month."
    ),
    ToolDef(
      id: 10,
      name: "Homes: high",
      cost: 140,
      unlock: 0,
      description: "140–880 residents per lot."
    ),
    ToolDef(
      id: 11,
      name: "Shops: high",
      cost: 160,
      unlock: 0,
      description: "110–720 jobs per lot."
    ),
    ToolDef(
      id: 12,
      name: "One-way road",
      cost: 12,
      unlock: 0,
      description: "Carries more cars in one direction. Drag the way they should go. Bridges cost $25 a tile."
    ),
    ToolDef(
      id: 13,
      name: "Avenue",
      cost: 28,
      unlock: 0,
      description: "Carries more cars than a road. Bridges cost $50 a tile."
    ),
    ToolDef(
      id: 14,
      name: "Freeway",
      cost: 60,
      unlock: 0,
      description: "A fast route across the city. Bridges cost $100 a tile."
    ),
    ToolDef(
      id: 15,
      name: "Elevated freeway",
      cost: 90,
      unlock: 0,
      description: "Passes over roads, rail and water."
    ),
    ToolDef(
      id: 16,
      name: "Bus stop",
      cost: 40,
      unlock: 0,
      description: "Place on a road. Link two or more stops to carry riders."
    ),
    ToolDef(
      id: 17,
      name: "Rail track",
      cost: 20,
      unlock: 0,
      description: "Links train stations. Bridges cost $40 a tile."
    ),
    ToolDef(
      id: 18,
      name: "Train station",
      cost: 300,
      unlock: 0,
      description: "Place on track. Link two or more stations to carry riders."
    ),
    ToolDef(
      id: 19,
      name: "Subway tunnel",
      cost: 70,
      unlock: 0,
      description: "Runs under buildings, water and hills."
    ),
    ToolDef(
      id: 20,
      name: "Subway station",
      cost: 420,
      unlock: 0,
      description: "Place on a tunnel. Link two or more stations to carry riders."
    ),
    ToolDef(
      id: 21,
      name: "Coal plant",
      cost: 750,
      unlock: 0,
      description: "Powers 24,000 residents. $120 a month. Causes smog."
    ),
    ToolDef(
      id: 22,
      name: "Nuclear plant",
      cost: 3500,
      unlock: 0,
      description: "Powers 100,000 residents. $350 a month. No smog."
    ),
  ]
  list.append(contentsOf: catalogSpecialTools)
  list.append(contentsOf: Zoning.zoningTools)
  list.append(
    ToolDef(
      id: 36,
      name: "High-speed rail",
      cost: 85,
      unlock: 0,
      description: "Faster trains. Draw over track to upgrade it. Bridges cost $170 a tile."
    )
  )
  list.append(
    ToolDef(
      id: 37,
      name: "Rail portal",
      cost: 240,
      unlock: 0,
      description: "Joins surface track to a subway tunnel. Place where they meet on land."
    )
  )
  list.append(contentsOf: catalogCivicTools)
  list.append(
    ToolDef(
      id: 46,
      name: "Elevated rail",
      cost: 95,
      unlock: 0,
      description: "Crosses roads and water. End it in line with track to add a ramp."
    )
  )
  list.append(
    ToolDef(
      id: 47,
      name: "8-lane highway",
      cost: 85,
      unlock: 0,
      description: "Carries the most cars. Bridges cost $150 a tile."
    )
  )
  list.append(
    ToolDef(
      id: 48,
      name: "Pier",
      cost: 45,
      unlock: 0,
      description: "A boardwalk over the water. Drag out from the shore."
    )
  )
  list.append(
    ToolDef(
      id: 49,
      name: "Trees",
      cost: 15,
      unlock: 0,
      description: "Drag across open land to plant trees."
    )
  )
  list.append(
    ToolDef(
      id: 50,
      name: "Water pump",
      cost: 480,
      unlock: 0,
      description: "Supplies 28,000 residents. $28 a month. Build beside water."
    )
  )
  list.append(
    ToolDef(
      id: 51,
      name: "Water pipe",
      cost: 5,
      unlock: 0,
      description: "Underground water main · Connect to towers or pumps to hydrate zones within 6 tiles."
    )
  )
  list.append(
    ToolDef(
      id: 52,
      name: "Opera house",
      cost: 1900,
      unlock: ZoneboroughRules.advanced ? 0 : 5000,
      description: "Adds culture, green space and jobs. $140 a month.",
      jobs: 140
    )
  )
  list.append(
    ToolDef(
      id: 53,
      name: "Spaceport",
      cost: 4200,
      unlock: 0,
      description: "Adds high-tech jobs and education. $260 a month.",
      jobs: 380
    )
  )
  list.append(
    ToolDef(
      id: 54,
      name: "Botanical dome",
      cost: 1350,
      unlock: 0,
      description: "Adds green space and makes people happier. $95 a month.",
      jobs: 75
    )
  )
  list.append(
    ToolDef(
      id: 55,
      name: "Convention center",
      cost: 2400,
      unlock: 0,
      description: "Draws visitors and adds shop jobs. $185 a month.",
      jobs: 310
    )
  )
  list.append(
    ToolDef(
      id: 56,
      name: "Solar plant",
      cost: 1600,
      unlock: 0,
      description: "Powers 18,000 residents. $65 a month. No smog."
    )
  )
  list.append(
    ToolDef(
      id: 57,
      name: "Observatory",
      cost: 1100,
      unlock: 0,
      description: "Adds education. $75 a month.",
      jobs: 55
    )
  )
  list.append(
    ToolDef(
      id: 58,
      name: "Triumphal arch",
      cost: 1250,
      unlock: 0,
      description: "Raises land value nearby. $45 a month.",
      jobs: 20
    )
  )
  list.append(
    ToolDef(
      id: 59,
      name: "Grand obelisk",
      cost: 1050,
      unlock: ZoneboroughRules.advanced ? 0 : 1000,
      description: "A marble landmark with reflecting pools. $35 a month.",
      jobs: 15
    )
  )
  list.append(
    ToolDef(
      id: 60,
      name: "Clock tower",
      cost: 850,
      unlock: ZoneboroughRules.advanced ? 0 : 500,
      description: "A landmark with four glowing clock faces. $30 a month.",
      jobs: 12
    )
  )
  list.append(
    ToolDef(
      id: 61,
      name: "Sky needle",
      cost: 2800,
      unlock: ZoneboroughRules.advanced ? 0 : 10000,
      description: "A tall tower with a viewing deck. $150 a month.",
      jobs: 165
    )
  )
  list.append(
    ToolDef(
      id: 62,
      name: "Maglev rail",
      cost: 160,
      unlock: 0,
      description: "Elevated magnetic levitation guideway · Glides over roads and rail ($260 bridge)."
    )
  )
  return list
}()

// MARK: Capacities, Limits, and Costs

let POWER_PER_TURBINE: Int = 4000
let POWER_PER_SOLAR: Int = 18000
let WATER_PER_TOWER: Int = 7000
let WATER_PER_PUMP: Int = 28000
let PIPE_RADIUS: Int = 6
let POWER_PER_COAL: Int = 24000
let POWER_PER_NUCLEAR: Int = 100000
let MAX_UNDO: Int = 50
let MAX_SAVE_CHARS: Int = 5_000_000
let GRID_LEN: Int = kGridLen
let SAT_STRIDE: Int = kSatStride
let RAIL_BRIDGE_COST: Int = 40
let OVERPASS_COST: Int = 60

let UPKEEP: [Double] = {
  var values: [Double] = [
    0,  // 0 CLEAR
    0.25,  // 1 ROAD
    0,  // 2 RES
    0,  // 3 COM
    0,  // 4 IND
    3,  // 5 PARK
    20,  // 6 POWER
    20,  // 7 WATER
    80,  // 8 SCHOOL
    70,  // 9 TRANSIT
    0,  // 10 DENSE_RES
    0,  // 11 DENSE_COM
    0.25,  // 12 ONE_WAY
    0.6,  // 13 AVENUE
    1.5,  // 14 FREEWAY
    2.0,  // 15 ELEVATED_FREEWAY
    4,  // 16 BUS_STOP
    0.5,  // 17 RAIL
    35,  // 18 TRAIN_STATION
    1.5,  // 19 SUBWAY_TUNNEL
    45,  // 20 SUBWAY_STATION
    120,  // 21 COAL
    350,  // 22 NUCLEAR
    95,  // 23 SEAPORT
    180,  // 24 AIRPORT
    40,  // 25 SHIPPING
    10,  // 26 BEACH
    90,  // 27 HIGH_SCHOOL
    230,  // 28 UNIVERSITY
    0,  // 29 MED_RES
    0,  // 30 MED_COM
    0,  // 31 MED_IND
    0,  // 32 DENSE_IND
    0,  // 33 MIXED
    0,  // 34 MED_MIXED
    0,  // 35 DENSE_MIXED
    0,  // 36 HIGH_SPEED
    8,  // 37 PORTAL
  ]
  values.append(contentsOf: catalogCivicTools.map { Double($0.upkeep ?? 0) })
  values.append(2.5)  // 46 ELEVATED_RAIL
  values.append(3.0)  // 47 MEGA_HIGHWAY
  values.append(1.5)  // 48 PIER
  values.append(0.2)  // 49 TREES
  values.append(28)  // 50 WATER_PUMP
  values.append(0.1)  // 51 WATER_PIPE
  values.append(140)  // 52 OPERA_HOUSE
  values.append(260)  // 53 SPACEPORT
  values.append(95)  // 54 BOTANICAL_DOME
  values.append(185)  // 55 CONVENTION_CENTER
  values.append(65)  // 56 SOLAR
  values.append(75)  // 57 OBSERVATORY
  values.append(45)  // 58 TRIUMPHAL_ARCH
  values.append(35)  // 59 OBELISK
  values.append(30)  // 60 CLOCK_TOWER
  values.append(150)  // 61 SKY_NEEDLE
  values.append(2.8)  // 62 MAGLEV
  return values
}()

let ROAD_CAP: [Double] = {
  var cap = Array(repeating: 0.0, count: TOOLS.count)
  cap[TILE.ROAD] = 50
  cap[TILE.ONE_WAY] = 80
  cap[TILE.AVENUE] = 160
  cap[TILE.FREEWAY] = 320
  cap[TILE.ELEVATED_FREEWAY] = 380
  cap[TILE.MEGA_HIGHWAY] = 640
  return cap
}()

let VALID_SURFACE_TYPES: Set<Int> = {
  var set: Set<Int> = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14,
    17, 18,
    21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    47, 48, 49, 50,
    52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
  ]
  for tool in catalogCivicTools {
    set.insert(tool.id)
  }
  return set
}()

// MARK: Helpers

@inline(__always)
func isRoadType(_ t: Int) -> Bool {
  t == TILE.ROAD
    || t == TILE.ONE_WAY
    || t == TILE.AVENUE
    || t == TILE.FREEWAY
    || t == TILE.MEGA_HIGHWAY
}

func canRezone(_ old: Int, _ next: Int) -> Bool {
  old != next && isZone(old) && isZone(next)
}

@inline(__always)
func bridgeCostForRoad(_ tool: Int) -> Int {
  if tool == TILE.MEGA_HIGHWAY { return 150 }
  if tool == TILE.FREEWAY { return 100 }
  if tool == TILE.AVENUE { return 50 }
  return 25
}
