import Foundation
import simd

// MARK: Coal Plant Helpers

private func stripedChimney(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ baseD: Float,
  _ topD: Float,
  _ topY: Float,
  _ rings: Int,
  _ lod: Int
) {
  let pedH: Float = 0.14
  b.box(x, pedH * 0.5 + 0.025, z, baseD + 0.04, pedH, baseD + 0.04, 0x3b414a)
  let startY = pedH + 0.025
  let shaftH = topY - startY
  let ringsF = Float(rings)
  let stepH = shaftH / ringsF

  for i in 0..<rings {
    let iF = Float(i)
    let t0 = iF / ringsF
    let t1 = (iF + 0.5) / ringsF
    let d = baseD * (1.0 - t1) + topD * t1
    let y = startY + (iF + 0.5) * stepH
    let col: UInt32 = (i == 0 && lod < 2) ? 0x3c434d : (i % 2 == 1 ? 0xe84b27 : 0xf4efe0)
    b.add("cylinder", x, y, z, d, stepH * 1.06, d, col)
    if t0 > 0.99 { break }
  }

  if lod < 2 {
    b.add("cylinder", x, topY + 0.015, z, topD * 1.08, 0.03, topD * 1.08, 0x252a30)
  }
  if lod == 0 {
    b.add("lamp", x, topY + 0.048, z, 0.034, 0.034, 0.034, 0xff4626)
  }
}

private func coalHeap(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ lod: Int
) {
  b.add("cone", x, h * 0.45 + 0.028, z, w, h, d, 0x1e242b)
  if lod == 2 { return }
  b.add(
    "shrub",
    x - w * 0.18,
    h * 0.34 + 0.028,
    z + d * 0.12,
    w * 0.56,
    h * 0.68,
    d * 0.54,
    0x28303a,
    0.6
  )
  if lod == 0 {
    b.add(
      "shrub",
      x + w * 0.17,
      h * 0.28 + 0.028,
      z - d * 0.14,
      w * 0.48,
      h * 0.56,
      d * 0.48,
      0x161b21,
      1.4
    )
  }
}

