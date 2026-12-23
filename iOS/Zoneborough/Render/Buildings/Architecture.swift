import Foundation

// MARK: File-Local Palette Aliases and Helpers

private let kWhite: UInt32 = BuildingPalette.white
private let kTrim: UInt32 = BuildingPalette.trim
private let kRed: UInt32 = BuildingPalette.red

private let kHighDensityLevelMap: [Int] = [0, 2, 3, 3, 4, 5]
private let kTowerHeightScale: [Float] = [0.25, 0.5, 1.03, 1.87, 2.95, 4.38]

@inline(__always)
private func hashCoord(_ x: Float, _ z: Float, _ seed: Int) -> Float {
  cityHashF(Int(x), Int(z), seed)
}

@inline(__always)
private func hashBucket(_ x: Float, _ z: Float, _ seed: Int, _ count: Int) -> Int {
  let idx = Int(floor(cityHash(Int(x), Int(z), seed) * Double(count)))
  return min(count - 1, max(0, idx))
}

private func roofGarden(
  _ b: RecipeBuilder,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ seed: Float,
  _ lod: Int
) {
  b.add("lawn", x, y + 0.012, z, w * 0.78, 0.02, d * 0.78, 0x69b84a)
  if lod != 0 { return }
  let g1 = pickF(BuildingPalette.hedges, seed)
  b.add("shrub", x - w * 0.2, y + 0.055, z + d * 0.18, 0.09, 0.08, 0.09, g1)
  b.add("shrub", x + w * 0.22, y + 0.05, z - d * 0.16, 0.08, 0.07, 0.08, 0x85be3e)
  if seed > 0.45 {
    // Timber pergola frame and warm patio bollard.
    for dx: Float in [-1, 1] {
      for dz: Float in [-1, 1] {
        b.box(x + dx * w * 0.18, y + 0.06, z + dz * d * 0.16, 0.02, 0.1, 0.02, 0x9c6e46)
      }
    }
    b.box(x, y + 0.112, z, w * 0.42, 0.014, d * 0.38, 0xc79564)
    b.add("lamp", x + w * 0.24, y + 0.045, z + d * 0.22, 0.036, 0.036, 0.036, 0xffe6a3)
  }
}

private func streetFront(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ s: Float,
  _ awnColor: UInt32,
  _ lampColor: UInt32
) {
  // Storefront base frame, projecting awnings, lit fascia sign, and sidewalk bollard.
  b.box(x, 0.11, z, w + 0.055, 0.16, d + 0.055, 0x344656)
  b.box(x, 0.205, z, w + 0.085, 0.032, d + 0.085, kTrim)
  b.add("wedge", x, 0.165, z + d * 0.5 + 0.055, w * 0.56, 0.065, 0.09, awnColor)
  b.add("light", x, 0.23, z + d * 0.5 + 0.042, w * 0.34, 0.034, 0.024, lampColor)
  if s > 0.42 {
    b.add("wedge", x + w * 0.5 + 0.05, 0.165, z, 0.09, 0.065, d * 0.48, awnColor, Float.pi * 0.5)
  }
  b.box(x - w * 0.36, 0.055, z + d * 0.5 + 0.09, 0.02, 0.07, 0.02, 0x3e4b59)
  b.add("lamp", x - w * 0.36, 0.1, z + d * 0.5 + 0.09, 0.038, 0.038, 0.038, 0xffe9a8)
}

// MARK: Private Building Archetypes

private func lowCommercial(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ h: Float,
  _ r: Float,
  _ q: Float,
  _ s: Float,
  _ lod: Int
) {
  let bs = BuildingStyles.blockStyle(Int(x), Int(z))
  if bs.isNew {
    if bs.lotHash < 0.68 {
      BuildingStyles.boutiqueCornerShop(b, x, z, h, r, q, lod)
    } else {
      BuildingStyles.curvedResort(b, x, z, max(Float(0.32), h), r, q, lod, nil)
    }
    return
  }

  let style = hashBucket(x, z, 23, 3)
  let awn = pickF(BuildingPalette.awnings, s)
  let body = pickF(BuildingPalette.sandStone, r)
  let glassCol = pickF(BuildingPalette.tealGlass, q)

  if lod == 2 {
    b.add(style == 2 ? "roundGlass" : "house", x, h * 0.5, z, 0.72, h, 0.7, body)
    return
  }

  b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd)

  if style == 0 {
    // Corner bistro / shopfront with warm brick, awning, and roof skylight.
    let w: Float = 0.74
    let d: Float = 0.68
    b.add("house", x, h * 0.5 + 0.03, z - 0.03, w, h, d, pickF(BuildingPalette.brick, r))
    b.box(x, h + 0.048, z - 0.03, w + 0.06, 0.042, d + 0.06, kTrim)
    if lod == 0 {
      streetFront(b, x, z - 0.03, w, d, s, awn, 0xffe49e)
      b.add("light", x + 0.12, h + 0.08, z - 0.03, 0.24, 0.035, 0.22, 0xe2f6ff)
      b.box(x - 0.18, h + 0.09, z - 0.12, 0.14, 0.055, 0.14, kWhite)
    }
  } else if style == 1 {
    // Twin narrow row shops with contrasting facades and staggered parapets.
    let h2 = h * (0.85 + 0.35 * s)
    b.add("house", x - 0.2, h * 0.5 + 0.03, z - 0.02, 0.36, h, 0.68, body)
    b.add("house", x + 0.2, h2 * 0.5 + 0.03, z - 0.02, 0.36, h2, 0.68, pickF(BuildingPalette.plaster, q))
    b.box(x - 0.2, h + 0.045, z - 0.02, 0.39, 0.035, 0.72, pickF(BuildingPalette.slate, r))
    b.box(x + 0.2, h2 + 0.045, z - 0.02, 0.39, 0.035, 0.72, pickF(BuildingPalette.roofs, s))
    if lod == 0 {
      b.add("wedge", x - 0.2, 0.16, z + 0.37, 0.28, 0.06, 0.09, awn)
      b.add("wedge", x + 0.2, 0.16, z + 0.37, 0.28, 0.06, 0.09, pickF(BuildingPalette.awnings, q))
      b.add("light", x - 0.2, 0.22, z + 0.34, 0.2, 0.03, 0.02, 0xffd782)
      b.add("light", x + 0.2, 0.22, z + 0.34, 0.2, 0.03, 0.02, 0xd8f6ff)
    }
  } else {
    // Glass pavilion cafe with overhanging copper canopy.
    let rad: Float = 0.68
    b.add("roundGlass", x, h * 0.5 + 0.03, z, rad, h, rad, glassCol)
    b.add("cylinder", x, h + 0.055, z, rad + 0.16, 0.042, rad + 0.16, pickF(BuildingPalette.copper, s))
    if lod == 0 {
      b.add("dome", x, h + 0.12, z, rad * 0.56, 0.12, rad * 0.56, 0xc9ecf5)
      b.add("lamp", x + 0.26, 0.08, z + 0.34, 0.038, 0.038, 0.038, 0xffe9a8)
      b.add("lamp", x - 0.26, 0.08, z + 0.34, 0.038, 0.038, 0.038, 0xffe9a8)
    }
  }
}

