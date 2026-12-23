import Foundation

// MARK: Block Style Metadata

struct BlockStyleInfo {
  var isNew: Bool
  var bx: Int
  var bz: Int
  var blockHash: Float
  var lotHash: Float
}

// MARK: File-Local Swatches and Helpers

private let kDarkSteel: UInt32 = 0x2e3b47
private let kGold: UInt32 = 0xf0b83c
private let kBrightGold: UInt32 = 0xf8cf58

private let kBrick: [UInt32] = [0xc85e44, 0xb84c38, 0xd46d4c, 0xa84332, 0xcf7a58]
private let kTownColors: [UInt32] = [0xc85e44, 0x627c92, 0xdfa75c, 0x5c8a78, 0xd67c5a, 0xefe2c6]
private let kGlassCols: [UInt32] = [0x2a8f9d, 0x359ea8, 0x1e7488, 0x4aa7c6, 0x3c91b5, 0x5480a3]
private let kTerracotta: [UInt32] = [0xd85a36, 0xe27245, 0xc94e32, 0xdf8248]
private let kWorkshopCols: [UInt32] = [0x258db5, 0xeb9b38, 0xd4523b, 0x35699e, 0x389174]
private let kContainerCols: [UInt32] = [0xe45238, 0x258db5, 0xf2ab2e, 0x36a273, 0x3f69a8, 0xd87028]

@inline(__always)
private func hashCoord(_ x: Float, _ z: Float, _ seed: Int) -> Float {
  cityHashF(Int(x), Int(z), seed)
}

// Tasteful perimeter hedges and sunshade accents.
private func hedgeStrip(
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
  b.add("bush", x, y + 0.032, z, w, 0.064, d, col)
}

private func storefrontArcade(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ hBase: Float,
  _ s: Float,
  _ awnCol: UInt32,
  _ lod: Int
) {
  b.box(x, hBase * 0.5 + 0.02, z, w, hBase, d, 0x334352)
  b.box(x, hBase + 0.034, z, w + 0.035, 0.028, d + 0.035, BuildingPalette.trim)
  b.add(
    "light",
    x,
    hBase * 0.46 + 0.02,
    z + d * 0.5 + 0.005,
    w * 0.68,
    hBase * 0.54,
    0.014,
    0xffe49e
  )
  b.add("wedge", x, hBase * 0.72 + 0.02, z + d * 0.5 + 0.038, w * 0.72, 0.052, 0.072, awnCol)
  if s > 0.4 {
    b.add(
      "wedge",
      x + w * 0.5 + 0.038,
      hBase * 0.72 + 0.02,
      z,
      d * 0.62,
      0.052,
      0.072,
      awnCol,
      Float.pi * 0.5
    )
  }
  if lod == 0 {
    for dx: Float in [-0.24, 0, 0.24] {
      b.box(
        x + dx * w,
        hBase * 0.46 + 0.02,
        z + d * 0.5 + 0.01,
        0.02,
        hBase * 0.56,
        0.018,
        kDarkSteel
      )
    }
    b.add("lamp", x - w * 0.36, 0.09, z + d * 0.5 + 0.055, 0.032, 0.032, 0.032, 0xffe9a8)
  }
}

private func skyGardenDeck(
  _ b: RecipeBuilder,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ seed: Float,
  _ lod: Int
) {
  b.add("lawn", x, y + 0.011, z, w * 0.84, 0.02, d * 0.84, 0x62be49)
  if lod == 2 { return }
  b.add("wood", x + w * 0.14, y + 0.015, z + d * 0.14, w * 0.38, 0.018, d * 0.36, 0xc38e5a)
  hedgeStrip(
    b,
    x - w * 0.22,
    y + 0.018,
    z + d * 0.24,
    w * 0.34,
    0.065,
    pickF(BuildingPalette.hedges, seed),
    lod
  )
  b.add("bush", x + w * 0.22, y + 0.048, z - d * 0.2, 0.085, 0.07, 0.085, 0x4ca350)
  if lod == 0 {
    b.add(
      "shrub",
      x - w * 0.22,
      y + 0.045,
      z - d * 0.18,
      0.07,
      0.055,
      0.07,
      pickF(BuildingPalette.blooms, seed)
    )
    b.add("lamp", x + w * 0.24, y + 0.042, z + d * 0.22, 0.034, 0.034, 0.034, 0xffe6a3)
    if w > 0.26 && d > 0.26 && seed > 0.35 {
      // Elevated miniature terrace tree sitting flush on deck.
      let tx = x - w * 0.16
      let tz = z - d * 0.14
      b.box(tx, y + 0.055, tz, 0.022, 0.08, 0.022, 0x75533a)
      b.add("crown", tx, y + 0.12, tz, 0.13, 0.13, 0.13, 0x58a845, seed * 6.0)
    }
  }
}

// MARK: BuildingStyles Namespace