private func coalPlant(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ lod: Int) {
  // Base industrial pad.
  b.add("paving", x, 0.015, z, 0.96, 0.03, 0.96, 0x5c636b)

  if lod == 2 {
    // Far silhouette: brick hall, boiler block, twin red-striped chimneys, coal pile.
    b.add("house", x - 0.16, 0.19, z + 0.08, 0.54, 0.32, 0.38, 0x5d3530)
    b.add("siding", x - 0.16, 0.29, z - 0.25, 0.5, 0.52, 0.28, 0x39434e)
    stripedChimney(b, x + 0.27, z - 0.25, 0.15, 0.095, 1.34, 4, 2)
    stripedChimney(b, x + 0.27, z - 0.01, 0.125, 0.082, 1.08, 3, 2)
    coalHeap(b, x + 0.21, z + 0.29, 0.34, 0.14, 0.28, 2)
    return
  }

  // Dark coal yard apron and low concrete bunker curb.
  b.add("asphalt", x + 0.18, 0.031, z + 0.28, 0.52, 0.008, 0.34, 0x2c3239)
  b.box(x + 0.18, 0.055, z + 0.44, 0.52, 0.05, 0.025, 0x767f88)
  b.box(x + 0.43, 0.055, z + 0.28, 0.025, 0.05, 0.32, 0x767f88)

  // Dark brick turbine hall, stone plinth, and parapet.
  let hx = x - 0.16
  let hz = z + 0.08
  b.box(hx, 0.052, hz, 0.56, 0.044, 0.4, 0x393f47)
  b.add("house", hx, 0.21, hz, 0.54, 0.32, 0.38, 0x5c342e)
  b.box(hx, 0.38, hz, 0.57, 0.026, 0.41, 0x31373f)

  // Sawtooth clerestory roof monitors with neon strips.
  for i in 0..<3 {
    let sx = hx - 0.17 + Float(i) * 0.17
    b.add("sawtooth", sx, 0.435, hz, 0.34, 0.09, 0.15, 0x455361, Float.pi * 0.5)
    b.add("light", sx - 0.072, 0.43, hz, 0.014, 0.045, 0.28, 0x43f2e6)
  }

  // Neon industrial windows on brick turbine hall.
  for i in 0..<4 {
    let wx = hx - 0.195 + Float(i) * 0.13
    b.box(wx, 0.22, hz + 0.193, 0.074, 0.17, 0.014, 0x242a30)
    b.add("light", wx, 0.22, hz + 0.198, 0.054, 0.145, 0.012, i == 3 ? 0xffaa38 : 0x3ef0e4)
  }
  for i in 0..<2 {
    let wz = hz - 0.08 + Float(i) * 0.16
    b.box(hx - 0.273, 0.22, wz, 0.014, 0.16, 0.09, 0x242a30)
    b.add("light", hx - 0.278, 0.22, wz, 0.012, 0.135, 0.07, 0x3ef0e4)
  }

  // Boiler house and breeching ducts.
  let bx = x - 0.16
  let bz = z - 0.25
  b.add("siding", bx, 0.29, bz, 0.5, 0.52, 0.28, 0x38424d)
  b.box(bx, 0.562, bz, 0.52, 0.025, 0.3, 0x2a313a)
  b.add("siding", x + 0.14, 0.23, z - 0.25, 0.22, 0.14, 0.12, 0x46515c)
  b.add("siding", x + 0.14, 0.21, z - 0.01, 0.22, 0.12, 0.1, 0x46515c)

  if lod == 0 {
    // Boiler structural buckstays, furnace neon slits, and roof steam header.
    for dx: Float in [-0.17, 0, 0.17] {
      b.box(bx + dx, 0.3, bz - 0.145, 0.022, 0.52, 0.018, 0x252b33)
    }
    for dz: Float in [-0.07, 0.07] {
      b.add("light", bx - 0.254, 0.36, bz + dz, 0.012, 0.2, 0.042, 0xff932e)
    }
    b.rod(Vec3(bx - 0.18, 0.6, bz - 0.05), Vec3(bx + 0.18, 0.6, bz - 0.05), 0.045, 0x8e9ba6)
    b.add("cylinder", bx - 0.14, 0.65, bz + 0.06, 0.05, 0.15, 0.05, 0x77838e)
  }

  // Twin tall red-striped chimneys.
  stripedChimney(b, x + 0.27, z - 0.25, 0.155, 0.092, 1.36, lod == 0 ? 8 : 5, lod)
  stripedChimney(b, x + 0.27, z - 0.01, 0.13, 0.078, 1.1, lod == 0 ? 7 : 5, lod)

  // Little coal heaps.
  coalHeap(b, x + 0.22, z + 0.3, 0.24, 0.14, 0.22, lod)
  coalHeap(b, x + 0.36, z + 0.23, 0.16, 0.095, 0.16, lod)
  coalHeap(b, x + 0.06, z + 0.35, 0.16, 0.09, 0.15, lod)

  // Overhead gantry crane straddling the coal yard.
  let gx0 = x + 0.05
  let gx1 = x + 0.39
  let gz0 = z + 0.18
  let gz1 = z + 0.4
  let gTopY: Float = 0.36
  let gCol: UInt32 = 0xe89e2c

  for gx in [gx0, gx1] {
    b.rod(Vec3(gx, 0.03, gz0), Vec3(gx, gTopY, gz0 + 0.05), 0.022, gCol)
    b.rod(Vec3(gx, 0.03, gz1), Vec3(gx, gTopY, gz1 - 0.05), 0.022, gCol)
    b.box(gx, gTopY, (gz0 + gz1) * 0.5, 0.028, 0.026, 0.18, gCol)
  }
  b.box((gx0 + gx1) * 0.5, gTopY + 0.02, gz0 + 0.07, 0.38, 0.026, 0.022, gCol)
  b.box((gx0 + gx1) * 0.5, gTopY + 0.02, gz1 - 0.07, 0.38, 0.026, 0.022, gCol)

  // Gantry trolley, hoist cable, and clamshell grab.
  let tx = x + 0.22
  let tz = z + 0.29
  b.box(tx, gTopY + 0.042, tz, 0.09, 0.034, 0.1, 0x2f3842)
  if lod == 0 {
    b.rod(Vec3(tx, gTopY + 0.02, tz), Vec3(tx, 0.22, tz), 0.012, 0x9aa4ad)
    b.box(tx, 0.205, tz, 0.065, 0.045, 0.055, 0x272e36)
    b.add("lamp", tx, gTopY + 0.07, tz, 0.024, 0.024, 0.024, 0xffc845)

    // Gantry ground rails and inclined coal conveyor threading into the boiler house.
    b.box((gx0 + gx1) * 0.5, 0.034, gz0, 0.38, 0.012, 0.016, 0x454d56)
    b.box((gx0 + gx1) * 0.5, 0.034, gz1, 0.38, 0.012, 0.016, 0x454d56)
    b.box(x + 0.145, 0.07, z + 0.15, 0.08, 0.07, 0.08, 0x46505a)
    b.rod(Vec3(x + 0.145, 0.08, z + 0.15), Vec3(x + 0.07, 0.34, z - 0.13), 0.048, 0x4b5662)
    b.rod(Vec3(x + 0.145, 0.105, z + 0.15), Vec3(x + 0.07, 0.365, z - 0.13), 0.024, 0x2c343d)
  }
}

