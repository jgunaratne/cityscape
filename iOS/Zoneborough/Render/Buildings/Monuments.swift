import Foundation
import simd

// MARK: File-Local Palette

private let kWhite: UInt32 = 0xfaf8f0
private let kCream: UInt32 = 0xf2e7d0
private let kLimestone: UInt32 = 0xe4d6bc
private let kMarble: UInt32 = 0xf4f2ec
private let kSlate: UInt32 = 0x3b4d5e
private let kDark: UInt32 = 0x26313c
private let kPaver: UInt32 = 0xc9cdd1
private let kTurf: UInt32 = 0x64ba4c
private let kPool: UInt32 = 0x3ec6e8
private let kRed: UInt32 = 0xe84b27
private let kOrange: UInt32 = 0xf07c29
private let kGold: UInt32 = 0xf2b938
private let kCopper: UInt32 = 0x3c9e88
private let kGlass: UInt32 = 0x287ea8
private let kLightGlass: UInt32 = 0x86e0ec
private let kSolarBlue: UInt32 = 0x163d7a
private let kGlow: UInt32 = 0xffe8a3

// MARK: Local Frame Helper

private struct MonumentFrame {
  let b: RecipeBuilder
  let x: Float
  let z: Float
  let cx: Float
  let cz: Float
  let size: Float
  let half: Float
  let lod: Int
  let treeFn: TreeFn?

  init(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ size: Int,
    _ lod: Int,
    _ treeFn: TreeFn?
  ) {
    let sizeF = Float(size)
    self.b = b
    self.x = x
    self.z = z
    self.cx = x + (sizeF - 1.0) * 0.5
    self.cz = z + (sizeF - 1.0) * 0.5
    self.size = sizeF
    self.half = sizeF * 0.5
    self.lod = lod
    self.treeFn = treeFn
  }

  @inline(__always)
  func add(
    _ shape: String,
    _ lx: Float,
    _ y: Float,
    _ lz: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float = 0
  ) {
    b.add(shape, cx + lx, y, cz + lz, w, h, d, color, angle)
  }

  @inline(__always)
  func box(
    _ lx: Float,
    _ y: Float,
    _ lz: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float = 0
  ) {
    b.box(cx + lx, y, cz + lz, w, h, d, color, angle)
  }

  @inline(__always)
  func rod(
    _ ax: Float,
    _ ay: Float,
    _ az: Float,
    _ bx: Float,
    _ by: Float,
    _ bz: Float,
    _ r: Float,
    _ col: UInt32
  ) {
    b.rod(Vec3(cx + ax, ay, cz + az), Vec3(cx + bx, by, cz + bz), r, col)
  }

  func tree(_ lx: Float, _ lz: Float, _ s: Float, _ seed: Int) {
    guard let treeFn = treeFn else { return }
    treeFn(b, cx + lx, cz + lz, s, cityHashF(Int(x) + seed, Int(z) + seed * 3, 19), lod)
  }
}

// MARK: Monument Builders

