import Foundation

// MARK: File-Local Swatches and Helpers

private let kTrim: UInt32 = 0xe4e7dc
private let kDarkSteel: UInt32 = 0x2c3947
private let kCharcoal: UInt32 = 0x252f3a

private let kWarmBrick: [UInt32] = [0xb9503b, 0xc96449, 0xa34332, 0xd17554, 0xb25744]
private let kSandStone: [UInt32] = [0xf2dfc0, 0xe8cfb0, 0xebd9be, 0xf5e8d0]
private let kCreamPlaster: [UInt32] = [0xfaf1dc, 0xf5e4c3, 0xfff6e4, 0xf0dcb8]
private let kSlateRoof: [UInt32] = [0x364656, 0x2c3a47, 0x455768, 0x4e6274]
private let kCopper: [UInt32] = [0xc97b4b, 0xd68b56, 0xb5663a, 0xde9a61]
private let kSolarBlue: [UInt32] = [0x1752a3, 0x1d63bd, 0x14468c]
private let kCurveGlass: [UInt32] = [0x2277b8, 0x2c89cc, 0x1c669e, 0x3b9bd9]
private let kMarketGlass: [UInt32] = [0x5bc9de, 0x44b5cc, 0x73d8e8]
private let kAwnings: [UInt32] = [0xe05236, 0x258999, 0xe59636, 0x2f689c, 0xc74738, 0x2d8b78]

private let kBrickRowHeights: [Float] = [0.48, 0.48, 0.94, 1.56, 1.98, 2.38]
private let kBrickTerraceHeights: [Float] = [0.5, 0.5, 1.0, 1.72, 2.35, 2.75]
private let kCopperCurveHeights: [Float] = [0.5, 0.5, 1.05, 1.82, 2.86, 3.35]
private let kMixedHighHeights: [Float] = [0.25, 0.72, 1.15, 1.82, 2.7, 3.72]

private let kNoopTree: TreeFn = { _, _, _, _, _, _ in }

private func addHedge(
  _ b: RecipeBuilder,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ col: UInt32,
  _ lod: Int
) {
  if lod == 2 { return }
  b.add("bush", x, y + 0.03, z, w, 0.06, d, col)
}

private func addRooftopGarden(
  _ b: RecipeBuilder,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ seed: Float,
  _ lod: Int
) {
  b.add("lawn", x, y + 0.01, z, w * 0.84, 0.02, d * 0.84, 0x62be49)
  if lod == 2 { return }
  b.add(
    "bush",
    x - w * 0.22,
    y + 0.045,
    z + d * 0.18,
    0.085,
    0.065,
    0.085,
    pickF(BuildingPalette.hedges, seed)
  )
  b.add("bush", x + w * 0.22, y + 0.042, z - d * 0.16, 0.075, 0.06, 0.075, 0x7ec042)
  if lod == 0 {
    b.add(
      "shrub",
      x + w * 0.18,
      y + 0.04,
      z + d * 0.2,
      0.065,
      0.05,
      0.065,
      pickF(BuildingPalette.blooms, seed)
    )
    b.add("lamp", x - w * 0.2, y + 0.042, z - d * 0.18, 0.03, 0.03, 0.03, 0xffe6a3)
  }
}

private func addShopPodium(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ hBase: Float,
  _ s: Float,
  _ awnCol: UInt32,
  _ trimCol: UInt32,
  _ lod: Int
) {
  b.box(x, hBase * 0.5 + 0.02, z, w, hBase, d, kDarkSteel)
  b.box(x, hBase + 0.034, z, w + 0.04, 0.028, d + 0.04, trimCol)

  let winH = hBase * 0.55
  b.add("light", x, hBase * 0.45 + 0.02, z + d * 0.5 + 0.006, w * 0.68, winH, 0.016, 0xffe6a3)
  b.add("light", x + w * 0.5 + 0.006, hBase * 0.45 + 0.02, z, 0.016, winH, d * 0.54, 0xffdf94)

  let awnY = hBase * 0.74 + 0.02
  b.add("wedge", x, awnY, z + d * 0.5 + 0.042, w * 0.72, 0.052, 0.08, awnCol)
  if lod < 2 && s > 0.35 {
    b.add("wedge", x + w * 0.5 + 0.042, awnY, z, d * 0.6, 0.052, 0.08, awnCol, Float.pi * 0.5)
  }

  if lod == 0 {
    for dx: Float in [-0.25, 0, 0.25] {
      b.box(
        x + dx * w,
        hBase * 0.45 + 0.02,
        z + d * 0.5 + 0.012,
        0.02,
        winH + 0.01,
        0.018,
        kCharcoal
      )
    }
    b.add("light", x, hBase + 0.016, z + d * 0.5 + 0.024, w * 0.36, 0.024, 0.014, 0xfff1be)
    b.box(x - w * 0.34, 0.05, z + d * 0.5 + 0.064, 0.066, 0.036, 0.066, 0xd8cbb8)
    b.add(
      "shrub",
      x - w * 0.34,
      0.082,
      z + d * 0.5 + 0.064,
      0.072,
      0.06,
      0.072,
      pickF(BuildingPalette.hedges, s)
    )
    b.box(x + w * 0.35, 0.058, z + d * 0.5 + 0.064, 0.018, 0.072, 0.018, kDarkSteel)
    b.add("lamp", x + w * 0.35, 0.102, z + d * 0.5 + 0.064, 0.034, 0.034, 0.034, 0xffe9a8)
  }
}

// MARK: Residential Variants