enum BuildingStyles {
  // Deterministic block-level selector (~30% new styles, ~70% preserved existing design).
  // Street grids align on coord % 5 == 3, so (coord - 3) / 5 indexes city blocks cleanly.
  static func blockStyle(_ x: Int, _ z: Int, _ salt: Int = 120) -> BlockStyleInfo {
    let bx = Int(floor(Double(x - 3) / 5.0))
    let bz = Int(floor(Double(z - 3) / 5.0))
    let bh = cityHash(bx, bz, salt)
    return BlockStyleInfo(
      isNew: bh < 0.3,
      bx: bx,
      bz: bz,
      blockHash: Float(bh),
      lotHash: cityHashF(x, z, salt + 17)
    )
  }

  // Compact rooftop HVAC cabinet + silver ductwork pipes sitting flush on y.
  static func roofDuctwork(
    _ b: RecipeBuilder,
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ d: Float,
    _ seed: Float,
    _ lod: Int
  ) {
    if lod != 0 { return }
    let uw = min(0.16, w * 0.28)
    let ud = min(0.14, d * 0.26)
    let sgn: Float = seed > 0.5 ? 1.0 : -1.0
    let ux = x + sgn * w * 0.18
    let uz = z - d * 0.16
    b.add("siding", ux, y + 0.028, uz, uw, 0.056, ud, 0xc3cdd4)
    b.box(ux, y + 0.058, uz, uw * 0.72, 0.012, ud * 0.72, 0x4a5866)
    // Horizontal duct runs + vertical exhaust hood sitting flush on roof.
    let ductLen = min(0.28, w * 0.44)
    b.box(x - sgn * w * 0.04, y + 0.02, uz, ductLen, 0.028, 0.032, 0xb8c5ce)
    b.box(
      x - sgn * w * 0.2,
      y + 0.02,
      uz + d * 0.1,
      0.032,
      0.028,
      min(0.18, d * 0.26),
      0xb8c5ce
    )
    b.add("cylinder", ux - sgn * 0.02, y + 0.068, uz, 0.038, 0.022, 0.038, 0x8997a3)
  }

  // 1. Paired Townhouse Row with Dormers (fits cottage lv=1 and residential midrise lv=2).
  static func pairedTownhouse(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil,
    _ stories: Int = 1
  ) {
    let s = hashCoord(x, z, 137)
    let count = stories == 1 ? 2 : (s > 0.45 ? 3 : 2)
    let totalW: Float = stories == 1 ? 0.78 : 0.84
    let unitW = totalW / Float(count) - 0.012
    let d: Float = stories == 1 ? 0.48 + q * 0.06 : 0.56 + q * 0.08
    let baseH: Float = stories == 1 ? 0.24 + q * 0.07 : 0.58 + q * 0.18
    let roofH: Float = stories == 1 ? 0.16 : 0.2
    let roofCol = pickF(s > 0.5 ? BuildingPalette.slate : kTerracotta, q)
    let altRoof = pickF(BuildingPalette.slate, r)

    if lod == 2 {
      let avgH = baseH * 1.04
      b.add("house", x, avgH * 0.5, z, totalW, avgH, d, pickF(kTownColors, r))
      b.add("gable", x, avgH + roofH * 0.5, z, totalW + 0.04, roofH, d + 0.04, roofCol)
      return
    }

    b.add("paving", x, 0.016, z, 0.94, 0.032, 0.94, 0xcacbb9)

    for i in 0..<count {
      let ux = x + (Float(i) - Float(count - 1) * 0.5) * (totalW / Float(count))
      let uh = baseH * (i % 2 == 0 ? 1.0 : 1.08)
      let wall = pickF(kTownColors, r + Float(i) * 0.31)
      let rc = (i % 2 != 0) ? altRoof : roofCol

      // Main townhouse body + cornice trim + steep pitched gable.
      b.add("house", ux, uh * 0.5 + 0.03, z - 0.03, unitW, uh, d, wall)
      b.box(ux, uh + 0.038, z - 0.03, unitW + 0.025, 0.024, d + 0.035, BuildingPalette.white)
      b.add("gable", ux, uh + 0.048 + roofH * 0.5, z - 0.03, unitW + 0.032, roofH, d + 0.048, rc)

      // Projecting front roof dormer with cross-gable and lit window.
      let dormW = min(0.125, unitW * 0.42)
      let dormZ = z - 0.03 + d * 0.24
      let dormY = uh + 0.048 + roofH * 0.34
      b.add("house", ux, dormY, dormZ, dormW, 0.085, 0.11, BuildingPalette.white)
      b.add("gable", ux, dormY + 0.062, dormZ, 0.13, 0.052, dormW + 0.022, rc, Float.pi * 0.5)

      if lod == 0 {
        b.add("light", ux, dormY + 0.004, dormZ + 0.058, dormW * 0.56, 0.042, 0.012, 0xffe9a8)
        // Brick chimney.
        b.box(ux + unitW * 0.24, uh + roofH + 0.05, z - 0.1, 0.046, 0.11, 0.046, 0xb8583e)
        // Raised front stoop + door + Juliet balcony rail / sunshade.
        let fz = z - 0.03 + d * 0.5
        b.add("paving", ux - unitW * 0.16, 0.042, fz + 0.045, 0.1, 0.05, 0.09, 0xd8cdb8)
        b.box(
          ux - unitW * 0.16,
          0.095,
          fz + 0.008,
          0.065,
          0.11,
          0.018,
          (i % 2 != 0) ? 0x2a6c7a : 0x5d372e
        )
        b.add("lamp", ux - unitW * 0.04, 0.125, fz + 0.02, 0.022, 0.022, 0.022, 0xffe599)
        if stories >= 2 {
          b.box(
            ux + unitW * 0.12,
            uh * 0.58 + 0.03,
            fz + 0.022,
            unitW * 0.48,
            0.022,
            0.045,
            BuildingPalette.white
          )
          b.add(
            "wedge",
            ux + unitW * 0.12,
            uh * 0.8 + 0.03,
            fz + 0.026,
            unitW * 0.48,
            0.036,
            0.05,
            pickF(BuildingPalette.awnings, s + Float(i) * 0.25)
          )
        } else {
          b.box(ux + unitW * 0.14, 0.075, fz + 0.018, 0.11, 0.028, 0.032, 0x5a3b2e)
          b.add(
            "shrub",
            ux + unitW * 0.14,
            0.098,
            fz + 0.018,
            0.085,
            0.034,
            0.034,
            pickF(BuildingPalette.blooms, s + Float(i) * 0.3)
          )
        }
      }
    }

    if lod == 0 {
      // Shared front hedge + rear garden tree.
      let hedgeCol = pickF(BuildingPalette.hedges, s)
      hedgeStrip(b, x - 0.24, 0.032, z + 0.39, 0.3, 0.065, hedgeCol, lod)
      hedgeStrip(b, x + 0.24, 0.032, z + 0.39, 0.3, 0.065, hedgeCol, lod)
      if let tree = tree {
        tree(b, x + (s > 0.5 ? 0.35 : -0.35), z - 0.36, 0.26, q, 0)
      }
    }
  }