// MARK: Nuclear Plant Helpers

private func hyperboloidTower(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ lod: Int) {
  let basinD: Float = 0.47
  // Cooling basin and glowing green-blue water pool.
  b.add("cylinder", x, 0.042, z, basinD, 0.045, basinD, 0x899aa2)
  b.add(
    lod == 0 ? "light" : "cylinder",
    x,
    0.056,
    z,
    basinD - 0.06,
    0.022,
    basinD - 0.06,
    0x27d6c0
  )

  let yStart: Float = 0.13
  let yTop: Float = 1.28
  let rNeck: Float = 0.148
  let tNeck: Float = 0.64
  let k: Float = 3.2
  func diamAt(_ t: Float) -> Float {
    let dt = t - tNeck
    return 2.0 * rNeck * sqrt(1.0 + k * dt * dt)
  }

  // Diagonal V-strut lattice skirt via rods.
  if lod < 2 {
    let pairs = lod == 0 ? 12 : 6
    let pairsF = Float(pairs)
    let rFoot = basinD * 0.47
    let rCollar = diamAt(0) * 0.48
    let strutD: Float = lod == 0 ? 0.015 : 0.018
    for i in 0..<pairs {
      let iF = Float(i)
      let a0 = (iF / pairsF) * Float.pi * 2.0
      let a1 = ((iF + 0.5) / pairsF) * Float.pi * 2.0
      let a2 = ((iF + 1.0) / pairsF) * Float.pi * 2.0
      let pTop = Vec3(x + cos(a1) * rCollar, yStart + 0.005, z + sin(a1) * rCollar)
      let pFootL = Vec3(x + cos(a0) * rFoot, 0.052, z + sin(a0) * rFoot)
      let pFootR = Vec3(x + cos(a2) * rFoot, 0.052, z + sin(a2) * rFoot)
      b.rod(pFootL, pTop, strutD, 0xd4dfe3)
      b.rod(pFootR, pTop, strutD, 0xd4dfe3)
    }
  }

  // Stepped hyperboloid concrete shell.
  let rings = lod == 0 ? 15 : (lod == 1 ? 8 : 4)
  let ringsF = Float(rings)
  let stepH = (yTop - yStart) / ringsF
  for i in 0..<rings {
    let t = (Float(i) + 0.5) / ringsF
    let d = diamAt(t)
    let y = yStart + (Float(i) + 0.5) * stepH
    let col: UInt32 =
      (i == 0 || i == rings - 1) ? 0xeef3f4 : (i % 2 == 0 ? 0xe5eced : 0xdbe3e6)
    b.add("cylinder", x, y, z, d, stepH * 1.09, d, col)
  }

  // Green-blue architectural bands and top rim lip.
  b.add(
    "cylinder",
    x,
    yStart + 0.045,
    z,
    diamAt(0.04) + 0.014,
    0.032,
    diamAt(0.04) + 0.014,
    0x20a89c
  )
  b.add(
    "cylinder",
    x,
    yTop - 0.055,
    z,
    diamAt(0.95) + 0.014,
    0.045,
    diamAt(0.95) + 0.014,
    0x25bfa9
  )
  if lod < 2 {
    b.add("cylinder", x, yTop - 0.008, z, diamAt(1) + 0.016, 0.024, diamAt(1) + 0.016, 0xf4f8f7)
  }

  if lod == 0 {
    // Recessed throat, subtle teal vapor glow, and crown beacons.
    let topD = diamAt(1)
    b.add("cylinder", x, yTop - 0.04, z, topD * 0.84, 0.03, topD * 0.84, 0x2b3c44)
    b.add("light", x, yTop - 0.022, z, topD * 0.72, 0.016, topD * 0.72, 0x4ee8d8)
    for sgn: Float in [-1, 1] {
      b.add("lamp", x + sgn * topD * 0.48, yTop + 0.02, z, 0.028, 0.028, 0.028, 0x3ef0d8)
    }
  }
}