// 1. One-story detached Japanese-inspired courtyard cottage (kind=2, < 0.9 high).
private func japaneseCourtyardHouse(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 331)
  let flip: Float = s > 0.5 ? 1 : -1
  let wallH: Float = 0.2 + q * 0.03
  let roofH: Float = 0.13
  let roofCol: UInt32 = s > 0.65 ? 0x263847 : 0x2f3b47
  let wallCol = pickF(kCreamPlaster, r)

  if lod == 2 {
    b.add("house", x, wallH * 0.5, z - 0.08, 0.68, wallH, 0.44, wallCol)
    b.add("roof", x, wallH + roofH * 0.5, z - 0.08, 0.78, roofH, 0.54, roofCol)
    return
  }

  // Zen pebble courtyard & stepping-stone path.
  b.add("sand", x, 0.014, z, 0.92, 0.028, 0.92, 0xe4dcc8)
  b.add("lawn", x + flip * 0.18, 0.028, z + 0.18, 0.34, 0.014, 0.32, 0x6ab34c)

  // Main rear wing + perpendicular side wing forming an L-shaped courtyard home.
  b.add("house", x, wallH * 0.5 + 0.03, z - 0.17, 0.7, wallH, 0.32, wallCol)
  b.add("house", x - flip * 0.22, wallH * 0.46 + 0.03, z + 0.12, 0.26, wallH * 0.92, 0.32, wallCol)

  // Cedar engawa veranda along courtyard edge.
  b.add("wood", x + flip * 0.05, 0.04, z + 0.02, 0.44, 0.026, 0.11, 0x8f5d38)

  // Low overhanging kawara roofs.
  b.add("gable", x, wallH + 0.03 + roofH * 0.5, z - 0.17, 0.8, roofH, 0.42, roofCol)
  b.add(
    "gable",
    x - flip * 0.22,
    wallH * 0.92 + 0.03 + roofH * 0.42,
    z + 0.12,
    0.4,
    roofH * 0.84,
    0.34,
    roofCol,
    Float.pi * 0.5
  )
  b.box(x, wallH + 0.03 + roofH, z - 0.17, 0.78, 0.02, 0.032, kTrim)

  if lod == 0 {
    // Timber wall posts & shoji glow.
    for px: Float in [-0.34, 0, 0.34] {
      b.add("wood", x + px, wallH * 0.5 + 0.03, z - 0.008, 0.024, wallH, 0.02, 0x4f3524)
    }
    b.add(
      "light",
      x + flip * 0.04,
      wallH * 0.48 + 0.03,
      z - 0.006,
      0.24,
      wallH * 0.58,
      0.014,
      0xfff0c2
    )
    // Courtyard stepping stones, wooden gate lintel & stone lantern.
    b.add("paving", x + flip * 0.04, 0.032, z + 0.22, 0.11, 0.016, 0.08, 0xc7c3b2)
    b.add("paving", x + flip * 0.12, 0.032, z + 0.34, 0.11, 0.016, 0.08, 0xc7c3b2)
    b.add("wood", x + flip * 0.12, 0.12, z + 0.42, 0.22, 0.024, 0.04, 0x5d3d28)
    b.box(x + flip * 0.28, 0.075, z + 0.08, 0.048, 0.08, 0.048, 0x9aa3ab)
    b.add("lamp", x + flip * 0.28, 0.128, z + 0.08, 0.032, 0.032, 0.032, 0xffe69c)
    // Perimeter cedar privacy fence.
    b.add("wood", x - flip * 0.42, 0.07, z - 0.04, 0.03, 0.09, 0.72, 0x7c5335)
    b.add("shrub", x + flip * 0.3, 0.065, z + 0.28, 0.09, 0.07, 0.09, 0x4ca350)
  }

  tree(b, x + flip * 0.28, z + 0.2, 0.28 + 0.08 * q, r, lod)
}

// 2. Cliff Chalet (kind=2, single detached house < 0.9 high).
private func cliffChalet(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 349)
  let flip: Float = s > 0.5 ? 1 : -1
  let baseH: Float = 0.11
  let bodyH: Float = 0.24 + q * 0.04
  let roofH: Float = 0.34
  let roofCol: UInt32 = s > 0.5 ? 0x344656 : 0x7d3b2d

  if lod == 2 {
    b.box(x, baseH * 0.5, z, 0.64, baseH, 0.58, 0x67737e)
    b.add("house", x, baseH + bodyH * 0.5, z, 0.6, bodyH, 0.52, 0xc7894f)
    b.add("gable", x, baseH + bodyH + roofH * 0.5, z, 0.74, roofH, 0.68, roofCol)
    return
  }

  // Rocky cliff terrace & stone foundation plinth.
  b.add("paving", x, 0.015, z, 0.9, 0.03, 0.9, 0x9aa39a)
  b.box(x, baseH * 0.5 + 0.02, z - 0.03, 0.68, baseH, 0.58, 0x64707c)

  // Warm cedar chalet cabin + steep alpine overhanging gable roof.
  b.add("wood", x, baseH + bodyH * 0.5 + 0.02, z - 0.03, 0.6, bodyH, 0.5, 0xc98a50)
  b.add("gable", x, baseH + bodyH + roofH * 0.5 + 0.02, z - 0.03, 0.76, roofH, 0.68, roofCol)
  b.box(x, baseH + bodyH + 0.02, z - 0.03, 0.74, 0.024, 0.66, BuildingPalette.white)

  // Cantilevered alpine timber balcony.
  b.add("wood", x, baseH + 0.06, z + 0.28, 0.56, 0.026, 0.14, 0x9b663c)

  if lod == 0 {
    // Stone hearth chimney rising cleanly beside ridge.
    b.box(x + flip * 0.22, baseH + bodyH + roofH * 0.68, z - 0.15, 0.075, 0.28, 0.075, 0x77828c)
    // Timber balcony posts, warm glowing hearth window, front entry stair.
    for bx: Float in [-0.24, 0, 0.24] {
      b.add("wood", x + bx, baseH + 0.12, z + 0.34, 0.022, 0.1, 0.022, BuildingPalette.white)
    }
    b.add("light", x, baseH + bodyH * 0.56 + 0.02, z + 0.225, 0.28, 0.11, 0.015, 0xffe69e)
    b.add("light", x, baseH + bodyH + 0.11, z + 0.225, 0.14, 0.09, 0.015, 0xffe494)
    b.add("paving", x - flip * 0.16, 0.065, z + 0.34, 0.14, 0.08, 0.14, 0x869099)
    b.add("lamp", x + flip * 0.16, baseH + 0.12, z + 0.34, 0.03, 0.03, 0.03, 0xffe9a8)
    b.add("bush", x + flip * 0.33, 0.055, z + 0.22, 0.095, 0.07, 0.095, 0x3b8c47)
  }

  _ = r
  tree(b, x - flip * 0.35, z - 0.32, 0.34 + 0.08 * q, 0.18, lod)
}