/// 52: Opera house (3x3) with sweeping white sail-shell vaults over a stepped plaza.
private func operaHouse(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.03, 0, size - 0.04, 0.06, size - 0.04, 0xd8d2c5)
  // Reflecting pool along front and side.
  f.box(0, 0.065, 1.08, 2.35, 0.014, 0.48, kPool)
  // Stepped granite podium.
  f.add("paving", 0, 0.14, -0.1, 2.48, 0.16, 1.88, 0xc9c0b0)
  f.add("paving", 0, 0.24, -0.18, 2.18, 0.08, 1.56, kLimestone)
  // Grand front staircase.
  for s in 0..<3 {
    let sf = Float(s)
    f.box(0, 0.09 + sf * 0.045, 0.86 - sf * 0.1, 1.5 - sf * 0.1, 0.045, 0.14, kCream)
  }
  // Glowing glass foyer beneath the shells.
  f.add("glass", -0.45, 0.48, -0.12, 0.92, 0.42, 1.18, kGlass)
  f.add("glass", 0.56, 0.42, -0.05, 0.76, 0.32, 0.96, kGlass)
  // Sweeping layered white sail-shell domes (main concert hall and chamber hall).
  let mainShells: [(Float, Float, Float, Float, Float)] = [
    (-0.45, 0.28, -0.52, 0.92, 0.98),
    (-0.45, 0.28, -0.14, 1.06, 1.24),
    (-0.45, 0.28, 0.26, 0.88, 0.86),
  ]
  for (sx, sy, sz, w, h) in mainShells {
    f.add("dome", sx, sy + h * 0.42, sz, w, h, 0.62, kWhite)
    if lod == 0 {
      f.add("light", sx, sy + 0.18, sz + 0.28, w * 0.52, 0.14, 0.04, kGlow)
    }
  }
  let sideShells: [(Float, Float, Float, Float, Float)] = [
    (0.56, 0.28, -0.36, 0.72, 0.74),
    (0.56, 0.28, 0.02, 0.84, 0.94),
    (0.56, 0.28, 0.36, 0.66, 0.62),
  ]
  for (sx, sy, sz, w, h) in sideShells {
    f.add("dome", sx, sy + h * 0.42, sz, w, h, 0.52, kWhite)
    if lod == 0 {
      f.add("light", sx, sy + 0.15, sz + 0.23, w * 0.48, 0.12, 0.04, kGlow)
    }
  }
  if lod == 0 {
    for lx: Float in [-1.18, -0.4, 0.4, 1.18] {
      f.add("cylinderFar", lx, 0.16, 1.34, 0.024, 0.2, 0.024, kDark)
      f.add("lamp", lx, 0.27, 1.34, 0.045, 0.045, 0.045, kGlow)
    }
    f.tree(-1.26, -1.18, 0.38, 3)
    f.tree(1.26, -1.18, 0.38, 7)
  }
}

/// 53: Spaceport (4x4) with orbital launch pad, gantry tower, rocket, fuel spheres, and mission control.
private func spaceport(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, 0xa8b0b8)
  f.add("asphalt", -0.6, 0.055, 1.25, 2.4, 0.014, 0.72, 0x454f5e)
  // Raised concrete launch pad and flame trench.
  let px: Float = 0.52
  let pz: Float = -0.35
  f.box(px, 0.16, pz, 1.72, 0.22, 1.72, 0x8f98a2)
  f.box(px, 0.28, pz, 1.24, 0.06, 1.24, 0x6e7782)
  f.box(px, 0.14, pz + 0.78, 0.54, 0.14, 0.42, kDark)
  // Sleek multi-stage orbital rocket and twin side boosters.
  f.add("cylinder", px, 1.28, pz, 0.32, 1.92, 0.32, kWhite)
  f.add("cylinder", px, 0.88, pz, 0.33, 0.22, 0.33, kOrange)
  f.add("cylinder", px, 1.62, pz, 0.33, 0.12, 0.33, kDark)
  f.add("cone", px, 2.52, pz, 0.34, 0.58, 0.34, kWhite)
  for s: Float in [-1, 1] {
    f.add("cylinder", px + s * 0.24, 0.92, pz, 0.14, 1.22, 0.14, 0xf2f4f7)
    f.add("cone", px + s * 0.24, 1.66, pz, 0.14, 0.26, 0.14, kRed)
  }
  // Red-and-white launch gantry tower.
  let gx = px - 0.52
  for tier in 0..<6 {
    let col = tier % 2 == 0 ? kRed : kWhite
    f.box(gx, 0.48 + Float(tier) * 0.36, pz, 0.28, 0.34, 0.28, col)
  }
  if lod < 2 {
    // Swing access arms linking gantry to rocket.
    for ay: Float in [0.95, 1.55, 2.08] {
      f.box(gx + 0.26, ay, pz, 0.34, 0.055, 0.09, 0xd8dfe6)
    }
    f.rod(gx, 2.46, pz, gx, 2.95, pz, 0.025, kWhite)
    f.add("lamp", gx, 2.98, pz, 0.065, 0.065, 0.065, kRed)
    // Four lightning protection masts around the pad.
    for sx: Float in [-1, 1] {
      for sz: Float in [-1, 1] {
        f.rod(
          px + sx * 0.78,
          0.27,
          pz + sz * 0.78,
          px + sx * 0.78,
          1.85,
          pz + sz * 0.78,
          0.02,
          0xcfd6dc
        )
        if lod == 0 {
          f.add("lamp", px + sx * 0.78, 1.88, pz + sz * 0.78, 0.04, 0.04, 0.04, kRed)
        }
      }
    }
  }
  // Twin spherical cryogenic fuel tanks.
  for tz: Float in [-1.05, -0.25] {
    f.add("cylinder", -1.22, 0.18, tz, 0.42, 0.26, 0.42, 0x7d8792)
    f.add("dome", -1.22, 0.46, tz, 0.56, 0.36, 0.56, kWhite)
  }
  // Mission control and vehicle assembly building.
  f.add("siding", -1.12, 0.48, 0.92, 1.18, 0.86, 0.96, 0xe8edf2)
  f.box(-1.12, 0.48, 1.41, 0.78, 0.22, 0.04, kGlass)
  f.box(-1.12, 0.93, 0.92, 1.24, 0.06, 1.02, kSlate)
  if lod == 0 {
    f.add("dome", -1.12, 1.08, 0.92, 0.42, 0.24, 0.42, kWhite)
    f.add("light", -1.12, 0.72, 1.41, 0.62, 0.05, 0.03, 0x5ce6ff)
  }
}

