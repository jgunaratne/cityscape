import Foundation

// MARK: Types

struct TransportPath {
  var ids: [Int]
  var ends: [Float]
  var length: Float
  var rail: Bool
  var loop: Bool
  var elevated: [UInt8]? = nil
  var tunnel: [UInt8]? = nil
  var skyRail: [UInt8]? = nil
  var express: Float = 0
  var maglev: Float = 0
  var stops: [Float]? = nil
}

struct PathPoint: Equatable {
  var x: Float
  var z: Float
  var heading: Float
  var underground: Bool = false
  var skyRail: Bool = false
  var index: Int? = nil
  var elevated: Bool = false
}

struct TrainLine {
  var path: TransportPath
  var metro: Bool
  var rail: Bool
  var low: Float
  var high: Float
  var r: Float
}

// MARK: TransportRoutes

enum TransportRoutes {
  private static let directions: [Int] = [1, kGridN, -1, -kGridN]

  @inline(__always)
  private static func inGrid(_ i: Int, _ j: Int) -> Bool {
    j >= 0 && j < kGridLen && (abs(i - j) == kGridN || (i / kGridN) == (j / kGridN))
  }

  /// Cache actual travel length: a quarter turn is shorter than a straight tile.
  /// The same sampler drives the locomotive, each following coach, and road lanes.
  static func pathFor(
    _ ids: [Int],
    _ rail: Bool,
    _ loop: Bool = false,
    _ elevated: [UInt8]? = nil
  ) -> TransportPath {
    var ends = [Float](repeating: 0, count: ids.count)
    var length: Double = 0
    for k in 0..<ids.count {
      let from: Int? = k > 0 ? ids[k - 1] : (loop ? ids.last : nil)
      let to: Int? = k + 1 < ids.count ? ids[k + 1] : (loop ? ids.first : nil)
      let bend: Bool
      if let f = from, let t = to {
        bend = abs(ids[k] - f) != abs(ids[k] - t)
      } else {
        bend = false
      }
      length += (from == nil || to == nil) ? 0.5 : (bend ? Double.pi / 4.0 : 1.0)
      ends[k] = Float(length)
    }
    return TransportPath(
      ids: ids,
      ends: ends,
      length: Float(length),
      rail: rail,
      loop: loop,
      elevated: elevated
    )
  }

  static func pointOnPath(
    _ path: TransportPath,
    _ distance: Float,
    _ forward: Bool = true,
    _ city: City? = nil
  ) -> PathPoint {
    let ids = path.ids
    guard !ids.isEmpty else {
      return PathPoint(x: 0, z: 0, heading: 0)
    }
    let length = path.length
    let loop = path.loop
    let ends = path.ends
    let pos: Float
    if loop {
      if length > 0 {
        let rem = distance.truncatingRemainder(dividingBy: length)
        pos = (rem + length).truncatingRemainder(dividingBy: length)
      } else {
        pos = 0
      }
    } else {
      pos = clampF(distance, 0, length)
    }

    var l = 0
    var r = ids.count - 1
    while l < r {
      let mid = (l + r) >> 1
      if ends[mid] < pos {
        l = mid + 1
      } else {
        r = mid
      }
    }

    let start: Float = l > 0 ? ends[l - 1] : 0
    let from: Int? = l > 0 ? ids[l - 1] : (loop ? ids.last : nil)
    let to: Int? = l + 1 < ids.count ? ids[l + 1] : (loop ? ids.first : nil)
    let offSurface =
      (path.elevated?.safe(l) ?? 0) != 0
      || (path.skyRail?.safe(l) ?? 0) != 0
      || (path.tunnel?.safe(l) ?? 0) != 0
    let span = ends[l] - start
    let frac: Float = span > 0 ? (pos - start) / span : 0
    let base = RoadCurves.sampleBend(
      offSurface ? nil : city,
      ids[l],
      path.rail,
      from,
      to,
      frac
    )
    var sample = PathPoint(x: base.x, z: base.z, heading: base.heading)
    if !forward { sample.heading += Float.pi }
    if let tunnel = path.tunnel {
      sample.underground = tunnel.safe(l) != 0
      sample.skyRail = (path.skyRail?.safe(l) ?? 0) != 0
      sample.index = ids[l]
    }
    if let elevated = path.elevated {
      sample.elevated = elevated.safe(l) != 0
    }
    return sample
  }

  static func railNeighbors(_ city: City, _ i: Int, _ metro: Bool = false) -> [Int] {
    var links: [Int] = []
    for d in directions {
      let j = i + d
      if !inGrid(i, j) { continue }
      if metro {
        if RoadTopology.isTunnel(city.under.safe(j)) { links.append(j) }
        continue
      }
      let axis = abs(d) == 1 ? 1 : 2
      if !RoadTopology.railAt(city, j) { continue }
      let ci = city.crossing.safe(i)
      let cj = city.crossing.safe(j)
      if (ci != 0 && ci != axis) || (cj != 0 && cj != axis) { continue }
      links.append(j)
    }
    return links
  }