  // 2. Mediterranean Courtyard Villa (fits cottage lv=1 and residential midrise lv=2).
  static func mediterraneanVilla(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil,
    _ stories: Int = 1
  ) {
    let s = hashCoord(x, z, 149)
    let flip: Float = s > 0.5 ? 1.0 : -1.0
    let wall = pickF(BuildingPalette.plaster, r)
    let roofCol = pickF(kTerracotta, q)
    let hMain: Float = stories == 1 ? 0.23 + q * 0.06 : 0.46 + q * 0.14
    let hWing = hMain * 0.88

    if lod == 2 {
      b.add("house", x, hMain * 0.5, z, 0.78, hMain, 0.62, wall)
      b.add("roof", x, hMain + 0.08, z, 0.82, 0.16, 0.66, roofCol)
      return
    }

    // Sunlit travertine courtyard pad + perimeter stucco walls.
    b.add("paving", x, 0.016, z, 0.94, 0.032, 0.94, 0xe4d6b8)
    b.box(x - 0.31, 0.062, z + 0.4, 0.24, 0.065, 0.045, wall)
    b.box(x + 0.31, 0.062, z + 0.4, 0.24, 0.065, 0.045, wall)

    // Back main hall + left and right courtyard wings forming a U-plan.
    b.add("house", x, hMain * 0.5 + 0.03, z - 0.16, 0.78, hMain, 0.28, wall)
    b.box(x, hMain + 0.038, z - 0.16, 0.81, 0.024, 0.31, BuildingPalette.white)
    b.add("gable", x, hMain + 0.115, z - 0.16, 0.82, 0.14, 0.33, roofCol)

    for side: Float in [-1, 1] {
      let wx = x + side * 0.27
      b.add("house", wx, hWing * 0.5 + 0.03, z + 0.12, 0.24, hWing, 0.34, wall)
      b.box(wx, hWing + 0.038, z + 0.12, 0.27, 0.022, 0.37, BuildingPalette.white)
      b.add("gable", wx, hWing + 0.095, z + 0.12, 0.38, 0.11, 0.28, roofCol, Float.pi * 0.5)
    }

    // Corner belvedere tower.
    let tx = x + flip * 0.27
    let tz = z - 0.16
    let th = hMain * 1.38
    b.add("house", tx, th * 0.5 + 0.03, tz, 0.24, th, 0.24, wall)
    b.box(tx, th + 0.04, tz, 0.27, 0.024, 0.27, BuildingPalette.white)
    b.add("roof", tx, th + 0.11, tz, 0.29, 0.13, 0.29, roofCol)

    // Courtyard plunge pool / fountain + cedar pergola loggia.
    b.box(x, 0.042, z + 0.14, 0.2, 0.028, 0.22, BuildingPalette.white)
    b.box(x, 0.048, z + 0.14, 0.15, 0.026, 0.17, 0x3ec5e3)

    if lod == 0 {
      // Timber pergola loggia along inner courtyard edge.
      b.add("wood", x, hWing * 0.65 + 0.03, z - 0.01, 0.3, 0.018, 0.09, 0xb87e4d)
      for px: Float in [-0.11, 0.11] {
        b.add("wood", x + px, hWing * 0.34 + 0.03, z + 0.02, 0.02, hWing * 0.64, 0.02, 0x9c673d)
      }
      // Terracotta window sunshades and courtyard bougainvillea / hedges.
      b.add("wedge", x - flip * 0.27, hWing * 0.65 + 0.03, z + 0.31, 0.14, 0.04, 0.055, 0xe88a3c)
      hedgeStrip(b, x - 0.32, 0.032, z + 0.35, 0.16, 0.055, pickF(BuildingPalette.hedges, r), lod)
      hedgeStrip(b, x + 0.32, 0.032, z + 0.35, 0.16, 0.055, pickF(BuildingPalette.hedges, q), lod)
      b.add(
        "shrub",
        x - flip * 0.13,
        0.068,
        z + 0.06,
        0.075,
        0.065,
        0.075,
        pickF(BuildingPalette.blooms, s)
      )
      b.add("lamp", x + flip * 0.12, 0.07, z + 0.28, 0.028, 0.028, 0.028, 0xffe599)
      if let tree = tree {
        tree(b, x - flip * 0.36, z - 0.35, 0.25, s, 0)
      }
    }
  }

