import Foundation

// MARK: File-Local Swatches and Helpers

private let kWhite: UInt32 = BuildingPalette.white
private let kTrim: UInt32 = BuildingPalette.trim
private let kRed: UInt32 = BuildingPalette.red

private let kRoofs: [UInt32] = [
  0xe85c37, 0x346887, 0xeb8146, 0x437089, 0xb84837, 0x557ba0, 0xf79546, 0x3a9385,
]
// Muted architectural trims for mixed-use buildings (subtle dusty mauve, warm
// terracotta, slate, and sage-copper rather than saturated neon purple).
private let kPurpleTrims: [UInt32] = [0x8f7d96, 0x6f7e8c, 0xb67e6a, 0x7d9083]
private let kPurpleAccents: [UInt32] = [0x6e5f74, 0x52606e, 0x91604f, 0x5c6f63]
private let kAwningColors: [UInt32] = [0xe84b27, 0x2a8f9d, 0xeb8c2e, 0xc46d5e, 0x3b6fa0, 0x4d7c6f]
private let kHighMixedScale: [Float] = [0.25, 0.72, 1.15, 1.85, 2.75, 3.85]

private let kNoopTree: TreeFn = { _, _, _, _, _, _ in }

@inline(__always)
private func hashCoord(_ x: Float, _ z: Float, _ seed: Int) -> Float {
  cityHashF(Int(x), Int(z), seed)
}

@inline(__always)
private func hashBucket(_ x: Float, _ z: Float, _ seed: Int, _ count: Int) -> Int {
  let idx = Int(floor(cityHash(Int(x), Int(z), seed) * Double(count)))
  return min(count - 1, max(0, idx))
}

private func stripedAwning(
  _ b: RecipeBuilder,
  _ cx: Float,
  _ y: Float,
  _ cz: Float,
  _ span: Float,
  _ depth: Float,
  _ height: Float,
  _ color: UInt32,
  _ angle: Float,
  _ lod: Int
) {
  if lod == 2 { return }
  let stripes = lod == 0 ? 5 : 3
  let seg = span / Float(stripes)
  let alongX = abs(angle) < 0.1
  for i in 0..<stripes {
    let off = (Float(i) - Float(stripes - 1) * 0.5) * seg
    let col = i % 2 == 0 ? color : kWhite
    b.add(
      "wedge",
      alongX ? cx + off : cx,
      y,
      alongX ? cz : cz + off,
      seg * 0.99,
      height,
      depth,
      col,
      angle
    )
  }
}

private func greenTerrace(
  _ b: RecipeBuilder,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ seed: Float,
  _ lod: Int
) {
  b.add("lawn", x, y + 0.012, z, w * 0.86, 0.022, d * 0.86, 0x62be49)
  if lod == 2 { return }
  b.add(
    "shrub",
    x - w * 0.24,
    y + 0.055,
    z + d * 0.2,
    0.095,
    0.08,
    0.095,
    pickF(BuildingPalette.hedges, seed)
  )
  b.add("shrub", x + w * 0.24, y + 0.05, z - d * 0.18, 0.085, 0.075, 0.085, 0x85be3e)
  if lod == 0 {
    b.add(
      "shrub",
      x + w * 0.18,
      y + 0.045,
      z + d * 0.22,
      0.07,
      0.055,
      0.07,
      pickF(BuildingPalette.blooms, seed)
    )
    if seed > 0.42 {
      for dx: Float in [-1, 1] {
        for dz: Float in [-1, 1] {
          b.box(x + dx * w * 0.16, y + 0.06, z + dz * d * 0.14, 0.018, 0.095, 0.018, 0x9c6e46)
        }
      }
      b.box(x, y + 0.11, z, w * 0.38, 0.014, d * 0.34, 0xc79564)
      b.add("lamp", x - w * 0.22, y + 0.045, z - d * 0.2, 0.034, 0.034, 0.034, 0xffe6a3)
    }
  }
}

