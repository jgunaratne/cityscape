import Foundation

// MARK: Starter City Seeding

func seedCity(_ type: inout [UInt8], _ level: inout [UInt8]) {
  let terrain = terrainFor()

  func put(_ x: Int, _ z: Int, _ kind: Int, _ floors: Int = 1) {
    let gx = x + kGridMid
    let gz = z + kGridMid
    let i = gz * kGridN + gx
    if kind != 1 && terrain.water(gx, gz) { return }
    type[i] = UInt8(kind)
    level[i] = UInt8(floors)
  }

  // Individual neighborhoods are cut into the street grid rather than filling a square.
  let neighborhoods: [(Int, Int, Int, Int)] = [
    (-12, -7, 4, 2),
    (-7, -12, 3, 1),
    (8, -7, 1, 1),
    (-7, 13, 2, 1),
  ]
  for (x0, z0, cols, rows) in neighborhoods {
    for x in x0...(x0 + 5 * cols) {
      for z in z0...(z0 + 5 * rows) {
        if (x - x0) % 5 == 0 || (z - z0) % 5 == 0 {
          if !terrain.water(x + kGridMid, z + kGridMid) {
            put(x, z, 1)
          }
          continue
        }
        let r = cityHash(x, z)
        let d = hypot(Double(x + 1), Double(z) + 1.5)
        if r < 0.12 || (z >= 13 && r < 0.38) { continue }
        if x > 8 || (x > 4 && z < -7) {
          put(x, z, 4, r < 0.48 ? 1 : 2)
        } else if d < 3.5 || (z < 0 && d < 6.8 && r > 0.73) {
          put(x, z, 3, d < 2.5 ? 3 : 1 + Int(floor(r * 2.0)))
        } else if r > 0.955 {
          put(x, z, 5)
        } else if d < 5.0 || r > 0.79 {
          // Established apartments are medium-density lots.
          put(x, z, 29, 2)
        } else {
          put(x, z, 2, 1)
        }
      }
    }
  }

  // Stepped skyline with the tallest spire set back from the waterfront.
  let skyline: [(Int, Int, Int)] = [
    (-4, -3, 4),
    (-3, -4, 3),
    (-1, -3, 5),
    (0, -3, 3),
    (1, -4, 4),
    (2, -5, 3),
    (-3, -1, 3),
    (0, 0, 3),
    (2, -1, 2),
    (-1, -5, 3),
  ]
  for (x, z, h) in skyline {
    put(x, z, 3, h)
  }

  for z in 3...13 { put(-2, z, 1) }
  for z in -2...4 { put(8, z, 1) }
  for x in 9...11 { put(x, -2, 1) }
  for x in -12...(-7) { put(x, 3, 1) }
  for z in 0...2 {
    for x in 1...2 {
      put(x, z, 5)
    }
  }
  put(9, 0, 6)
  put(11, 0, 6)
  put(-8, -6, 7)

  // A compact office core, mixed residential towers at the waterfront,
  // apartments along the inner avenues and detached homes beyond them.
  for i in 0..<type.count {
    let t = Int(type[i])
    if t == 4 { level[i] = 1 }
    if t != 2 && t != 3 && t != 29 { continue }
    let dx = (i % kGridN) - 79
    let dz = (i / kGridN) - 78
    let d = hypot(Double(dx), Double(dz))
    if d <= 3.0 {
      if dz > 0 && dx <= 1 {
        type[i] = 10
        level[i] = 1
      } else if dx == 1 && dz < 0 {
        type[i] = 35
        level[i] = 2
      } else {
        type[i] = 11
        level[i] = level[i] == 5 ? 5 : 1
      }
    } else if d <= 7.0 {
      if t == 3 && d <= 4.0 {
        type[i] = 30
        level[i] = UInt8(max(1, Int(level[i]) - 1))
      } else {
        let wasHome = t != 3
        type[i] = 29
        level[i] = (wasHome && d <= 4.3) ? 2 : 1
      }
    } else if t != 3 {
      type[i] = 2
      level[i] = 1
    }
  }
}

func seedCity(_ city: City) {
  seedCity(&city.type, &city.level)
}