  // 3. Curved Modernist White Resort with Rooftop Pool and Awning (midrise and tower).
  static func curvedResort(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ h: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    let s = hashCoord(x, z, 163)
    let flip: Float = s > 0.5 ? 1.0 : -1.0
    let w = 0.68 + r * 0.1
    let d = 0.64 + q * 0.1
    let awnCol = pickF(BuildingPalette.awnings, s)
    let gl = pickF(kGlassCols, q)

    if lod == 2 {
      b.add("roundHouse", x, h * 0.5, z, w, h, d, BuildingPalette.white)
      b.add("cylinder", x, h + 0.03, z, w * 0.8, 0.05, d * 0.8, 0x30cae8)
      return
    }

    b.add("paving", x, 0.02, z, 0.95, 0.04, 0.95, 0xe4e0d0)
    // Sweeping curved ground podium + porte-cochere canopy.
    b.add("roundHouse", x, 0.11, z, w + 0.06, 0.14, d + 0.06, BuildingPalette.white)
    b.add("cylinder", x, 0.19, z, w + 0.1, 0.028, d + 0.1, BuildingPalette.trim)

    // Main curved white resort body + intersecting curved aqua glass wing.
    b.add(
      "roundHouse",
      x - flip * 0.04,
      h * 0.5 + 0.04,
      z - 0.03,
      w * 0.86,
      h,
      d * 0.86,
      BuildingPalette.white
    )
    b.add(
      "roundGlass",
      x + flip * 0.12,
      h * 0.42 + 0.04,
      z + 0.09,
      w * 0.54,
      h * 0.84,
      d * 0.52,
      gl
    )

    // Wrap-around cantilevered modernist white balcony ribbons.
    let step: Float = h > 1.8 ? 0.34 : 0.24
    for y in stride(from: Float(0.32), to: h - 0.06, by: step) {
      b.add(
        "cylinder",
        x - flip * 0.04,
        y,
        z - 0.03,
        w * 0.94,
        0.026,
        d * 0.94,
        BuildingPalette.white
      )
    }

    // Rooftop pool deck + turquoise pool + bright cabana awning.
    let roofY = h + 0.045
    b.add(
      "cylinder",
      x - flip * 0.04,
      roofY,
      z - 0.03,
      w * 0.9,
      0.032,
      d * 0.9,
      BuildingPalette.white
    )
    b.add("wood", x - flip * 0.04, roofY + 0.022, z - 0.03, w * 0.54, 0.018, d * 0.52, 0xc99460)
    // Turquoise pool + coping.
    let px = x - flip * 0.09
    let pz = z + 0.04
    b.box(px, roofY + 0.034, pz, w * 0.32, 0.022, d * 0.26, BuildingPalette.white)
    b.box(px, roofY + 0.038, pz, w * 0.27, 0.022, d * 0.21, 0x2ec7e6)
    // Resort poolside sunshade awning / cabana.
    let ax = x + flip * 0.11
    let az = z - 0.08
    b.add("wedge", ax, roofY + 0.11, az, w * 0.24, 0.055, d * 0.24, awnCol)
    if lod == 0 {
      b.add("light", px, roofY + 0.042, pz, w * 0.2, 0.012, d * 0.08, 0x8af2ff)
      for dx: Float in [-1, 1] {
        for dz: Float in [-1, 1] {
          b.add(
            "wood",
            ax + dx * w * 0.09,
            roofY + 0.065,
            az + dz * d * 0.09,
            0.016,
            0.075,
            0.016,
            0x9c6e46
          )
        }
      }
      b.add("bush", x - flip * 0.24, roofY + 0.055, z - 0.16, 0.08, 0.065, 0.08, 0x4ca350)
      b.add("lamp", x + flip * 0.12, roofY + 0.055, z + 0.12, 0.032, 0.032, 0.032, 0xffe9a8)
      // Ground porte-cochere awning and perimeter hedges.
      b.add("wedge", x, 0.17, z + d * 0.45, w * 0.44, 0.045, 0.08, awnCol)
      b.add("light", x, 0.11, z + d * 0.44, w * 0.34, 0.06, 0.016, 0xffe49e)
      hedgeStrip(b, x - 0.32, 0.04, z + 0.4, 0.2, 0.06, pickF(BuildingPalette.hedges, r), lod)
      hedgeStrip(b, x + 0.32, 0.04, z + 0.4, 0.2, 0.06, pickF(BuildingPalette.hedges, q), lod)
      if let tree = tree {
        tree(b, x - flip * 0.39, z + 0.38, 0.26, q, 0)
      }
    }
  }