private func shopPodium(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ hBase: Float,
  _ s: Float,
  _ awnCol: UInt32,
  _ purpleCol: UInt32,
  _ lod: Int
) {
  b.box(x, hBase * 0.5 + 0.02, z, w, hBase, d, 0x334454)
  b.box(x, hBase + 0.036, z, w + 0.05, 0.032, d + 0.05, kTrim)
  b.box(x, hBase + 0.058, z, w + 0.06, 0.018, d + 0.06, purpleCol)

  // Welcoming display windows and glowing signage.
  let winH = hBase * 0.56
  b.add("light", x, hBase * 0.46 + 0.02, z + d * 0.5 + 0.006, w * 0.68, winH, 0.018, 0xffe6a3)
  b.add("light", x + w * 0.5 + 0.006, hBase * 0.46 + 0.02, z, 0.018, winH, d * 0.56, 0xffdf94)

  let awnY = hBase * 0.72 + 0.02
  stripedAwning(b, x, awnY, z + d * 0.5 + 0.044, w * 0.76, 0.088, 0.058, awnCol, 0, lod)
  if s > 0.35 {
    stripedAwning(
      b,
      x + w * 0.5 + 0.044,
      awnY,
      z,
      d * 0.66,
      0.088,
      0.058,
      awnCol,
      Float.pi * 0.5,
      lod
    )
  }

  if lod == 0 {
    // Storefront mullions, sign light, sidewalk planters, and bollard lamp.
    for dx: Float in [-0.26, 0, 0.26] {
      b.box(
        x + dx * w,
        hBase * 0.46 + 0.02,
        z + d * 0.5 + 0.012,
        0.022,
        winH + 0.01,
        0.02,
        0x24313d
      )
    }
    b.add("light", x, hBase + 0.02, z + d * 0.5 + 0.032, w * 0.4, 0.026, 0.018, 0xfff1be)
    b.box(x - w * 0.34, 0.05, z + d * 0.5 + 0.068, 0.07, 0.04, 0.07, 0xd8cbb8)
    b.add(
      "shrub",
      x - w * 0.34,
      0.086,
      z + d * 0.5 + 0.068,
      0.075,
      0.065,
      0.075,
      pickF(BuildingPalette.hedges, s)
    )
    b.box(x + w * 0.36, 0.058, z + d * 0.5 + 0.068, 0.02, 0.075, 0.02, 0x3e4b59)
    b.add("lamp", x + w * 0.36, 0.105, z + d * 0.5 + 0.068, 0.036, 0.036, 0.036, 0xffe9a8)
  }
}

// MARK: Zone Density Builders

