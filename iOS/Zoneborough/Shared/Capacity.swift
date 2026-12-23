import Foundation

// MARK: Growth Need Types

// Reuses GrowthIssue declared in Protocol.swift.
struct GrowthNeed: Codable, Equatable, Hashable {
  var issue: GrowthIssue
  var reason: String
  var target: Int
  var lackPower: Int
  var lackWater: Int
  var ready: Int
  var isolated: Int
}

typealias GrowthNeeds = GrowthNeed

// MARK: File-Local Helpers

private func formatEnUS(_ value: Int) -> String {
  let digits = String(abs(value))
  let count = digits.count
  guard count > 3 else { return value < 0 ? "-\(digits)" : digits }
  var out = ""
  out.reserveCapacity(count + (count - 1) / 3 + 1)
  if value < 0 { out.append("-") }
  for (i, ch) in digits.enumerated() {
    if i > 0 && (count - i) % 3 == 0 {
      out.append(",")
    }
    out.append(ch)
  }
  return out
}

// MARK: Capacity Namespace

enum Capacity {
  // Construction needs the first residents of a new building to fit, not just
  // today's population. Count only lots that can actually reach a road.
  static func growthNeeds(_ city: City) -> GrowthNeed? {
    let s = city.stats
    let pop = s.pop
    let power = s.power
    let water = s.water
    let happy = s.happy

    var ready = 0
    var waiting = 0
    var isolated = 0
    for i in 0..<city.type.count {
      let t = Int(city.type[i])
      if !isZone(t) || city.level[i] != 0 { continue }
      if city.access[i] == 0 {
        isolated += 1
        continue
      }
      ready += 1
      if let table = housing[t], table.count > 1 {
        waiting += table[1]
      }
    }

    if pop == 0 && ready == 0 && isolated == 0 { return nil }
    let target = max(1, pop + waiting)
    let lackPower = max(0, target - power)
    let lackWater = max(0, target - water)

    var deficits: [String] = []
    if lackPower != 0 { deficits.append("power") }
    if lackWater != 0 { deficits.append("water") }

    let issue: GrowthIssue
    if !deficits.isEmpty {
      issue = .utilities
    } else if isolated != 0 {
      issue = .access
    } else if happy < 38 {
      issue = .happiness
    } else {
      return nil
    }

    let reason: String
    switch issue {
    case .utilities:
      reason = "More \(deficits.joined(separator: " and ")) needed for \(formatEnUS(target)) residents."
    case .access:
      let noun = isolated == 1 ? "lot needs" : "lots need"
      reason = "\(isolated) zoned \(noun) a nearby road."
    case .happiness:
      reason = "Happiness is \(happy)%. New buildings need 38%."
    }

    return GrowthNeed(
      issue: issue,
      reason: reason,
      target: target,
      lackPower: lackPower,
      lackWater: lackWater,
      ready: ready,
      isolated: isolated
    )
  }
}