  // 4. Red Brick Historic Clock / Library-Inspired Midrise with Gold Spire (lv=2..3).
  static func historicClockMidrise(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ office: Bool,
    _ h: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    let s = hashCoord(x, z, 179)
    let w = 0.72 + r * 0.08
    let d = 0.62 + q * 0.06
    let bodyH = h * 0.68
    let wall = pickF(kBrick, r)
    let stone = pickF(BuildingPalette.sandStone, q)
    let roofCol = pickF(BuildingPalette.slate, s)

    if lod == 2 {
      b.add("house", x, bodyH * 0.5, z, w, bodyH, d, wall)
      b.add("roof", x, bodyH + 0.1, z, w + 0.05, 0.2, d + 0.05, roofCol)
      b.add("cone", x, bodyH + 0.36, z, 0.14, 0.32, 0.14, kGold)
      return
    }

    // Limestone plaza + raised stone plinth.
    b.add("paving", x, 0.02, z, 0.96, 0.04, 0.96, 0xc9cbbd)
    b.box(x, 0.1, z, w + 0.04, 0.12, d + 0.04, stone)

    // Main red-brick classical hall.
    b.add("house", x, bodyH * 0.5 + 0.04, z - 0.02, w, bodyH, d, wall)
    b.box(x, bodyH + 0.056, z - 0.02, w + 0.06, 0.04, d + 0.06, BuildingPalette.white)
    b.add("roof", x, bodyH + 0.155, z - 0.02, w + 0.04, 0.17, d + 0.04, roofCol)

    // Classical stone portico with triangular pediment and columns.
    let portZ = z - 0.02 + d * 0.5 + 0.042
    b.add("gable", x, 0.295, portZ, 0.09, 0.085, 0.32, BuildingPalette.trim, Float.pi * 0.5)
    b.box(x, 0.24, portZ, 0.33, 0.028, 0.095, BuildingPalette.white)
    for cx: Float in [-0.12, -0.04, 0.04, 0.12] {
      b.add("cylinder", x + cx, 0.145, portZ + 0.02, 0.024, 0.17, 0.024, BuildingPalette.white)
    }
    if office || lod == 0 {
      b.add("light", x, 0.14, z - 0.02 + d * 0.5 + 0.008, 0.22, 0.12, 0.015, 0xffe49e)
    }

    // Central brick and stone clock tower + 4-sided clock faces + gold cupola + gold spire.
    let tw: Float = 0.23
    let shaftBase = bodyH + 0.06
    let shaftH = min(0.19, h * 0.16)
    b.add("house", x, shaftBase + shaftH * 0.5, z - 0.02, tw, shaftH, tw, wall)
    let belfryY = shaftBase + shaftH
    let belfryH: Float = 0.13
    b.box(x, belfryY + belfryH * 0.5, z - 0.02, tw + 0.02, belfryH, tw + 0.02, stone)
    b.box(
      x,
      belfryY + belfryH + 0.014,
      z - 0.02,
      tw + 0.055,
      0.028,
      tw + 0.055,
      BuildingPalette.white
    )

    // Glowing clock faces on all 4 sides.
    let clockY = belfryY + belfryH * 0.52
    let cOff = (tw + 0.024) * 0.5
    b.add("light", x, clockY, z - 0.02 + cOff, 0.095, 0.095, 0.014, 0xfff3c4)
    b.add("light", x, clockY, z - 0.02 - cOff, 0.095, 0.095, 0.014, 0xfff3c4)
    b.add("light", x + cOff, clockY, z - 0.02, 0.014, 0.095, 0.095, 0xfff3c4)
    b.add("light", x - cOff, clockY, z - 0.02, 0.014, 0.095, 0.095, 0xfff3c4)

    // Gold cupola dome and slender gold spire (kept within midrise height bounds).
    let domeBase = belfryY + belfryH + 0.028
    b.add("dome", x, domeBase + 0.045, z - 0.02, 0.19, 0.09, 0.19, kGold)
    let spireH = min(0.2, max(0.12, h * 0.15))
    b.add(
      "cone",
      x,
      domeBase + 0.085 + spireH * 0.45,
      z - 0.02,
      0.055,
      spireH * 0.9,
      0.055,
      kBrightGold
    )
    b.add("lamp", x, domeBase + 0.09 + spireH * 0.9, z - 0.02, 0.032, 0.032, 0.032, 0xffe9a8)

    if lod == 0 {
      // Stone pilasters, cornice bands, and manicured front hedges.
      for dx: Float in [-1, 1] {
        b.box(x + dx * w * 0.46, bodyH * 0.5 + 0.04, z - 0.02, 0.045, bodyH, d + 0.025, stone)
        b.box(
          x + dx * w * 0.24,
          bodyH * 0.5 + 0.04,
          z - 0.02 + d * 0.5,
          0.032,
          bodyH * 0.92,
          0.024,
          stone
        )
      }
      b.add("paving", x, 0.045, z + 0.39, 0.26, 0.03, 0.14, 0xdad4c0)
      hedgeStrip(b, x - 0.28, 0.04, z + 0.38, 0.22, 0.065, pickF(BuildingPalette.hedges, r), lod)
      hedgeStrip(b, x + 0.28, 0.04, z + 0.38, 0.22, 0.065, pickF(BuildingPalette.hedges, q), lod)
      for dx: Float in [-1, 1] {
        b.add("lamp", x + dx * 0.17, 0.12, z + 0.36, 0.032, 0.032, 0.032, 0xffe9a8)
      }
      if let tree = tree, r > 0.4 {
        tree(b, x - 0.4, z - 0.36, 0.26, q, 0)
      }
    }
  }