private func containmentDome(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ lod: Int) {
  b.add("cylinder", x, 0.04, z, 0.35, 0.04, 0.35, 0x9aa9b0)
  b.add("cylinder", x, 0.23, z, 0.32, 0.36, 0.32, 0xebf0ee)
  b.add("cylinder", x, 0.41, z, 0.336, 0.032, 0.336, 0x21a89c)
  b.add("dome", x, 0.495, z, 0.32, 0.175, 0.32, 0xf5f8f7)

  if lod == 0 {
    // Vertical exterior concrete buttress ribs.
    for i in 0..<6 {
      let a = (Float(i) / 6.0) * Float.pi * 2.0
      b.box(
        x + cos(a) * 0.162,
        0.23,
        z + sin(a) * 0.162,
        0.022,
        0.35,
        0.022,
        0xd4dfe2,
        -a
      )
    }
    // Top cupola and teal sensor beacon.
    b.add("cylinder", x, 0.595, z, 0.08, 0.035, 0.08, 0xd8e2e5)
    b.add("lamp", x, 0.632, z, 0.03, 0.03, 0.03, 0x3ef0d8)
  }
}

private func nuclearPlant(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ lod: Int) {
  // Base concrete pad.
  b.add("paving", x, 0.015, z, 0.96, 0.03, 0.96, 0xcad4d8)

  if lod == 2 {
    hyperboloidTower(b, x + 0.2, z - 0.2, 2)
    containmentDome(b, x - 0.22, z - 0.16, 2)
    b.add("siding", x - 0.04, 0.14, z + 0.22, 0.68, 0.22, 0.28, 0xcfdbe0)
    b.box(x - 0.04, 0.26, z + 0.22, 0.7, 0.025, 0.3, 0x22ab9e)
    return
  }

  // Green-blue perimeter curb accents.
  b.box(x, 0.034, z + 0.465, 0.9, 0.014, 0.022, 0x21a89c)
  b.box(x - 0.465, 0.034, z, 0.022, 0.014, 0.9, 0x21a89c)

  // Flared hyperboloid cooling tower and pale containment dome.
  hyperboloidTower(b, x + 0.2, z - 0.2, lod)
  containmentDome(b, x - 0.22, z - 0.16, lod)

  // Airlock / fuel-handling annex between containment and turbine hall.
  b.box(x - 0.22, 0.13, z + 0.02, 0.22, 0.2, 0.13, 0xd6e0e4)
  b.add("light", x - 0.333, 0.12, z + 0.02, 0.012, 0.07, 0.05, 0x36ebd4)

  // Modern turbine hall with teal-glass gallery and green-blue roof trim.
  let tx = x - 0.04
  let tz = z + 0.22
  b.add("siding", tx, 0.135, tz, 0.68, 0.21, 0.28, 0xd0dce0)
  b.add("glass", tx, 0.13, tz + 0.008, 0.62, 0.11, 0.28, 0x1d6c79)
  b.box(tx, 0.248, tz, 0.71, 0.026, 0.31, 0x21a89c)
  b.add("light", tx, 0.232, tz + 0.146, 0.64, 0.016, 0.016, 0x36ebd4)

  // Visible stepped cylindrical steam turbines mounted on the turbine hall deck.
  for dz: Float in [-0.055, 0.055] {
    let ty: Float = 0.305
    b.rod(Vec3(tx - 0.25, ty, tz + dz), Vec3(tx + 0.21, ty, tz + dz), 0.076, 0x94a8b2)
    b.rod(Vec3(tx - 0.17, ty, tz + dz), Vec3(tx + 0.04, ty, tz + dz), 0.096, 0xb8c8cf)
    b.rod(Vec3(tx + 0.06, ty, tz + dz), Vec3(tx + 0.18, ty, tz + dz), 0.088, 0x23b5a6)
    if lod == 0 {
      for sx: Float in [-0.18, 0, 0.15] {
        b.box(tx + sx, 0.275, tz + dz, 0.028, 0.036, 0.09, 0x586772)
      }
    }
  }

  // Green-blue and brushed-steel coolant piping connecting dome, turbine hall, and cooling tower.
  b.rod(Vec3(x - 0.11, 0.21, z - 0.1), Vec3(x - 0.11, 0.21, z + 0.1), 0.036, 0x23b5a6)
  b.rod(Vec3(x + 0.18, 0.15, z + 0.09), Vec3(x + 0.18, 0.11, z - 0.01), 0.04, 0x23b5a6)

  if lod == 0 {
    b.rod(Vec3(x - 0.04, 0.18, z - 0.12), Vec3(x - 0.04, 0.18, z + 0.09), 0.028, 0x9cb0ba)

    // High-voltage switchyard transformers on front-right.
    for dz: Float in [0.16, 0.28] {
      b.box(x + 0.37, 0.095, z + dz, 0.11, 0.13, 0.09, 0x5f727e)
      b.box(x + 0.37, 0.165, z + dz, 0.09, 0.014, 0.07, 0x24b5a6)
      for dx: Float in [-0.024, 0.024] {
        b.add("cylinder", x + 0.37 + dx, 0.195, z + dz, 0.016, 0.05, 0.016, 0xedf4f5)
      }
    }
    b.add("light", x + 0.37, 0.09, z + 0.33, 0.07, 0.022, 0.012, 0x3ef0d8)

    // Campus greenery strip and walkway bollard lamps.
    for bx: Float in [-0.36, -0.22, 0.14, 0.28] {
      b.add("shrub", x + bx, 0.055, z + 0.415, 0.075, 0.055, 0.07, 0x3ba682, bx * 5.0)
    }
    for lx: Float in [-0.1, 0.04] {
      b.box(x + lx, 0.065, z + 0.41, 0.016, 0.07, 0.016, 0x4b5c66)
      b.add("lamp", x + lx, 0.108, z + 0.41, 0.024, 0.024, 0.024, 0x8ef5eb)
    }
  }
}

// MARK: PowerPlants Namespace

enum PowerPlants {
  static func powerPlant(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ kind: Int,
    _ lod: Int = 0
  ) {
    if kind == 21 {
      coalPlant(b, x, z, lod)
    } else if kind == 22 {
      nuclearPlant(b, x, z, lod)
    }
  }
}
