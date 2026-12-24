import Foundation

private final class InMemoryStorage: KeyValueStorage {
  private var store: [String: String] = [:]

  func getItem(_ key: String) -> String? {
    store[key]
  }

  func setItem(_ key: String, _ value: String) {
    store[key] = value
  }

  func removeItem(_ key: String) {
    store.removeValue(forKey: key)
  }
}

/// Standalone checks for the native layout policy, compile-time Zoneborough rules,
/// milestones, and web-to-Swift save format. Run from iOS/ as described in the README.
/// No Metal device is needed.
@main
struct ZoneboroughChecks {
  static func main() throws {
    checkViewports()
    try checkTemplates()
    try checkWaterRulesAndLegacyPipes()
    try checkIntercityAndBorderRules()
    try checkPopulationMilestones()
    let mode = ZoneboroughRules.advanced ? "advanced (dev)" : "Zoneborough 1.0 (normal)"
    print("Zoneborough checks passed in \(mode) mode.")
  }

  private static func checkViewports() {
    let tinyPortrait = CityViewport(size: CGSize(width: 320, height: 480))
    let tinyLandscape = CityViewport(size: CGSize(width: 568, height: 260))
    let cover = CityViewport(size: CGSize(width: 410, height: 590))
    let landscape = CityViewport(size: CGSize(width: 645, height: 300))
    let expanded = CityViewport(size: CGSize(width: 840, height: 570))
    let portrait = CityViewport(size: CGSize(width: 820, height: 1100))
    let tablet = CityViewport(size: CGSize(width: 1194, height: 790))
    let duoOuter = CityViewport(size: CGSize(width: 466, height: 600))
    let duoOuterWide = CityViewport(size: CGSize(width: 600, height: 440))
    let duoInner = CityViewport(size: CGSize(width: 669, height: 880))
    let duoInnerWide = CityViewport(size: CGSize(width: 880, height: 640))

    precondition(!tinyPortrait.isShort && !tinyPortrait.showsExpandedControls && !tinyPortrait.showsFullHUD)
    precondition(!tinyPortrait.showsCityName)
    precondition(tinyLandscape.isShort && !tinyLandscape.showsExpandedControls && !tinyLandscape.showsFullHUD)
    precondition(tinyLandscape.showsCityName)
    precondition(!cover.showsExpandedControls && !cover.isShort)
    precondition(landscape.isShort && !landscape.showsFullHUD)
    precondition(expanded.showsExpandedControls && !expanded.showsFullHUD)
    precondition(portrait.hasTwoRowHeader && portrait.panelTop >= 120)
    precondition(tablet.showsFullHUD && !tablet.hasTwoRowHeader)
    let largePortrait = CityViewport(size: CGSize(width: 1032, height: 1320))
    precondition(largePortrait.hasTwoRowHeader && largePortrait.panelTop >= 120)

    precondition(!duoOuter.isShort && !duoOuter.showsExpandedControls)
    precondition(duoOuterWide.isShort)
    precondition(duoInner.showsStats && duoInner.showsMinimapInAdaptive && !duoInner.showsFullHUD)
    precondition(duoInnerWide.showsStats && duoInnerWide.showsExpandedControls)

    for layout in [
      tinyPortrait, tinyLandscape, cover, landscape, expanded, portrait, tablet,
      duoOuter, duoOuterWide, duoInner, duoInnerWide,
    ] {
      let panel = layout.panelSize(atlas: false)
      let offset: CGFloat = layout.showsExpandedControls ? layout.panelTop : 8
      precondition(panel.height + offset <= layout.size.height)
      precondition(panel.width <= layout.size.width)
      precondition(layout.panelSize(atlas: true).height <= layout.size.height)
      precondition(layout.mapSide <= min(layout.size.width, layout.size.height))
      for detail in DetailLevel.allCases {
        let low = CityRenderBudget(
          size: layout.size, scale: 3, detail: detail, conservingPower: true)
        precondition(low.samples == 1 && low.pixels.width * low.pixels.height <= 850_000)
        let expected = layout.size.width / layout.size.height
        precondition(abs(low.pixels.width / low.pixels.height - expected) < 0.01)
      }
    }
    let balanced = CityRenderBudget(
      size: expanded.size, scale: 3, detail: .auto, conservingPower: false)
    precondition(
      balanced.samples == 1 && balanced.pixels.width * balanced.pixels.height <= 1_200_000)
    let high = CityRenderBudget(
      size: expanded.size, scale: 3, detail: .high, conservingPower: false)
    precondition(high.samples == 4 && high.pixels.width > balanced.pixels.width)
  }