  // 5. Bold Terraced Glass Office with Sky Garden and Asymmetric Setbacks (lv=2..4).
  static func terracedGlassOffice(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ lv: Int,
    _ h: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int
  ) {
    let s = hashCoord(x, z, 193)
    let fx: Float = s > 0.5 ? 1.0 : -1.0
    let fz: Float = q > 0.5 ? 1.0 : -1.0
    let w = 0.68 + r * 0.14
    let d = 0.68 + q * 0.12
    let glDark = pickF(kGlassCols, r)
    let glLight: UInt32 = 0x52b8d1

    if lod == 2 {
      b.add("glass", x, h * 0.3, z, w, h * 0.6, d, glDark)
      b.add("glass", x + fx * 0.12, h * 0.72, z - fz * 0.1, w * 0.6, h * 0.56, d * 0.6, glLight)
      return
    }

    b.add("paving", x, 0.022, z, 0.96, 0.044, 0.96, 0xc2c6bc)
    storefrontArcade(b, x, z, w * 0.92, d * 0.92, 0.16, s, pickF(BuildingPalette.awnings, r), lod)

    // Tier 1: Wide asymmetric base block.
    let h1 = h * 0.46
    b.add("glass", x, h1 * 0.5 + 0.04, z, w, h1, d, glDark)
    b.box(x, h1 + 0.056, z, w + 0.04, 0.036, d + 0.04, BuildingPalette.white)

    // Tier 2: Offset mid volume leaving an L-shaped mid-level sky garden.
    let h2 = h * 0.78
    let w2 = w * 0.66
    let d2 = d * 0.66
    let x2 = x + fx * (w - w2) * 0.45
    let z2 = z - fz * (d - d2) * 0.45
    b.add("glass", x2, (h1 + h2) * 0.5 + 0.04, z2, w2, h2 - h1, d2, glLight)
    b.box(x2, h2 + 0.056, z2, w2 + 0.04, 0.036, d2 + 0.04, kDarkSteel)

    // Tier 3: Bold cantilevered upper crown + sloped glass skylight.
    let h3 = h
    let w3 = w * 0.44
    let d3 = d * 0.44
    let x3 = x2 + fx * (w2 - w3) * 0.36
    let z3 = z2 - fz * (d2 - d3) * 0.36
    b.add("glass", x3, (h2 + h3) * 0.5 + 0.04, z3, w3, h3 - h2, d3, glDark)
    b.box(x3, h3 + 0.056, z3, w3 + 0.04, 0.034, d3 + 0.04, BuildingPalette.white)
    b.add(
      "wedge",
      x3,
      h3 + 0.13,
      z3,
      w3 * 0.88,
      0.12,
      d3 * 0.88,
      0x8be0f2,
      fx > 0 ? 0 : Float.pi
    )

    // Sky gardens on both asymmetric setback terraces.
    let sg1x = x - fx * w * 0.22
    let sg1z = z + fz * d * 0.22
    skyGardenDeck(b, sg1x, h1 + 0.074, sg1z, w * 0.48, d * 0.48, s, lod)
    skyGardenDeck(
      b,
      x2 - fx * w2 * 0.18,
      h2 + 0.074,
      z2 + fz * d2 * 0.18,
      w2 * 0.52,
      d2 * 0.52,
      q,
      lod
    )

    if lod == 0 {
      // Crisp white vertical structural fins and horizontal sunshade eyebrows.
      for dir: Float in [-1, 1] {
        b.box(
          x + dir * (w * 0.5 + 0.014),
          h1 * 0.5 + 0.06,
          z,
          0.026,
          h1,
          d * 0.85,
          BuildingPalette.white
        )
      }
      for y in stride(from: Float(0.34), to: h2 - 0.12, by: 0.34) {
        b.box(x2, y, z2 + (d2 * 0.5 + 0.022), w2 * 0.88, 0.022, 0.042, BuildingPalette.white)
      }
      // Neat rooftop HVAC ductwork on upper terrace.
      roofDuctwork(b, x2 - fx * 0.06, h2 + 0.074, z2 - fz * 0.05, w2 * 0.5, d2 * 0.5, s, lod)
      b.add("light", x3, h3 + 0.06, z3 + d3 * 0.5 + 0.014, w3 * 0.6, 0.024, 0.014, 0xd8f6ff)
    }

    if lv >= 4 {
      b.add("cylinder", x3, h3 + 0.36, z3, 0.026, 0.5, 0.026, BuildingPalette.white)
      b.add("lamp", x3, h3 + 0.62, z3, 0.05, 0.05, 0.05, 0x9ef3ff)
    }
  }