// Type 29: Medium-Density Residential.
private func mediumRes(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: @escaping TreeFn
) {
  if lv == 2 || lv == 3 {
    Architecture.tower(b, x, z, 2, lv, r, q, lod, tree)
    return
  }

  let s = hashCoord(x, z, 41)
  let w = 0.62 + r * 0.18
  let d = 0.58 + q * 0.18

  if lv == 1 {
    // Duplex / walk-up townhome row (bridges cottage lv 1 and midRiseBlock lv 2).
    let h = 0.33 + q * 0.1
    let wallA = pickF(BuildingPalette.brick, r)
    let wallB = pickF(BuildingPalette.plaster, q)
    let roofCol = pickF(kRoofs, s)
    if lod == 2 {
      b.add("house", x, h * 0.5, z, w, h, d, wallA)
      b.add("gable", x, h + 0.08, z, w + 0.06, 0.16, d + 0.06, roofCol)
      return
    }
    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc7c9ba)
    b.add("house", x - w * 0.25, h * 0.5 + 0.03, z - 0.02, w * 0.48, h, d, wallA)
    b.add("house", x + w * 0.25, h * 0.54 + 0.03, z - 0.02, w * 0.48, h * 1.08, d, wallB)
    b.add("gable", x - w * 0.25, h + 0.1, z - 0.02, w * 0.53, 0.14, d + 0.06, roofCol)
    b.add(
      "gable",
      x + w * 0.25,
      h * 1.08 + 0.1,
      z - 0.02,
      w * 0.53,
      0.14,
      d + 0.06,
      pickF(BuildingPalette.slate, r)
    )
    if lod == 0 {
      for sx: Float in [-w * 0.25, w * 0.25] {
        b.box(x + sx, 0.042, z + d * 0.5 + 0.03, 0.14, 0.05, 0.09, 0xd8cdb8)
        b.add("wedge", x + sx, 0.16, z + d * 0.5 + 0.02, 0.16, 0.045, 0.075, roofCol)
        b.box(x + sx, 0.09, z + d * 0.5 - 0.01, 0.07, 0.12, 0.02, 0x6b3f35)
      }
      b.box(x, 0.045, z + 0.43, 0.72, 0.06, 0.06, pickF(BuildingPalette.hedges, r))
      tree(b, x - 0.39, z + 0.36, 0.28, q, 0)
    }
    return
  }

  // lv 4 or 5: Mid-high courtyard / stepped apartment complex (capped below dense high-rises).
  let h = (0.78 + 0.33 * r) * (lv == 4 ? Float(2.05) : Float(2.55))
  let wall = pickF(s > 0.5 ? BuildingPalette.brick : BuildingPalette.sandStone, q)
  let wingWall = pickF(BuildingPalette.plaster, r)
  let acc = pickF(BuildingPalette.slate, s)

  if lod == 2 {
    b.add("house", x, h * 0.5, z, w, h, d, wall)
    b.add("house", x, h + 0.1, z, w * 0.65, 0.2, d * 0.65, acc)
    return
  }

  b.box(x, 0.022, z, 0.97, 0.044, 0.97, 0xc4c6b5)
  b.box(x, 0.11, z, w + 0.04, 0.14, d + 0.04, acc)

  if s > 0.5 {
    // U-shaped courtyard mid-rise with twin wings and garden terrace.
    b.add("house", x, h * 0.5 + 0.04, z - d * 0.24, w, h, d * 0.46, wall)
    b.add(
      "house",
      x - w * 0.32,
      h * 0.44 + 0.04,
      z + d * 0.14,
      w * 0.36,
      h * 0.88,
      d * 0.48,
      wingWall
    )
    b.add(
      "house",
      x + w * 0.32,
      h * 0.44 + 0.04,
      z + d * 0.14,
      w * 0.36,
      h * 0.88,
      d * 0.48,
      wingWall
    )
    b.box(x, h + 0.055, z - d * 0.24, w + 0.04, 0.036, d * 0.5, kTrim)
    greenTerrace(b, x, h + 0.072, z - d * 0.24, w * 0.82, d * 0.4, r, lod)
    if lod == 0 {
      for y in stride(from: Float(0.28), to: h - 0.08, by: 0.26) {
        b.box(x, y, z + d * 0.01, w * 0.42, 0.024, 0.05, kWhite)
      }
      tree(b, x, z + d * 0.24, 0.3, s, 0)
    }
  } else {
    // Stepped twin-bay apartment block with mansard cap and roof garden.
    let h1 = h * 0.72
    b.add("house", x, h1 * 0.5 + 0.04, z, w, h1, d, wall)
    b.add(
      "house",
      x - 0.05,
      h1 + (h - h1) * 0.5 + 0.04,
      z - 0.04,
      w * 0.72,
      h - h1,
      d * 0.72,
      wingWall
    )
    b.box(x - 0.05, h + 0.055, z - 0.04, w * 0.76, 0.036, d * 0.76, acc)
    greenTerrace(b, x, h1 + 0.05, z, w * 0.9, d * 0.9, q, lod)
    greenTerrace(b, x - 0.05, h + 0.074, z - 0.04, w * 0.62, d * 0.62, s, lod)
    if lod == 0 {
      for y in stride(from: Float(0.28), to: h1 - 0.06, by: 0.26) {
        b.box(x, y, z, w + 0.05, 0.024, d + 0.05, kWhite)
      }
      tree(b, x - 0.4, z + 0.38, 0.28, r, 0)
    }
  }
}