  private static func itinerary(_ links: [Int: [Int]], _ a: Int, _ b: Int) -> [Int] {
    var prev: [Int: Int] = [a: -1]
    var queue: [Int] = [a]
    var head = 0
    while head < queue.count && prev[b] == nil {
      let node = queue[head]
      head += 1
      if let neighbors = links[node] {
        for next in neighbors where prev[next] == nil {
          queue.append(next)
          prev[next] = node
        }
      }
    }
    if prev[b] == nil { return [] }
    var route: [Int] = []
    var j: Int? = b
    while let cur = j, cur != -1 {
      route.append(cur)
      j = prev[cur]
    }
    route.reverse()
    return route
  }

  /// Seed from visible chunks, but follow each connected service through hidden
  /// chunks too. This keeps the endpoints stable while the player pans.
  static func trainLines(
    _ city: City,
    _ seeds: [Int],
    _ metro: Bool = false,
    _ limit: Int = 60
  ) -> [TrainLine] {
    guard let railGraph = city.railGraph else { return [] }
    var lines: [TrainLine] = []
    var seen = Set<Int>()
    let grid = kGridLen

    func isStation(_ i: Int) -> Bool {
      if i >= 2 * grid {
        return city.viaduct.safe(i % grid) == 18
      }
      if i >= grid {
        return city.under.safe(i - grid) == 20
      }
      return city.type.safe(i) == 18
    }

    func add(_ nodes: [Int], _ loop: Bool = false) {
      if nodes.count < 2 || lines.count >= limit { return }
      let ids = nodes.map { $0 % grid }
      var path = pathFor(ids, true, loop)
      path.tunnel = nodes.map { ($0 >= grid && $0 < 2 * grid) ? UInt8(1) : UInt8(0) }
      path.skyRail = nodes.map { $0 >= 2 * grid ? UInt8(1) : UInt8(0) }
      var fastCount = 0
      var maglevCount = 0
      var underground = true
      for v in nodes {
        if v < grid && city.fast.safe(v) != 0 { fastCount += 1 }
        if (v >= 2 * grid && city.viaduct.safe(v % grid) == 62)
          || (v < grid && city.fast.safe(v) == 2)
        {
          maglevCount += 1
        }
        if !(v >= grid && v < 2 * grid) { underground = false }
      }
      path.express = Float(fastCount) / Float(nodes.count)
      path.maglev = Float(maglevCount) / Float(nodes.count)
      var stopDistances: [Float] = []
      for k in 0..<nodes.count {
        if !isStation(nodes[k]) { continue }
        let start: Float = k > 0 ? path.ends[k - 1] : 0
        let end = path.ends[k]
        let pos: Float
        if !loop && k == 0 {
          pos = 0
        } else if !loop && k == nodes.count - 1 {
          pos = path.length
        } else {
          pos = (start + end) * 0.5
        }
        stopDistances.append(pos)
      }
      if !stopDistances.isEmpty {
        path.stops = stopDistances
      }
      lines.append(
        TrainLine(
          path: path,
          metro: underground,
          rail: !underground,
          low: 0,
          high: path.length,
          r: cityHashF(ids[0], ids[ids.count - 1], 5)
        )
      )
    }

    for seed in seeds {
      let root = (metro && city.portals.safe(seed) == 0) ? seed + grid : seed
      if railGraph[root] == nil { continue }
      if lines.count >= limit { break }
      if seen.contains(root) { continue }

      var queue: [Int] = [root]
      var links: [Int: [Int]] = [:]
      var ends: [Int] = []
      var stops: [Int] = []
      seen.insert(root)
      var loop = true
      var h = 0
      while h < queue.count {
        let i = queue[h]
        h += 1
        guard let neighbors = railGraph[i] else { continue }
        if neighbors.count != 2 { loop = false }
        if neighbors.count == 1 { ends.append(i) }
        if isStation(i) { stops.append(i) }
        links[i] = neighbors
        for j in neighbors where !seen.contains(j) {
          queue.append(j)
          seen.insert(j)
        }
      }
      if queue.count < 2 { continue }
      if loop {
        var ids: [Int] = [root]
        var prev = root
        var cur: Int? = links[root]?.first
        while let i = cur, i != root, ids.count < queue.count {
          ids.append(i)
          let next = links[i]?.first(where: { $0 != prev })
          prev = i
          cur = next
        }
        add(ids, true)
        continue
      }

      // Route end-to-end between true line endpoints so trains run through
      // intermediate stations rather than turning around at them.
      var terminals: [Int]
      if ends.count >= 2 {
        terminals = ends
      } else {
        var seenTerminals = Set<Int>()
        terminals = []
        for node in ends where seenTerminals.insert(node).inserted {
          terminals.append(node)
        }
        for node in stops where seenTerminals.insert(node).inserted {
          terminals.append(node)
        }
      }
      if terminals.count < 2, let tail = queue.last {
        terminals = [root, tail]
      }
      var sumX: Double = 0
      var sumZ: Double = 0
      for i in terminals {
        sumX += Double(i % kGridN)
        sumZ += Double((i % grid) / kGridN)
      }
      let cx = sumX / Double(terminals.count)
      let cz = sumZ / Double(terminals.count)
      let indexed = terminals.enumerated().map { idx, node -> (idx: Int, node: Int, angle: Double) in
        let ang = atan2(Double((node % grid) / kGridN) - cz, Double(node % kGridN) - cx)
        return (idx: idx, node: node, angle: ang)
      }
      terminals = indexed.sorted {
        $0.angle != $1.angle ? $0.angle < $1.angle : $0.idx < $1.idx
      }.map { $0.node }

      for k in stride(from: 0, to: terminals.count, by: 2) {
        if lines.count >= limit { break }
        add(itinerary(links, terminals[k], terminals[(k + 1) % terminals.count]))
      }
    }
    return lines
  }

