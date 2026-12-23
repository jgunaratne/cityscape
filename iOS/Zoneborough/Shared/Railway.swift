import Foundation

// MARK: Types

struct ActiveStop: Equatable, Hashable {
  var idx: Int
  var kind: Int
  var compIdx: Int
}

struct CompMeta: Equatable, Hashable {
  var kind: Int
  var stopCount: Int
  var express: Double?
  var hasTrain: Bool?
  var hasSubway: Bool?

  init(
    kind: Int,
    stopCount: Int,
    express: Double? = nil,
    hasTrain: Bool? = nil,
    hasSubway: Bool? = nil
  ) {
    self.kind = kind
    self.stopCount = stopCount
    self.express = express
    self.hasTrain = hasTrain
    self.hasSubway = hasSubway
  }
}

// MARK: Railway Graph and Service

enum Railway {
  private static let steps: [Int] = [1, kGridN, -1, -kGridN]

  @inline(__always)
  private static func track(_ city: City, _ i: Int) -> Bool {
    let t = Int(city.type[i])
    return t == 17 || t == 18 || city.crossing[i] != 0
  }

  @inline(__always)
  private static func inBounds(_ i: Int, _ j: Int) -> Bool {
    j >= 0 && j < kGridLen && (abs(i - j) == kGridN || (i / kGridN) == (j / kGridN))
  }

  private static func links(_ city: City, _ i: Int, _ underground: Bool) -> [Int] {
    var result: [Int] = []
    let crossI = Int(city.crossing[i])
    for d in steps {
      let j = i + d
      if !inBounds(i, j) { continue }
      if underground {
        if city.under[j] != 0 { result.append(j) }
        continue
      }
      let axis = abs(d) == 1 ? 1 : 2
      let crossJ = Int(city.crossing[j])
      if track(city, j)
        && (crossI == 0 || crossI == axis)
        && (crossJ == 0 || crossJ == axis)
      {
        result.append(j)
      }
    }
    return result
  }

  // The same map drives service coverage and vehicle animation. A tunnel passing
  // under a through track stays independent unless the player puts a portal there.
  static func railway(_ city: City) -> [Int: [Int]] {
    let terrain = city.terrain
    var graph: [Int: [Int]] = [:]

    for i in 0..<kGridLen {
      city.portals[i] = 0
    }
    for i in 0..<kGridLen {
      let u = Int(city.under[i])
      if u == 37 {
        city.portals[i] = 1
      } else if Int(city.type[i]) == 17 && u == 19 && !terrain.water(i % kGridN, i / kGridN) {
        let a = links(city, i, false)
        let b = links(city, i, true)
        if a.count == 1 && b.count == 1 && a[0] != b[0] {
          city.portals[i] = 1
        }
      }
    }

    @inline(__always)
    func underground(_ i: Int) -> Int {
      city.portals[i] != 0 ? i : i + kGridLen
    }

    for i in 0..<kGridLen {
      if track(city, i) {
        graph[i] = links(city, i, false)
      }
      if city.under[i] != 0 {
        let id = underground(i)
        var neighbors = graph[id] ?? []
        let underLinks = links(city, i, true)
        for j in underLinks {
          neighbors.append(underground(j))
        }
        graph[id] = neighbors
      }
    }

    for i in 0..<kGridLen {
      city.railRamps[i] = 0
    }
    let twoGrid = 2 * kGridLen
    for i in 0..<kGridLen {
      let v = Int(city.viaduct[i])
      if v == 0 { continue }
      var elevated: [Int] = []
      var nodes: [Int] = []
      for d in steps {
        let j = i + d
        if inBounds(i, j) && city.viaduct[j] != 0 {
          elevated.append(d)
          nodes.append(twoGrid + j)
        }
      }
      let t = Int(city.type[i])
      let canRamp =
        elevated.count == 1
        && v != 18
        && v != 62
        && !terrain.water(i % kGridN, i / kGridN)
        && (t == 0 || t == 17)
      if canRamp {
        let next = i - elevated[0]
        if inBounds(i, next)
          && track(city, next)
          && city.viaduct[next] == 0
          && city.crossing[next] == 0
        {
          nodes.append(next)
          graph[next]?.append(twoGrid + i)
          city.railRamps[i] = Int16(next - i)
        }
      }
      graph[twoGrid + i] = nodes
    }
    return graph
  }

  static func collectRailService(
    _ city: City,
    _ meta: inout [CompMeta],
    _ active: inout [ActiveStop],
    _ train: inout [Int32],
    _ subway: inout [Int32]
  ) -> Int {
    let graph = railway(city)
    city.railGraph = graph
    var seen = Set<Int>()
    var count = 0
    let twoGrid = 2 * kGridLen

    // Sort keys so component indices and stop ordering are deterministic.
    let starts = graph.keys.sorted()
    for start in starts {
      if seen.contains(start) { continue }
      var queue = [start]
      var stops: [(idx: Int, kind: Int)] = []
      seen.insert(start)
      var fast = 0
      var h = 0
      while h < queue.count {
        let v = queue[h]
        h += 1
        let idx = v % kGridLen
        if v < kGridLen && city.fast[idx] != 0 { fast += 1 }
        let kind: Int
        if v < kGridLen {
          kind = Int(city.type[idx])
        } else if v >= twoGrid {
          kind = Int(city.viaduct[idx])
        } else {
          kind = Int(city.under[idx])
        }
        if kind == 18 || kind == 20 {
          stops.append((idx: idx, kind: kind))
        }
        if let neighbors = graph[v] {
          for j in neighbors where !seen.contains(j) {
            seen.insert(j)
            queue.append(j)
          }
        }
      }
      if stops.count < 2 { continue }
      let compIdx = meta.count
      var hasSubway = false
      var hasTrain = false
      for s in stops {
        if s.kind == 20 { hasSubway = true }
        if s.kind == 18 { hasTrain = true }
      }
      meta.append(
        CompMeta(
          kind: hasSubway ? 20 : 18,
          stopCount: stops.count,
          express: Double(fast) / Double(queue.count),
          hasTrain: hasTrain,
          hasSubway: hasSubway
        )
      )
      for stop in stops {
        active.append(ActiveStop(idx: stop.idx, kind: stop.kind, compIdx: compIdx))
        let satIdx = (stop.idx / kGridN + 1) * kSatStride + (stop.idx % kGridN) + 1
        if stop.kind == 18 {
          train[satIdx] = 1
        } else {
          subway[satIdx] = 1
        }
        count += 1
      }
    }
    return count
  }
}
