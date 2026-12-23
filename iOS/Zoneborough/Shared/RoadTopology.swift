import Foundation

// MARK: Types

struct FreewayLink: Equatable, Hashable {
  var i: Int
  var target: Int
  var dir: Int
  var along: Bool
  var axis: Int
  var tiles: [Int]
}

// MARK: Road Topology

enum RoadTopology {
  private static let dirs: [Int] = [1, -1, kGridN, -kGridN]

  @inline(__always)
  static func isStreet(_ t: Int) -> Bool {
    t == 1 || (t >= 12 && t <= 14) || t == 47
  }

  @inline(__always)
  static func isRail(_ t: Int) -> Bool {
    t == 17 || t == 18
  }

  @inline(__always)
  static func isTunnel(_ t: Int) -> Bool {
    t == 19 || t == 20 || t == 37
  }

  @inline(__always)
  static func railAt(_ city: City, _ i: Int) -> Bool {
    isRail(city.type.safe(i)) || city.crossing.safe(i) != 0
  }

  // Normalize a street to local coordinates, with its length along `a`.
  // On straight one-way streets the local positive axis follows the drag.
  static func axis(_ city: City, _ x: Int, _ z: Int, _ i: Int, _ t: Int) -> Bool {
    let cross = city.crossing.safe(i)
    if cross != 0 {
      if isRail(t) { return cross == 1 }
      if isStreet(t) { return cross == 2 }
    }
    if t == 12 {
      return (city.dir.safe(i) % 2) == 0
    }
    if isRail(t) {
      let ew =
        (x > 0 && railAt(city, i - 1) && city.crossing.safe(i - 1) != 2)
        || (x < kGridN - 1 && railAt(city, i + 1) && city.crossing.safe(i + 1) != 2)
      let ns =
        (z > 0 && railAt(city, i - kGridN) && city.crossing.safe(i - kGridN) != 1)
        || (z < kGridN - 1 && railAt(city, i + kGridN) && city.crossing.safe(i + kGridN) != 1)
      return ew || !ns
    }
    let data: [UInt8]
    let connects: (Int) -> Bool
    if t == 15 {
      data = city.over
      connects = { $0 == 15 }
    } else if isTunnel(t) {
      data = city.under
      connects = isTunnel
    } else {
      data = city.type
      connects = isStreet
    }
    return (x > 0 && connects(data.safe(i - 1)))
      || (x < kGridN - 1 && connects(data.safe(i + 1)))
      || !((z > 0 && connects(data.safe(i - kGridN)))
        || (z < kGridN - 1 && connects(data.safe(i + kGridN))))
  }

  @inline(__always)
  static func stepInBounds(_ i: Int, _ dir: Int) -> Int {
    if dir == 1 { return (i % kGridN) < kGridN - 1 ? i + 1 : -1 }
    if dir == -1 { return (i % kGridN) > 0 ? i - 1 : -1 }
    if dir == kGridN { return i + kGridN < kGridLen ? i + kGridN : -1 }
    if dir == -kGridN { return i - kGridN >= 0 ? i - kGridN : -1 }
    return -1
  }

  private static func isClearUnderneath(_ city: City, _ i: Int) -> Bool {
    if i < 0 { return false }
    let x = i % kGridN
    let z = i / kGridN
    if terrainOf(city).water(x, z) { return false }
    if city.crossing.safe(i) != 0 { return false }
    let t = city.type.safe(i)
    if isStreet(t) || isRail(t) { return false }
    return t == 0 || t == 5
  }

  private static func isStraightElevated(_ city: City, _ i: Int, _ along: Bool) -> Bool {
    if i < 0 || city.over.safe(i) != 15 || city.crossing.safe(i) != 0 { return false }
    let p1 = stepInBounds(i, along ? kGridN : 1)
    let p2 = stepInBounds(i, along ? -kGridN : -1)
    return (p1 < 0 || city.over.safe(p1) != 15) && (p2 < 0 || city.over.safe(p2) != 15)
  }

  private static func isGroundFreewayMatch(
    _ city: City,
    _ g: Int,
    _ dir: Int,
    _ along: Bool
  ) -> Bool {
    if g < 0 || city.over.safe(g) != 0 || city.crossing.safe(g) != 0 { return false }
    let gt = city.type.safe(g)
    if gt != 14 && gt != 47 { return false }
    let p1 = stepInBounds(g, along ? kGridN : 1)
    let p2 = stepInBounds(g, along ? -kGridN : -1)
    let hasP1 = p1 >= 0 && isStreet(city.type.safe(p1))
    let hasP2 = p2 >= 0 && isStreet(city.type.safe(p2))
    if !hasP1 && !hasP2 { return true }
    if hasP1 && hasP2 {
      let next = stepInBounds(g, dir)
      return next >= 0 && isStreet(city.type.safe(next))
    }
    return false
  }

  private static func isRampEndpointDir(_ city: City, _ i: Int, _ dir: Int) -> Bool {
    let along = abs(dir) == 1
    if !isStraightElevated(city, i, along) { return false }
    // Players commonly start an elevated drag on the final existing freeway
    // tile. Accept a single shared tip, but never land a ramp on cross traffic.
    let ti = city.type.safe(i)
    let overlap =
      (ti == 14 || ti == 47)
      && city.bus.safe(i) == 0
      && !terrainOf(city).water(i % kGridN, i / kGridN)
      && !isStreet(city.type.safe(stepInBounds(i, along ? kGridN : 1)))
      && !isStreet(city.type.safe(stepInBounds(i, along ? -kGridN : -1)))
      && !isStreet(city.type.safe(stepInBounds(i, -dir)))
    if !overlap && !isClearUnderneath(city, i) { return false }
    let g = stepInBounds(i, dir)
    if !isGroundFreewayMatch(city, g, dir, along) { return false }
    let prev = stepInBounds(i, -dir)
    return prev >= 0 && city.over.safe(prev) == 15
  }

  /// Returns endpoint ramp link metadata when `city.over[i] == 15` is an elevated
  /// endpoint aligned with an adjacent ground freeway (`type == 14`) and clear
  /// of underpasses/bridges below the ramp, or `nil` otherwise.
  static func freewayLink(_ city: City?, _ i: Int) -> FreewayLink? {
    guard let city = city, i >= 0, i < kGridLen else { return nil }
    if city.over.safe(i) != 15 { return nil }

    for dir in dirs {
      if !isRampEndpointDir(city, i, dir) { continue }
      let along = abs(dir) == 1
      let target = stepInBounds(i, dir)
      var tiles = [i]
      let second = stepInBounds(i, -dir)
      if second >= 0
        && isStraightElevated(city, second, along)
        && isClearUnderneath(city, second)
      {
        let third = stepInBounds(second, -dir)
        if third >= 0 && city.over.safe(third) == 15 && !isRampEndpointDir(city, third, -dir) {
          tiles.append(second)
        }
      }
      return FreewayLink(
        i: i,
        target: target,
        dir: dir,
        along: along,
        axis: along ? 1 : 2,
        tiles: tiles
      )
    }
    return nil
  }
}
