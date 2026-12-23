import Foundation

// MARK: Types

struct TrafficNode: Equatable {
  var i: Int
  var code: Int
  var type: Int
  var high: Bool
  var time: Int
  var cap: Double
}

struct LotAddress: LotCoord, Equatable {
  var x: Int
  var z: Int
  var near: [Int]
  var hub: Int
  var key: Int
}

struct ShortestPathTree {
  var distance: [Int32]
  var parent: [Int32]
  var order: [Int32]
}

final class TrafficDistrict {
  var inbound: ShortestPathTree
  var outbound: ShortestPathTree
  var jobs: Double

  init(inbound: ShortestPathTree, outbound: ShortestPathTree, jobs: Double = 0) {
    self.inbound = inbound
    self.outbound = outbound
    self.jobs = jobs
  }
}

final class TrafficNetwork {
  var nodes: [TrafficNode]
  var addresses: [LotAddress]
  var districts: [Int: TrafficDistrict]
  var commute: CommuteModel
  var homes: [Double]
  var weights: [Double]
  var load: [Double]
  var work: [Double]
  var strandedLoad: [Double]
  var hasHomeNode: [UInt8]

  init(
    nodes: [TrafficNode],
    addresses: [LotAddress],
    districts: [Int: TrafficDistrict],
    commute: CommuteModel
  ) {
    let count = nodes.count
    self.nodes = nodes
    self.addresses = addresses
    self.districts = districts
    self.commute = commute
    self.homes = [Double](repeating: 0, count: count)
    self.weights = [Double](repeating: 0, count: count)
    self.load = [Double](repeating: 0, count: count)
    self.work = [Double](repeating: 0, count: count)
    self.strandedLoad = [Double](repeating: 0, count: count)
    self.hasHomeNode = [UInt8](repeating: 0, count: count)
  }
}

struct TrafficSummary: Equatable {
  var traffic: Int
  var peakTrips: Int
  var railCommuters: Int
  var hotspots: Int
  var worst: Int
}

// MARK: Traffic Simulation

enum TrafficSim {
  private static let steps: [Int] = [1, kGridN, -1, -kGridN]

  @inline(__always)
  private static func weight(_ t: Int) -> Int {
    if t == 47 { return 1 }
    if t >= 14 { return 2 }
    if t == 13 { return 3 }
    if t == 12 { return 4 }
    return 5
  }

  @inline(__always)
  private static func isResidentialOnly(_ t: Int) -> Bool {
    t == 2 || t == 10 || t == 29
  }

  // Dijkstra from all job access points in one district. Use small integer
  // travel times and bucket queues, so rebuilding the network stays bounded.
  // Parents point back toward employment; reversed order aggregates commuters
  // from thousands of lots in a single pass, rather than routing every person.
  private static func tree(
    _ edges: [[Int]],
    _ nodes: [TrafficNode],
    _ roots: [Int]
  ) -> ShortestPathTree {
    let n = nodes.count
    var distance = [Int32](repeating: -1, count: n)
    var parent = [Int32](repeating: -1, count: n)
    var order: [Int32] = []
    order.reserveCapacity(n)
    var buckets: [[Int]] = [[]]
    for root in roots {
      distance[root] = 0
      buckets[0].append(root)
    }
    var cost = 0
    while cost < buckets.count {
      let batch = buckets[cost]
      if !batch.isEmpty {
        buckets[cost] = []
        let cost32 = Int32(cost)
        for a in batch {
          if distance[a] != cost32 { continue }
          order.append(Int32(a))
          for b in edges[a] {
            let next = cost + nodes[b].time
            let next32 = Int32(next)
            if distance[b] != -1 && distance[b] <= next32 { continue }
            parent[b] = Int32(a)
            distance[b] = next32
            if next >= buckets.count {
              buckets.append(contentsOf: repeatElement([], count: next - buckets.count + 1))
            }
            buckets[next].append(b)
          }
        }
      }
      cost += 1
    }
    return ShortestPathTree(distance: distance, parent: parent, order: order)
  }

  @inline(__always)
  private static func coverage(_ table: [Int32], _ x: Int, _ z: Int, _ radius: Int) -> Bool {
    let left = max(0, x - radius)
    let right = min(kGridN, x + radius + 1)
    let a = max(0, z - radius) * kSatStride
    let b = min(kGridN, z + radius + 1) * kSatStride
    return Int(table[b + right]) - Int(table[b + left]) - Int(table[a + right])
      + Int(table[a + left]) > 0
  }