// Type 30: Medium-Density Commercial.
private func mediumCom(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: @escaping TreeFn
) {
  if lv == 2 || lv == 3 {
    Architecture.tower(b, x, z, 3, lv, r, q, lod, tree)
    return
  }

  let s = hashCoord(x, z, 47)
  let w = 0.64 + r * 0.18
  let d = 0.62 + q * 0.18
  let gl = pickF(BuildingPalette.tealGlass, r)
  let stone = pickF(BuildingPalette.sandStone, q)
  let sl = pickF(BuildingPalette.slate, s)

  if lv == 1 {
    // 2-story boutique retail arcade.
    let h = 0.32 + q * 0.1
    if lod == 2 {
      b.add("house", x, h * 0.5, z, w, h, d, stone)
      return
    }
    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd)
    b.add("house", x, h * 0.5 + 0.03, z - 0.02, w, h, d, stone)
    b.box(x, h + 0.046, z - 0.02, w + 0.05, 0.034, d + 0.05, sl)
    stripedAwning(
      b,
      x,
      0.16,
      z + d * 0.5 + 0.03,
      w * 0.62,
      0.08,
      0.052,
      pickF(kAwningColors, s),
      0,
      lod
    )
    if lod == 0 {
      b.add("light", x, 0.11, z + d * 0.5 - 0.01, w * 0.6, 0.1, 0.018, 0xffe49e)
      b.add("wedge", x, h + 0.095, z - 0.02, w * 0.5, 0.06, d * 0.44, 0x99d9ea)
    }
    return
  }

  // lv 4 or 5: Mid-rise business campus / atrium center.
  let h = (0.78 + 0.33 * r) * (lv == 4 ? Float(2.35) : Float(2.95))
  if lod == 2 {
    b.add("glass", x, h * 0.5, z, w, h, d, gl)
    b.add("house", x - 0.12, h * 0.36, z - 0.1, w * 0.6, h * 0.72, d * 0.6, stone)
    return
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5)
  b.box(x, 0.12, z, w + 0.06, 0.16, d + 0.06, sl)
  b.add("glass", x + 0.05, h * 0.5 + 0.04, z + 0.04, w * 0.74, h, d * 0.74, gl)
  b.add("house", x - 0.12, h * 0.36 + 0.04, z - 0.1, w * 0.56, h * 0.72, d * 0.56, stone)
  b.box(x + 0.05, h + 0.056, z + 0.04, w * 0.78, 0.036, d * 0.78, kWhite)
  b.add("wedge", x + 0.05, h + 0.13, z + 0.04, w * 0.46, 0.11, d * 0.44, pickF(BuildingPalette.copper, s))
  greenTerrace(b, x - 0.12, h * 0.72 + 0.05, z - 0.1, w * 0.5, d * 0.5, s, lod)

  if lod == 0 {
    b.add("light", x, 0.14, z + d * 0.5 + 0.032, w * 0.62, 0.08, 0.018, 0xd8f6ff)
    b.box(x + 0.05, h * 0.5 + 0.06, z + 0.04 + d * 0.38, 0.035, h * 0.94, 0.028, kWhite)
    b.add("lamp", x + 0.05, h + 0.21, z + 0.04, 0.045, 0.045, 0.045, 0xffe6a3)
    tree(b, x - 0.41, z + 0.4, 0.29, q, 0)
  }
}