  // 6. Colorful Shipping / Workshop Warehouse (fits factory lv=1..5).
  static func workshopWarehouse(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ lv: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int
  ) {
    let s = hashCoord(x, z, 211)
    let h = (0.28 + q * 0.22) * (1.0 + Float(max(0, lv - 1)) * 0.2)
    let hallCol = pickF(kWorkshopCols, r)
    let awnCol = pickF(BuildingPalette.awnings, s)

    if lod == 2 {
      b.add("siding", x - 0.06, h * 0.5, z - 0.08, 0.72, h, 0.54, hallCol)
      b.add("siding", x + 0.16, 0.1, z + 0.28, 0.3, 0.14, 0.16, pickF(kContainerCols, q))
      return
    }

    b.add("paving", x, 0.016, z, 0.95, 0.032, 0.95, 0x9ba3aa)

    // Main colorful corrugated metal workshop hall + clerestory / sawtooth roof.
    b.add("siding", x - 0.06, h * 0.5 + 0.02, z - 0.1, 0.74, h, 0.54, hallCol)
    b.box(x - 0.06, h + 0.032, z - 0.1, 0.77, 0.026, 0.57, BuildingPalette.white)
    if s > 0.45 {
      b.add("ironGable", x - 0.06, h + 0.095, z - 0.1, 0.76, 0.11, 0.56, kDarkSteel)
      b.box(x - 0.06, h + 0.15, z - 0.1, 0.44, 0.045, 0.14, BuildingPalette.trim)
      if lod == 0 {
        b.add("light", x - 0.06, h + 0.15, z - 0.025, 0.36, 0.025, 0.016, 0xdff8ff)
      }
    } else {
      for i in 0..<3 {
        b.add(
          "sawtooth",
          x - 0.28 + Float(i) * 0.22,
          h + 0.08,
          z - 0.1,
          0.5,
          0.095,
          0.2,
          0xc3d5de,
          Float.pi * 0.5
        )
      }
    }

    // Flat side office/dispatch annex with rooftop HVAC ductwork.
    let annexH = max(0.18, h * 0.62)
    b.add(
      "siding",
      x + 0.34,
      annexH * 0.5 + 0.02,
      z - 0.12,
      0.16,
      annexH,
      0.46,
      BuildingPalette.trim
    )
    roofDuctwork(b, x - 0.08, h + 0.045, z - 0.1, 0.54, 0.38, s, lod)

    // Colorful shipping containers stacked in front yard.
    let c1 = pickF(kContainerCols, r)
    let c2 = pickF(kContainerCols, q + 0.37)
    let c3 = pickF(kContainerCols, s + 0.61)
    b.add("siding", x - 0.2, 0.08, z + 0.3, 0.32, 0.1, 0.14, c1)
    b.add("siding", x + 0.18, 0.08, z + 0.3, 0.3, 0.1, 0.14, c2)
    b.add("siding", x - 0.04, 0.18, z + 0.3, 0.28, 0.095, 0.13, c3)

    if lod == 0 {
      // Container steel end-frames.
      let frames: [(Float, Float)] = [
        (-0.36, 0.08),
        (0.33, 0.08),
        (-0.18, 0.18),
      ]
      for (cx, cy) in frames {
        b.box(x + cx, cy, z + 0.3, 0.016, 0.09, 0.12, kDarkSteel)
      }
      // Workshop loading bay doors + sunshade rain awnings + warm dock lamps.
      for i in 0..<2 {
        let bx = x - 0.22 + Float(i) * 0.28
        b.box(bx, 0.095, z + 0.174, 0.17, 0.15, 0.018, kDarkSteel)
        b.add("wedge", bx, 0.185, z + 0.2, 0.19, 0.04, 0.06, awnCol)
        b.add("light", bx, 0.172, z + 0.184, 0.09, 0.02, 0.016, 0xffe49e)
      }
      // Cedar pallet crate and safety lamp.
      b.add("wood", x + 0.36, 0.055, z + 0.22, 0.08, 0.05, 0.08, 0xc38e5a)
      b.add("lamp", x + 0.34, annexH + 0.045, z + 0.05, 0.032, 0.032, 0.032, 0xffd269)
    }
  }