// 3. Narrow Brick Row Apartments (NOT LOW DENSITY: kind=29, 10).
private func brickRowApartments(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 367)
  let scale: Float = kind == 10 ? 1.14 : 1.0
  let baseH = kBrickRowHeights[lv] * (0.9 + 0.18 * q) * scale
  let count = 3
  let totalW: Float = 0.86
  let unitW = totalW / Float(count) - 0.014
  let d: Float = 0.62 + r * 0.1

  if lod == 2 {
    b.add("house", x, baseH * 0.5, z, totalW, baseH, d, pickF(kWarmBrick, r))
    b.add("gable", x, baseH + 0.09, z, totalW + 0.03, 0.18, d + 0.03, pickF(kSlateRoof, q))
    return
  }

  b.add("paving", x, 0.02, z, 0.96, 0.04, 0.96, 0xc7c8b8)

  for i in 0..<count {
    let ux = x + Float(i - 1) * (totalW / Float(count))
    let uh = baseH * (0.93 + Float((i + (s > 0.5 ? 1 : 0)) % 3) * 0.065)
    let wall = pickF(kWarmBrick, r + Float(i) * 0.29)
    let roofCol = pickF(kSlateRoof, q + Float(i) * 0.37)

    // Narrow masonry bay + limestone plinth & cornice.
    b.box(ux, 0.09, z - 0.02, unitW + 0.012, 0.12, d + 0.018, pickF(kSandStone, q))
    b.add("house", ux, uh * 0.5 + 0.04, z - 0.02, unitW, uh, d, wall)
    b.box(ux, uh + 0.05, z - 0.02, unitW + 0.022, 0.032, d + 0.032, kTrim)

    if i % 2 == 0 {
      b.add("gable", ux, uh + 0.135, z - 0.02, unitW + 0.02, 0.14, d + 0.03, roofCol)
    } else {
      // Stepped brick parapet & rooftop skylight.
      b.box(ux, uh + 0.09, z - 0.02, unitW * 0.92, 0.05, d * 0.92, wall)
      b.box(ux, uh + 0.125, z - 0.02, unitW * 0.6, 0.03, d * 0.55, roofCol)
    }

    if lod == 0 {
      // Limestone mid-band, stone stoop, entryway & rooftop chimney.
      if uh > 0.75 {
        b.box(ux, uh * 0.55 + 0.04, z - 0.02, unitW + 0.018, 0.022, d + 0.024, kTrim)
      }
      b.box(ux + unitW * 0.22, uh + 0.16, z - d * 0.25, 0.045, 0.12, 0.045, 0x9e4332)
      b.add("paving", ux, 0.05, z + d * 0.5 + 0.035, 0.13, 0.06, 0.09, 0xd8cdb8)
      b.box(ux, 0.11, z + d * 0.5 - 0.005, 0.065, 0.11, 0.018, i == 1 ? 0x2a6c7a : 0x452d26)
      b.add("lamp", ux + 0.06, 0.14, z + d * 0.5 + 0.015, 0.022, 0.022, 0.022, 0xffe599)
    }
  }

  if lod == 0 {
    addHedge(b, x - 0.26, 0.04, z + 0.41, 0.28, 0.06, pickF(BuildingPalette.hedges, s), lod)
    addHedge(b, x + 0.26, 0.04, z + 0.41, 0.28, 0.06, pickF(BuildingPalette.hedges, r), lod)
    if r > 0.42 {
      tree(b, x - 0.4, z + 0.4, 0.26, q, 0)
    }
  }
}

// 4. Stepped Brick & Copper Courtyard Tower (high-level med/high res: kind=29 lv4-5, kind=10 lv3-4).
private func brickTerraceTower(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 383)
  let scale: Float = kind == 10 ? 1.15 : 1.0
  let h = kBrickTerraceHeights[lv] * (0.92 + 0.16 * r) * scale
  let w: Float = 0.72 + r * 0.1
  let d: Float = 0.7 + q * 0.1
  let wall = pickF(kWarmBrick, q)
  let cop = pickF(kCopper, s)

  if lod == 2 {
    b.add("house", x, h * 0.5, z, w, h, d, wall)
    b.add("dome", x, h + 0.12, z, w * 0.56, 0.22, d * 0.56, cop)
    return
  }

  b.add("paving", x, 0.022, z, 0.97, 0.044, 0.97, 0xc4c6b5)
  b.box(x, 0.12, z, w + 0.04, 0.16, d + 0.04, pickF(kSandStone, r))

  let h1 = h * 0.68
  b.add("house", x, h1 * 0.5 + 0.04, z, w, h1, d, wall)
  b.box(x, h1 + 0.055, z, w + 0.05, 0.036, d + 0.05, kTrim)

  let h2 = h - h1
  b.add(
    "house",
    x - 0.04,
    h1 + h2 * 0.5 + 0.05,
    z - 0.04,
    w * 0.72,
    h2,
    d * 0.72,
    pickF(kCreamPlaster, r)
  )
  b.box(x - 0.04, h + 0.065, z - 0.04, w * 0.76, 0.036, d * 0.76, kTrim)
  b.add("dome", x - 0.04, h + 0.18, z - 0.04, w * 0.5, 0.2, d * 0.5, cop)

  addRooftopGarden(b, x, h1 + 0.072, z, w * 0.9, d * 0.9, s, lod)
  if lod == 0 {
    for y in stride(from: Float(0.34), to: h1 - 0.06, by: 0.3) {
      b.box(x, y, z + d * 0.515, w * 0.66, 0.024, 0.045, BuildingPalette.white)
    }
    b.add("lamp", x - 0.04, h + 0.3, z - 0.04, 0.042, 0.042, 0.042, 0xffe6a3)
    tree(b, x - 0.4, z + 0.4, 0.28, q, 0)
  }
}

// MARK: Commercial Variants

// 5. Blue Solar Atrium Mall (commercial kind=3, 30, 11 lv=1..3).
private func solarAtriumMall(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 401)
  let scale: Float = kind == 11 ? 1.12 : 1.0
  let lvBase: Float = lv == 1 ? 0.38 : (lv == 2 ? 0.86 : 1.48)
  let h = lvBase * (0.94 + 0.14 * r) * scale
  let w: Float = 0.82
  let d: Float = 0.74
  let pvBlue = pickF(kSolarBlue, s)
  let stone = pickF(kSandStone, q)

  if lod == 2 {
    b.add("house", x, h * 0.5, z, w, h, d, stone)
    b.add("wedge", x, h + 0.12, z, w * 0.84, 0.2, d * 0.72, pvBlue)
    return
  }

  b.add("paving", x, 0.02, z, 0.97, 0.04, 0.97, 0xd4d7ca)

  // Twin sandstone retail wings flanking a vaulted cyan glass atrium core.
  b.add("house", x - 0.25, h * 0.5 + 0.03, z, 0.32, h, d, stone)
  b.add("house", x + 0.25, h * 0.5 + 0.03, z, 0.32, h, d, stone)
  b.add("glass", x, h * 0.54 + 0.03, z, 0.26, h * 1.08, d + 0.04, 0x3ba8c4)
  b.add("dome", x, h * 1.08 + 0.09, z, 0.28, 0.14, d * 0.86, 0x86e1f2)

  // Angled cobalt-blue solar array canopies on both wings.
  let pvAngle: Float = s > 0.5 ? 0 : Float.pi
  for side: Float in [-0.25, 0.25] {
    b.box(x + side, h + 0.042, z, 0.34, 0.028, d + 0.03, kTrim)
    b.add("wedge", x + side, h + 0.115, z, 0.3, 0.12, d * 0.84, pvBlue, pvAngle)
  }

  // Welcoming mall entrance canopy & glowing glass portal.
  b.add("light", x, 0.12, z + d * 0.5 + 0.022, 0.32, 0.14, 0.02, 0xd8f8ff)
  b.box(x, 0.21, z + d * 0.5 + 0.05, 0.42, 0.028, 0.1, 0x1d63bd)

  if lod == 0 {
    // Silver PV grid mullions & street-level arcade piers.
    for side: Float in [-0.25, 0.25] {
      b.box(x + side, h + 0.12, z, 0.018, 0.11, d * 0.86, kTrim)
      b.add("light", x + side, 0.11, z + d * 0.5 + 0.006, 0.2, 0.1, 0.014, 0xffe6a3)
      b.add("wedge", x + side, 0.18, z + d * 0.5 + 0.035, 0.22, 0.042, 0.068, 0x258999)
    }
    b.add("light", x, h * 1.08 + 0.03, z + d * 0.5 + 0.025, 0.22, 0.032, 0.016, 0xa8f2ff)
    b.add("lamp", x - 0.36, 0.11, z + 0.42, 0.034, 0.034, 0.034, 0xffe9a8)
    b.add("lamp", x + 0.36, 0.11, z + 0.42, 0.034, 0.034, 0.034, 0xffe9a8)
    tree(b, x - 0.42, z + 0.39, 0.24, r, 0)
  }
}