// Type 31: Medium Industrial Complex.
private func mediumInd(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let style = hashBucket(x, z, 53, 3)
  let s = hashCoord(x, z, 7)
  let h = (0.48 + q * 0.24) * (1.0 + Float(lv - 1) * 0.2)

  if lod == 2 {
    b.add("house", x - 0.08, h * 0.5, z, 0.64, h, 0.62, style == 1 ? 0x62788a : 0xc97349)
    b.add("cylinder", x + 0.28, h * 0.55, z - 0.14, 0.24, h * 1.1, 0.24, 0xb8d4de)
    return
  }

  b.box(x, 0.018, z, 0.97, 0.036, 0.97, 0x909aa2)

  if style == 0 {
    // Multi-bay sawtooth production hall, tank cluster, and striped stack.
    let wall: UInt32 = r < 0.5 ? 0xd57a4e : 0xe4b05c
    b.add("house", x - 0.13, h * 0.48 + 0.03, z - 0.02, 0.6, h * 0.96, 0.72, wall)
    for i in 0..<3 {
      b.add(
        "sawtooth",
        x - 0.33 + Float(i) * 0.2,
        h + 0.07,
        z - 0.02,
        0.68,
        0.11,
        0.19,
        0xc3d5de,
        Float.pi * 0.5
      )
    }
    let tankCoords: [(Float, Float, Float, Float, UInt32)] = [
      (0.3, -0.24, 0.24, h * 0.92, kWhite),
      (0.3, 0.08, 0.22, h * 0.78, 0xb8d4de),
      (0.3, 0.34, 0.18, h * 0.64, 0x4aa7c6),
    ]
    for (dx, dz, rad, th, col) in tankCoords {
      b.add("cylinder", x + dx, th * 0.5 + 0.03, z + dz, rad, th, rad, col)
      b.add("dome", x + dx, th + 0.06, z + dz, rad, 0.07, rad, kTrim)
    }
    for k in 0..<5 {
      let fk = Float(k)
      b.add(
        "cylinder",
        x + 0.06,
        0.14 + fk * (h * 0.24),
        z - 0.34,
        0.11 - fk * 0.008,
        h * 0.24,
        0.11 - fk * 0.008,
        k % 2 != 0 ? kWhite : kRed
      )
    }
    if lod == 0 {
      b.add("lamp", x + 0.06, 0.08 + h * 1.24, z - 0.34, 0.042, 0.042, 0.042, kRed)
      for i in 0..<2 {
        b.box(x - 0.26 + Float(i) * 0.24, 0.1, z + 0.35, 0.15, 0.15, 0.02, 0x3b4854)
      }
    }
  } else if style == 1 {
    // High-bay automated logistics and cold-storage complex.
    b.add("house", x - 0.14, h * 0.42 + 0.03, z - 0.04, 0.56, h * 0.84, 0.68, 0x5d7386)
    b.add("siding", x + 0.22, h * 0.56 + 0.03, z - 0.12, 0.34, h * 1.12, 0.52, 0x4b5f70)
    b.box(x - 0.14, h * 0.84 + 0.045, z - 0.04, 0.6, 0.034, 0.72, kTrim)
    for dx: Float in [-0.28, -0.02] {
      b.add("wedge", x + dx, h * 0.84 + 0.085, z - 0.04, 0.18, 0.055, 0.48, 0x22568a)
    }
    if lod == 0 {
      for i in 0..<3 {
        let bx = x - 0.3 + Float(i) * 0.2
        b.box(bx, 0.095, z + 0.31, 0.13, 0.14, 0.022, 0x34424f)
        b.add("light", bx, 0.175, z + 0.325, 0.07, 0.02, 0.016, 0xffe49e)
      }
      b.box(x + 0.24, 0.08, z + 0.3, 0.26, 0.1, 0.14, s > 0.5 ? 0x2a8f9d : 0xe8a53c)
      b.box(x + 0.24, 0.18, z + 0.3, 0.24, 0.09, 0.13, 0xc9553c)
    }
  } else {
    // Processing and pipe-bridge plant.
    b.add("house", x - 0.18, h * 0.48 + 0.03, z + 0.06, 0.5, h * 0.96, 0.62, 0xbd6543)
    b.add("ironGable", x - 0.18, h + 0.08, z + 0.06, 0.54, 0.12, 0.66, 0x4b5c6c)
    let tanks: [(Float, Float, Float, Float)] = [
      (0.24, -0.22, 0.26, h * 1.05),
      (0.24, 0.18, 0.26, h * 0.9),
    ]
    for (dx, dz, rad, th) in tanks {
      b.add("cylinder", x + dx, th * 0.5 + 0.03, z + dz, rad, th, rad, 0xc5d6df)
      b.add("dome", x + dx, th + 0.06, z + dz, rad, 0.08, rad, 0x3a9385)
    }
    b.box(x + 0.02, h * 0.72, z - 0.06, 0.48, 0.04, 0.06, 0xe8a845)
    b.add("cylinder", x - 0.28, h * 0.7 + 0.15, z - 0.32, 0.095, h * 1.35, 0.095, 0x455361)
    b.add("cylinder", x - 0.28, h * 1.38 + 0.15, z - 0.32, 0.105, 0.06, 0.105, kRed)
    if lod == 0 {
      b.add("lamp", x - 0.28, h * 1.44 + 0.16, z - 0.32, 0.04, 0.04, 0.04, 0xffd269)
      b.add("light", x - 0.18, h * 0.55, z + 0.375, 0.26, 0.04, 0.016, 0x43f2e6)
    }
  }
}