  // 7. Boutique Corner Market and Rooftop Terrace (lowCommercial 3:lv1).
  static func boutiqueCornerShop(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ h: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int
  ) {
    let s = hashCoord(x, z, 227)
    let w: Float = 0.72
    let d: Float = 0.66
    let wall = pickF(s > 0.5 ? kBrick : BuildingPalette.plaster, r)
    let awnCol = pickF(BuildingPalette.awnings, q)

    if lod == 2 {
      b.add("house", x, h * 0.5, z, w, h, d, wall)
      return
    }

    b.add("paving", x, 0.018, z, 0.95, 0.036, 0.95, 0xc9cbbd)
    b.add("house", x, h * 0.5 + 0.03, z - 0.03, w, h, d, wall)
    b.box(x, h + 0.045, z - 0.03, w + 0.04, 0.034, d + 0.04, BuildingPalette.white)
    storefrontArcade(b, x, z - 0.03, w + 0.01, d + 0.01, min(0.18, h * 0.55), s, awnCol, lod)

    // Rooftop dining cedar terrace + sunshade canopy + HVAC ductwork.
    b.add("wood", x - 0.06, h + 0.07, z - 0.01, w * 0.56, 0.018, d * 0.54, 0xc48e5a)
    b.add("wedge", x - 0.12, h + 0.135, z + 0.04, 0.2, 0.045, 0.18, awnCol)
    roofDuctwork(b, x + 0.16, h + 0.062, z - 0.1, 0.36, 0.36, s, lod)

    if lod == 0 {
      hedgeStrip(b, x - 0.26, 0.035, z + 0.4, 0.22, 0.06, pickF(BuildingPalette.hedges, r), lod)
      b.add("bush", x - 0.18, h + 0.095, z - 0.14, 0.07, 0.06, 0.07, 0x4ca350)
      b.add("lamp", x - 0.02, h + 0.095, z + 0.08, 0.03, 0.03, 0.03, 0xffe9a8)
    }
  }

  // 8. Botanical Pergola and Floral Terrace Park (park 5:lv1).
  static func botanicalPark(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ r: Float,
    _ q: Float,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) {
    b.add("lawn", x, 0.01, z, 0.993, 0.022, 0.993, 0x7bc64a)
    b.add("paving", x, 0.024, z, 0.15, 0.016, 0.98, 0xe8ddc2)
    b.add("paving", x, 0.024, z, 0.98, 0.016, 0.14, 0xe8ddc2)

    if let tree = tree {
      for dx: Float in [-0.3, 0.3] {
        for dz: Float in [-0.3, 0.3] {
          let tr = (r + dx + dz * 2.0 + 3.0).truncatingRemainder(dividingBy: 1.0)
          tree(b, x + dx, z + dz, 0.36 + q * 0.24, tr, lod)
        }
      }
    }

    if lod == 2 { return }

    b.add("paving", x, 0.038, z, 0.36, 0.028, 0.36, 0xebe2cb)
    b.add("wood", x, 0.18, z, 0.32, 0.022, 0.32, 0xb87e4d)

    if lod == 0 {
      for dx: Float in [-0.12, 0.12] {
        for dz: Float in [-0.12, 0.12] {
          b.add("wood", x + dx, 0.11, z + dz, 0.024, 0.13, 0.024, 0x9c673d)
        }
      }
      b.add("lamp", x, 0.155, z, 0.042, 0.042, 0.042, 0xffe9a8)
      for sgn: Float in [-1, 1] {
        b.add(
          "bush",
          x + sgn * 0.2,
          0.055,
          z - sgn * 0.14,
          0.1,
          0.065,
          0.1,
          pickF(BuildingPalette.hedges, r)
        )
        b.add(
          "shrub",
          x + sgn * 0.14,
          0.052,
          z + sgn * 0.2,
          0.085,
          0.055,
          0.085,
          pickF(BuildingPalette.blooms, q + sgn * 0.25)
        )
      }
    }
  }
}