  @inline(__always)
  private static func attraction(_ a: Int, _ d: TrafficDistrict) -> Double {
    let inward = d.inbound.distance[a]
    let outward = d.outbound.distance[a]
    if inward == -1 || outward == -1 { return 0 }
    let distance = 42.0 + Double(inward + outward) * 0.5
    return d.jobs / (distance * distance)
  }

  // Each surface tile and each elevated tile have different graph nodes. Only
  // genuine ramp endpoints switch layers. No phantom shortcut under a bridge.
  static func createTrafficNetwork(_ city: City, _ capacity: [Double]) -> TrafficNetwork {
    var nodes: [TrafficNode] = []
    var id = [Int32](repeating: -1, count: kGridLen * 2)

    func add(_ i: Int, _ type: Int, _ high: Bool) {
      let code = high ? i + kGridLen : i
      id[code] = Int32(nodes.count)
      nodes.append(
        TrafficNode(i: i, code: code, type: type, high: high, time: weight(type), cap: capacity[type])
      )
    }

    for i in 0..<kGridLen {
      let t = Int(city.type[i])
      if RoadTopology.isStreet(t) { add(i, t, false) }
      if city.over[i] != 0 { add(i, 15, true) }
    }

    var out = [[Int]](repeating: [], count: nodes.count)
    var back = [[Int]](repeating: [], count: nodes.count)

    func connect(_ a: Int, _ b: Int) {
      if a < 0 || b < 0 { return }
      out[a].append(b)
      back[b].append(a)
    }

    for a in 0..<nodes.count {
      let node = nodes[a]
      let i = node.i
      let code = node.code
      let type = node.type
      let high = node.high
      let rowI = i / kGridN
      for k in 0..<4 {
        let step = steps[k]
        let j = i + step
        if j < 0 || j >= kGridLen || (k % 2 == 0 && rowI != j / kGridN) { continue }
        if !high {
          if type == 12 && Int(city.dir[i]) != k { continue }
          if Int(city.type[j]) == 12 && Int(city.dir[j]) == ((k + 2) & 3) { continue }
          let crossAxis = (k % 2) + 1
          if Int(city.crossing[i]) == crossAxis || Int(city.crossing[j]) == crossAxis { continue }
        }
        connect(a, Int(id[code + step]))
      }
      if high, let link = RoadTopology.freewayLink(city, i) {
        let targetId = Int(id[link.target])
        connect(a, targetId)
        connect(targetId, a)
      }
    }

    // Address the nearest frontage of each occupied lot or campus. Equidistant
    // frontages share arrivals. Transit relief is evaluated per connected network.
    var addresses: [LotAddress] = []
    var destinations: [Int: Set<Int>] = [:]
    let satTransit = city.satTransit

    for i in 0..<kGridLen {
      let type = Int(city.type[i])
      let siteCode = Int(city.site[i])
      if city.level[i] == 0
        || (!isZone(type) && !(type >= 23 && type <= 28) && type < 38)
        || !Sites.isAnchor(siteCode)
      {
        continue
      }
      let x = i % kGridN
      let z = i / kGridN
      let size = Sites.siteSize(siteCode)
      var near: [Int] = []
      var best = Int.max
      let v0 = max(0, z - 2)
      let v1 = min(kGridN - 1, z + size + 1)
      let u0 = max(0, x - 2)
      let u1 = min(kGridN - 1, x + size + 1)
      let xEnd = x + size - 1
      let zEnd = z + size - 1
      for v in stride(from: v0, through: v1, by: 1) {
        let row = v * kGridN
        let dz = max(0, max(z - v, v - zEnd))
        for u in stride(from: u0, through: u1, by: 1) {
          let n = Int(id[row + u])
          if n < 0 { continue }
          let dx = max(0, max(x - u, u - xEnd))
          let d = dx * dx + dz * dz
          if d < best {
            best = d
            near.removeAll(keepingCapacity: true)
          }
          if d == best { near.append(n) }
        }
      }
      let hub = coverage(satTransit, x, z, 10) ? 1 : 0
      let key = (x / 12) + 16 * (z / 12)
      addresses.append(LotAddress(x: x, z: z, near: near, hub: hub, key: key))
      if !near.isEmpty && !isResidentialOnly(type) {
        for a in near {
          destinations[key, default: Set<Int>()].insert(a)
        }
      }
    }

    // Coarsen only when necessary. Maximum sixteen destination fields, even
    // for a fully built map. Preserve local coverage for small cities.
    var side = 12
    while destinations.count > 16 {
      side *= 2
      let keys = Set(destinations.keys)
      destinations.removeAll(keepingCapacity: true)
      for idx in 0..<addresses.count {
        let lot = addresses[idx]
        let isJob =
          keys.contains(lot.key)
          && !lot.near.isEmpty
          && !isResidentialOnly(Int(city.type[lot.z * kGridN + lot.x]))
        let newKey = (lot.x / side) + 16 * (lot.z / side)
        addresses[idx].key = newKey
        if !isJob { continue }
        for nodeId in lot.near {
          destinations[newKey, default: Set<Int>()].insert(nodeId)
        }
      }
    }

    var districts: [Int: TrafficDistrict] = [:]
    districts.reserveCapacity(destinations.count)
    for key in destinations.keys.sorted() {
      let roots = destinations[key]!.sorted()
      districts[key] = TrafficDistrict(
        inbound: tree(back, nodes, roots),
        outbound: tree(out, nodes, roots),
        jobs: 0
      )
    }

    let commute: CommuteModel
    if let existing = city.commuteModel {
      commute = existing
    } else {
      let created = CommuteSim.createCommuteModel()
      city.commuteModel = created
      commute = created
    }
    CommuteSim.buildCommuteIndex(commute, addresses, city.activeStops, city.compMeta)

    return TrafficNetwork(
      nodes: nodes,
      addresses: addresses,
      districts: districts,
      commute: commute
    )
  }

