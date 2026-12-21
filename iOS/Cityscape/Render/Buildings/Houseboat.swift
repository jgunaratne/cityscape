import Foundation

// MARK: File-Local Palette and Helpers

private let kHulls: [UInt32] = [0x3d352e, 0x2f3b47, 0x4b3b30, 0x32424a]
private let kCabins: [UInt32] = [
  0xd95f43, 0x2f8f9d, 0xe8b44c, 0xf3ead8, 0x3b638c, 0x5c8f68, 0xc76b7b,
]
private let kRoofs: [UInt32] = [0x3b4856, 0x56687a, 0x8b4a3a, 0x2f5f68, 0x485648]
private let kTimber: UInt32 = 0x9b744b
private let kPiling: UInt32 = 0x67472c
private let kWhite: UInt32 = 0xfbf9e6
private let kGlass: UInt32 = 0xffe49c

private let kShoreDirs: [(Int, Int)] = [
  (1, 0),
  (-1, 0),
  (0, 1),
  (0, -1),
]

private func shoreDir(_ city: City, _ x: Int, _ z: Int) -> (Int, Int) {
  let terrain = terrainOf(city)
  for (dx, dz) in kShoreDirs {
    let nx = x + dx
    let nz = z + dz
    if nx >= 0 && nx < kGridN && nz >= 0 && nz < kGridN && !terrain.water(nx, nz) {
      return (dx, dz)
    }
  }
  return (0, 1)
}

// MARK: Houseboat Namespace

enum Houseboat {
  static func vacantMooring(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ lod: Int
  ) {
    let (sxi, szi) = shoreDir(city, x, z)
    let sx = Float(sxi)
    let sz = Float(szi)
    let fx = Float(x)
    let fz = Float(z)

    // Timber mooring dock extending from the shore into the water slip.
    let ew = sxi != 0
    b.add(
      "wood",
      fx + sx * 0.28,
      0.06,
      fz + sz * 0.28,
      ew ? 0.56 : 0.22,
      0.04,
      ew ? 0.22 : 0.56,
      kTimber
    )
    if lod < 2 {
      for dx: Float in [-0.34, 0.34] {
        for dz: Float in [-0.34, 0.34] {
          b.add("cylinder", fx + dx, 0.04, fz + dz, 0.045, 0.34, 0.045, kPiling)
        }
      }
      b.box(fx - sx * 0.16, 0.05, fz - sz * 0.16, 0.12, 0.06, 0.12, 0xff7043)
    }
  }

  static func houseboat(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ lv: Int,
    _ r: Float,
    _ q: Float,
    _ lod: Int
  ) {
    let (sxi, szi) = shoreDir(city, x, z)
    let sx = Float(sxi)
    let sz = Float(szi)
    let fx = Float(x)
    let fz = Float(z)
    let angle = atan2(sx, sz)
    let ew = sxi != 0
    let hull = pickF(kHulls, r)
    let cabin = pickF(kCabins, q)
    let roof = pickF(kRoofs, (r + q).truncatingRemainder(dividingBy: 1.0))
    let stories = lv >= 4 ? 2 : 1

    // Gangway pier linking the floating home to the shoreline.
    b.add(
      "wood",
      fx + sx * 0.38,
      0.08,
      fz + sz * 0.38,
      ew ? 0.44 : 0.2,
      0.036,
      ew ? 0.2 : 0.44,
      kTimber
    )
    if lod < 2 {
      for side: Float in [-0.14, 0.14] {
        b.add(
          "cylinder",
          fx + sx * 0.44 + (ew ? 0 : side),
          0.02,
          fz + sz * 0.44 + (ew ? side : 0),
          0.04,
          0.34,
          0.04,
          kPiling
        )
      }
    }

    // Floating barge hull and timber deck.
    let bx = fx - sx * 0.04
    let bz = fz - sz * 0.04
    let w: Float = ew ? 0.66 : 0.56
    let d: Float = ew ? 0.56 : 0.66
    b.box(bx, 0.035, bz, w + 0.08, 0.1, d + 0.08, hull)
    b.add("wood", bx, 0.095, bz, w + 0.1, 0.03, d + 0.1, kTimber)

    // Main painted cabin (1 or 2 stories on higher-level houseboats).
    let cabinH: Float = stories == 2 ? 0.46 : 0.26
    b.add(
      "siding",
      bx - sx * 0.04,
      0.11 + cabinH * 0.5,
      bz - sz * 0.04,
      w * 0.84,
      cabinH,
      d * 0.84,
      cabin
    )

    // Roof (sloped/pitched gable or modern flat terrace with trim).
    let roofY: Float = 0.11 + cabinH
    if r > 0.45 {
      b.add(
        "gable",
        bx - sx * 0.04,
        roofY + 0.085,
        bz - sz * 0.04,
        w * 0.9,
        0.17,
        d * 0.9,
        roof,
        angle
      )
    } else {
      b.box(bx - sx * 0.04, roofY + 0.025, bz - sz * 0.04, w * 0.92, 0.045, d * 0.92, kWhite)
      b.box(bx - sx * 0.04, roofY + 0.055, bz - sz * 0.04, w * 0.86, 0.03, d * 0.86, roof)
    }

    if lod < 2 {
      // Glowing cabin windows along both sides.
      for side: Float in [-1, 1] {
        let wx = bx - sx * 0.04 + (ew ? 0 : side * w * 0.425)
        let wz = bz - sz * 0.04 + (ew ? side * d * 0.425 : 0)
        b.box(wx, 0.24, wz, ew ? 0.3 : 0.02, 0.1, ew ? 0.02 : 0.3, kGlass)
        if stories == 2 {
          b.box(wx, 0.45, wz, ew ? 0.28 : 0.02, 0.09, ew ? 0.02 : 0.28, kGlass)
        }
      }
      // Front deck warm lantern.
      let deckX = bx + sx * (ew ? w * 0.36 : 0.24)
      let deckZ = bz + sz * (ew ? 0.24 : d * 0.36)
      b.add("lamp", deckX, 0.24, deckZ, 0.04, 0.04, 0.04, 0xffd57a)
      if lv >= 3 && lod == 0 {
        // Rooftop flower box / planter.
        b.box(bx - sx * 0.04, roofY + 0.09, bz - sz * 0.04, 0.18, 0.06, 0.18, 0x4ca350)
      }
    }
  }
}