/// 54: Botanical dome (3x3) with triple glass conservatory domes, lush gardens, and koi pond.
private func botanicalDome(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("lawn", 0, 0.015, 0, size - 0.04, 0.03, size - 0.04, kTurf)
  f.add("paving", 0, 0.032, 0, 0.36, 0.014, size - 0.08, 0xebe0c8)
  f.add("paving", 0, 0.032, 0, size - 0.08, 0.014, 0.36, 0xebe0c8)
  // Central grand conservatory dome.
  f.add("cylinder", 0, 0.14, -0.08, 1.48, 0.22, 1.48, kCream)
  f.add("dome", 0, 0.68, -0.08, 1.42, 0.92, 1.42, kLightGlass)
  f.add("cylinder", 0, 1.15, -0.08, 0.26, 0.12, 0.26, kWhite)
  f.add("dome", 0, 1.28, -0.08, 0.28, 0.16, 0.28, kCopper)
  // Twin flanking conservatory wings.
  for s: Float in [-1, 1] {
    f.add("cylinder", s * 0.88, 0.1, -0.08, 0.84, 0.16, 0.84, kCream)
    f.add("dome", s * 0.88, 0.42, -0.08, 0.8, 0.52, 0.8, kLightGlass)
    if lod == 0 {
      // Flower parterres.
      f.add("shrub", s * 0.78, 0.08, 0.88, 0.48, 0.1, 0.34, s > 0 ? 0xf26b8a : 0xffbe3b)
      f.add("shrub", s * 0.78, 0.08, -0.96, 0.44, 0.1, 0.32, s > 0 ? 0x9b72e8 : 0xff7b54)
    }
  }
  // Front ornamental koi pond.
  f.add("cylinder", 0, 0.04, 0.92, 0.78, 0.02, 0.54, kPool)
  if lod < 2 {
    f.tree(-1.18, -1.16, 0.48, 11)
    f.tree(1.18, -1.16, 0.48, 17)
    f.tree(-1.18, 1.16, 0.44, 23)
    f.tree(1.18, 1.16, 0.44, 29)
    if lod == 0 {
      f.add("lamp", 0, 1.39, -0.08, 0.05, 0.05, 0.05, kGlow)
    }
  }
}