private func midRiseBlock(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ office: Bool,
  _ h: Float,
  _ r: Float,
  _ q: Float,
  _ s: Float,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let bs = BuildingStyles.blockStyle(Int(x), Int(z))
  if bs.isNew {
    if !office {
      if bs.lotHash < 0.34 {
        BuildingStyles.pairedTownhouse(b, x, z, r, q, lod, tree, 2)
      } else if bs.lotHash < 0.6 {
        BuildingStyles.mediterraneanVilla(b, x, z, r, q, lod, tree, 2)
      } else if bs.lotHash < 0.85 {
        BuildingStyles.curvedResort(b, x, z, h * 0.9, r, q, lod, tree)
      } else {
        BuildingStyles.historicClockMidrise(b, x, z, false, h, r, q, lod, tree)
      }
    } else if bs.lotHash < 0.44 {
      BuildingStyles.historicClockMidrise(b, x, z, true, h, r, q, lod, tree)
    } else if bs.lotHash < 0.78 {
      BuildingStyles.terracedGlassOffice(b, x, z, 2, h, r, q, lod)
    } else {
      BuildingStyles.curvedResort(b, x, z, h * 0.95, r, q, lod, tree)
    }
    return
  }

  let style = hashBucket(x, z, 29, office ? 3 : 4)
  let w = 0.62 + r * 0.2
  let d = 0.6 + q * 0.18

  if lod == 2 {
    let shape: String = (office && style == 2) ? "roundGlass" : ((office && style == 1) ? "glass" : "house")
    let col = office ? pickF(BuildingPalette.tealGlass, r) : pickF(BuildingPalette.sandStone, q)
    b.add(shape, x, h * 0.5, z, w, h, d, col)
    return
  }

  b.box(x, 0.02, z, 0.97, 0.04, 0.97, 0xc6c8b8)

  if !office {
    // Mid-rise residential (kind 2 lv 2, or kind 10 lv 2).
    if style == 0 {
      // Three colorful narrow brownstones/townhomes side-by-side.
      let cols: [UInt32] = [
        pickF(BuildingPalette.brick, r),
        pickF(BuildingPalette.sandStone, q),
        pickF(BuildingPalette.slate, s),
      ]
      for i in -1...1 {
        let fi = Float(i)
        let bx = x + fi * 0.26
        let bh = h * (0.9 + Float((i + 2) % 2) * 0.14)
        b.add("house", bx, bh * 0.5 + 0.04, z - 0.02, 0.24, bh, d, cols[i + 1])
        b.box(bx, bh + 0.055, z - 0.02, 0.265, 0.034, d + 0.05, kTrim)
        if lod == 0 {
          b.box(bx, 0.04, z + d * 0.5 + 0.03, 0.11, 0.045, 0.08, 0xd8cdb8)
          b.add(
            "wedge",
            bx,
            0.15,
            z + d * 0.5 + 0.03,
            0.13,
            0.04,
            0.07,
            pickF(BuildingPalette.roofs, s + fi * 0.3)
          )
          b.box(bx, bh + 0.08, z - 0.02, 0.14, 0.04, 0.14, 0x768592)
        }
      }
      if lod == 0 {
        b.box(x, 0.045, z + 0.43, 0.78, 0.065, 0.065, pickF(BuildingPalette.hedges, r))
      }
    } else if style == 1 {
      // U-shaped courtyard apartment with projecting balconies and pitched gable wings.
      let wall = pickF(BuildingPalette.plaster, q)
      let rc = pickF(BuildingPalette.roofs, r)
      b.add("house", x, h * 0.5 + 0.04, z - d * 0.24, w, h, d * 0.48, wall)
      b.add("house", x - w * 0.32, h * 0.5 + 0.04, z + d * 0.12, w * 0.36, h, d * 0.48, wall)
      b.add("house", x + w * 0.32, h * 0.5 + 0.04, z + d * 0.12, w * 0.36, h, d * 0.48, wall)
      b.add("gable", x, h + 0.11, z - d * 0.24, w + 0.06, 0.14, d * 0.54, rc)
      if lod == 0 {
        for side: Float in [-1, 1] {
          for y in stride(from: Float(0.26), to: h - 0.05, by: 0.22) {
            b.box(x + side * (w * 0.5 + 0.02), y, z - 0.02, 0.05, 0.024, d * 0.48, kWhite)
          }
        }
        if let tree = tree {
          tree(b, x, z + d * 0.24, 0.28, s, 0)
        }
      }
    } else if style == 2 {
      // Curved-bay corner apartment with copper dome and cornice bands.
      let wall = pickF(BuildingPalette.brick, r)
      b.add("house", x - 0.08, h * 0.5 + 0.04, z - 0.04, w * 0.82, h, d * 0.86, wall)
      b.add("roundHouse", x + w * 0.28, h * 0.5 + 0.04, z + d * 0.24, 0.34, h + 0.08, 0.34, wall)
      b.add("dome", x + w * 0.28, h + 0.19, z + d * 0.24, 0.36, 0.16, 0.36, pickF(BuildingPalette.copper, s))
      b.box(x - 0.08, h + 0.055, z - 0.04, w * 0.86, 0.036, d * 0.9, kTrim)
      if lod == 0 {
        for y in stride(from: Float(0.24), to: h, by: 0.22) {
          b.box(x - 0.08, y, z - 0.04, w * 0.85, 0.022, d * 0.89, kWhite)
        }
        b.add("wedge", x - 0.08, 0.16, z + d * 0.43, 0.24, 0.05, 0.08, pickF(BuildingPalette.awnings, q))
      }
    } else {
      // Modernist stepped loft with balcony bands and roof garden.
      let wall = pickF(BuildingPalette.sandStone, r)
      b.add("house", x - 0.07, h * 0.5 + 0.04, z, w * 0.86, h, d * 0.88, wall)
      b.add(
        "glass",
        x + w * 0.26,
        h * 0.68 + 0.04,
        z + 0.05,
        w * 0.38,
        h * 0.52,
        d * 0.55,
        0x3b86a8
      )
      b.box(x - 0.07, h + 0.052, z, w * 0.9, 0.032, d * 0.92, pickF(BuildingPalette.slate, s))
      roofGarden(b, x - 0.07, h + 0.068, z, w * 0.78, d * 0.8, s, lod)
      if lod == 0 {
        for y in stride(from: Float(0.22), to: h - 0.05, by: 0.2) {
          b.box(x - 0.07, y, z + d * 0.46, w * 0.65, 0.024, 0.06, kWhite)
        }
      }
    }
  } else {
    // Mid-rise commercial (kind 3 or 11, lv 2).
    if style == 0 {
      // Main-Street Arcade with vertical pilasters, cornices, and storefront awnings.
      let wall = pickF(BuildingPalette.sandStone, q)
      b.add("house", x, h * 0.5 + 0.04, z, w, h, d, wall)
      b.box(x, h + 0.06, z, w + 0.07, 0.048, d + 0.07, pickF(BuildingPalette.slate, r))
      if lod == 0 {
        streetFront(b, x, z, w, d, s, pickF(BuildingPalette.awnings, s), 0xffe49e)
        for dx: Float in [-1, 0, 1] {
          b.box(x + dx * w * 0.36, h * 0.5 + 0.08, z + d * 0.5 + 0.014, 0.034, h * 0.72, 0.028, kWhite)
        }
        b.add("gable", x, h + 0.13, z, w * 0.68, 0.11, d * 0.66, pickF(BuildingPalette.copper, q))
      }
    } else if style == 1 {
      // Glass and copper loft with sloped wedge skylight and terrace.
      let gl = pickF(BuildingPalette.tealGlass, r)
      b.add("house", x, 0.15, z, w + 0.04, 0.22, d + 0.04, pickF(BuildingPalette.slate, s))
      b.add("glass", x - 0.05, h * 0.55 + 0.12, z, w * 0.86, h * 0.85, d * 0.86, gl)
      b.add(
        "wedge",
        x - 0.05,
        h + 0.12,
        z,
        w * 0.86,
        0.18,
        d * 0.86,
        pickF(BuildingPalette.copper, q),
        s > 0.5 ? Float.pi * 0.5 : 0
      )
      if lod == 0 {
        streetFront(b, x, z, w + 0.04, d + 0.04, s, pickF(BuildingPalette.awnings, r), 0xd8f6ff)
      }
    } else {
      // Rounded Art-Moderne Emporium.
      let gl = pickF(BuildingPalette.tealGlass, q)
      b.add("roundGlass", x + 0.07, h * 0.5 + 0.04, z + 0.06, w * 0.72, h, d * 0.72, gl)
      b.add(
        "house",
        x - 0.12,
        h * 0.42 + 0.04,
        z - 0.08,
        w * 0.56,
        h * 0.84,
        d * 0.68,
        pickF(BuildingPalette.sandStone, r)
      )
      b.add("cylinder", x + 0.07, h + 0.06, z + 0.06, w * 0.76, 0.04, d * 0.76, kWhite)
      if lod == 0 {
        roofGarden(b, x - 0.12, h * 0.84 + 0.05, z - 0.08, w * 0.5, d * 0.6, s, lod)
        streetFront(b, x, z, w * 0.86, d * 0.86, s, pickF(BuildingPalette.awnings, q), 0xffdfa0)
      }
    }
  }
  if lod == 0 && r > 0.45, let tree = tree {
    tree(b, x - 0.4, z + 0.4, 0.28, q, 0)
  }
}