  /// At an intersection traffic continues straight. At an elbow it follows the
  /// only outgoing street, including direction changes on one-way streets, and
  /// crosses freeway ramps between surface type 14 and elevated over 15.
  static func streetPath(
    _ city: City,
    _ start: Int,
    _ along: Bool,
    _ kind: Int
  ) -> TransportPath {
    let one = kind == 12
    let startElev = kind == 15

    func key(_ i: Int, _ elev: Bool) -> Int {
      elev ? i + kGridLen : i
    }

    func dirAt(_ idx: Int) -> Int? {
      let d = city.dir.safe(idx)
      return (d >= 0 && d < directions.count) ? directions[d] : nil
    }

    func nextState(_ i: Int, _ elev: Bool, _ d: Int) -> (j: Int, elev: Bool)? {
      let j = i + d
      if !inGrid(i, j) { return nil }
      if elev {
        if city.over.safe(j) == 15 { return (j: j, elev: true) }
        if let link = RoadTopology.freewayLink(city, i), link.target == j {
          return (j: j, elev: false)
        }
        return nil
      }
      if !one && city.type.safe(i) == 14 && city.over.safe(j) == 15 {
        if let link = RoadTopology.freewayLink(city, j), link.target == i {
          return (j: j, elev: true)
        }
      }
      let tj = city.type.safe(j)
      if one ? (tj == 12) : (RoadTopology.isStreet(tj) && tj != 12) {
        let axis = abs(d) == 1 ? 1 : 2
        if city.crossing.safe(i) != axis && city.crossing.safe(j) != axis {
          return (j: j, elev: false)
        }
      }
      return nil
    }

    var walked = Set<Int>([key(start, startElev)])
    var loop = false

    func trace(_ sign: Int) -> (out: [Int], outElev: [UInt8]) {
      var out: [Int] = []
      var outElev: [UInt8] = []
      var i = start
      var elev = startElev
      var delta = sign * (along ? 1 : kGridN)
      while out.count < 160 {
        var d: Int? = delta
        var next: (j: Int, elev: Bool)? = nil
        if one {
          if sign == 1 {
            d = dirAt(i)
          } else {
            d = directions.first { v in
              nextState(i, elev, v) != nil && dirAt(i + v) == -v
            }
          }
          if let dir = d {
            next = nextState(i, elev, dir)
          }
        } else {
          next = nextState(i, elev, delta)
          if next == nil {
            var bends: [(v: Int, next: (j: Int, elev: Bool))] = []
            for v in directions where v != -delta {
              if let candidate = nextState(i, elev, v) {
                bends.append((v: v, next: candidate))
              }
            }
            if bends.isEmpty { break }
            let pickIdx = jsMod(start + i + (sign < 0 ? 1 : 0), bends.count)
            let turn = bends[pickIdx]
            d = turn.v
            next = turn.next
          }
        }
        guard let step = next, let chosenDir = d else { break }
        i = step.j
        elev = step.elev
        delta = chosenDir
        let k = key(i, elev)
        if walked.contains(k) {
          loop = (i == start && elev == startElev && out.count >= 3)
          break
        }
        walked.insert(k)
        out.append(i)
        outElev.append(elev ? 1 : 0)
      }
      return (out: out, outElev: outElev)
    }

    let fwd = trace(1)
    let bwd = loop ? (out: [Int](), outElev: [UInt8]()) : trace(-1)
    var ids = Array(bwd.out.reversed())
    ids.append(start)
    ids.append(contentsOf: fwd.out)

    var elevArr = Array(bwd.outElev.reversed())
    elevArr.append(startElev ? 1 : 0)
    elevArr.append(contentsOf: fwd.outElev)

    let firstElev = elevArr[0]
    let hasMix = startElev || elevArr.contains { $0 != firstElev }
    return pathFor(ids, false, loop, hasMix ? elevArr : nil)
  }
}