/// 55: Convention center (4x4) with multi-vaulted glass-and-steel exhibition hall and plaza.
private func conventionCenter(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, kPaver)
  f.box(0, 0.056, 1.38, 2.8, 0.014, 0.42, kPool)
  // Main glass exhibition hall.
  f.add("glass", 0, 0.36, -0.22, 3.42, 0.62, 2.24, kGlass)
  f.box(0, 0.69, -0.22, 3.52, 0.06, 2.34, kWhite)
  // Four sweeping barrel-vault skylight roofs.
  for k in 0..<4 {
    let vx = -1.26 + Float(k) * 0.84
    f.add("dome", vx, 0.88, -0.22, 0.78, 0.38, 2.28, k % 2 == 0 ? 0xeef3f7 : kLightGlass)
  }
  // Projecting sunlit entrance atrium.
  f.add("glass", 0, 0.32, 0.98, 1.36, 0.54, 0.48, kLightGlass)
  f.box(0, 0.61, 0.98, 1.52, 0.06, 0.6, kSlate)
  if lod == 0 {
    let banners: [UInt32] = [kRed, kGold, 0x269cd8, kCopper]
    for k in 0..<4 {
      let bx = -1.35 + Float(k) * 0.9
      f.add("cylinderFar", bx, 0.24, 1.72, 0.025, 0.38, 0.025, kDark)
      f.box(bx + 0.05, 0.32, 1.72, 0.09, 0.2, 0.02, banners[k])
    }
    f.add("light", 0, 0.52, 1.23, 1.18, 0.06, 0.03, kGlow)
    f.tree(-1.72, 1.62, 0.42, 5)
    f.tree(1.72, 1.62, 0.42, 9)
  }
}

/// 56: Solar plant (3x3) with photovoltaic arrays and glowing solar-thermal collector tower.
private func solarPlant(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("sand", 0, 0.02, 0, size - 0.04, 0.04, size - 0.04, 0xd8cdb8)
  // Central solar collector tower with glowing receiver.
  f.add("cylinder", 0, 0.62, -0.78, 0.28, 1.18, 0.28, kWhite)
  f.add("light", 0, 1.28, -0.78, 0.24, 0.22, 0.24, 0xfff0a6)
  f.add("siding", 0.88, 0.16, -0.92, 0.68, 0.26, 0.46, 0xdce3e8)
  // Neat rows of tilted photovoltaic panel arrays.
  for rz: Float in [-0.15, 0.38, 0.92] {
    for rx: Float in [-0.88, 0, 0.88] {
      if lod < 2 {
        f.box(rx - 0.22, 0.09, rz, 0.03, 0.12, 0.03, 0x6f7b87)
        f.box(rx + 0.22, 0.09, rz, 0.03, 0.12, 0.03, 0x6f7b87)
      }
      f.add("wedge", rx, 0.16, rz, 0.72, 0.1, 0.34, kSolarBlue)
      if lod == 0 {
        f.box(rx, 0.165, rz, 0.74, 0.015, 0.02, 0xc9d8e8)
      }
    }
  }
  f.add("wedge", -0.88, 0.16, -0.78, 0.72, 0.1, 0.34, kSolarBlue)
}

/// 57: Observatory (2x2) with domed astronomical observatory and telescope barrel.
private func observatory(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, kLimestone)
  f.add("lawn", 0, 0.016, 0, size - 0.02, 0.02, size - 0.02, kTurf)
  f.add("cylinder", 0, 0.28, -0.06, 1.06, 0.48, 1.06, kWhite)
  f.add("cylinder", 0, 0.54, -0.06, 1.12, 0.06, 1.12, kLimestone)
  f.add("dome", 0, 0.84, -0.06, 1.02, 0.62, 1.02, kCopper)
  // Dark shutter slit and protruding telescope tube.
  f.box(0, 0.92, 0.24, 0.16, 0.44, 0.42, kDark)
  if lod < 2 {
    f.rod(0, 0.82, 0.05, 0, 1.24, 0.56, 0.09, kWhite)
  }
  // Twin smaller side domes.
  for s: Float in [-1, 1] {
    f.add("cylinder", s * 0.62, 0.18, 0.18, 0.44, 0.28, 0.44, kCream)
    f.add("dome", s * 0.62, 0.42, 0.18, 0.42, 0.26, 0.42, kCopper)
  }
  if lod == 0 {
    f.tree(-0.78, -0.74, 0.36, 13)
    f.tree(0.78, -0.74, 0.36, 21)
  }
}