private func residentialTower(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ h: Float,
  _ r: Float,
  _ q: Float,
  _ s: Float,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let bs = BuildingStyles.blockStyle(Int(x), Int(z))
  if bs.isNew && bs.lotHash < 0.65 {
    BuildingStyles.curvedResort(b, x, z, h * 0.92, r, q, lod, tree)
    return
  }

  let style = hashBucket(x, z, 37, 3)
  let w = 0.58 + r * 0.22
  let d = 0.58 + q * 0.2
  let wall = pickF(style == 1 ? BuildingPalette.sandStone : BuildingPalette.plaster, q)
  let acc = pickF(BuildingPalette.slate, r)

  if lod == 2 {
    b.add(style == 0 ? "roundHouse" : "house", x, h * 0.5, z, w, h, d, wall)
    return
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5)
  b.box(x, 0.13, z, w + 0.06, 0.18, d + 0.06, acc)

  if style == 0 {
    // Curved-bay balcony residential tower.
    b.add("house", x - 0.05, h * 0.5 + 0.04, z - 0.04, w * 0.82, h, d * 0.82, wall)
    b.add("roundHouse", x + w * 0.22, h * 0.5 + 0.04, z + d * 0.2, 0.42, h + 0.12, 0.42, wall)
    b.add("cylinder", x + w * 0.22, h + 0.18, z + d * 0.2, 0.46, 0.04, 0.46, kWhite)
    b.add("dome", x + w * 0.22, h + 0.27, z + d * 0.2, 0.36, 0.15, 0.36, pickF(BuildingPalette.copper, s))
    if lod == 0 {
      let step: Float = 0.34
      for y in stride(from: Float(0.36), to: h - 0.05, by: step) {
        b.box(x - 0.05, y, z - d * 0.44, w * 0.56, 0.026, 0.065, kWhite)
        b.box(x - w * 0.44, y, z - 0.04, 0.065, 0.026, d * 0.56, kWhite)
      }
      roofGarden(b, x - 0.05, h + 0.05, z - 0.04, w * 0.72, d * 0.72, s, lod)
    }
  } else if style == 1 {
    // Stepped terrace condo with lush terrace gardens and warm facade ribs.
    let h1 = h * 0.68
    b.add("house", x, h1 * 0.5 + 0.04, z, w, h1, d, wall)
    b.add("house", x - 0.06, h1 + (h - h1) * 0.5 + 0.04, z - 0.05, w * 0.7, h - h1, d * 0.7, wall)
    b.box(x - 0.06, h + 0.055, z - 0.05, w * 0.75, 0.04, d * 0.75, kWhite)
    roofGarden(b, x, h1 + 0.05, z, w * 0.92, d * 0.92, s, lod)
    roofGarden(b, x - 0.06, h + 0.075, z - 0.05, w * 0.62, d * 0.62, r, lod)
    if lod == 0 {
      for y in stride(from: Float(0.36), to: h1 - 0.06, by: 0.32) {
        b.box(x, y, z, w + 0.06, 0.028, d + 0.06, kWhite)
      }
      streetFront(b, x, z, w, d, s, pickF(BuildingPalette.awnings, r), 0xffe49e)
    }
  } else {
    // Twin-wing brick/slate high-rise with sky-bridge crown.
    let wingW = w * 0.42
    b.add("house", x - w * 0.25, h * 0.5 + 0.04, z, wingW, h, d * 0.88, pickF(BuildingPalette.brick, r))
    b.add("house", x + w * 0.25, h * 0.46 + 0.04, z, wingW, h * 0.92, d * 0.88, wall)
    b.box(x, h * 0.84, z, w * 0.85, 0.14, d * 0.46, acc)
    b.box(x - w * 0.25, h + 0.055, z, wingW + 0.05, 0.04, d * 0.92, kWhite)
    if lod == 0 {
      for y in stride(from: Float(0.38), to: h * 0.8, by: 0.34) {
        b.box(x, y, z + d * 0.45, w * 0.8, 0.026, 0.05, kWhite)
      }
      roofGarden(b, x + w * 0.25, h * 0.92 + 0.05, z, wingW * 0.9, d * 0.8, s, lod)
    }
  }
  if lod == 0 && lv >= 4 {
    b.add("lamp", x, h + 0.24, z, 0.045, 0.045, 0.045, 0xffe6a3)
  }
  if lod == 0 && r > 0.35, let tree = tree {
    tree(b, x - 0.4, z + 0.4, 0.3, q, 0)
  }
}

