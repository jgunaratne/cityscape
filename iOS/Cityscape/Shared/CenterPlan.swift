import Foundation

// MARK: Center Plan Types

struct CenterPlanDraft: Equatable {
  var infill: Bool
  var core: UrbanCoreInfo
  var parcels: [Int: [Int]]
  var parcelOrder: [Int]
  var types: [UInt8]
  var cost: Int
  var residents: Int
  var up: Int
  var down: Int
  var revision: Int
}

// MARK: CenterPlan Namespace

enum CenterPlan {
  // Existing zoning stays untouched until the player approves this preview.
  // An optional infill-only plan never reduces the permitted density of a lot.
  static func centerPlan(_ city: City, _ infill: Bool = false) -> CenterPlanDraft {
    let core = UrbanCore.urbanCore(city)
    var parcels: [Int: [Int]] = [:]
    var parcelOrder: [Int] = []
    var types = city.type
    var cost = 0
    var residents = 0
    var up = 0
    var down = 0

    if core.radius != 0.0 {
      for i in 0..<types.count {
        let before = Int(types[i])
        guard
          let family = densities[zoneGroup(before)],
          city.over[i] == 0,
          city.viaduct[i] == 0,
          city.site[i] == 0
        else {
          continue
        }
        let tier = UrbanCore.preferredTier(core, i % kGridN, i / kGridN) - 1
        guard let current = family.firstIndex(of: before) else { continue }
        if tier == current || (infill && tier < current) { continue }
        guard tier >= 0 && tier < family.count else { continue }
        let next = family[tier]
        if parcels[next] == nil {
          parcels[next] = [i]
          parcelOrder.append(next)
        } else {
          parcels[next]?.append(i)
        }
        types[i] = UInt8(next)
        cost += TOOLS[next].cost
        let lvl = Int(city.level[i])
        if let table = housing[before], lvl >= 0, lvl < table.count {
          residents += table[lvl]
        }
        if tier > current {
          up += 1
        } else {
          down += 1
        }
      }
    }

    return CenterPlanDraft(
      infill: infill,
      core: core,
      parcels: parcels,
      parcelOrder: parcelOrder,
      types: types,
      cost: cost,
      residents: residents,
      up: up,
      down: down,
      revision: city.revision
    )
  }

  static func applyCenterPlan(_ city: City, _ plan: CenterPlanDraft?) -> String {
    guard let plan = plan, city.revision == plan.revision, !plan.parcels.isEmpty else {
      return "Refresh the density preview."
    }
    if city.money < plan.cost {
      return "Not enough funds to rezone this area."
    }
    let keys = plan.parcelOrder.isEmpty ? plan.parcels.keys.sorted() : plan.parcelOrder
    for tool in keys {
      guard let indices = plan.parcels[tool] else { continue }
      let q = city.quote(tool, indices)
      if !q.error.isEmpty || q.tiles.count != indices.count {
        return "A lot has changed. Refresh the preview."
      }
    }
    var changes: [TileSnapshot] = []
    for tool in keys {
      guard let indices = plan.parcels[tool] else { continue }
      _ = city.build(tool, indices)
      if let entry = city.popUndo() {
        changes.append(contentsOf: entry.changes)
      }
    }
    city.pushUndo(UndoEntry(cost: plan.cost, changes: changes))
    return ""
  }
}