// 6. Independent Theater with Glowing Marquee (commercial kind=3, 30 lv=1..2).
private func indieTheater(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 419)
  let h: Float = lv == 1 ? 0.46 + q * 0.1 : 0.88 + q * 0.18
  let w: Float = 0.72
  let d: Float = 0.76
  let facadeCol: UInt32 = s > 0.5 ? 0x226b78 : 0x3b4e63
  let decoTrim: UInt32 = 0xf4dfb4

  if lod == 2 {
    b.add("house", x, h * 0.5, z - 0.02, w, h, d, facadeCol)
    b.box(x, 0.2, z + d * 0.5 + 0.04, 0.5, 0.11, 0.14, 0xf2b544)
    return
  }

  b.add("paving", x, 0.02, z, 0.96, 0.04, 0.96, 0xc7c9bc)

  // Main auditorium box + stepped Art-Deco front parapet.
  b.add("house", x, h * 0.5 + 0.03, z - 0.04, w, h, d * 0.9, facadeCol)
  b.box(x, h + 0.05, z + d * 0.34, w * 0.72, 0.11, 0.14, decoTrim)
  b.box(x, h + 0.125, z + d * 0.34, w * 0.42, 0.08, 0.14, 0xd44b3e)

  // Iconic cantilevered glowing marquee over sidewalk.
  let marqZ = z + d * 0.45 + 0.02
  b.box(x, 0.23, marqZ, 0.54, 0.09, 0.18, kCharcoal)
  b.add("light", x, 0.23, marqZ + 0.092, 0.48, 0.064, 0.016, 0xffef9e)
  b.add("light", x - 0.272, 0.23, marqZ, 0.016, 0.064, 0.14, 0xffcf6b)
  b.add("light", x + 0.272, 0.23, marqZ, 0.016, 0.064, 0.14, 0xffcf6b)
  b.box(x, 0.282, marqZ, 0.56, 0.02, 0.19, 0xd44b3e)

  // Vertical glowing Deco blade sign.
  let bladeH = max(Float(0.24), h * 0.65)
  let bladeY = 0.29 + bladeH * 0.5
  b.box(x, bladeY, marqZ + 0.02, 0.075, bladeH, 0.1, 0xc73c32)
  b.add("light", x, bladeY, marqZ + 0.074, 0.045, bladeH * 0.82, 0.014, 0xffd269)

  // Rooftop projector fly-tower / penthouse.
  b.box(x, h + 0.08, z - 0.14, w * 0.64, 0.12, d * 0.42, 0x455666)

  if lod == 0 {
    // Street-level ticket kiosk, glowing poster bays & marquee soffit bulbs.
    b.add("glass", x, 0.1, z + d * 0.41 + 0.03, 0.14, 0.13, 0.11, 0x62d4eb)
    b.add("light", x, 0.11, z + d * 0.41 + 0.03, 0.1, 0.09, 0.09, 0xffe494)
    for px: Float in [-0.21, 0.21] {
      b.add("light", x + px, 0.11, z + d * 0.41 + 0.008, 0.11, 0.11, 0.014, 0xffb36b)
    }
    for bx: Float in [-0.18, 0, 0.18] {
      b.add("lamp", x + bx, 0.175, marqZ + 0.04, 0.024, 0.024, 0.024, 0xfff3b8)
    }
    b.add("lamp", x, bladeY + bladeH * 0.5 + 0.025, marqZ + 0.02, 0.034, 0.034, 0.034, 0xffdf78)
    addHedge(b, x - 0.34, 0.04, z + 0.38, 0.14, 0.06, pickF(BuildingPalette.hedges, r), lod)
    addHedge(b, x + 0.34, 0.04, z + 0.38, 0.14, 0.06, pickF(BuildingPalette.hedges, q), lod)
  }
}