private func officeTower(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ lv: Int,
  _ h: Float,
  _ r: Float,
  _ q: Float,
  _ s: Float,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let bs = BuildingStyles.blockStyle(Int(x), Int(z))
  if lv < 5 && bs.isNew {
    if lv == 3 && bs.lotHash < 0.3 {
      BuildingStyles.historicClockMidrise(b, x, z, true, h * 0.72, r, q, lod, tree)
    } else if bs.lotHash < 0.76 {
      BuildingStyles.terracedGlassOffice(b, x, z, lv, h, r, q, lod)
    } else {
      BuildingStyles.curvedResort(b, x, z, h * 0.86, r, q, lod, tree)
    }
    return
  }

  let w = 0.58 + r * 0.24
  let d = 0.6 + q * 0.2
  let gl = pickF(BuildingPalette.tealGlass, r)
  let sand = pickF(BuildingPalette.sandStone, q)
  let sl = pickF(BuildingPalette.slate, s)
  let cop = pickF(BuildingPalette.copper, q)

  // Level 5 landmark towers have 3 bespoke crown silhouettes (height <= h + 1.95).
  let variant = lv == 5 ? hashBucket(x, z, 29, 3) : hashBucket(x, z, 19, 5)

  if lod == 2 {
    if variant == 0 {
      b.add("roundGlass", x, h * 0.5, z, w, h, d, gl)
      if lv >= 4 {
        b.add("roundGlass", x, h + 0.2, z, w * 0.66, 0.4, d * 0.66, gl)
      }
    } else if variant == 2 && lv >= 4 {
      b.add("house", x, h * 0.5, z, w, h, d, sand)
      b.add("cone", x, h + 0.4, z, w * 0.5, 0.8, d * 0.5, cop)
    } else {
      b.add("glass", x, h * 0.5, z, w, h, d, gl)
      if variant == 1 && lv >= 4 {
        b.add("glass", x + 0.14, h * 0.38, z + 0.12, w * 0.55, h * 0.76, d * 0.55, gl)
      }
    }
    return
  }

  // Ground plaza.
  b.box(x, 0.022, z, 0.99, 0.044, 0.99, 0xc4c6b5)

  if variant == 0 {
    // 0: Rounded curtain wall / multi-step cylinder tower.
    let oval: Float = s > 0.45 ? 1.0 : 0.82
    let rw = w * 0.94
    let rd = d * 0.94 * oval
    let h1 = h * 0.72
    let h2 = h * 0.28
    b.add("roundHouse", x, 0.12, z, rw + 0.06, 0.18, rd + 0.06, sl)
    b.add("cylinder", x, 0.22, z, rw + 0.1, 0.036, rd + 0.1, kWhite)
    b.add("roundGlass", x, h1 * 0.5 + 0.04, z, rw, h1, rd, gl)
    b.add("cylinder", x, h1 + 0.06, z, rw + 0.05, 0.045, rd + 0.05, kWhite)
    b.add("roundGlass", x, h1 + h2 * 0.5 + 0.06, z, rw * 0.76, h2, rd * 0.76, gl)
    b.add("cylinder", x, h + 0.08, z, rw * 0.8, 0.045, rd * 0.8, cop)
    // Crown rotunda and dome/spire (capped well below h + 1.95).
    b.add("roundGlass", x, h + 0.22, z, rw * 0.52, 0.26, rd * 0.52, gl)
    b.add("cylinder", x, h + 0.36, z, rw * 0.56, 0.036, rd * 0.56, kWhite)
    b.add("dome", x, h + 0.49, z, rw * 0.46, 0.24, rd * 0.46, cop)
    if lv >= 4 {
      let mastH: Float = lv == 5 ? 0.95 : 0.55
      b.add("cylinder", x, h + 0.61 + mastH * 0.5, z, 0.03, mastH, 0.03, kWhite)
      b.add("lamp", x, h + 0.61 + mastH, z, 0.06, 0.06, 0.06, kRed)
    }
    if lod == 0 {
      for a: Float in [0, 1.57, 3.14, 4.71] {
        b.add(
          "shrub",
          x + cos(a) * rw * 0.42,
          h1 + 0.11,
          z + sin(a) * rd * 0.42,
          0.08,
          0.07,
          0.08,
          0x61b34b
        )
      }
      b.add("light", x, 0.2, z + rd * 0.5 + 0.04, rw * 0.36, 0.032, 0.025, 0xd8f6ff)
      b.add("lamp", x, h + 0.37, z + rd * 0.27, 0.04, 0.04, 0.04, 0xffe6a3)
    }
  } else if variant == 1 {
    // 1: Sleek glass with offset volumes and roof terrace gardens.
    let mainW = w * 0.64
    let mainD = d * 0.66
    let ox: Float = s > 0.5 ? -0.1 : 0.1
    let oz: Float = q > 0.5 ? -0.09 : 0.09
    b.add("glass", x + ox, h * 0.5 + 0.04, z + oz, mainW, h, mainD, gl)
    b.box(x + ox, h + 0.055, z + oz, mainW + 0.05, 0.04, mainD + 0.05, sl)
    // Offset mid volume.
    let hMid = h * 0.66
    b.add(
      "glass",
      x - ox * 1.4,
      hMid * 0.5 + 0.04,
      z - oz * 1.2,
      w * 0.56,
      hMid,
      d * 0.56,
      pickF(BuildingPalette.windows, q)
    )
    b.box(x - ox * 1.4, hMid + 0.055, z - oz * 1.2, w * 0.6, 0.038, d * 0.6, kWhite)
    // Low cantilevered terrace podium.
    let hLow = max(Float(0.45), h * 0.34)
    b.add("house", x + ox * 0.4, hLow * 0.5 + 0.04, z - oz * 1.4, w * 0.8, hLow, d * 0.44, sand)
    b.box(x + ox * 0.4, hLow + 0.055, z - oz * 1.4, w * 0.84, 0.036, d * 0.48, kWhite)
    // Roof terrace gardens on all stepped roofs.
    roofGarden(b, x - ox * 1.4, hMid + 0.074, z - oz * 1.2, w * 0.52, d * 0.52, s, lod)
    roofGarden(b, x + ox, h + 0.075, z + oz, mainW * 0.92, mainD * 0.92, r, lod)
    if lod == 0 {
      // Vertical white architectural fins and angled skylight.
      for dx: Float in [-1, 1] {
        b.box(
          x + ox + (dx * mainW) * 0.5,
          h * 0.5 + 0.06,
          z + oz,
          0.038,
          h + 0.04,
          mainD + 0.04,
          kWhite
        )
      }
      b.add("wedge", x + ox, h + 0.14, z + oz, mainW * 0.48, 0.14, mainD * 0.46, 0x99d9ea)
      b.add(
        "light",
        x + ox,
        h + 0.06,
        z + oz + mainD * 0.5 + 0.025,
        mainW * 0.65,
        0.028,
        0.02,
        0xdff8ff
      )
      streetFront(b, x, z, w * 0.88, d * 0.88, s, pickF(BuildingPalette.awnings, r), 0xd8f6ff)
    }
    if lv >= 4 {
      b.add("cylinder", x + ox, h + 0.42, z + oz, 0.028, 0.65, 0.028, sl)
      b.add("lamp", x + ox, h + 0.75, z + oz, 0.055, 0.055, 0.055, kRed)
    }
  } else if variant == 2 {
    // 2: Art-Deco spire, vertical fins, and stepped copper/sand ziggurat crown.
    let bodyCol = (lv == 5 || q < 0.5) ? sand : sl
    let isGlass = bodyCol == sl
    b.box(x, 0.13, z, w + 0.07, 0.18, d + 0.07, sl)
    b.box(x, 0.23, z, w + 0.11, 0.04, d + 0.11, cop)
    b.add(isGlass ? "glass" : "house", x, h * 0.5 + 0.04, z, w, h, d, bodyCol)
    b.box(x, h + 0.055, z, w + 0.05, 0.042, d + 0.05, kWhite)

    // Vertical Art-Deco corner and center fins.
    if lod == 0 {
      for dx: Float in [-1, 1] {
        for dz: Float in [-1, 1] {
          b.box(x + (dx * w) * 0.5, h * 0.5 + 0.08, z + (dz * d) * 0.5, 0.048, h + 0.1, 0.048, kWhite)
        }
      }
      for dir: Float in [-1, 1] {
        b.box(x, h * 0.52 + 0.04, z + (dir * d) * 0.5, 0.055, h * 0.96, 0.042, cop)
        b.box(x + (dir * w) * 0.5, h * 0.52 + 0.04, z, 0.042, h * 0.96, 0.055, cop)
      }
      streetFront(b, x, z, w, d, s, cop, 0xffe49e)
    }

    // Stepped ziggurat crown (4 tiers at lv 5, 2-3 tiers at lv 3..4).
    let tiers = lv == 5 ? 4 : (lv == 4 ? 3 : 2)
    var topY = h + 0.075
    for j in 0..<tiers {
      let kScale: Float = 0.8 - Float(j) * 0.16
      let th: Float = lv == 5 ? 0.18 : 0.16
      b.add(
        j % 2 == 0 ? "glass" : "house",
        x,
        topY + th * 0.5,
        z,
        w * kScale,
        th,
        d * kScale,
        j % 2 == 0 ? gl : bodyCol
      )
      b.box(
        x,
        topY + th + 0.018,
        z,
        w * kScale + 0.045,
        0.036,
        d * kScale + 0.045,
        j == tiers - 1 ? cop : kWhite
      )
      if lod == 0 && j < 2 {
        b.add(
          "light",
          x,
          topY + th + 0.02,
          z + (d * kScale) * 0.5 + 0.024,
          w * kScale * 0.5,
          0.024,
          0.018,
          0xffe9a8
        )
      }
      topY += th + 0.036
    }
    let coneH: Float = lv == 5 ? 0.32 : 0.24
    b.add("cone", x, topY + coneH * 0.5, z, w * 0.34, coneH, d * 0.34, cop)
    topY += coneH
    let spireH: Float = lv == 5 ? 0.54 : (lv == 4 ? 0.42 : 0.28)
    b.add("cylinder", x, topY + spireH * 0.5, z, 0.032, spireH, 0.032, kWhite)
    b.add("lamp", x, topY + spireH, z, 0.062, 0.062, 0.062, kRed)
  } else if variant == 3 {
    // 3: Twin-blade teal/slate atrium tower with sloped wedge crowns and skybridge.
    let bladeW = w * 0.34
    let gap = w * 0.27
    let hLeft = h
    let hRight = h * (0.84 + 0.14 * s)
    // Dark recessed atrium core.
    b.add("glass", x, h * 0.42 + 0.04, z, w * 0.46, h * 0.84, d * 0.62, sl)
    // Twin blades.
    b.add("glass", x - gap, hLeft * 0.5 + 0.04, z, bladeW, hLeft, d * 0.9, gl)
    b.add("glass", x + gap, hRight * 0.5 + 0.04, z, bladeW, hRight, d * 0.9, pickF(BuildingPalette.windows, q))
    // Skybridge linking blades near top.
    b.box(x, hRight * 0.82, z, gap * 2.0, 0.16, d * 0.42, kWhite)
    // Sloped wedge crowns.
    b.add("wedge", x - gap, hLeft + 0.12, z, bladeW, 0.18, d * 0.9, cop, Float.pi * 0.5)
    b.add("wedge", x + gap, hRight + 0.11, z, bladeW, 0.16, d * 0.9, kWhite, -Float.pi * 0.5)
    if lod == 0 {
      b.add("light", x, hRight * 0.82, z + d * 0.22, gap * 1.4, 0.035, 0.02, 0xd8f6ff)
      for y in stride(from: Float(0.38), to: h * 0.85, by: 0.42) {
        b.box(x - gap, y, z, bladeW + 0.04, 0.028, d * 0.94, kWhite)
        b.box(x + gap, y, z, bladeW + 0.04, 0.028, d * 0.94, kWhite)
      }
      streetFront(b, x, z, w * 0.92, d * 0.92, s, pickF(BuildingPalette.awnings, q), 0xd8f6ff)
      roofGarden(b, x, h * 0.84 + 0.05, z, w * 0.42, d * 0.56, s, lod)
    }
    if lv >= 4 {
      b.add("cylinder", x - gap, hLeft + 0.45, z, 0.026, 0.52, 0.026, sl)
      b.add("lamp", x - gap, hLeft + 0.72, z, 0.05, 0.05, 0.05, kRed)
    }
  } else {
    // 4: 45-degree faceted crystal and copper tower.
    let rotW = min(w, d) * 0.74
    b.box(x, 0.16, z, w + 0.06, 0.24, d + 0.06, sl)
    b.box(x, 0.295, z, w + 0.1, 0.042, d + 0.1, kWhite)
    b.add("glass", x, h * 0.35 + 0.04, z, w * 0.86, h * 0.7, d * 0.86, pickF(BuildingPalette.windows, q))
    b.add("glass", x, h * 0.5 + 0.04, z, rotW, h, rotW, gl, Float.pi * 0.25)
    b.box(x, h + 0.055, z, rotW + 0.05, 0.04, rotW + 0.05, cop, Float.pi * 0.25)
    // Top glass lantern drum.
    b.add("roundGlass", x, h + 0.2, z, rotW * 0.72, 0.26, rotW * 0.72, gl)
    b.add("cylinder", x, h + 0.34, z, rotW * 0.76, 0.036, rotW * 0.76, kWhite)
    if lod == 0 {
      roofGarden(b, x, h * 0.7 + 0.05, z, w * 0.82, d * 0.82, s, lod)
      streetFront(b, x, z, w + 0.06, d + 0.06, s, pickF(BuildingPalette.awnings, s), 0xffe49e)
    }
    if lv >= 4 {
      b.add("cylinder", x, h + 0.65, z, 0.028, 0.6, 0.028, kWhite)
      b.add("lamp", x, h + 0.96, z, 0.055, 0.055, 0.055, kRed)
    }
  }

  if lod == 0 && r > 0.38, let tree = tree {
    tree(b, x - 0.41, z + 0.4, 0.31, q, 0)
  }
}