/// 58: Triumphal arch (2x2) with carved limestone monumental arch and gilded crest.
private func triumphalArch(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, 0xd9d1c2)
  f.add("cylinder", 0, 0.055, 0, 1.62, 0.02, 1.62, 0xe8e0d0)
  // Twin massive piers.
  for s: Float in [-1, 1] {
    f.box(s * 0.46, 0.1, 0, 0.48, 0.12, 0.58, kLimestone)
    f.box(s * 0.46, 0.58, 0, 0.4, 0.88, 0.5, kCream)
    if lod == 0 {
      for fz: Float in [-0.26, 0.26] {
        f.add("cylinderFar", s * 0.34, 0.54, fz, 0.06, 0.78, 0.06, kMarble)
        f.add("cylinderFar", s * 0.58, 0.54, fz, 0.06, 0.78, 0.06, kMarble)
      }
    }
  }
  // Vaulted entablature and sculpted attic frieze.
  f.box(0, 1.08, 0, 1.42, 0.14, 0.58, kLimestone)
  f.box(0, 1.28, 0, 1.32, 0.28, 0.5, kCream)
  f.box(0, 1.45, 0, 1.44, 0.07, 0.6, kMarble)
  // Gilded rooftop sculptural crest.
  f.box(0, 1.56, 0, 0.42, 0.16, 0.22, kGold)
  if lod == 0 {
    for s in [-1, 1] {
      let sf = Float(s)
      f.add("lamp", sf * 0.46, 0.09, 0.38, 0.045, 0.045, 0.045, kGlow)
      f.add("lamp", sf * 0.46, 0.09, -0.38, 0.045, 0.045, 0.045, kGlow)
      f.tree(sf * 0.78, 0.76, 0.34, 31 + s)
      f.tree(sf * 0.78, -0.76, 0.34, 41 + s)
    }
  }
}

/// 59: Grand obelisk (2x2) with white marble shaft, gilded pyramidion, and reflecting pools.
private func grandObelisk(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("lawn", 0, 0.015, 0, size - 0.04, 0.03, size - 0.04, kTurf)
  f.add("paving", 0, 0.032, 0, 1.56, 0.02, 1.56, 0xe2dcd0)
  // Twin reflecting pools.
  for s: Float in [-1, 1] {
    f.box(s * 0.56, 0.046, 0, 0.28, 0.014, 1.18, kPool)
  }
  // Stepped pedestal and tapered marble shaft.
  f.box(0, 0.1, 0, 0.66, 0.12, 0.66, kLimestone)
  f.box(0, 0.22, 0, 0.48, 0.14, 0.48, kMarble)
  f.box(0, 0.92, 0, 0.32, 1.28, 0.32, kMarble)
  f.box(0, 1.88, 0, 0.24, 0.76, 0.24, kMarble)
  f.add("roof", 0, 2.44, 0, 0.25, 0.38, 0.25, kGold)
  if lod == 0 {
    for sx in [-1, 1] {
      let sxf = Float(sx)
      for sz in [-1, 1] {
        let szf = Float(sz)
        f.add("lamp", sxf * 0.34, 0.18, szf * 0.34, 0.04, 0.04, 0.04, kGlow)
        f.tree(sxf * 0.8, szf * 0.8, 0.34, 51 + sx * 3 + sz)
      }
    }
  }
}