// 7. Futuristic Stepped Greenhouse Market (commercial kind=3, 30, 11 lv=1..3).
private func steppedGreenhouseMarket(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 433)
  let scale: Float = kind == 11 ? 1.12 : 1.0
  let lvBase: Float = lv == 1 ? 0.44 : (lv == 2 ? 0.96 : 1.62)
  let h = lvBase * (0.94 + 0.14 * q) * scale
  let gl = pickF(kMarketGlass, s)
  let w1: Float = 0.84
  let d1: Float = 0.78

  if lod == 2 {
    b.add("glass", x, h * 0.36, z, w1, h * 0.72, d1, gl)
    b.add("dome", x, h * 0.9, z, w1 * 0.55, h * 0.38, d1 * 0.55, 0x7ae2f2)
    return
  }

  b.add("paving", x, 0.02, z, 0.97, 0.04, 0.97, 0xd4d9cc)

  // Tier 1: Wide biophilic market hall with sloped glass conservatory eaves.
  let h1 = h * 0.42
  b.add("glass", x, h1 * 0.5 + 0.03, z, w1, h1, d1, gl)
  b.box(x, h1 + 0.042, z, w1 + 0.04, 0.028, d1 + 0.04, BuildingPalette.white)
  addRooftopGarden(b, x, h1 + 0.056, z, w1 * 0.92, d1 * 0.92, s, lod)

  // Tier 2: Offset stepped conservatory deck.
  let h2 = h * 0.76
  let w2 = w1 * 0.68
  let d2 = d1 * 0.66
  b.add("glass", x - 0.04, (h1 + h2) * 0.5 + 0.03, z - 0.05, w2, h2 - h1, d2, gl)
  b.box(x - 0.04, h2 + 0.042, z - 0.05, w2 + 0.04, 0.026, d2 + 0.04, BuildingPalette.white)
  addRooftopGarden(b, x - 0.04, h2 + 0.055, z - 0.05, w2 * 0.88, d2 * 0.88, r, lod)

  // Tier 3: Futuristic glazed conservatory crown dome + wedge skylight.
  let h3 = h - h2
  b.add(
    "wedge",
    x - 0.04,
    h2 + h3 * 0.45 + 0.04,
    z - 0.05,
    w2 * 0.7,
    h3 * 0.9,
    d2 * 0.68,
    0x8be6f5
  )
  b.add("dome", x - 0.04, h + 0.09, z - 0.05, w2 * 0.52, 0.16, d2 * 0.52, 0x9ef0ff)

  // Inviting warm market stalls below.
  b.add("light", x, 0.1, z + d1 * 0.5 + 0.006, w1 * 0.66, 0.11, 0.016, 0xffe494)
  b.add("wedge", x, 0.175, z + d1 * 0.5 + 0.04, w1 * 0.72, 0.046, 0.075, pickF(kAwnings, r))

  if lod == 0 {
    // White structural exoskeleton ribs.
    for rx: Float in [-0.39, 0, 0.39] {
      b.box(
        x + rx,
        h1 * 0.5 + 0.04,
        z + d1 * 0.5 + 0.012,
        0.024,
        h1 + 0.02,
        0.024,
        BuildingPalette.white
      )
    }
    for rx: Float in [-0.24, 0.16] {
      b.box(
        x + rx,
        (h1 + h2) * 0.5 + 0.04,
        z - 0.05 + d2 * 0.5 + 0.012,
        0.022,
        h2 - h1,
        0.022,
        BuildingPalette.white
      )
    }
    b.add("lamp", x - 0.04, h + 0.18, z - 0.05, 0.036, 0.036, 0.036, 0xaff5ff)
    tree(b, x + 0.34, z + 0.36, 0.26, q, 0)
  }
}

// 8. Ocean Liner Inspired White Boutique (commercial kind=3, 30 lv=1..3).
private func oceanLinerBoutique(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 449)
  let flip: Float = s > 0.5 ? 1 : -1
  let scale: Float = kind == 11 ? 1.12 : 1.0
  let lvBase: Float = lv == 1 ? 0.42 : (lv == 2 ? 0.92 : 1.54)
  let h = lvBase * (0.94 + 0.14 * r) * scale
  let w: Float = 0.76
  let d: Float = 0.66
  let navy: UInt32 = 0x1b4b8a

  if lod == 2 {
    b.add("house", x - flip * 0.08, h * 0.5, z, w * 0.72, h, d * 0.85, BuildingPalette.white)
    b.add("roundHouse", x + flip * 0.2, h * 0.45, z, 0.42, h * 0.9, 0.56, BuildingPalette.white)
    return
  }

  b.add("paving", x, 0.02, z, 0.96, 0.04, 0.96, 0xd8dbce)

  // Streamline white hull body + sweeping curved prow.
  b.add("house", x - flip * 0.09, h * 0.5 + 0.03, z, w * 0.68, h, d * 0.84, BuildingPalette.white)
  b.add(
    "roundHouse",
    x + flip * 0.18,
    h * 0.44 + 0.03,
    z,
    0.44,
    h * 0.88,
    d * 0.82,
    BuildingPalette.white
  )

  // Horizontal navy speed-stripes & recessed teal ribbon glass bands.
  let bands = lv == 1 ? 1 : (lv == 2 ? 2 : 3)
  for i in 0..<bands {
    let by = 0.22 + Float(i) * ((h - 0.24) / Float(max(1, bands)))
    b.box(x - flip * 0.09, by, z, w * 0.72, 0.034, d * 0.88, navy)
    b.add("cylinder", x + flip * 0.18, by, z, 0.46, 0.034, d * 0.85, navy)
    if by + 0.09 < h {
      b.add("roundGlass", x + flip * 0.18, by + 0.065, z, 0.445, 0.065, d * 0.825, 0x2a8f9d)
    }
  }

  // Teakwood promenade upper deck + nautical ship-funnel skylight stack.
  let deckY = h * 0.88 + 0.04
  b.add("cylinder", x + flip * 0.18, deckY, z, 0.44, 0.028, d * 0.82, 0xc38e5a)
  b.box(x - flip * 0.09, h + 0.042, z, w * 0.72, 0.028, d * 0.88, BuildingPalette.white)
  b.add("wood", x - flip * 0.09, h + 0.062, z, w * 0.56, 0.018, d * 0.7, 0xc38e5a)
  b.add("cylinder", x - flip * 0.12, h + 0.15, z - 0.06, 0.18, 0.16, 0.24, 0xd94b38)
  b.add("cylinder", x - flip * 0.12, h + 0.22, z - 0.06, 0.19, 0.045, 0.25, navy)

  // Warm boutique window arcade along street front.
  b.add("light", x - flip * 0.06, 0.11, z + d * 0.42 + 0.01, 0.44, 0.1, 0.016, 0xffe6a3)

  if lod == 0 {
    // Ship bridge radar mast & bow railings.
    b.add("cylinder", x + flip * 0.02, h + 0.16, z + 0.1, 0.024, 0.2, 0.024, BuildingPalette.white)
    b.add("lamp", x + flip * 0.02, h + 0.27, z + 0.1, 0.032, 0.032, 0.032, 0x9ef3ff)
    b.add("wedge", x - flip * 0.06, 0.18, z + d * 0.42 + 0.038, 0.46, 0.042, 0.072, navy)
    addHedge(b, x - flip * 0.28, 0.04, z + 0.4, 0.22, 0.06, pickF(BuildingPalette.hedges, q), lod)
  }
}