// MARK: Architecture Namespace

enum Architecture {
  static func cottage(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil,
    _ level: Int = 1
  ) {
    let s = hashCoord(x, z, 7)
    let bs = BuildingStyles.blockStyle(Int(x), Int(z))
    // Give ~65% of single-family homes one of 8 distinct styles on a spacious green yard.
    if s < 0.65 {
      Homes.yardHome(b, x, z, r, q, lod, tree, level)
      return
    }
    if bs.isNew {
      BuildingStyles.mediterraneanVilla(b, x, z, r, q, lod, tree, 1)
      return
    }

    let t = hashCoord(x, z, 11)
    let style = hashBucket(x, z, 19, 4)
    let flip: Float = t > 0.5 ? 1.0 : -1.0
    let wall = pickF(style == 2 ? BuildingPalette.sandStone : BuildingPalette.plaster, r)
    let roofCol = pickF(BuildingPalette.roofs, q)
    let w = 0.46 + r * 0.14
    let d = 0.44 + q * 0.14
    let h: Float = (q > 0.72 ? 0.32 : 0.24) + 0.014 * Float(level - 1)
    if lod == 0 && level >= 3 {
      b.box(x - 0.22, 0.045, z - 0.38, 0.34, 0.09, 0.065, 0x458954)
    }
    if lod == 0 && level >= 4 {
      b.box(x + 0.19, 0.039, z + 0.36, 0.22, 0.052, 0.12, 0xc48b58)
    }

    if lod == 2 {
      b.add("house", x, h * 0.5, z, w, h, d, wall)
      b.add(style == 2 ? "roof" : "gable", x, h + 0.1, z, w + 0.08, 0.2, d + 0.08, roofCol)
      return
    }

    if style == 0 {
      // Gable Craftsman bungalow with cross-gable porch and stone chimney.
      b.add("house", x, h * 0.5, z, w, h, d, wall)
      b.add("gable", x, h + 0.11, z, w + 0.09, 0.22, d + 0.09, roofCol)
      if lod == 0 {
        b.box(x, h + 0.005, z, w + 0.07, 0.026, d + 0.08, kWhite)
        // Front covered porch.
        let pz = z + d * 0.5 + 0.085
        b.box(x, 0.024, pz, w * 0.72, 0.048, 0.17, 0xd8cdb8)
        b.add("gable", x, 0.205, pz, w * 0.54, 0.095, 0.19, roofCol, Float.pi * 0.5)
        for px: Float in [-1, 1] {
          b.box(x + px * w * 0.24, 0.105, pz + 0.06, 0.022, 0.125, 0.022, kWhite)
        }
        b.box(x, 0.09, z + d * 0.5 + 0.008, 0.08, 0.14, 0.02, 0x6b3f35)
        b.add("lamp", x + 0.07, 0.135, z + d * 0.5 + 0.022, 0.028, 0.028, 0.028, 0xffe599)
        b.box(x + flip * w * 0.28, h + 0.15, z - d * 0.2, 0.062, 0.22, 0.062, 0xc88a70)
      }
    } else if style == 1 {
      // L-shaped suburban home with attached side wing/garage and porch.
      b.add("house", x - flip * 0.06, h * 0.5, z - 0.04, w, h, d * 0.84, wall)
      b.add("gable", x - flip * 0.06, h + 0.1, z - 0.04, w + 0.08, 0.2, d * 0.84 + 0.08, roofCol)
      let wx = x + flip * 0.18
      let wz = z + 0.11
      b.add("house", wx, 0.105, wz, 0.24, 0.21, 0.3, s > 0.5 ? kWhite : wall)
      b.add("gable", wx, 0.255, wz, 0.32, 0.095, 0.27, roofCol, Float.pi * 0.5)
      if lod == 0 {
        b.box(wx, 0.085, wz + 0.155, 0.16, 0.13, 0.015, 0xdfe4e8)
        b.box(x - flip * 0.08, 0.02, z + d * 0.42 + 0.055, 0.22, 0.04, 0.12, 0xd8cdb8)
        b.add("wedge", x - flip * 0.08, 0.17, z + d * 0.42 + 0.055, 0.24, 0.055, 0.13, roofCol)
        b.box(x - flip * 0.08, 0.085, z + d * 0.38, 0.075, 0.13, 0.02, 0x704340)
        b.add("lamp", x - flip * 0.02, 0.13, z + d * 0.4 + 0.02, 0.026, 0.026, 0.026, 0xffe599)
      }
    } else if style == 2 {
      // Storybook cottage with steep hip roof, front dormer, and flower box.
      b.add("house", x, h * 0.5, z, w, h, d, wall)
      b.add("roof", x, h + 0.115, z, w + 0.1, 0.24, d + 0.1, roofCol)
      if lod == 0 {
        b.box(x, h, z, w + 0.08, 0.032, d + 0.08, kWhite)
        // Front roof dormer.
        b.box(x - flip * 0.07, h + 0.07, z + d * 0.22, 0.14, 0.11, 0.14, wall)
        b.add(
          "gable",
          x - flip * 0.07,
          h + 0.15,
          z + d * 0.22,
          0.16,
          0.07,
          0.16,
          roofCol,
          Float.pi * 0.5
        )
        b.box(x + flip * 0.12, 0.085, z + d * 0.5 + 0.01, 0.078, 0.13, 0.02, 0x6b3f35)
        b.box(x - flip * 0.1, 0.08, z + d * 0.5 + 0.022, 0.14, 0.035, 0.035, 0x5c3e31)
        b.add(
          "shrub",
          x - flip * 0.1,
          0.105,
          z + d * 0.5 + 0.022,
          0.11,
          0.04,
          0.04,
          pickF(BuildingPalette.blooms, s)
        )
        b.box(x + flip * 0.1, h + 0.17, z - 0.1, 0.058, 0.2, 0.058, 0xf0dbc6)
      }
    } else {
      // Modernist split-level with shed/wedge roof and terrace deck.
      b.add("house", x - flip * 0.06, 0.14, z, w * 0.88, 0.28, d * 0.92, wall)
      b.add("wedge", x - flip * 0.06, 0.325, z, w * 0.94, 0.09, d * 0.98, pickF(BuildingPalette.slate, q))
      b.add("house", x + flip * 0.14, 0.105, z + 0.05, 0.25, 0.21, d * 0.74, pickF(BuildingPalette.sandStone, q))
      if lod == 0 {
        b.box(x + flip * 0.14, 0.22, z + 0.05, 0.28, 0.025, d * 0.78, kWhite)
        b.box(x - flip * 0.04, 0.018, z + d * 0.5 + 0.07, 0.26, 0.036, 0.14, 0xb88656)
        b.add("lamp", x + 0.02, 0.13, z + d * 0.5 + 0.02, 0.026, 0.026, 0.026, 0xffe9a8)
      }
    }

    if lod != 0 {
      if let tree = tree {
        tree(b, x + flip * 0.34, z - 0.3, 0.32 + 0.16 * q, r, 1)
      }
      return
    }

    // Garden walkway, trimmed hedges, and yard trees.
    b.box(x, 0.01, z + 0.37, 0.11, 0.02, 0.24, 0xe9d8b4)
    let hedgeCol = pickF(BuildingPalette.hedges, s)
    b.box(x - 0.27, 0.045, z + 0.42, 0.28, 0.075, 0.075, hedgeCol)
    b.box(x + 0.27, 0.045, z + 0.42, 0.28, 0.075, 0.075, hedgeCol)
    if s > 0.35 {
      b.box(x - flip * 0.41, 0.045, z, 0.075, 0.075, 0.62, hedgeCol)
    }
    b.add("shrub", x - flip * 0.28, 0.06, z + 0.32, 0.1, 0.08, 0.1, pickF(BuildingPalette.blooms, r))
    if let tree = tree {
      tree(b, x + flip * 0.35, z - 0.31, 0.32 + 0.18 * q, r, 0)
      if q > 0.3 {
        tree(b, x - flip * 0.35, z + 0.26, 0.22 + 0.15 * r, q, 0)
      }
    }
  }