/// 60: Clock tower (1x1) with four illuminated clock faces and copper spire.
private func clockTower(_ f: MonumentFrame) {
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, 0.94, 0.05, 0.94, 0xd8d1c4)
  f.box(0, 0.16, 0, 0.52, 0.24, 0.52, kLimestone)
  f.box(0, 0.82, 0, 0.4, 1.12, 0.4, 0xc98a63)
  f.box(0, 1.46, 0, 0.46, 0.34, 0.46, kCream)
  // Four glowing clock dials.
  if lod < 2 {
    for s: Float in [-1, 1] {
      f.add("light", 0, 1.46, s * 0.235, 0.24, 0.24, 0.02, 0xfff3c4)
      f.add("light", s * 0.235, 1.46, 0, 0.02, 0.24, 0.24, 0xfff3c4)
    }
  }
  f.box(0, 1.66, 0, 0.5, 0.06, 0.5, kLimestone)
  f.add("roof", 0, 2.02, 0, 0.46, 0.66, 0.46, kCopper)
  if lod == 0 {
    for sx: Float in [-1, 1] {
      for sz: Float in [-1, 1] {
        f.add("cone", sx * 0.2, 1.78, sz * 0.2, 0.08, 0.22, 0.08, kCopper)
      }
    }
    f.add("lamp", 0, 2.38, 0, 0.045, 0.045, 0.045, kGold)
  }
}

/// 61: Sky needle (2x2) with futuristic observation tower and glowing saucer deck.
private func skyNeedle(_ f: MonumentFrame) {
  let size = f.size
  let lod = f.lod
  f.add("paving", 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, kPaver)
  f.add("cylinder", 0, 0.14, 0, 1.24, 0.2, 1.24, kWhite)
  f.add("roundGlass", 0, 0.24, 0, 1.08, 0.18, 1.08, kGlass)
  // Central elevator core.
  f.add("cylinder", 0, 1.75, 0, 0.22, 3.1, 0.22, 0xe8eef2)
  // Three angled tripod legs pinching at the waist and flaring to the saucer.
  for k in 0..<3 {
    let a = (Float(k) * Float.pi * 2.0) / 3.0
    let c = cos(a)
    let s = sin(a)
    f.rod(c * 0.56, 0.2, s * 0.56, c * 0.16, 2.15, s * 0.16, 0.065, kWhite)
    f.rod(c * 0.16, 2.15, s * 0.16, c * 0.44, 3.08, s * 0.44, 0.055, kWhite)
  }
  // Wide saucer observation deck with glowing panoramic ring.
  f.add("cylinder", 0, 3.12, 0, 1.18, 0.1, 1.18, kWhite)
  f.add("roundGlass", 0, 3.24, 0, 1.26, 0.16, 1.26, kLightGlass)
  f.add("cylinder", 0, 3.36, 0, 1.38, 0.09, 1.38, kWhite)
  f.add("dome", 0, 3.48, 0, 0.96, 0.18, 0.96, 0xe05a36)
  // Tall spire and beacon.
  f.rod(0, 3.55, 0, 0, 4.45, 0, 0.032, kWhite)
  if lod < 2 {
    f.add("lamp", 0, 4.48, 0, 0.07, 0.07, 0.07, kRed)
    if lod == 0 {
      for sx in [-1, 1] {
        let sxf = Float(sx)
        for sz in [-1, 1] {
          f.tree(sxf * 0.78, Float(sz) * 0.78, 0.34, 71 + sx + sz * 2)
        }
      }
    }
  }
}

// MARK: Monuments Namespace

enum Monuments {
  @discardableResult
  static func drawMonument(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ size: Int,
    _ kind: Int,
    _ lod: Int,
    _ tree: TreeFn? = nil
  ) -> Bool {
    if kind < 52 || kind > 61 { return false }
    let f = MonumentFrame(b, x, z, size, lod, tree)
    if kind == 52 {
      operaHouse(f)
    } else if kind == 53 {
      spaceport(f)
    } else if kind == 54 {
      botanicalDome(f)
    } else if kind == 55 {
      conventionCenter(f)
    } else if kind == 56 {
      solarPlant(f)
    } else if kind == 57 {
      observatory(f)
    } else if kind == 58 {
      triumphalArch(f)
    } else if kind == 59 {
      grandObelisk(f)
    } else if kind == 60 {
      clockTower(f)
    } else if kind == 61 {
      skyNeedle(f)
    }
    return true
  }
}