// 9. Copper Tower with Curving Blue Glass Facade (commercial kind=3, 30, 11 lv=3..4/5).
private func copperCurveTower(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 463)
  let flip: Float = s > 0.5 ? 1 : -1
  let scale: Float = kind == 11 ? 1.18 : (kind == 30 ? 0.94 : 1.0)
  let h = kCopperCurveHeights[lv] * (0.94 + 0.16 * r) * scale
  let w: Float = 0.68 + r * 0.12
  let d: Float = 0.66 + q * 0.12
  let cop = pickF(kCopper, s)
  let deepCop: UInt32 = 0x8f4d2e
  let bGlass = pickF(kCurveGlass, q)

  if lod == 2 {
    b.add("house", x - flip * 0.06, h * 0.5, z - 0.05, w * 0.72, h, d * 0.72, cop)
    b.add("roundGlass", x + flip * 0.07, h * 0.46, z + 0.06, w * 0.74, h * 0.92, d * 0.74, bGlass)
    b.add("cone", x, h + 0.24, z, 0.16, 0.44, 0.16, cop)
    return
  }

  b.add("paving", x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5)

  // Recessed dark-copper retail podium with warm lobby glow.
  b.box(x, 0.12, z, w + 0.06, 0.16, d + 0.06, deepCop)
  b.box(x, 0.215, z, w + 0.09, 0.032, d + 0.09, cop)
  b.add("light", x, 0.12, z + d * 0.5 + 0.032, w * 0.62, 0.1, 0.016, 0xdcf7ff)

  // Sculptural warm copper spine & side wings embracing a curving sapphire glass facade.
  b.add("house", x - flip * 0.08, h * 0.5 + 0.04, z - 0.07, w * 0.66, h, d * 0.66, cop)
  b.add(
    "roundGlass",
    x + flip * 0.08,
    h * 0.46 + 0.04,
    z + 0.07,
    w * 0.74,
    h * 0.92,
    d * 0.74,
    bGlass
  )

  // Horizontal burnished-copper spandrel rings around the curved glass prow.
  for y in stride(from: Float(0.52), to: h * 0.9, by: 0.44) {
    b.add("cylinder", x + flip * 0.08, y, z + 0.07, w * 0.765, 0.028, d * 0.765, cop)
  }

  // Crown: sloped copper-and-glass lantern + slender copper finial.
  b.box(x - flip * 0.08, h + 0.055, z - 0.07, w * 0.7, 0.038, d * 0.7, deepCop)
  b.add("roundGlass", x - flip * 0.04, h + 0.18, z - 0.04, w * 0.46, 0.22, d * 0.46, bGlass)
  b.add(
    "wedge",
    x - flip * 0.04,
    h + 0.34,
    z - 0.04,
    w * 0.48,
    0.14,
    d * 0.48,
    cop,
    flip > 0 ? 0 : Float.pi
  )

  let spireH: Float = lv >= 4 ? 0.58 : 0.38
  b.add(
    "cylinder",
    x - flip * 0.04,
    h + 0.38 + spireH * 0.5,
    z - 0.04,
    0.028,
    spireH,
    0.028,
    cop
  )
  b.add("lamp", x - flip * 0.04, h + 0.38 + spireH, z - 0.04, 0.052, 0.052, 0.052, 0xffdfa0)

  if lod == 0 {
    // Vertical copper pilasters along rear masonry spine + street trees.
    for dx: Float in [-1, 1] {
      b.box(
        x - flip * 0.08 + dx * w * 0.31,
        h * 0.52 + 0.04,
        z - 0.07,
        0.042,
        h + 0.04,
        d * 0.68,
        deepCop
      )
    }
    b.add("wedge", x, 0.19, z + d * 0.5 + 0.07, w * 0.52, 0.045, 0.075, cop)
    tree(b, x - flip * 0.4, z + 0.4, 0.3, q, 0)
  }
}

// MARK: Industrial Variants

// 10. Train-Era Brick Warehouse with Water Tank (industrial kind=4, 31, 32 lv=1..5).
private func brickRailWarehouse(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 479)
  let mult: Float = kind == 32 ? 1.55 : (kind == 31 ? 1.22 : 1.0)
  let h = (0.34 + q * 0.18) * (1.0 + Float(lv - 1) * 0.18) * mult
  let brickCol = pickF(kWarmBrick, r)
  let w: Float = 0.78
  let d: Float = 0.58

  if lod == 2 {
    b.add("house", x, h * 0.5, z - 0.04, w, h, d, brickCol)
    b.add("cylinder", x + 0.22, h + 0.22, z - 0.12, 0.22, 0.22, 0.22, 0x9c673d)
    b.add("cone", x + 0.22, h + 0.37, z - 0.12, 0.24, 0.09, 0.24, kCharcoal)
    return
  }

  b.add("paving", x, 0.018, z, 0.96, 0.036, 0.96, 0x8f979e)

  // Masonry warehouse hall + stone cornice + clerestory roof monitor.
  b.add("house", x - 0.02, h * 0.5 + 0.02, z - 0.06, w, h, d, brickCol)
  b.box(x - 0.02, h + 0.035, z - 0.06, w + 0.04, 0.032, d + 0.04, kTrim)
  b.add("ironGable", x - 0.02, h + 0.1, z - 0.06, w + 0.02, 0.1, d, kSlateRoof[0])
  b.box(x - 0.02, h + 0.155, z - 0.06, w * 0.58, 0.048, 0.18, 0x4e5f6e)

  // Elevated rooftop cedar water tank on steel trestle legs.
  let tx = x + (s > 0.5 ? Float(0.22) : Float(-0.22))
  let tz = z - 0.14
  let legH: Float = 0.14
  let roofTop = h + 0.05
  for dx: Float in [-0.06, 0.06] {
    for dz: Float in [-0.06, 0.06] {
      b.box(tx + dx, roofTop + legH * 0.5, tz + dz, 0.022, legH, 0.022, kCharcoal)
    }
  }
  b.box(tx, roofTop + legH, tz, 0.19, 0.02, 0.19, kDarkSteel)
  b.add("cylinder", tx, roofTop + legH + 0.11, tz, 0.2, 0.2, 0.2, 0x9c673d)
  b.add("cylinder", tx, roofTop + legH + 0.07, tz, 0.208, 0.018, 0.208, kCharcoal)
  b.add("cylinder", tx, roofTop + legH + 0.15, tz, 0.208, 0.018, 0.208, kCharcoal)
  b.add("cone", tx, roofTop + legH + 0.255, tz, 0.22, 0.09, 0.22, kCharcoal)

  // Brick boiler chimney.
  let stackX = x - (s > 0.5 ? Float(0.28) : Float(-0.28))
  let stackH = h * 0.8 + 0.34
  b.add("cylinder", stackX, stackH * 0.5 + 0.02, z - 0.24, 0.1, stackH, 0.1, 0x8f3f2f)
  b.add("cylinder", stackX, stackH + 0.03, z - 0.24, 0.115, 0.035, 0.115, kCharcoal)

  // Timber freight loading dock along front facade.
  b.add("wood", x - 0.02, 0.05, z + 0.28, w * 0.9, 0.044, 0.12, 0xa36d40)

  if lod == 0 {
    // Rolling freight doors, steel rain canopies, brick pilasters & cargo crates.
    for i in 0..<3 {
      let bx = x - 0.26 + Float(i) * 0.24
      b.box(bx, 0.11, z + 0.235, 0.13, 0.12, 0.02, kDarkSteel)
      b.add("wedge", bx, 0.185, z + 0.26, 0.15, 0.032, 0.055, 0x455666)
    }
    for px: Float in [-0.39, -0.14, 0.12, 0.35] {
      b.box(x + px, h * 0.5 + 0.02, z + 0.23, 0.032, h, 0.022, 0x8f3f2f)
    }
    b.add("light", x - 0.02, h + 0.155, z + 0.034, w * 0.48, 0.024, 0.014, 0xffe49e)
    b.add("wood", x + 0.22, 0.095, z + 0.31, 0.09, 0.06, 0.08, 0xc9935b)
    b.box(x - 0.24, 0.095, z + 0.31, 0.1, 0.06, 0.08, 0x258db5)
    b.add("lamp", tx, roofTop + legH + 0.305, tz, 0.034, 0.034, 0.034, 0xe84b27)
  }
}