  static func tower(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ kind: Int,
    _ lv: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    let office = kind == 3 || kind == 11
    // A newly occupied high-density building is already a mid-rise. Its
    // development stage still controls occupancy, improvements, and final height.
    var effLv = clamp(lv, 0, 5)
    if kind == 10 || kind == 11 {
      effLv = kHighDensityLevelMap[effLv]
    }
    let s = hashCoord(x, z, 7)
    let h: Float
    if (kind == 10 || kind == 11) && effLv >= 3 && !(x == 79 && z == 77) {
      h = TowerHeight.towerHeight(Int(x), Int(z), effLv)
    } else {
      let densityMult: Float = kind > 9 ? 1.23 : 1.0
      h = (0.78 + 0.33 * r) * kTowerHeightScale[effLv] * densityMult
    }

    if effLv == 1 {
      lowCommercial(b, x, z, h, r, q, s, lod)
      return
    }
    if effLv == 2 {
      midRiseBlock(b, x, z, office, h, r, q, s, lod, tree)
      return
    }
    if !office {
      residentialTower(b, x, z, effLv, h, r, q, s, lod, tree)
      return
    }
    officeTower(b, x, z, effLv, h, r, q, s, lod, tree)
  }

  static func factory(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ lv: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int
  ) {
    let bs = BuildingStyles.blockStyle(Int(x), Int(z))
    if bs.isNew {
      BuildingStyles.workshopWarehouse(b, x, z, lv, r, q, lod)
      return
    }

    let style = hashBucket(x, z, 23, 4)
    let s = hashCoord(x, z, 7)
    let h = (0.24 + q * 0.28) * (1.0 + Float(max(0, lv - 1)) * 0.22)

    if lod == 2 {
      let col: UInt32 = style == 2 ? 0x8fa3b0 : (r < 0.4 ? 0xeab660 : 0xd58052)
      b.add("house", x, h * 0.5, z, 0.82, h, 0.72, col)
      return
    }

    b.box(x, 0.015, z, 0.96, 0.03, 0.96, 0x9aa2a8)

    if style == 0 {
      // 0: Sawtooth daylight mill and striped smokestack.
      let wall: UInt32 = r < 0.5 ? 0xd87a4e : 0xeab660
      b.add("house", x - 0.04, h * 0.5 + 0.02, z, 0.74, h, 0.72, wall)
      for i in 0..<3 {
        b.add(
          "sawtooth",
          x - 0.27 + Float(i) * 0.23,
          h + 0.08,
          z,
          0.22,
          0.12,
          0.68,
          0xc3d5de,
          Float.pi * 0.5
        )
      }
      for k in 0..<5 {
        let fk = Float(k)
        b.add(
          "cylinder",
          x + 0.31,
          0.12 + fk * 0.15,
          z - 0.24,
          0.13 - fk * 0.01,
          0.15,
          0.13 - fk * 0.01,
          k % 2 != 0 ? kWhite : kRed
        )
      }
      if lod == 0 {
        b.add("lamp", x + 0.31, 0.82, z - 0.24, 0.042, 0.042, 0.042, kRed)
        for i in 0..<3 {
          b.box(x - 0.26 + Float(i) * 0.22, 0.095, z + 0.37, 0.14, 0.16, 0.02, 0x45535f)
        }
      }
    } else if style == 1 {
      // 1: Tank and silo farm with domed storage vessels and control house.
      b.add("house", x - 0.21, h * 0.45 + 0.02, z + 0.18, 0.38, h * 0.9, 0.4, 0x5c7182)
      b.box(x - 0.21, h * 0.9 + 0.03, z + 0.18, 0.41, 0.03, 0.43, kTrim)
      let tankCols: [UInt32] = [kWhite, 0xb8d4de, 0x4aa7c6]
      let coords: [(Float, Float, Float, Float)] = [
        (0.2, -0.18, 0.34, h + 0.14),
        (-0.18, -0.2, 0.3, h + 0.08),
        (0.2, 0.2, 0.28, h * 0.95),
      ]
      for (idx, coord) in coords.enumerated() {
        let (dx, dz, rad, th) = coord
        b.add("cylinder", x + dx, th * 0.5 + 0.02, z + dz, rad, th, rad, tankCols[idx])
        b.add("dome", x + dx, th + 0.06, z + dz, rad, 0.09, rad, kTrim)
      }
      if lod == 0 {
        b.box(x, h * 0.65, z - 0.02, 0.52, 0.032, 0.032, 0xe8a845)
        b.add("lamp", x + 0.2, h + 0.22, z - 0.18, 0.04, 0.04, 0.04, 0xffd269)
      }
    } else if style == 2 {
      // 2: Modern logistics warehouse with rooftop solar and lit dock bays.
      b.add("house", x, h * 0.45 + 0.02, z - 0.04, 0.84, h * 0.9, 0.66, 0x62788a)
      b.add("siding", x, h * 0.9 + 0.035, z - 0.04, 0.88, 0.04, 0.7, kTrim)
      for dx: Float in [-0.24, 0.04, 0.28] {
        b.add("wedge", x + dx, h * 0.9 + 0.085, z - 0.04, 0.2, 0.06, 0.48, 0x22568a)
      }
      if lod == 0 {
        for i in 0..<3 {
          let dx = x - 0.25 + Float(i) * 0.25
          b.box(dx, 0.09, z + 0.3, 0.16, 0.15, 0.022, 0x384654)
          b.box(dx, 0.18, z + 0.33, 0.18, 0.022, 0.07, 0x3a9385)
          b.add("light", dx, 0.168, z + 0.315, 0.08, 0.02, 0.02, 0xffe49e)
        }
      }
    } else {
      // 3: Heavy foundry with clerestory monitor, twin stacks, and cargo yard.
      b.add("house", x - 0.06, h * 0.5 + 0.02, z - 0.06, 0.72, h, 0.58, 0xc96942)
      b.add("ironGable", x - 0.06, h + 0.09, z - 0.06, 0.76, 0.14, 0.62, 0x526373)
      for dz: Float in [-0.22, 0.06] {
        b.add("cylinder", x + 0.34, h * 0.8 + 0.12, z + dz, 0.09, h * 1.1 + 0.24, 0.09, 0x455361)
        b.add("cylinder", x + 0.34, h * 1.35 + 0.22, z + dz, 0.098, 0.06, 0.098, kRed)
      }
      if lod == 0 {
        // Colorful shipping containers in yard.
        b.box(x - 0.2, 0.07, z + 0.34, 0.28, 0.1, 0.14, s > 0.5 ? 0x2a8f9d : 0xe8a53c)
        b.box(x + 0.14, 0.07, z + 0.34, 0.28, 0.1, 0.14, 0xc9553c)
        b.box(x - 0.04, 0.17, z + 0.34, 0.26, 0.09, 0.13, 0x3b6fa0)
      }
    }
  }