  private static func checkTemplates() throws {
    let starter = City(starter: true)
    precondition(starter.money == 4500)
    precondition(starter.lastEarnedMilestones.isEmpty)
    for milestone in POPULATION_MILESTONES where starter.peak >= milestone.pop {
      precondition(starter.claimedMilestones.contains(milestone.pop))
    }

    let data = try Data(contentsOf: URL(fileURLWithPath: "Generated/atlas.json"))
    guard let atlas = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
    else {
      throw CityCodecError.invalid("Expected a dictionary of regional cities")
    }
    precondition(Set(atlas.keys) == Set(["nyc", "sf", "sea", "la"]))
    for (id, template) in atlas {
      let city = try City.load(dictionary: template)
      precondition(city.terrainId == id)
      precondition(city.lastEarnedMilestones.isEmpty)
      for milestone in POPULATION_MILESTONES {
        precondition(city.claimedMilestones.contains(milestone.pop))
      }
      let airport = city.type.firstIndex(of: UInt8(TILE.AIRPORT))
      let port = city.type.firstIndex(of: UInt8(TILE.SEAPORT))
      guard let airport, let port else {
        throw CityCodecError.invalid("Missing transport site in \(id)")
      }
      precondition(Sites.siteSize(Int(city.site[airport])) == 8)
      precondition(Sites.siteSize(Int(city.site[port])) == 4)
      let restored = try City.load(city.save())
      precondition(restored.site == city.site && restored.type == city.type)
      precondition(restored.stats.pop == city.stats.pop)
      precondition(restored.claimedMilestones == city.claimedMilestones)
    }
  }

  private static func checkWaterRulesAndLegacyPipes() throws {
    let tile = kGridMid * kGridN + kGridMid
    let towerTile = 70 * kGridN + 70
    let farRoad = 74 * kGridN + 88
    let farZone = 75 * kGridN + 88

    // Build a city with a water tower, power, distant road/zone, and a legacy pipe.
    let seed = City(starter: false)
    precondition(seed.build(TILE.POWER, 70 * kGridN + 71).error.isEmpty)
    precondition(seed.build(TILE.WATER, towerTile).error.isEmpty)
    precondition(seed.build(TILE.ROAD, farRoad).error.isEmpty)
    precondition(seed.build(TILE.RES, farZone).error.isEmpty)

    if ZoneboroughRules.advanced {
      let funds = seed.money
      let placement = seed.build(TILE.WATER_PIPE, tile)
      precondition(placement.error.isEmpty && seed.stats.pipes == 1)
      precondition(seed.watered[farZone] == 0)
      precondition(!seed.constructionBlocker(farZone).isEmpty)
      let saved = try City.load(seed.save())
      precondition(saved.pipe[tile] == 1 && saved.money == funds - placement.cost)
      let undone = seed.undo()
      precondition(undone && seed.pipe[tile] == 0 && seed.money == funds)
      return
    }

    // Normal mode: pipe tool is gated, water coverage is automatic, and legacy pipes stay intact.
    let blockedPipe = seed.build(TILE.WATER_PIPE, tile)
    precondition(!blockedPipe.error.isEmpty)
    precondition(seed.watered[farZone] == 1)
    precondition(seed.constructionBlocker(farZone).isEmpty)

    // Inject legacy pipe data into an encoded save dictionary and reload in normal mode.
    guard
      let rawData = seed.save().data(using: .utf8),
      var dict = try JSONSerialization.jsonObject(with: rawData, options: []) as? [String: Any]
    else {
      throw CityCodecError.invalid("Failed to serialize test city")
    }
    var legacyPipes = [UInt8](repeating: 0, count: kGridLen)
    legacyPipes[tile] = 1
    dict["pipe"] = CityCodec.encodeRle(legacyPipes)

    let loaded = try City.load(dictionary: dict)
    precondition(loaded.pipe[tile] == 1)
    precondition(loaded.stats.pipes == 0)
    precondition(loaded.watered[farZone] == 1)
    precondition(loaded.constructionBlocker(farZone).isEmpty)

    // Demolishing empty land over a hidden legacy pipe in normal mode must not erase it.
    let clearPipe = loaded.build(TILE.CLEAR, tile)
    precondition(!clearPipe.error.isEmpty)
    let resaved = try City.load(loaded.save())
    precondition(resaved.pipe[tile] == 1)
  }