  static func assignTraffic(_ city: City, _ network: TrafficNetwork) -> TrafficSummary {
    let nodes = network.nodes
    let nodeCount = nodes.count
    let addresses = network.addresses
    let districts = network.districts
    let districtKeys = districts.keys.sorted()
    let commuteModel = network.commute

    if !commuteModel.evaluated {
      CommuteSim.evaluateCommuteService(
        commuteModel,
        city,
        addresses,
        city.compMeta,
        city.routableRes
      )
    }

    for a in 0..<nodeCount {
      network.homes[a] = 0
      network.weights[a] = 0
      network.load[a] = 0
      network.strandedLoad[a] = 0
      network.hasHomeNode[a] = 0
    }
    for i in 0..<kGridLen {
      city.traffic[i] = 0
      city.trips[i] = 0
      city.elevatedTraffic[i] = 0
    }
    for key in districtKeys {
      districts[key]!.jobs = 0
    }

    let totalPop = commuteModel.totalPop
    let totalJobs = commuteModel.totalJobs

    for s in 0..<addresses.count {
      let addr = addresses[s]
      if addr.near.isEmpty { continue }
      let jobs = commuteModel.lotJobs[s]
      if jobs > 0, let dist = districts[addr.key] {
        dist.jobs += jobs
      }
      if commuteModel.lotPop[s] > 0 {
        for m in 0..<addr.near.count {
          network.hasHomeNode[addr.near[m]] = 1
        }
      }
    }

    for key in districtKeys {
      let d = districts[key]!
      if d.jobs == 0 { continue }
      for a in 0..<nodeCount {
        if network.hasHomeNode[a] != 0 {
          network.weights[a] += attraction(a, d)
        }
      }
    }

    var stranded = 0.0
    var commuters = 0.0
    var railCommuters = 0.0
    let hasDistricts = !districts.isEmpty

    for s in 0..<addresses.count {
      let addr = addresses[s]
      let near = addr.near
      let residents = commuteModel.lotPop[s]
      let jobs = commuteModel.lotJobs[s]

      let railRes = commuteModel.lotRailShare[s]
      let busRes = commuteModel.lotBusShare[s]
      let railFit = commuteModel.lotRailFit[s]
      let railJob = commuteModel.lotRailJobShare[s]
      let busJob = commuteModel.lotBusJobShare[s]

      let hubRes = (addr.hub != 0 && totalJobs > 0) ? 0.08 : 0.0
      let hubJob = (addr.hub != 0 && totalPop > 0) ? 0.08 : 0.0

      var hasRoadJob = false
      for m in 0..<near.count {
        if network.weights[near[m]] > 0 {
          hasRoadJob = true
          break
        }
      }

      let railBridgeOnly = !hasRoadJob && hasDistricts && !near.isEmpty && railFit > 0
      let cap = railBridgeOnly ? 0.88 : 0.68
      let rawRailCommute = railBridgeOnly ? max(railRes, 0.8 * railFit) : railRes
      let railCommuteShare = min(cap, rawRailCommute)
      let otherCommuteShare = min(cap - railCommuteShare, busRes + hubRes)
      let commuteShare = railCommuteShare + otherCommuteShare

      let clampedRailRes = min(0.68, railRes)
      let clampedRailJob = min(0.68, railJob)
      let railResErrand = clampedRailRes * 0.5
      let otherResErrand = min(0.68 - clampedRailRes, busRes + hubRes) * 0.5
      let railJobErrand = clampedRailJob * 0.5
      let otherJobErrand = min(0.68 - clampedRailJob, busJob + hubJob) * 0.5

      // Estimate peak-hour commutes, shopping, deliveries and service traffic.
      let commute = residents * 0.14 * (1.0 - commuteShare)
      let errands =
        residents * 0.043 * (1.0 - railResErrand - otherResErrand)
        + jobs * 0.067 * (1.0 - railJobErrand - otherJobErrand)
      commuters += commute + errands
      railCommuters +=
        residents * 0.14 * railCommuteShare
        + residents * 0.043 * railResErrand
        + jobs * 0.067 * railJobErrand

      if near.isEmpty {
        stranded += commute + errands
        continue
      }

      let invNear = 1.0 / Double(near.count)
      let commuteEach = commute * invNear
      let errandEach = errands * invNear
      let strandFactor = railBridgeOnly ? max(0.0, 1.0 - railFit) : 1.0
      for m in 0..<near.count {
        let a = near[m]
        network.homes[a] += commuteEach
        network.strandedLoad[a] += commuteEach * strandFactor
        network.load[a] += errandEach
      }
    }

    // Distribute trips by reachable jobs and inverse squared travel time.
    // Both directions must exist: a one-way dead end is not a return commute.
    for a in 0..<nodeCount {
      if network.homes[a] != 0 && network.weights[a] == 0 {
        network.load[a] += network.homes[a]
        if hasDistricts { stranded += network.strandedLoad[a] }
      }
    }

    for key in districtKeys {
      let d = districts[key]!
      for dirIdx in 0..<2 {
        let sp = dirIdx == 0 ? d.inbound : d.outbound
        let parent = sp.parent
        let order = sp.order
        for a in 0..<nodeCount {
          network.work[a] = 0
        }
        for k in stride(from: order.count - 1, through: 0, by: -1) {
          let a = Int(order[k])
          let h = network.homes[a]
          let w = network.weights[a]
          if h != 0 && w != 0 {
            network.work[a] += (h * 0.5 * attraction(a, d)) / w
          }
          let wa = network.work[a]
          network.load[a] += wa
          let p = Int(parent[a])
          if p >= 0 {
            network.work[p] += wa
          }
        }
      }
    }

    var delay = 0.0
    var total = 0.0
    var hotspots = 0
    var worst = 0
    for a in 0..<nodeCount {
      let node = nodes[a]
      let la = network.load[a]
      let ratio = node.cap > 0 ? la / node.cap : 0.0
      let congestion = clamp(Int(floor((100.0 * ratio) / (ratio + 1.1) + 0.5)), 0, 100)
      if node.high {
        city.elevatedTraffic[node.i] = UInt8(congestion)
      } else {
        city.traffic[node.i] = UInt8(congestion)
      }
      city.trips[node.i] += Float(la)
      if congestion >= 70 { hotspots += 1 }
      if congestion > worst { worst = congestion }
      delay += Double(congestion) * la
      total += la
    }

    for i in 0..<kGridLen {
      city.localTraffic[i] = 0
    }
    for addr in addresses {
      if addr.near.isEmpty { continue }
      var sum = 0
      for a in addr.near {
        sum += Int(city.traffic[nodes[a].i])
      }
      let avg = Int(floor(Double(sum) / Double(addr.near.count) + 0.5))
      city.localTraffic[addr.z * kGridN + addr.x] = UInt8(clamp(avg, 0, 255))
    }

    commuteModel.evaluated = false
    let blocked = commuters != 0 ? stranded / commuters : 0.0
    let avgDelay = total != 0 ? delay / total : 0.0
    return TrafficSummary(
      traffic: min(100, Int(floor(avgDelay * (1.0 - blocked) + 100.0 * blocked + 0.5))),
      peakTrips: Int(floor(commuters + 0.5)),
      railCommuters: max(0, Int(floor(railCommuters + 0.5))),
      hotspots: hotspots,
      worst: worst
    )
  }
}