  static func park(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    let bs = BuildingStyles.blockStyle(Int(x), Int(z))
    if bs.isNew && bs.lotHash < 0.5 {
      BuildingStyles.botanicalPark(b, x, z, r, q, lod, tree)
      return
    }

    let theme = hashBucket(x, z, 31, 4)
    b.add("lawn", x, 0.01, z, 0.993, 0.022, 0.993, 0x83cc4d)
    b.box(x, 0.026, z, 0.15, 0.018, 1.0, 0xfbe1a1)
    b.box(x, 0.025, z, 1.0, 0.017, 0.136, 0xfbe1a1)

    if let tree = tree {
      for dx: Float in [-0.29, 0.29] {
        for dz: Float in [-0.29, 0.29] {
          let tr = (r + dx + dz * 2.0 + 3.0).truncatingRemainder(dividingBy: 1.0)
          tree(b, x + dx, z + dz, 0.38 + q * 0.28, tr, lod)
        }
      }
    }

    if lod == 2 { return }

    if theme == 0 {
      // Fountain plaza park.
      b.add("cylinder", x, 0.065, z, 0.36, 0.08, 0.36, kWhite)
      b.add("cylinder", x, 0.11, z, 0.29, 0.018, 0.29, 0x4ccce9)
      b.add("cylinder", x, 0.19, z, 0.055, 0.16, 0.055, kWhite)
      if lod == 0 {
        b.add("lamp", x, 0.29, z, 0.06, 0.06, 0.06, 0x9ef3ff)
        for sgn: Float in [-1, 1] {
          b.add(
            "shrub",
            x + sgn * 0.18,
            0.055,
            z - sgn * 0.18,
            0.09,
            0.06,
            0.09,
            pickF(BuildingPalette.blooms, r)
          )
          b.box(x + sgn * 0.2, 0.048, z + sgn * 0.16, 0.12, 0.032, 0.045, 0x9c653e)
        }
      }
    } else if theme == 1 {
      // Gazebo pavilion park.
      b.add("cylinder", x, 0.042, z, 0.34, 0.045, 0.34, 0xe8ddc1)
      b.add("roof", x, 0.28, z, 0.36, 0.16, 0.36, pickF(BuildingPalette.copper, q))
      if lod == 0 {
        for dx: Float in [-0.11, 0.11] {
          for dz: Float in [-0.11, 0.11] {
            b.box(x + dx, 0.13, z + dz, 0.022, 0.14, 0.022, kWhite)
          }
        }
        b.add("lamp", x, 0.18, z, 0.046, 0.046, 0.046, 0xffe6a3)
        b.add("shrub", x - 0.18, 0.05, z + 0.36, 0.12, 0.06, 0.08, pickF(BuildingPalette.blooms, q))
      }
    } else if theme == 2 {
      // Pond and footbridge park.
      b.box(x, 0.028, z, 0.44, 0.022, 0.34, 0x35b6d6)
      b.box(x, 0.05, z, 0.12, 0.038, 0.42, 0xb87643)
      if lod == 0 {
        b.add("shrub", x + 0.22, 0.055, z - 0.16, 0.1, 0.07, 0.1, 0x56ad49)
        b.add("lamp", x - 0.18, 0.08, z + 0.22, 0.036, 0.036, 0.036, 0xffe9a8)
      }
    } else {
      // Sports court and picnic park.
      b.box(x, 0.034, z, 0.4, 0.018, 0.28, q > 0.5 ? 0x328a9e : 0xd66845)
      b.box(x, 0.045, z, 0.02, 0.006, 0.26, kWhite)
      if lod == 0 {
        b.box(x - 0.19, 0.09, z, 0.018, 0.11, 0.018, kWhite)
        b.box(x + 0.19, 0.09, z, 0.018, 0.11, 0.018, kWhite)
        b.add("lamp", x - 0.34, 0.1, z - 0.34, 0.038, 0.038, 0.038, 0xffe9a8)
      }
    }
  }

  static func sidewalkAccent(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ r: Float,
    _ q: Float
  ) {
    let side: Float = r > 0.5 ? 1.0 : -1.0
    let off = side * 0.355
    let px = along ? x + (q - 0.5) * 0.4 : x + off
    let pz = along ? z + off : z + (q - 0.5) * 0.4
    if r > 0.72 {
      // Sidewalk planter with miniature shrub.
      b.box(px, 0.068, pz, 0.08, 0.045, 0.08, 0xd8cbb8)
      b.add("shrub", px, 0.11, pz, 0.09, 0.08, 0.09, pickF(BuildingPalette.hedges, q))
    } else {
      // Sidewalk bench or bollard.
      b.box(px, 0.062, pz, along ? 0.11 : 0.045, 0.035, along ? 0.045 : 0.11, 0xa86b42)
    }
  }
}