// 11. Heritage Brick & Copper Kettle Works (industrial kind=4, 31, 32 lv=1..5).
private func copperCraftWorks(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  _ = r
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 491)
  let mult: Float = kind == 32 ? 1.5 : (kind == 31 ? 1.2 : 1.0)
  let h = (0.36 + q * 0.18) * (1.0 + Float(lv - 1) * 0.18) * mult
  let wall = pickF(kWarmBrick, q)
  let cop = pickF(kCopper, s)

  if lod == 2 {
    b.add("house", x - 0.1, h * 0.5, z, 0.56, h, 0.66, wall)
    b.add("cylinder", x + 0.26, h * 0.46, z, 0.26, h * 0.92, 0.26, cop)
    return
  }

  b.add("paving", x, 0.018, z, 0.96, 0.036, 0.96, 0x949ba2)
  b.add("house", x - 0.12, h * 0.5 + 0.02, z - 0.03, 0.56, h, 0.66, wall)
  b.box(x - 0.12, h + 0.035, z - 0.03, 0.6, 0.032, 0.7, kTrim)
  b.add("ironGable", x - 0.12, h + 0.1, z - 0.03, 0.58, 0.11, 0.68, 0x3b4a59)

  // Twin copper brew/storage kettles + elevated pipe bridge.
  for dz: Float in [-0.18, 0.14] {
    let kh = h * (dz < 0 ? 0.92 : 0.78)
    b.add("cylinder", x + 0.26, kh * 0.5 + 0.02, z + dz, 0.24, kh, 0.24, cop)
    b.add("dome", x + 0.26, kh + 0.06, z + dz, 0.24, 0.1, 0.24, cop)
  }
  b.box(x + 0.06, h * 0.66, z - 0.04, 0.34, 0.038, 0.045, kTrim)

  if lod == 0 {
    b.box(x - 0.12, 0.095, z + 0.31, 0.18, 0.13, 0.02, kDarkSteel)
    b.add("wedge", x - 0.12, 0.175, z + 0.34, 0.22, 0.04, 0.065, 0x258999)
    b.add("wood", x + 0.26, 0.055, z + 0.35, 0.12, 0.055, 0.09, 0xb87e4d)
    b.add("lamp", x + 0.26, h * 0.92 + 0.12, z - 0.18, 0.032, 0.032, 0.032, 0xffe6a3)
  }
}

// MARK: Mixed-Use Variants

// 12. Non-Purple Mixed-Use Neighborhood Variants (kind=33, 34, 35: shop below + apartments above).
private func mixedNeighborhoodLot(
  _ b: RecipeBuilder,
  _ ix: Int,
  _ iz: Int,
  _ kind: Int,
  _ lv: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int,
  _ tree: TreeFn
) {
  let x = Float(ix)
  let z = Float(iz)
  let s = cityHashF(ix, iz, 509)
  let variant = Int(floor(cityHash(ix, iz, 521) * 3.0))
  let h: Float
  if kind == 33 {
    h = (0.4 + 0.1 * r) * (1.0 + Float(lv - 1) * 0.18)
  } else if kind == 34 {
    h = (0.64 + 0.2 * r) * (1.0 + Float(lv - 1) * 0.24)
  } else {
    h = (0.78 + 0.3 * r) * kMixedHighHeights[lv]
  }
  let hBase: Float = kind == 33 ? 0.18 : (kind == 34 ? 0.22 : 0.26)
  let hApt = max(Float(0.2), h - hBase)
  let w: Float = 0.72 + r * 0.08
  let d: Float = 0.68 + q * 0.08
  let awnCol = pickF(kAwnings, s)

  if variant == 0 {
    // 12a. Corner Bistro & Terracotta Loft Apartments (warm sandstone + copper/terracotta trim).
    let wall = pickF(kSandStone, q)
    let roofCol = pickF(kCopper, r)
    if lod == 2 {
      b.box(x, hBase * 0.5, z, w, hBase, d, kDarkSteel)
      b.add("house", x - 0.03, hBase + hApt * 0.5, z - 0.03, w * 0.82, hApt, d * 0.8, wall)
      b.add("gable", x - 0.03, hBase + hApt + 0.08, z - 0.03, w * 0.84, 0.14, d * 0.82, roofCol)
      return
    }
    b.add("paving", x, 0.02, z, 0.97, 0.04, 0.97, 0xcacbb9)
    addShopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, kTrim, lod)
    if kind >= 34 {
      addRooftopGarden(b, x, hBase + 0.056, z - 0.02, w * 0.92, d * 0.92, s, lod)
    }

    let aw = kind == 33 ? w * 0.92 : w * 0.76
    let ad = kind == 33 ? d * 0.9 : d * 0.74
    let ax = kind == 33 ? x : x - 0.04
    let az = kind == 33 ? z - 0.02 : z - 0.06
    b.add("house", ax, hBase + hApt * 0.5 + 0.04, az, aw, hApt, ad, wall)
    b.box(ax, hBase + hApt + 0.052, az, aw + 0.04, 0.034, ad + 0.04, kTrim)
    b.add("gable", ax, hBase + hApt + 0.125, az, aw + 0.03, 0.12, ad + 0.03, roofCol)

    if lod == 0 {
      for y in stride(from: hBase + 0.24, to: hBase + hApt - 0.04, by: 0.26) {
        b.box(ax, y, az + ad * 0.5 + 0.016, aw * 0.64, 0.022, 0.042, BuildingPalette.white)
      }
      tree(b, x - 0.4, z + 0.4, 0.26, q, 0)
    }
    return
  }

  if variant == 1 {
    // 12b. Emerald Arcade Shops & Narrow Brick Row Apartments Above.
    if lod == 2 {
      b.box(x, hBase * 0.5, z, w, hBase, d, 0x224f49)
      b.add(
        "house",
        x,
        hBase + hApt * 0.5,
        z - 0.02,
        w * 0.9,
        hApt,
        d * 0.84,
        pickF(kWarmBrick, r)
      )
      return
    }
    b.add("paving", x, 0.02, z, 0.97, 0.04, 0.97, 0xc7c8b8)
    addShopPodium(b, x, z - 0.02, w, d, hBase, s, 0x2d8b78, 0xd8c398, lod)

    let bays = 2
    let bw = (w * 0.92) / Float(bays) - 0.012
    let bd = d * (kind == 33 ? 0.88 : 0.78)
    let bz = kind == 33 ? z - 0.02 : z - 0.05
    for i in 0..<bays {
      let bx = x + (i == 0 ? -w * 0.235 : w * 0.235)
      let bh = hApt * (i == 0 ? 1.0 : 0.92 + 0.14 * q)
      b.add(
        "house",
        bx,
        hBase + bh * 0.5 + 0.04,
        bz,
        bw,
        bh,
        bd,
        pickF(kWarmBrick, r + Float(i) * 0.35)
      )
      b.box(bx, hBase + bh + 0.052, bz, bw + 0.025, 0.03, bd + 0.03, kTrim)
      b.add(
        "gable",
        bx,
        hBase + bh + 0.115,
        bz,
        bw + 0.02,
        0.1,
        bd + 0.02,
        pickF(kSlateRoof, s + Float(i) * 0.4)
      )
    }
    if lod == 0 {
      b.box(x - w * 0.2, hBase + hApt + 0.13, bz - bd * 0.22, 0.044, 0.1, 0.044, 0x9e4332)
      tree(b, x + 0.39, z + 0.39, 0.25, r, 0)
    }
    return
  }

  // 12c. Neighborhood Marquee / Bookshop Below + Curved-Bay Cream Apartments Above.
  let wall = pickF(kCreamPlaster, r)
  let capCol = pickF(kSlateRoof, q)
  if lod == 2 {
    b.box(x, hBase * 0.5, z, w, hBase, d, kDarkSteel)
    b.add("house", x - 0.04, hBase + hApt * 0.5, z - 0.03, w * 0.84, hApt, d * 0.82, wall)
    b.add(
      "dome",
      x + w * 0.22,
      hBase + hApt + 0.1,
      z + d * 0.18,
      0.26,
      0.14,
      0.26,
      pickF(kCopper, s)
    )
    return
  }

  b.add("paving", x, 0.02, z, 0.97, 0.04, 0.97, 0xc9cbbd)
  addShopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, 0xe8b24c, lod)

  let tw = w * (kind == 33 ? 0.9 : 0.78)
  let td = d * (kind == 33 ? 0.88 : 0.74)
  let tx = kind == 33 ? x : x - 0.04
  let tz = kind == 33 ? z - 0.02 : z - 0.05
  b.add("house", tx, hBase + hApt * 0.5 + 0.04, tz, tw, hApt, td, wall)
  b.add(
    "roundHouse",
    tx + tw * 0.26,
    hBase + hApt * 0.5 + 0.04,
    tz + td * 0.22,
    0.26,
    hApt + 0.04,
    0.26,
    wall
  )
  b.box(tx, hBase + hApt + 0.052, tz, tw + 0.04, 0.032, td + 0.04, capCol)
  b.add(
    "dome",
    tx + tw * 0.26,
    hBase + hApt + 0.14,
    tz + td * 0.22,
    0.26,
    0.13,
    0.26,
    pickF(kCopper, s)
  )
  addRooftopGarden(b, tx, hBase + hApt + 0.068, tz, tw * 0.84, td * 0.82, q, lod)

  if lod == 0 {
    for y in stride(from: hBase + 0.26, to: hBase + hApt - 0.04, by: 0.28) {
      b.box(tx, y, tz + td * 0.5 + 0.014, tw * 0.58, 0.02, 0.04, BuildingPalette.white)
    }
    tree(b, x - 0.4, z + 0.4, 0.26, s, 0)
  }
}