// Type 32: High Industrial Mega-Complex.
private func highInd(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let style = hashBucket(x, z, 61, 3)
  let h = (0.86 + q * 0.32) * (1.0 + Float(lv - 1) * 0.24)

  if lod == 2 {
    b.add("house", x - 0.06, h * 0.5, z, 0.66, h, 0.66, style == 2 ? 0x526575 : 0xc26944)
    b.add("cylinder", x + 0.28, h * 0.65, z - 0.2, 0.2, h * 1.3, 0.2, style == 0 ? kRed : 0x9ec0d1)
    return
  }

  b.box(x, 0.02, z, 0.98, 0.04, 0.98, 0x869099)

  if style == 0 {
    // Heavy mega-foundry: tall clerestory production hall, tank battery, and twin stacks.
    b.add("house", x - 0.12, h * 0.5 + 0.04, z, 0.62, h, 0.72, 0xb85e3c)
    b.add("ironGable", x - 0.12, h + 0.1, z, 0.66, 0.16, 0.76, 0x465666)
    b.add("siding", x - 0.12, h + 0.18, z, 0.34, 0.14, 0.56, 0x5c6e7e)
    for dz: Float in [-0.26, -0.04, 0.18] {
      b.add("cylinder", x + 0.3, h * 0.38 + 0.04, z + dz, 0.2, h * 0.76, 0.2, 0xc3d5de)
      b.add("dome", x + 0.3, h * 0.76 + 0.07, z + dz, 0.2, 0.07, 0.2, kTrim)
    }
    for dz: Float in [-0.24, 0.08] {
      b.add("cylinder", x + 0.08, h * 0.68 + 0.16, z + dz, 0.105, h * 1.36, 0.105, 0x3f4c59)
      b.add("cylinder", x + 0.08, h * 1.36 + 0.18, z + dz, 0.112, 0.08, 0.112, kRed)
      if lod == 0 {
        b.add("lamp", x + 0.08, h * 1.41 + 0.2, z + dz, 0.042, 0.042, 0.042, kRed)
      }
    }
    if lod == 0 {
      b.box(x - 0.12, 0.08, z + 0.38, 0.28, 0.1, 0.12, 0x2a8f9d)
      b.box(x + 0.2, 0.08, z + 0.38, 0.26, 0.1, 0.12, 0xe8a53c)
      b.add("light", x - 0.12, h * 0.58, z + 0.365, 0.42, 0.04, 0.018, 0xffaa38)
    }
  } else if style == 1 {
    // High-bay advanced manufacturing and clean-tech plant.
    b.add("siding", x - 0.16, h * 0.52 + 0.04, z - 0.12, 0.54, h * 1.04, 0.56, 0x4d6273)
    b.add("glass", x - 0.16, h * 0.52 + 0.04, z + 0.17, 0.44, h * 0.88, 0.04, 0x2a8f9d)
    b.add("house", x + 0.18, h * 0.36 + 0.04, z + 0.06, 0.38, h * 0.72, 0.68, 0x697f92)
    for i in 0..<3 {
      b.add(
        "sawtooth",
        x + 0.18,
        h * 0.72 + 0.08,
        z - 0.16 + Float(i) * 0.22,
        0.34,
        0.1,
        0.2,
        0xc3d5de
      )
    }
    b.box(x - 0.16, h * 1.04 + 0.06, z - 0.12, 0.58, 0.04, 0.6, kTrim)
    for dx: Float in [-0.28, -0.04] {
      b.add("cylinder", x + dx, h * 1.04 + 0.14, z - 0.12, 0.14, 0.12, 0.14, 0x8fa3b0)
    }
    if lod == 0 {
      b.box(x, h * 0.54, z + 0.02, 0.52, 0.042, 0.055, 0xe8a845)
      b.add("light", x + 0.18, 0.14, z + 0.41, 0.28, 0.036, 0.018, 0x43f2e6)
      b.add("lamp", x - 0.16, h * 1.04 + 0.23, z - 0.12, 0.042, 0.042, 0.042, 0x43f2e6)
    }
  } else {
    // Petrochemical refinery and tall fractionating columns.
    b.add("siding", x - 0.16, h * 0.36 + 0.04, z + 0.12, 0.52, h * 0.72, 0.52, 0x526575)
    b.box(x - 0.16, h * 0.72 + 0.055, z + 0.12, 0.56, 0.036, 0.56, kTrim)
    let cols: [(Float, Float, Float, Float, UInt32)] = [
      (0.24, -0.22, 0.18, h * 1.32, 0xb8d4de),
      (0.02, -0.28, 0.15, h * 1.15, kWhite),
      (0.26, 0.18, 0.28, h * 0.78, 0x9ec0d1),
    ]
    for (dx, dz, rad, th, col) in cols {
      b.add("cylinder", x + dx, th * 0.5 + 0.04, z + dz, rad, th, rad, col)
      b.add("cone", x + dx, th + 0.09, z + dz, rad * 1.05, 0.1, rad * 1.05, 0x465666)
      if th > h {
        b.add("cylinder", x + dx, th * 0.72, z + dz, rad + 0.04, 0.026, rad + 0.04, kRed)
      }
    }
    b.box(x + 0.04, h * 0.62, z - 0.05, 0.48, 0.04, 0.055, 0xe8a845)
    if lod == 0 {
      b.add("lamp", x + 0.24, h * 1.32 + 0.16, z - 0.22, 0.044, 0.044, 0.044, kRed)
      b.add("light", x - 0.16, h * 0.42, z + 0.39, 0.34, 0.036, 0.018, 0xffaa38)
    }
  }
}

