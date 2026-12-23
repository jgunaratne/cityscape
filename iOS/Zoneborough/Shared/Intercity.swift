import Foundation

// MARK: Regional Link Types

enum LinkMode: String, CaseIterable, Codable, Equatable, Hashable {
  case road
  case rail
}

typealias LinkKind = LinkMode

struct LinkSpec: Equatable, Hashable {
  let name: String
  let cost: Int
  let upkeep: Int
  let capacity: Int
}

struct CityCensus: Codable, Equatable, Hashable {
  var pop: Int
  var jobs: Int
  var iJobs: Int
  var cJobs: Int
  var roads: Int
  var traffic: Int
  var rail: Int
}

struct NeighborLink: Codable, Equatable, Hashable {
  var name: String
  var mode: LinkMode
  var pop: Int
  var jobs: Int
  var iJobs: Int
  var cJobs: Int
  var roads: Int
  var traffic: Int
  var rail: Int

  var census: CityCensus {
    CityCensus(
      pop: pop,
      jobs: jobs,
      iJobs: iJobs,
      cJobs: cJobs,
      roads: roads,
      traffic: traffic,
      rail: rail
    )
  }

  func toDictionary() -> [String: Any] {
    [
      "name": name,
      "mode": mode.rawValue,
      "pop": pop,
      "jobs": jobs,
      "iJobs": iJobs,
      "cJobs": cJobs,
      "roads": roads,
      "traffic": traffic,
      "rail": rail,
    ]
  }
}

struct RegionalLinkSummary: Codable, Equatable, Hashable {
  var name: String
  var mode: LinkMode
  var ready: Bool
  var outbound: Int
  var inbound: Int
  var freight: Int
  var net: Int
}

struct RegionalSummary: Codable, Equatable, Hashable {
  var outbound: Int
  var inbound: Int
  var freight: Int
  var revenue: Int
  var upkeep: Int
  var rail: Int
  var links: [RegionalLinkSummary]

  static let empty = RegionalSummary(
    outbound: 0,
    inbound: 0,
    freight: 0,
    revenue: 0,
    upkeep: 0,
    rail: 0,
    links: []
  )
}

enum IntercityError: LocalizedError, Equatable {
  case invalid(String)

  var errorDescription: String? {
    switch self {
    case .invalid(let message): return message
    }
  }
}

// MARK: File-Local Helpers

private let kMaxCensusValue = 50_000_000
private let kRoadSpec = LinkSpec(name: "Road", cost: 1200, upkeep: 24, capacity: 2200)
private let kRailSpec = LinkSpec(name: "Rail", cost: 2800, upkeep: 55, capacity: 8500)

@inline(__always)
private func jsRound(_ x: Double) -> Int {
  Int(floor(x + 0.5))
}

private func readCensusInt(_ rec: [String: Any], _ key: String) -> Int? {
  guard let raw = rec[key], let num = raw as? NSNumber else { return nil }
  if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
  let d = num.doubleValue
  guard d.isFinite, d == floor(d), d >= 0.0, d <= Double(kMaxCensusValue) else {
    return nil
  }
  return Int(d)
}

// MARK: Intercity Namespace

// Regional trips use each city's most recent local census. Only base counts
// cross the boundary; fares and imported jobs cannot recursively compound.
enum Intercity {
  static let linkKinds: [LinkMode: LinkSpec] = [
    .road: kRoadSpec,
    .rail: kRailSpec,
  ]

  static func spec(for mode: LinkMode) -> LinkSpec {
    switch mode {
    case .road: return kRoadSpec
    case .rail: return kRailSpec
    }
  }

  static func census(_ city: City) -> CityCensus {
    let s = city.stats
    var railCount = 0
    for stop in city.activeStops {
      if stop.kind == 18 || stop.kind == 20 {
        railCount += 1
      }
    }
    return CityCensus(
      pop: s.pop,
      jobs: s.jobs,
      iJobs: s.iJobs,
      cJobs: s.cJobs,
      roads: s.roads,
      traffic: s.traffic,
      rail: railCount
    )
  }

  static func readNeighbors(_ value: Any? = nil) throws -> [NeighborLink] {
    guard let value = value else { return [] }
    guard let entries = value as? [Any], entries.count <= 12 else {
      throw IntercityError.invalid("Invalid regional links")
    }
    var result: [NeighborLink] = []
    result.reserveCapacity(entries.count)
    for entry in entries {
      guard
        let rec = entry as? [String: Any],
        let modeRaw = rec["mode"] as? String,
        let mode = LinkMode(rawValue: modeRaw),
        let name = rec["name"] as? String,
        name.utf16.count <= 64,
        let pop = readCensusInt(rec, "pop"),
        let jobs = readCensusInt(rec, "jobs"),
        let iJobs = readCensusInt(rec, "iJobs"),
        let cJobs = readCensusInt(rec, "cJobs"),
        let roads = readCensusInt(rec, "roads"),
        let traffic = readCensusInt(rec, "traffic"),
        let rail = readCensusInt(rec, "rail")
      else {
        throw IntercityError.invalid("Invalid regional census")
      }
      result.append(
        NeighborLink(
          name: name,
          mode: mode,
          pop: pop,
          jobs: jobs,
          iJobs: iJobs,
          cJobs: cJobs,
          roads: roads,
          traffic: traffic,
          rail: rail
        )
      )
    }
    return result
  }

  static func intercity(_ local: CityCensus, _ neighbors: [NeighborLink]) -> RegionalSummary {
    guard ZoneboroughRules.advanced else { return .empty }
    var totals = RegionalSummary.empty
    for remote in neighbors {
      let isRail = remote.mode == .rail
      let route = spec(for: remote.mode)
      let ready =
        isRail
        ? (local.rail >= 2 && remote.rail >= 2)
        : (local.roads > 0 && remote.roads > 0)
      let capacity: Double
      if ready {
        let congestionFactor =
          isRail
          ? 1.0
          : 1.0 - Double(min(100, max(local.traffic, remote.traffic))) * 0.006
        capacity = Double(route.capacity) * congestionFactor
      } else {
        capacity = 0.0
      }

      func commuters(_ a: CityCensus, _ b: CityCensus) -> Int {
        jsRound(min(capacity * 0.5, min(Double(a.pop) * 0.05, Double(b.jobs) * 0.075)))
      }

      let remoteCensus = remote.census
      let outbound = commuters(local, remoteCensus)
      let inbound = commuters(remoteCensus, local)
      let trade =
        Double(min(local.iJobs, remote.cJobs)) * 0.09
        + Double(min(remote.iJobs, local.cJobs)) * 0.09
      let freight = jsRound(min(capacity * 0.3, trade))
      let revenue = jsRound(
        Double(inbound + outbound) * (isRail ? 0.19 : 0.13) + Double(freight) * 0.32
      )

      totals.outbound += outbound
      totals.inbound += inbound
      totals.freight += freight
      totals.revenue += revenue
      totals.upkeep += route.upkeep
      if isRail {
        totals.rail += inbound + outbound
      }
      totals.links.append(
        RegionalLinkSummary(
          name: remote.name,
          mode: remote.mode,
          ready: ready,
          outbound: outbound,
          inbound: inbound,
          freight: freight,
          net: revenue - route.upkeep
        )
      )
    }
    return totals
  }
}