// MARK: DistrictStyles Namespace

enum DistrictStyles {
  @discardableResult
  static func alternateLot(
    _ b: RecipeBuilder,
    _ x: Int,
    _ z: Int,
    _ kind: Int,
    _ level: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) -> Bool {
    if level < 1 { return false }
    let lv = max(1, min(5, level))

    // Preserve the central spire and existing level-5 tower skyline.
    if x == 79 && z == 77 { return false }
    if lv == 5 && (kind == 3 || kind == 10 || kind == 11) { return false }

    let drawTree = tree ?? kNoopTree
    let qLod = lod

    // Deterministic ~31.5% per-lot selection mixed evenly with existing architectural styles.
    let gate = cityHash(x, z, 355)
    if gate >= 0.315 { return false }

    let pickSeed = cityHash(x, z, 418)

    if kind == 2 {
      if pickSeed < 0.52 {
        japaneseCourtyardHouse(b, x, z, r, q, qLod, drawTree)
      } else {
        cliffChalet(b, x, z, r, q, qLod, drawTree)
      }
      return true
    }

    if kind == 29 || kind == 10 {
      if lv <= 3 && (kind == 29 || pickSeed < 0.72) {
        brickRowApartments(b, x, z, kind, lv, r, q, qLod, drawTree)
      } else if kind == 29 && pickSeed < 0.55 {
        brickRowApartments(b, x, z, kind, lv, r, q, qLod, drawTree)
      } else {
        brickTerraceTower(b, x, z, kind, lv, r, q, qLod, drawTree)
      }
      return true
    }

    if kind == 3 || kind == 30 || kind == 11 {
      if lv <= 2 {
        if pickSeed < 0.27 {
          solarAtriumMall(b, x, z, kind, lv, r, q, qLod, drawTree)
        } else if pickSeed < 0.53 {
          indieTheater(b, x, z, lv, r, q, qLod)
        } else if pickSeed < 0.78 {
          steppedGreenhouseMarket(b, x, z, kind, lv, r, q, qLod, drawTree)
        } else {
          oceanLinerBoutique(b, x, z, kind, lv, r, q, qLod)
        }
        return true
      }
      if lv == 3 && pickSeed >= 0.5 {
        if pickSeed < 0.68 {
          steppedGreenhouseMarket(b, x, z, kind, lv, r, q, qLod, drawTree)
        } else if pickSeed < 0.85 {
          oceanLinerBoutique(b, x, z, kind, lv, r, q, qLod)
        } else {
          solarAtriumMall(b, x, z, kind, lv, r, q, qLod, drawTree)
        }
        return true
      }
      copperCurveTower(b, x, z, kind, lv, r, q, qLod, drawTree)
      return true
    }

    if kind == 4 || kind == 31 || kind == 32 {
      if pickSeed < 0.65 {
        brickRailWarehouse(b, x, z, kind, lv, r, q, qLod)
      } else {
        copperCraftWorks(b, x, z, kind, lv, r, q, qLod)
      }
      return true
    }

    if kind == 33 || kind == 34 || kind == 35 {
      mixedNeighborhoodLot(b, x, z, kind, lv, r, q, qLod, drawTree)
      return true
    }

    return false
  }
}