// Types 33/34/35: Low / Medium / High Mixed Commercial and Residential.
private func mixedZone(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let s = hashCoord(x, z, 67)
  let awnCol = pickF(kAwningColors, s)
  let purpleCol = pickF(kPurpleTrims, r)
  let purpleCap = pickF(kPurpleAccents, q)
  let wallPalette =
    s > 0.6 ? BuildingPalette.brick : (s > 0.3 ? BuildingPalette.plaster : BuildingPalette.sandStone)
  let wall = pickF(wallPalette, q)

  if kind == 33 {
    // Low mixed: street-level shops, striped awnings, and apartments with purple roof trim.
    let h = (0.36 + 0.12 * r) * (1.0 + Float(lv - 1) * 0.2)
    let hBase: Float = 0.18
    let hApt = max(Float(0.18), h - hBase)
    let w = 0.66 + r * 0.1
    let d = 0.62 + q * 0.1

    if lod == 2 {
      b.add("house", x, h * 0.5, z, w, h, d, wall)
      b.box(x, h + 0.025, z, w + 0.05, 0.05, d + 0.05, purpleCol)
      return
    }

    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd)
    shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod)
    b.add("house", x, hBase + hApt * 0.5 + 0.04, z - 0.02, w * 0.92, hApt, d * 0.9, wall)
    // Purple rooftop trim and small rooftop garden.
    b.box(x, hBase + hApt + 0.058, z - 0.02, w * 0.98, 0.042, d * 0.96, purpleCol)
    greenTerrace(b, x, hBase + hApt + 0.078, z - 0.02, w * 0.78, d * 0.74, s, lod)
    if lod == 0 && r > 0.48 {
      tree(b, x - 0.4, z + 0.39, 0.25, q, 0)
    }
    return
  }

  if kind == 34 {
    // Medium mixed: retail podium, striped awnings, green terrace, and mid-rise apartments.
    let h = (0.62 + 0.22 * r) * (1.0 + Float(lv - 1) * 0.26)
    let hBase: Float = 0.22
    let hApt = max(Float(0.36), h - hBase)
    let w = 0.7 + r * 0.08
    let d = 0.68 + q * 0.08

    if lod == 2 {
      b.add("house", x, hBase * 0.5, z, w, hBase, d, 0x334454)
      b.add("house", x - 0.04, hBase + hApt * 0.5, z - 0.04, w * 0.8, hApt, d * 0.78, wall)
      b.box(x - 0.04, hBase + hApt + 0.03, z - 0.04, w * 0.84, 0.06, d * 0.82, purpleCol)
      return
    }

    b.box(x, 0.02, z, 0.97, 0.04, 0.97, 0xc7c9ba)
    shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod)
    // Green setback terrace on podium roof.
    greenTerrace(b, x, hBase + 0.066, z - 0.02, w * 0.94, d * 0.94, q, lod)

    // Mid-rise apartment massing offset toward back-left to expose front-right green terrace.
    let aw = w * 0.76
    let ad = d * 0.72
    let ax = x - 0.05
    let az = z - 0.07
    b.add("house", ax, hBase + hApt * 0.5 + 0.06, az, aw, hApt, ad, wall)
    if s > 0.45 {
      b.add(
        "glass",
        ax + aw * 0.36,
        hBase + hApt * 0.5 + 0.06,
        az + ad * 0.2,
        aw * 0.26,
        hApt,
        ad * 0.46,
        pickF(BuildingPalette.tealGlass, r)
      )
    }
    // Purple rooftop trim and penthouse cap.
    b.box(ax, hBase + hApt + 0.078, az, aw + 0.06, 0.048, ad + 0.06, purpleCol)
    b.box(ax, hBase + hApt + 0.12, az, aw * 0.52, 0.04, ad * 0.48, purpleCap)
    greenTerrace(b, ax, hBase + hApt + 0.1, az, aw * 0.86, ad * 0.84, r, lod)

    if lod == 0 {
      for y in stride(from: hBase + 0.24, to: hBase + hApt - 0.04, by: 0.22) {
        b.box(ax, y, az + ad * 0.5 + 0.018, aw * 0.64, 0.022, 0.045, kWhite)
      }
      tree(b, x - 0.4, z + 0.4, 0.28, s, 0)
    }
    return
  }

  // Type 35: High mixed tower with grand retail arcade, sky terrace, and purple-crowned tower.
  let safeLv = clamp(lv, 0, 5)
  let h = (0.78 + 0.33 * r) * kHighMixedScale[safeLv]
  let hBase: Float = 0.26
  let hApt = max(Float(0.48), h - hBase)
  let w = 0.7 + r * 0.08
  let d = 0.68 + q * 0.08

  if lod == 2 {
    b.add("house", x, hBase * 0.5, z, w, hBase, d, 0x334454)
    b.add("house", x - 0.03, hBase + hApt * 0.5, z - 0.04, w * 0.76, hApt, d * 0.74, wall)
    b.box(x - 0.03, hBase + hApt + 0.05, z - 0.04, w * 0.8, 0.1, d * 0.78, purpleCol)
    return
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5)
  shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod)
  // Lush green sky-terrace on podium roof.
  greenTerrace(b, x, hBase + 0.068, z - 0.02, w * 0.95, d * 0.95, s, lod)

  // Tall apartment tower rising above podium.
  let tw = w * 0.72
  let td = d * 0.7
  let tx = x - 0.04
  let tz = z - 0.06
  let style = hashBucket(x, z, 73, 2)

  if style == 0 {
    b.add("house", tx, hBase + hApt * 0.5 + 0.06, tz, tw, hApt, td, wall)
    b.add(
      "roundHouse",
      tx + tw * 0.3,
      hBase + hApt * 0.5 + 0.06,
      tz + td * 0.25,
      0.28,
      hApt + 0.08,
      0.28,
      wall
    )
    b.add(
      "dome",
      tx + tw * 0.3,
      hBase + hApt + 0.18,
      tz + td * 0.25,
      0.26,
      0.12,
      0.26,
      purpleCap
    )
  } else {
    let hMain = hApt * 0.76
    b.add("house", tx, hBase + hMain * 0.5 + 0.06, tz, tw, hMain, td, wall)
    b.add(
      "house",
      tx - 0.03,
      hBase + hMain + (hApt - hMain) * 0.5 + 0.06,
      tz - 0.03,
      tw * 0.76,
      hApt - hMain,
      td * 0.76,
      pickF(BuildingPalette.plaster, r)
    )
    greenTerrace(b, tx, hBase + hMain + 0.07, tz, tw * 0.9, td * 0.9, q, lod)
  }

  // Signature purple rooftop trim and crown.
  let crownW = style == 0 ? tw : tw * 0.76
  let crownD = style == 0 ? td : td * 0.76
  let crownX = style == 0 ? tx : tx - 0.03
  let crownZ = style == 0 ? tz : tz - 0.03
  let topY = hBase + hApt + 0.06
  b.box(crownX, topY + 0.025, crownZ, crownW + 0.07, 0.055, crownD + 0.07, purpleCol)
  b.box(crownX, topY + 0.075, crownZ, crownW * 0.7, 0.05, crownD * 0.7, purpleCap)
  greenTerrace(b, crownX, topY + 0.1, crownZ, crownW * 0.6, crownD * 0.6, r, lod)

  if lv >= 4 {
    b.add("cylinder", crownX, topY + 0.28, crownZ, 0.026, 0.36, 0.026, purpleCol)
    b.add("lamp", crownX, topY + 0.47, crownZ, 0.048, 0.048, 0.048, 0xe0b3ff)
  }

  if lod == 0 {
    for y in stride(from: hBase + 0.32, to: topY - 0.1, by: 0.32) {
      b.box(tx, y, tz + td * 0.5 + 0.018, tw * 0.68, 0.024, 0.048, kWhite)
    }
    tree(b, x - 0.41, z + 0.4, 0.3, r, 0)
  }
}

// MARK: DensityBuildings Namespace

enum DensityBuildings {
  static func developedLot(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ kind: Int,
    _ level: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    let lv = max(1, min(5, level != 0 ? level : 1))
    let safeTree = tree ?? kNoopTree

    if kind == 29 {
      mediumRes(b, x, z, lv, r, q, lod, safeTree)
    } else if kind == 30 {
      mediumCom(b, x, z, lv, r, q, lod, safeTree)
    } else if kind == 31 {
      mediumInd(b, x, z, lv, r, q, lod)
    } else if kind == 32 {
      highInd(b, x, z, lv, r, q, lod)
    } else if kind == 33 || kind == 34 || kind == 35 {
      mixedZone(b, x, z, kind, lv, r, q, lod, safeTree)
    } else if kind == 4 {
      Architecture.factory(b, x, z, lv, r, q, lod)
    } else if kind == 2 {
      Architecture.cottage(b, x, z, r, q, lod, safeTree, lv)
    } else {
      Architecture.tower(b, x, z, kind, lv, r, q, lod, safeTree)
    }
  }
}