  private static func checkIntercityAndBorderRules() throws {
    let borderRoad = 70 * kGridN + 0
    let city = City(starter: true)
    precondition(city.build(TILE.ROAD, borderRoad).error.isEmpty)

    let neighborDict: [String: Any] = [
      "name": "Bayport",
      "mode": "road",
      "pop": 12_000,
      "jobs": 7_500,
      "iJobs": 2_500,
      "cJobs": 5_000,
      "roads": 120,
      "traffic": 18,
      "rail": 4,
    ]

    guard
      let rawData = city.save().data(using: .utf8),
      var dict = try JSONSerialization.jsonObject(with: rawData, options: []) as? [String: Any]
    else {
      throw CityCodecError.invalid("Failed to serialize intercity test city")
    }
    dict["neighbors"] = [neighborDict]

    let loaded = try City.load(dictionary: dict)
    precondition(loaded.neighbors.count == 1 && loaded.neighbors[0].name == "Bayport")

    if ZoneboroughRules.advanced {
      precondition(loaded.stats.borderRoads == 1)
      precondition(loaded.stats.regional.links.count == 1)
      precondition(loaded.stats.regional.revenue > 0)
    } else {
      precondition(loaded.stats.borderRoads == 0)
      precondition(loaded.stats.regional == .empty)
      precondition(Intercity.intercity(Intercity.census(loaded), loaded.neighbors) == .empty)
      let reloaded = try City.load(loaded.save())
      precondition(reloaded.neighbors.count == 1 && reloaded.neighbors[0].name == "Bayport")

      let storage = InMemoryStorage()
      let regions = Regions(storage: storage, home: loaded) { _ in City(starter: false) }
      var didThrow = false
      do {
        _ = try regions.link("nyc", .road)
      } catch {
        didThrow = true
      }
      precondition(didThrow)
    }
  }

  private static func checkPopulationMilestones() throws {
    let city = City(starter: false)
    precondition(city.peak == 0 && city.claimedMilestones.isEmpty)
    precondition(city.lastEarnedMilestones.isEmpty)

    let clockPreview = city.quote(TILE.CLOCK_TOWER, 71 * kGridN + 70)
    if ZoneboroughRules.advanced {
      precondition(clockPreview.error.isEmpty)
    } else {
      precondition(!clockPreview.error.isEmpty)
    }

    // Drive each threshold directly so changes in traffic or housing demand cannot
    // turn a reward regression check into a probabilistic city growth test.
    let grants = [500, 1_000, 2_500, 5_000]
    for (index, threshold) in [500, 1_000, 5_000, 10_000].enumerated() {
      city.peak = threshold - 1
      city.tick()
      precondition(city.lastEarnedMilestones.isEmpty)
      precondition(!city.claimedMilestones.contains(threshold))
      city.peak = threshold
      let before = city.money + city.stats.net
      city.tick()
      let expectedGrant = ZoneboroughRules.advanced ? 0 : grants[index]
      precondition(city.money == before + expectedGrant)
      precondition(city.claimedMilestones.contains(threshold))
      precondition(city.lastEarnedMilestones.map(\.pop) == (ZoneboroughRules.advanced ? [] : [threshold]))
      let reward = POPULATION_MILESTONES[index]
      guard let tool = reward.unlockToolId else { preconditionFailure("Missing landmark") }
      precondition(TOOLS[tool].unlock == (ZoneboroughRules.advanced ? 0 : threshold))
      precondition(city.quote(tool, 71 * kGridN + 70).error.isEmpty)
      precondition(city.build(TILE.ROAD, 74 * kGridN + 75).error.isEmpty)
      precondition(city.undo())
      precondition(city.claimedMilestones.contains(threshold))
      let afterUndo = city.money + city.stats.net
      city.tick()
      precondition(city.lastEarnedMilestones.isEmpty && city.money == afterUndo)
    }

    // Save/load must preserve claimed milestones and never re-grant.
    let reloaded = try City.load(city.save())
    precondition(reloaded.claimedMilestones == city.claimedMilestones)
    let reloadMoney = reloaded.money
    let reloadNet = reloaded.stats.net
    reloaded.tick()
    precondition(reloaded.lastEarnedMilestones.isEmpty)
    precondition(reloaded.money == reloadMoney + reloadNet)
  }
}
