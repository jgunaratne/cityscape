import Foundation
import simd

// MARK: File-Local Palette

private let kWhite: UInt32 = 0xfbf9e6
private let kCream: UInt32 = 0xf2e7d0
private let kLimestone: UInt32 = 0xe5d8be
private let kSlate: UInt32 = 0x3b4d5e
private let kDark: UInt32 = 0x29333d
private let kAsphalt: UInt32 = 0x3c4554
private let kPaver: UInt32 = 0xc5c9cd
private let kTurf: UInt32 = 0x62b84a
private let kRed: UInt32 = 0xe84b27
private let kBrickRed: UInt32 = 0xc94a34
private let kGold: UInt32 = 0xf2b534
private let kCopper: UInt32 = 0x3a9b87
private let kPoliceBlue: UInt32 = 0x2155a4
private let kNavy: UInt32 = 0x1a2c4e
private let kTeal: UInt32 = 0x2894aa
private let kCyan: UInt32 = 0x3bc2d4
private let kGlass: UInt32 = 0x287ea8
private let kLightGlass: UInt32 = 0x82dce9
private let kGlow: UInt32 = 0xffe9a6
private let kPool: UInt32 = 0x34b8d8
private let kCedar: UInt32 = 0xb87a46
private let kBlooms: [UInt32] = [0xf46d5b, 0xffcf4d, 0xf07da8, 0x63b2e8]

// MARK: Local Frame Helper

private struct CivicFrame {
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
    _ angle: Float = 0,
    _ rot: Quat? = nil
  ) {
    b.add(shape, cx + lx, y, cz + lz, w, h, d, color, angle, rot)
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
    _ angle: Float = 0,
    _ rot: Quat? = nil
  ) {
    add("box", lx, y, lz, w, h, d, color, angle, rot)
  }

  @inline(__always)
  func rod(
    _ ax: Float,
    _ ay: Float,
    _ az: Float,
    _ bx: Float,
    _ by: Float,
    _ bz: Float,
    _ diam: Float,
    _ color: UInt32
  ) {
    b.rod(Vec3(cx + ax, ay, cz + az), Vec3(cx + bx, by, cz + bz), diam, color)
  }

  func tree(_ lx: Float, _ lz: Float, _ scale: Float, _ seed: Int) {
    guard let treeFn = treeFn else { return }
    let pad = min(half - 0.05, 0.62 * scale)
    let px = min(half - pad, max(-half + pad, lx))
    let pz = min(half - pad, max(-half + pad, lz))
    let hx = Int(x + floor(lx * 7.0 + 0.5))
    let hz = Int(z + floor(lz * 7.0 + 0.5))
    treeFn(b, cx + px, cz + pz, scale, cityHashF(hx, hz, seed), lod)
  }
}

private struct StadiumTier {
  var rx: Float
  var rz: Float
  var d: Float
  var h: Float
  var y: Float
  var col: UInt32
}

// MARK: Shared Props and Vehicles

private func lampPost(
  _ f: CivicFrame,
  _ lx: Float,
  _ lz: Float,
  _ h: Float = 0.16,
  _ color: UInt32 = kGlow
) {
  f.box(lx, h * 0.5 + 0.024, lz, 0.018, h, 0.018, kSlate)
  f.add("lamp", lx, h + 0.036, lz, 0.034, 0.034, 0.034, color)
}

private func bench(_ f: CivicFrame, _ lx: Float, _ lz: Float, _ horizontal: Bool = true) {
  f.box(lx, 0.044, lz, horizontal ? 0.12 : 0.044, 0.026, horizontal ? 0.044 : 0.12, 0x9c653d)
}

private func flagPole(
  _ f: CivicFrame,
  _ lx: Float,
  _ lz: Float,
  _ baseY: Float,
  _ h: Float,
  _ color: UInt32
) {
  f.add("cylinder", lx, baseY + h * 0.5, lz, 0.015, h, 0.015, 0xeae5d5)
  f.box(lx + 0.046, baseY + h - 0.038, lz, 0.078, 0.046, 0.01, color)
  if f.lod == 0 {
    f.add("lamp", lx, baseY + h + 0.012, lz, 0.02, 0.02, 0.02, kGold)
  }
}

private func medicalCross(
  _ f: CivicFrame,
  _ lx: Float,
  _ y: Float,
  _ lz: Float,
  _ span: Float,
  _ thick: Float,
  _ depth: Float,
  _ backSize: Float,
  _ facingZ: Bool = true
) {
  if facingZ {
    if backSize > 0 {
      f.box(lx, y, lz, backSize, backSize, depth * 0.6, kWhite)
    }
    let zOff = lz + (backSize > 0 ? depth * 0.45 : 0)
    f.box(lx, y, zOff, span, thick, depth, kRed)
    f.box(lx, y, zOff, thick, span, depth, kRed)
  } else {
    if backSize > 0 {
      f.box(lx, y, lz, backSize, depth * 0.6, backSize, kWhite)
    }
    let yOff = y + (backSize > 0 ? depth * 0.45 : 0)
    f.box(lx, yOff, lz, span, depth, thick, kRed)
    f.box(lx, yOff, lz, thick, depth, span, kRed)
  }
}

private func drawEmergencyCar(
  _ f: CivicFrame,
  _ lx: Float,
  _ lz: Float,
  _ bodyCol: UInt32,
  _ roofCol: UInt32,
  _ beaconA: UInt32,
  _ beaconB: UInt32,
  _ isTruck: Bool = false
) {
  let w: Float = isTruck ? 0.13 : 0.105
  let h: Float = isTruck ? 0.1 : 0.064
  let d: Float = isTruck ? 0.32 : 0.23
  f.box(lx, 0.032 + h * 0.5, lz, w, h, d, bodyCol)
  if isTruck {
    f.box(lx, 0.032 + h * 0.52, lz, w + 0.005, 0.022, d - 0.02, kWhite)
    f.box(lx, 0.032 + h + 0.014, lz - 0.03, w * 0.54, 0.016, d * 0.68, 0xd8e0e6)
    if f.lod == 0 {
      f.box(lx, 0.032 + h * 0.66, lz + d * 0.49, w * 0.84, 0.032, 0.012, kDark)
      f.add("lamp", lx - 0.028, 0.032 + h + 0.018, lz + d * 0.32, 0.024, 0.02, 0.024, beaconA)
      f.add("lamp", lx + 0.028, 0.032 + h + 0.018, lz + d * 0.32, 0.024, 0.02, 0.024, beaconB)
    }
  } else {
    f.box(lx, 0.032 + h + 0.02, lz - 0.01, w * 0.88, 0.04, d * 0.52, roofCol)
    if f.lod == 0 {
      f.box(lx, 0.032 + h + 0.018, lz + d * 0.26, w * 0.8, 0.026, 0.014, kDark)
      f.box(lx - 0.022, 0.032 + h + 0.046, lz, 0.038, 0.016, 0.024, beaconA)
      f.box(lx + 0.022, 0.032 + h + 0.046, lz, 0.038, 0.016, 0.024, beaconB)
    }
  }
  if f.lod == 0 {
    for dx in [-w * 0.46, w * 0.46] {
      for dz in [-d * 0.3, d * 0.3] {
        f.box(lx + dx, 0.04, lz + dz, 0.018, 0.032, 0.042, 0x1c2228)
      }
    }
    f.add("lamp", lx - w * 0.3, 0.052, lz + d * 0.505, 0.016, 0.016, 0.016, kGlow)
    f.add("lamp", lx + w * 0.3, 0.052, lz + d * 0.505, 0.016, 0.016, 0.016, kGlow)
  }
}

private func drawHelicopter(
  _ f: CivicFrame,
  _ lx: Float,
  _ yBase: Float,
  _ lz: Float,
  _ angle: Float = 0.35
) {
  let c = cos(angle)
  let s = sin(angle)
  func px(_ dx: Float, _ dz: Float) -> Float { lx + dx * c + dz * s }
  func pz(_ dx: Float, _ dz: Float) -> Float { lz - dx * s + dz * c }
  // Skids.
  for side: Float in [-0.045, 0.045] {
    f.box(px(0, side), yBase + 0.01, pz(0, side), 0.17, 0.01, 0.012, kSlate, angle)
  }
  // Cabin and tail boom.
  f.box(px(0.01, 0), yBase + 0.05, pz(0.01, 0), 0.15, 0.068, 0.088, kWhite, angle)
  f.box(px(0.01, 0), yBase + 0.044, pz(0.01, 0), 0.154, 0.018, 0.092, kRed, angle)
  f.add("glass", px(0.072, 0), yBase + 0.054, pz(0.072, 0), 0.048, 0.042, 0.074, 0x1f4b6e, angle)
  f.box(px(-0.12, 0), yBase + 0.054, pz(-0.12, 0), 0.15, 0.022, 0.022, kWhite, angle)
  f.add(
    "wedge",
    px(-0.19, 0),
    yBase + 0.078,
    pz(-0.19, 0),
    0.016,
    0.05,
    0.042,
    kRed,
    angle - Float.pi * 0.5
  )
  // Main rotor mast and blades.
  f.add("cylinder", px(0.01, 0), yBase + 0.095, pz(0.01, 0), 0.018, 0.028, 0.018, kDark)
  f.box(px(0.01, 0), yBase + 0.11, pz(0.01, 0), 0.34, 0.008, 0.018, kDark, angle + 0.4)
  f.box(px(0.01, 0), yBase + 0.11, pz(0.01, 0), 0.018, 0.008, 0.34, kDark, angle + 0.4)
}

// MARK: Civic Campuses

/// 38: City Hall (2x2) with grand columns, entrance steps, classical dome, and civic flags.
private func cityHall(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 2.0

  // Landscaped civic grounds and broad stone plaza.
  f.add("lawn", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kTurf)
  f.add("paving", 0, 0.025, 0.02 * u, 1.76 * u, 0.012, 1.72 * u, kLimestone)
  f.add("paving", 0, 0.026, 0.86 * u, 0.72 * u, 0.012, 0.28 * u, kCream)

  // Main Hall and Wings coordinates.
  let hallZ = -0.18 * u
  let wingW = 0.42 * u
  let wingD = 0.62 * u

  if lod == 2 {
    f.box(0, 0.07, hallZ, 1.44 * u, 0.08, 0.78 * u, kCream)
    f.add("house", -0.5 * u, 0.27, hallZ, wingW, 0.34, wingD, kCream)
    f.add("house", 0.5 * u, 0.27, hallZ, wingW, 0.34, wingD, kCream)
    f.add("gable", -0.5 * u, 0.49, hallZ, wingW + 0.04, 0.1, wingD + 0.04, kSlate)
    f.add("gable", 0.5 * u, 0.49, hallZ, wingW + 0.04, 0.1, wingD + 0.04, kSlate)
    f.add("house", 0, 0.32, hallZ, 0.66 * u, 0.44, 0.72 * u, kWhite)
    f.add("gable", 0, 0.48, hallZ + 0.44 * u, 0.22 * u, 0.12, 0.54 * u, kWhite, Float.pi * 0.5)
    f.add("cylinder", 0, 0.62, hallZ, 0.52 * u, 0.18, 0.52 * u, kCream)
    f.add("dome", 0, 0.84, hallZ, 0.5 * u, 0.26, 0.5 * u, kCopper)
    f.add("cylinder", 0, 1.02, hallZ, 0.1 * u, 0.1, 0.1 * u, kWhite)
    for fx in [-0.48 * u, 0.48 * u] {
      flagPole(f, fx, 0.58 * u, 0.03, 0.28, kRed)
    }
    f.tree(-0.78 * u, 0.74 * u, 0.42, 11)
    f.tree(0.78 * u, 0.74 * u, 0.42, 23)
    return
  }

  // Grand tiered front entrance steps.
  for s in 0..<3 {
    let sF = Float(s)
    f.box(
      0,
      0.04 + sF * 0.022,
      (0.48 - sF * 0.07) * u,
      (0.72 - sF * 0.04) * u,
      0.022,
      0.16 * u,
      kWhite
    )
  }
  // Raised neoclassical plinth.
  f.box(0, 0.07, hallZ, 1.48 * u, 0.08, 0.8 * u, kLimestone)

  // Symmetrical East and West wings.
  for side: Float in [-1, 1] {
    let wx = side * 0.5 * u
    f.add("house", wx, 0.28, hallZ, wingW, 0.34, wingD, kCream)
    f.box(wx, 0.46, hallZ, wingW + 0.04, 0.026, wingD + 0.04, kWhite)
    f.add("gable", wx, 0.525, hallZ, wingW + 0.05, 0.11, wingD + 0.05, kSlate)
  }

  // Central Rotunda Hall.
  f.add("house", 0, 0.32, hallZ, 0.66 * u, 0.44, 0.72 * u, kWhite)
  f.box(0, 0.55, hallZ, 0.7 * u, 0.03, 0.76 * u, kCream)
  f.add("light", 0, 0.2, hallZ + 0.365 * u, 0.2 * u, 0.18, 0.016, kGlow)

  // Grand Colonnaded Front Portico.
  let portZ = hallZ + 0.45 * u
  f.box(0, 0.1, portZ - 0.04 * u, 0.58 * u, 0.03, 0.22 * u, kWhite)
  for i in -2...2 {
    f.add("cylinder", Float(i) * 0.115 * u, 0.28, portZ + 0.02 * u, 0.03 * u, 0.34, 0.03 * u, kWhite)
  }
  f.box(0, 0.46, portZ - 0.02 * u, 0.58 * u, 0.03, 0.24 * u, kWhite)
  f.add("gable", 0, 0.535, portZ - 0.02 * u, 0.25 * u, 0.12, 0.6 * u, kWhite, Float.pi * 0.5)

  // Drum, clerestory, verdigris copper dome, and cupola lantern.
  f.add("cylinder", 0, 0.64, hallZ, 0.54 * u, 0.16, 0.54 * u, kCream)
  f.add("cylinder", 0, 0.64, hallZ, 0.55 * u, 0.075, 0.55 * u, kGlass)
  f.add("cylinder", 0, 0.73, hallZ, 0.57 * u, 0.024, 0.57 * u, kWhite)
  f.add("dome", 0, 0.87, hallZ, 0.52 * u, 0.26, 0.52 * u, kCopper)
  f.add("cylinder", 0, 1.04, hallZ, 0.12 * u, 0.09, 0.12 * u, kWhite)
  f.add("cone", 0, 1.12, hallZ, 0.14 * u, 0.08, 0.14 * u, kGold)
  if lod == 0 {
    f.add("lamp", 0, 1.175, hallZ, 0.03, 0.03, 0.03, kGlow)
    f.add("light", 0, 0.64, hallZ, 0.52 * u, 0.045, 0.52 * u, kGlow)
  }

  // Row of colorful original civic flags flanking the steps.
  let flagDefs: [(Float, UInt32)] = [
    (-0.54 * u, kPoliceBlue),
    (-0.41 * u, kGold),
    (0.41 * u, kRed),
    (0.54 * u, kCopper),
  ]
  for (fx, fCol) in flagDefs {
    flagPole(f, fx, 0.58 * u, 0.03, 0.3, fCol)
  }

  // Forecourt details and corner trees.
  if lod == 0 {
    for sgn: Float in [-1, 1] {
      f.box(sgn * 0.48 * u, 0.052, 0.72 * u, 0.26 * u, 0.044, 0.12 * u, kLimestone)
      f.add(
        "shrub",
        sgn * 0.48 * u,
        0.084,
        0.72 * u,
        0.18 * u,
        0.045,
        0.08 * u,
        kBlooms[sgn > 0 ? 1 : 0]
      )
      lampPost(f, sgn * 0.28 * u, 0.78 * u, 0.16)
      bench(f, sgn * 0.66 * u, 0.36 * u, false)
    }
  }
  f.tree(-0.8 * u, -0.76 * u, 0.38, 17)
  f.tree(0.8 * u, -0.76 * u, 0.38, 29)
  f.tree(-0.8 * u, 0.76 * u, 0.4, 41)
  f.tree(0.8 * u, 0.76 * u, 0.4, 53)
}

/// 39: Hospital (2x2) with modern multi-wing campus, rooftop helipad, and red medical emblem.
private func hospital(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 2.0

  // Campus base, healing lawn, and ambulance drive.
  f.add("paving", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kPaver)
  f.add("lawn", -0.46 * u, 0.024, 0.62 * u, 0.78 * u, 0.01, 0.56 * u, kTurf)
  f.add("asphalt", 0.16 * u, 0.025, 0.66 * u, 1.32 * u, 0.01, 0.48 * u, kAsphalt)

  // Main Tower, West Patient Wing, and East Helipad Wing coordinates.
  let twX = -0.1 * u
  let twZ = -0.44 * u
  let eX = 0.48 * u
  let eZ = 0.08 * u
  let wX = -0.62 * u
  let wZ = 0.04 * u

  if lod == 2 {
    f.add("house", twX, 0.38, twZ, 0.94 * u, 0.7, 0.54 * u, kWhite)
    f.add("glass", twX, 0.38, twZ, 0.96 * u, 0.24, 0.56 * u, kGlass)
    f.add("house", wX, 0.24, wZ, 0.54 * u, 0.42, 0.68 * u, kWhite)
    f.add("house", eX, 0.2, eZ, 0.74 * u, 0.34, 0.74 * u, kWhite)
    f.add("cylinder", eX, 0.385, eZ, 0.56 * u, 0.02, 0.56 * u, kSlate)
    medicalCross(f, twX, 0.58, twZ + 0.28 * u, 0.22 * u, 0.065 * u, 0.02, 0.28 * u, true)
    medicalCross(f, twX, 0.745, twZ, 0.22 * u, 0.065 * u, 0.02, 0.28 * u, false)
    f.tree(-0.74 * u, 0.72 * u, 0.38, 19)
    return
  }

  // Main Clinical Tower (North-Center).
  f.add("house", twX, 0.38, twZ, 0.96 * u, 0.7, 0.54 * u, kWhite)
  f.add("glass", twX, 0.28, twZ, 0.98 * u, 0.16, 0.55 * u, kGlass)
  f.add("glass", twX, 0.5, twZ, 0.98 * u, 0.14, 0.55 * u, kGlass)
  f.box(twX, 0.74, twZ, 1.0 * u, 0.03, 0.58 * u, kCream)
  f.box(twX, 0.78, twZ - 0.06 * u, 0.56 * u, 0.06, 0.34 * u, 0xd9e2e8)

  // Bold red medical emblem on main tower front and roof.
  medicalCross(f, twX, 0.62, twZ + 0.282 * u, 0.2 * u, 0.06 * u, 0.022, 0.26 * u, true)
  medicalCross(f, twX, 0.815, twZ - 0.06 * u, 0.22 * u, 0.065 * u, 0.018, 0.28 * u, false)

  // West Patient Wing and glass connector.
  f.add("glass", -0.46 * u, 0.22, -0.22 * u, 0.26 * u, 0.26, 0.24 * u, kLightGlass)
  f.add("house", wX, 0.24, wZ, 0.54 * u, 0.42, 0.68 * u, kWhite)
  f.add("glass", wX, 0.24, wZ, 0.555 * u, 0.18, 0.52 * u, kGlass)
  f.box(wX, 0.46, wZ, 0.58 * u, 0.026, 0.72 * u, kTeal)

  // East Diagnostic Wing and Helipad Deck.
  f.add("house", eX, 0.2, eZ, 0.76 * u, 0.34, 0.78 * u, kWhite)
  f.add("glass", eX, 0.18, eZ, 0.775 * u, 0.14, 0.56 * u, kGlass)
  f.box(eX, 0.38, eZ, 0.8 * u, 0.026, 0.82 * u, 0xe8eff4)

  // Elevated helipad with landing ring, H marking, beacons, and helicopter.
  let padY: Float = 0.4
  f.add("cylinder", eX, padY, eZ, 0.58 * u, 0.02, 0.58 * u, kSlate)
  f.add("cylinder", eX, padY + 0.011, eZ, 0.5 * u, 0.006, 0.5 * u, kWhite)
  f.add("cylinder", eX, padY + 0.014, eZ, 0.44 * u, 0.006, 0.44 * u, kSlate)
  f.box(eX - 0.075 * u, padY + 0.02, eZ, 0.032 * u, 0.006, 0.2 * u, kGold)
  f.box(eX + 0.075 * u, padY + 0.02, eZ, 0.032 * u, 0.006, 0.2 * u, kGold)
  f.box(eX, padY + 0.02, eZ, 0.16 * u, 0.006, 0.032 * u, kGold)

  if lod == 0 {
    drawHelicopter(f, eX, padY + 0.022, eZ, 0.42)
    for i in 0..<6 {
      let a = (Float(i) / 6.0) * Float.pi * 2.0
      f.add(
        "lamp",
        eX + cos(a) * 0.26 * u,
        padY + 0.02,
        eZ + sin(a) * 0.26 * u,
        0.02,
        0.02,
        0.02,
        kCyan
      )
    }
    // Covered ambulance canopy and ambulances.
    f.add("glass", -0.06 * u, 0.13, -0.06 * u, 0.36 * u, 0.2, 0.28 * u, kLightGlass)
    f.box(-0.06 * u, 0.22, 0.16 * u, 0.42 * u, 0.026, 0.24 * u, kWhite)
    f.box(-0.06 * u, 0.236, 0.16 * u, 0.4 * u, 0.01, 0.22 * u, kTeal)
    f.add("light", -0.06 * u, 0.11, 0.08 * u, 0.22 * u, 0.12, 0.016, 0xdcf7ff)
    drawEmergencyCar(f, -0.04 * u, 0.66 * u, kWhite, kWhite, kRed, kRed, false)
    drawEmergencyCar(f, 0.34 * u, 0.66 * u, kWhite, kWhite, kRed, kRed, false)
    // Healing garden benches and lamps.
    bench(f, -0.46 * u, 0.46 * u, true)
    lampPost(f, -0.34 * u, 0.78 * u, 0.15)
    lampPost(f, 0.74 * u, 0.78 * u, 0.15)
  }
  f.tree(-0.78 * u, 0.74 * u, 0.38, 31)
  f.tree(-0.78 * u, -0.78 * u, 0.34, 43)
  f.tree(0.76 * u, -0.76 * u, 0.34, 59)
}

/// 40: Fire Station (2x2) with red garage bays, watch tower, and little fire trucks.
private func fireStation(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 2.0

  // Paved yard, apparatus asphalt apron, and side drill lawn.
  f.add("paving", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kPaver)
  f.add("asphalt", 0, 0.025, 0.48 * u, 1.84 * u, 0.012, 0.86 * u, kAsphalt)
  f.add("lawn", 0.68 * u, 0.024, -0.48 * u, 0.46 * u, 0.01, 0.82 * u, kTurf)

  let hallX = -0.14 * u
  let hallZ = -0.32 * u
  let hallW = 1.24 * u
  let hallD = 0.72 * u
  let twX = 0.66 * u
  let twZ = -0.48 * u

  if lod == 2 {
    f.add("house", hallX, 0.22, hallZ, hallW, 0.38, hallD, kBrickRed)
    f.box(hallX, 0.42, hallZ, hallW + 0.05, 0.035, hallD + 0.05, kWhite)
    f.add("house", twX, 0.36, twZ, 0.3 * u, 0.66, 0.3 * u, kBrickRed)
    f.add("roof", twX, 0.77, twZ, 0.35 * u, 0.16, 0.35 * u, kRed)
    drawEmergencyCar(f, -0.42 * u, 0.46 * u, kRed, kWhite, kRed, kGold, true)
    drawEmergencyCar(f, 0.12 * u, 0.46 * u, kRed, kWhite, kRed, kGold, true)
    f.tree(0.74 * u, -0.78 * u, 0.36, 13)
    return
  }

  // Main brick apparatus hall.
  f.add("house", hallX, 0.22, hallZ, hallW, 0.38, hallD, kBrickRed)
  f.box(hallX, 0.42, hallZ, hallW + 0.06, 0.032, hallD + 0.06, kWhite)
  f.add("gable", hallX, 0.49, hallZ, hallW + 0.06, 0.11, hallD + 0.06, kSlate)

  // Three red garage bays facing South (+Z).
  let bayXs: [Float] = [-0.5 * u, -0.14 * u, 0.22 * u]
  let bayZ = hallZ + hallD * 0.5 + 0.008
  for bx in bayXs {
    f.box(bx, 0.15, bayZ, 0.28 * u, 0.24, 0.02, kWhite)
    f.box(bx, 0.13, bayZ + 0.006, 0.22 * u, 0.2, 0.018, kDark)
    f.box(bx, 0.21, bayZ + 0.01, 0.22 * u, 0.065, 0.02, kRed)
    if lod == 0 {
      f.add("light", bx, 0.11, bayZ + 0.002, 0.18 * u, 0.12, 0.012, kGlow)
    }
  }

  // Side dispatch / crew annex.
  f.add("house", 0.64 * u, 0.16, -0.08 * u, 0.34 * u, 0.26, 0.42 * u, kCream)
  f.box(0.64 * u, 0.3, -0.08 * u, 0.37 * u, 0.024, 0.45 * u, kWhite)

  // Iconic hose-drying / watch tower (NE).
  f.add("house", twX, 0.35, twZ, 0.3 * u, 0.64, 0.3 * u, kBrickRed)
  f.box(twX, 0.67, twZ, 0.34 * u, 0.03, 0.34 * u, kWhite)
  f.add("glass", twX, 0.74, twZ, 0.28 * u, 0.12, 0.28 * u, kGlass)
  f.add("roof", twX, 0.88, twZ, 0.36 * u, 0.16, 0.36 * u, kRed)
  f.add("lamp", twX, 0.975, twZ, 0.034, 0.034, 0.034, kRed)

  // Little fire trucks on the South apron.
  drawEmergencyCar(f, -0.5 * u, 0.44 * u, kRed, kWhite, kRed, kGold, true)
  drawEmergencyCar(f, -0.14 * u, 0.56 * u, kRed, kWhite, kRed, kGold, true)
  if lod == 0 {
    drawEmergencyCar(f, 0.24 * u, 0.44 * u, kRed, kWhite, kRed, kGold, true)
    // Yellow apron bay lines.
    for lx in [-0.68 * u, -0.32 * u, 0.04 * u, 0.4 * u] {
      f.box(lx, 0.033, 0.48 * u, 0.018, 0.004, 0.74 * u, kGold)
    }
    // Red fire hydrant and lamp posts.
    f.add("cylinder", 0.62 * u, 0.065, 0.18 * u, 0.04, 0.07, 0.04, kRed)
    f.add("lamp", 0.62 * u, 0.105, 0.18 * u, 0.03, 0.02, 0.03, kWhite)
    lampPost(f, -0.78 * u, 0.82 * u, 0.16)
    lampPost(f, 0.78 * u, 0.82 * u, 0.16)
  }
  f.tree(-0.8 * u, -0.76 * u, 0.34, 17)
  f.tree(0.78 * u, -0.78 * u, 0.34, 29)
}

/// 41: Police Precinct (2x2) with blue livery, communications mast, and patrol cars.
private func policePrecinct(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 2.0

  // Precinct granite pad, motor-pool asphalt apron, and corner planters.
  f.add("paving", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kPaver)
  f.add("asphalt", 0, 0.025, 0.52 * u, 1.82 * u, 0.012, 0.76 * u, kAsphalt)
  f.add("lawn", -0.78 * u, 0.024, -0.42 * u, 0.28 * u, 0.01, 0.92 * u, kTurf)
  f.add("lawn", 0.78 * u, 0.024, -0.42 * u, 0.28 * u, 0.01, 0.92 * u, kTurf)

  let bX = -0.04 * u
  let bZ = -0.34 * u
  let mastX = 0.44 * u
  let mastZ = -0.4 * u

  if lod == 2 {
    f.add("house", bX, 0.24, bZ, 1.3 * u, 0.42, 0.64 * u, 0xe1e7ee)
    f.box(bX, 0.46, bZ, 1.34 * u, 0.06, 0.68 * u, kPoliceBlue)
    f.add("house", -0.14 * u, 0.58, bZ - 0.04 * u, 0.74 * u, 0.18, 0.46 * u, kPoliceBlue)
    f.add("cylinder", mastX, 0.84, mastZ, 0.04 * u, 0.72, 0.04 * u, 0xd8e0e6)
    f.add("lamp", mastX, 1.22, mastZ, 0.032, 0.032, 0.032, kRed)
    drawEmergencyCar(f, -0.36 * u, 0.5 * u, kWhite, kPoliceBlue, kRed, 0x3ba8ff, false)
    drawEmergencyCar(f, 0.28 * u, 0.5 * u, kWhite, kPoliceBlue, kRed, 0x3ba8ff, false)
    return
  }

  // Main headquarters block with bold blue livery bands.
  f.add("house", bX, 0.24, bZ, 1.32 * u, 0.42, 0.64 * u, 0xe2e8ef)
  f.add("glass", bX, 0.22, bZ + 0.01 * u, 1.04 * u, 0.22, 0.655 * u, kGlass)
  f.box(bX, 0.46, bZ, 1.38 * u, 0.06, 0.7 * u, kPoliceBlue)
  f.box(bX, 0.495, bZ, 1.34 * u, 0.018, 0.66 * u, kWhite)

  // Upper command tier.
  f.add("house", -0.16 * u, 0.58, bZ - 0.04 * u, 0.78 * u, 0.18, 0.44 * u, kPoliceBlue)
  f.add("glass", -0.16 * u, 0.58, bZ - 0.04 * u, 0.68 * u, 0.1, 0.455 * u, kLightGlass)
  f.box(-0.16 * u, 0.68, bZ - 0.04 * u, 0.82 * u, 0.024, 0.48 * u, kWhite)

  // Projecting precinct entrance canopy and blue globes.
  f.box(bX, 0.19, 0.04 * u, 0.48 * u, 0.045, 0.2 * u, kPoliceBlue)
  f.box(bX, 0.22, 0.04 * u, 0.5 * u, 0.016, 0.22 * u, kWhite)
  f.add("light", bX, 0.11, -0.02 * u, 0.26 * u, 0.14, 0.016, 0xc7f2ff)
  let pitchHalfPi = quatFromEulerXYZ(Float.pi * 0.5, 0, 0)
  if lod == 0 {
    for sgn: Float in [-1, 1] {
      f.box(bX + sgn * 0.2 * u, 0.11, 0.11 * u, 0.032, 0.14, 0.032, kSlate)
      f.add("lamp", bX + sgn * 0.2 * u, 0.2, 0.11 * u, 0.034, 0.034, 0.034, 0x4cc4ff)
    }
    // Badge plaque accent above entrance canopy.
    f.add(
      "cylinder",
      bX,
      0.34,
      bZ + 0.335 * u,
      0.11 * u,
      0.02,
      0.11 * u,
      kGold,
      0,
      pitchHalfPi
    )
  }

  // Tall communications mast (NE roof).
  f.box(mastX, 0.51, mastZ, 0.2 * u, 0.06, 0.2 * u, kSlate)
  f.add("cylinder", mastX, 0.86, mastZ, 0.038 * u, 0.66, 0.038 * u, 0xdbe3ea)
  f.box(mastX, 0.96, mastZ, 0.22 * u, 0.018, 0.018, kWhite)
  f.box(mastX, 1.08, mastZ, 0.14 * u, 0.016, 0.016, kWhite)
  f.add(
    "cone",
    mastX + 0.08 * u,
    0.96,
    mastZ + 0.04 * u,
    0.09,
    0.06,
    0.09,
    kWhite,
    0,
    pitchHalfPi
  )
  f.add("lamp", mastX, 1.205, mastZ, 0.032, 0.032, 0.032, kRed)
  if lod == 0 {
    let guys: [(Float, Float)] = [
      (-0.08 * u, -0.08 * u),
      (0.08 * u, -0.08 * u),
      (-0.08 * u, 0.08 * u),
      (0.08 * u, 0.08 * u),
    ]
    for (dx, dz) in guys {
      f.rod(mastX + dx, 0.54, mastZ + dz, mastX, 0.94, mastZ, 0.012, 0xa8b4bf)
    }
  }

  // Police patrol cars on the apron.
  drawEmergencyCar(f, -0.46 * u, 0.5 * u, kNavy, kWhite, kRed, 0x3ba8ff, false)
  drawEmergencyCar(f, 0.0, 0.54 * u, kNavy, kWhite, kRed, 0x3ba8ff, false)
  if lod == 0 {
    drawEmergencyCar(f, 0.46 * u, 0.5 * u, kNavy, kWhite, kRed, 0x3ba8ff, false)
    for lx in [-0.68 * u, -0.24 * u, 0.22 * u, 0.68 * u] {
      f.box(lx, 0.033, 0.52 * u, 0.016, 0.004, 0.64 * u, kWhite)
    }
    lampPost(f, -0.8 * u, 0.82 * u, 0.16, 0xb8eeff)
    lampPost(f, 0.8 * u, 0.82 * u, 0.16, 0xb8eeff)
  }
  f.tree(-0.78 * u, -0.74 * u, 0.34, 21)
  f.tree(0.78 * u, -0.74 * u, 0.34, 37)
}

/// 42: Public Library (2x2) with twin reading wings, soaring glass atrium, and reading garden.
private func publicLibrary(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 2.0

  // Reading garden lawn and sandstone garden paths.
  f.add("lawn", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, 0x6ec04b)
  f.add("paving", 0, 0.024, 0.46 * u, 1.48 * u, 0.012, 0.84 * u, kLimestone)
  f.add("paving", 0, 0.025, 0.78 * u, 0.36 * u, 0.012, 0.38 * u, kCream)

  let libZ = -0.3 * u

  if lod == 2 {
    for sgn: Float in [-1, 1] {
      f.add("house", sgn * 0.52 * u, 0.23, libZ, 0.46 * u, 0.4, 0.78 * u, kCream)
    }
    f.add("glass", 0, 0.29, libZ, 0.62 * u, 0.52, 0.84 * u, kGlass)
    f.add("dome", 0, 0.64, libZ, 0.56 * u, 0.18, 0.74 * u, kLightGlass)
    f.add("cylinder", 0, 0.04, 0.56 * u, 0.38 * u, 0.03, 0.38 * u, kPool)
    f.tree(-0.76 * u, 0.74 * u, 0.42, 15)
    f.tree(0.76 * u, 0.74 * u, 0.42, 27)
    return
  }

  // Twin warm limestone reading pavilions.
  f.box(0, 0.055, libZ, 1.56 * u, 0.06, 0.88 * u, kLimestone)
  for sgn: Float in [-1, 1] {
    let wx = sgn * 0.52 * u
    f.add("house", wx, 0.28, libZ, 0.46 * u, 0.4, 0.78 * u, kCream)
    f.add("wood", wx, 0.495, libZ, 0.5 * u, 0.03, 0.84 * u, kCedar)
    f.box(wx, 0.515, libZ, 0.44 * u, 0.015, 0.76 * u, kSlate)
    if lod == 0 {
      for k in -2...2 {
        f.box(wx + sgn * 0.235 * u, 0.28, libZ + Float(k) * 0.15 * u, 0.018, 0.38, 0.028, kWhite)
      }
    }
  }

  // Soaring central glass atrium and vaulted skylight dome.
  f.add("glass", 0, 0.34, libZ, 0.62 * u, 0.52, 0.86 * u, kGlass)
  f.box(0, 0.61, libZ, 0.66 * u, 0.028, 0.9 * u, kWhite)
  f.add("dome", 0, 0.715, libZ, 0.54 * u, 0.19, 0.74 * u, kLightGlass)
  if lod == 0 {
    for rx in [-0.2 * u, 0.0, 0.2 * u] {
      f.box(rx, 0.34, libZ, 0.024, 0.54, 0.88 * u, kWhite)
    }
    f.add("light", 0, 0.22, libZ + 0.28 * u, 0.42 * u, 0.26, 0.22 * u, kGlow)
  }

  // Welcoming entry canopy and steps.
  f.add("wood", 0, 0.25, 0.2 * u, 0.46 * u, 0.026, 0.22 * u, kCedar)
  f.box(0, 0.05, 0.2 * u, 0.48 * u, 0.04, 0.18 * u, kWhite)

  // Reading garden: reflecting basin, open-book sculpture, and flower beds.
  let gZ = 0.56 * u
  f.add("cylinder", 0, 0.045, gZ, 0.44 * u, 0.04, 0.44 * u, kWhite)
  f.add("cylinder", 0, 0.066, gZ, 0.36 * u, 0.012, 0.36 * u, kPool)
  f.box(0, 0.09, gZ, 0.1 * u, 0.06, 0.1 * u, kLimestone)
  // Stylized open-book sculpture on pedestal.
  f.add("wedge", -0.042 * u, 0.135, gZ, 0.08 * u, 0.036, 0.1 * u, kWhite, Float.pi * 0.5)
  f.add("wedge", 0.042 * u, 0.135, gZ, 0.08 * u, 0.036, 0.1 * u, kWhite, -Float.pi * 0.5)

  if lod == 0 {
    for sgn: Float in [-1, 1] {
      f.box(sgn * 0.48 * u, 0.048, gZ, 0.32 * u, 0.038, 0.16 * u, kLimestone)
      f.add("shrub", sgn * 0.48 * u, 0.08, gZ, 0.24 * u, 0.05, 0.11 * u, kBlooms[sgn > 0 ? 2 : 1])
      bench(f, sgn * 0.34 * u, 0.32 * u, true)
      lampPost(f, sgn * 0.22 * u, 0.84 * u, 0.15)
    }
  }
  f.tree(-0.78 * u, 0.74 * u, 0.42, 19)
  f.tree(0.78 * u, 0.74 * u, 0.42, 31)
  f.tree(-0.8 * u, -0.78 * u, 0.38, 47)
  f.tree(0.8 * u, -0.78 * u, 0.38, 61)
}

/// 43: Science Museum (3x3) with futuristic planetarium dome, sleek wings, and colorful sculpture.
private func scienceMuseum(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 3.0

  // Granite plaza, perimeter lawn, and reflecting pools.
  f.add("lawn", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kTurf)
  f.add("paving", 0, 0.024, 0.04 * u, 2.74 * u, 0.012, 2.7 * u, 0xd4dbe2)

  let pX = 0.42 * u
  let pZ = -0.34 * u
  let wX = -0.68 * u
  let wZ = -0.26 * u
  let ringQ = quatFromEulerXYZ(0.22, 0, -0.18)

  if lod == 2 {
    f.add("cylinder", pX, 0.15, pZ, 1.24 * u, 0.24, 1.24 * u, kWhite)
    f.add("dome", pX, 0.58, pZ, 1.16 * u, 0.64, 1.16 * u, 0xeef5fa)
    f.add("cylinder", pX, 0.42, pZ, 1.38 * u, 0.045, 1.38 * u, kCyan, 0, ringQ)
    f.add("house", wX, 0.25, wZ, 1.12 * u, 0.44, 0.96 * u, kWhite)
    f.add("glass", wX, 0.25, wZ + 0.14 * u, 0.96 * u, 0.28, 0.72 * u, kGlass)
    f.add("cylinder", -0.68 * u, 0.05, 0.76 * u, 0.48 * u, 0.05, 0.48 * u, kWhite)
    f.box(-0.68 * u, 0.24, 0.76 * u, 0.14 * u, 0.34, 0.14 * u, kRed, 0.5)
    f.box(-0.62 * u, 0.26, 0.76 * u, 0.28 * u, 0.12, 0.12 * u, kGold, -0.4)
    f.tree(-1.18 * u, 1.14 * u, 0.48, 23)
    f.tree(1.18 * u, 1.14 * u, 0.48, 41)
    return
  }

  // Futuristic planetarium drum, dome, and tilted orbital halo ring.
  f.add("cylinder", pX, 0.15, pZ, 1.28 * u, 0.24, 1.28 * u, kWhite)
  f.add("cylinder", pX, 0.22, pZ, 1.3 * u, 0.08, 1.3 * u, kGlass)
  f.add("dome", pX, 0.59, pZ, 1.18 * u, 0.66, 1.18 * u, 0xf2f7fb)
  f.add("cylinder", pX, 0.42, pZ, 1.44 * u, 0.042, 1.44 * u, kCyan, 0, ringQ)
  if lod == 0 {
    f.add("cylinder", pX, 0.93, pZ, 0.18 * u, 0.06, 0.18 * u, kPoliceBlue)
    f.add("lamp", pX, 0.98, pZ, 0.045, 0.045, 0.045, kLightGlass)
    f.add("light", pX, 0.22, pZ, 1.24 * u, 0.045, 1.24 * u, 0xb8f6ff)
  }

  // Cantilevered exhibition wing, glazed skybridge, and observatory dome.
  f.add("glass", -0.1 * u, 0.26, -0.28 * u, 0.36 * u, 0.24, 0.36 * u, kLightGlass)
  f.add("house", wX, 0.25, wZ, 1.14 * u, 0.44, 0.96 * u, kWhite)
  f.add("glass", wX, 0.24, wZ + 0.08 * u, 1.0 * u, 0.28, 0.84 * u, kGlass)
  f.add("wedge", wX, 0.56, wZ, 1.18 * u, 0.18, 1.0 * u, kPoliceBlue, Float.pi * 0.5)
  // Rooftop observatory dome.
  f.add("cylinder", wX - 0.22 * u, 0.54, wZ - 0.18 * u, 0.34 * u, 0.12, 0.34 * u, kCream)
  f.add("dome", wX - 0.22 * u, 0.68, wZ - 0.18 * u, 0.32 * u, 0.18, 0.32 * u, 0xe8eff4)

  // Entry canopy and twin reflecting pools.
  f.add("wedge", 0.06 * u, 0.24, 0.34 * u, 0.72 * u, 0.08, 0.3 * u, kCyan)
  f.add("light", 0.06 * u, 0.12, 0.2 * u, 0.44 * u, 0.14, 0.02, 0xd8f8ff)
  let pools: [(Float, Float, Float, Float)] = [
    (0.72 * u, 0.68 * u, 0.88 * u, 0.52 * u),
    (0.06 * u, 0.92 * u, 0.34 * u, 0.42 * u),
  ]
  for (px, pz, pw, pd) in pools {
    f.box(px, 0.032, pz, pw + 0.06, 0.016, pd + 0.06, kWhite)
    f.box(px, 0.038, pz, pw, 0.01, pd, kPool)
  }

  // Colorful outdoor abstract kinetic sculpture (SW forecourt plaza).
  let sx = -0.74 * u
  let sz = 0.76 * u
  f.add("cylinder", sx, 0.052, sz, 0.54 * u, 0.052, 0.54 * u, kWhite)
  f.add("cylinder", sx, 0.085, sz, 0.42 * u, 0.024, 0.42 * u, kSlate)
  f.add(
    "cone",
    sx - 0.06 * u,
    0.28,
    sz,
    0.14 * u,
    0.38,
    0.14 * u,
    kRed,
    0,
    quatFromEulerXYZ(0.18, 0, -0.24)
  )
  f.box(
    sx + 0.06 * u,
    0.24,
    sz + 0.02 * u,
    0.11 * u,
    0.34,
    0.11 * u,
    kPoliceBlue,
    0.45,
    quatFromEulerXYZ(-0.25, 0.4, 0.32)
  )
  f.box(sx, 0.34, sz - 0.04 * u, 0.28 * u, 0.09, 0.09 * u, kGold, 0.6)
  f.add("shrub", sx + 0.11 * u, 0.42, sz + 0.06 * u, 0.12 * u, 0.12 * u, 0.12 * u, 0x35ba7a)
  if lod == 0 {
    f.add("lamp", sx - 0.11 * u, 0.46, sz, 0.04, 0.04, 0.04, kGold)
    bench(f, -0.34 * u, 0.86 * u, false)
    bench(f, 0.32 * u, 1.06 * u, true)
    lampPost(f, -0.22 * u, 1.24 * u, 0.18, 0xb8f6ff)
    lampPost(f, 0.34 * u, 1.24 * u, 0.18, 0xb8f6ff)
  }
  f.tree(-1.2 * u, 1.18 * u, 0.46, 17)
  f.tree(1.2 * u, 1.18 * u, 0.46, 29)
  f.tree(-1.2 * u, -1.16 * u, 0.44, 43)
  f.tree(1.2 * u, -1.16 * u, 0.44, 59)
}

/// 44: Stadium (4x4) with multi-tiered oval seating bowl, cantilevered roof, floodlights, and soccer pitch.
private func stadium(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 4.0

  // Exterior granite concourse plaza and landscaped corner lawns.
  f.add("lawn", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, kTurf)
  f.add("paving", 0, 0.022, 0, size - 0.24, 0.012, size - 0.24, kPaver)

  // Lush green soccer pitch centered at (0, 0).
  let pitchW = 1.9 * u
  let pitchD = 1.18 * u
  f.add("lawn", 0, 0.032, 0, 2.24 * u, 0.022, 1.48 * u, 0x449a40)
  if lod == 2 {
    f.add("lawn", 0, 0.045, 0, pitchW, 0.008, pitchD, 0x5cc750)
  } else {
    let stripes = lod == 0 ? 9 : 5
    let sw = pitchW / Float(stripes)
    for i in 0..<stripes {
      f.add(
        "lawn",
        -pitchW * 0.5 + (Float(i) + 0.5) * sw,
        0.045,
        0,
        sw * 0.99,
        0.008,
        pitchD,
        i % 2 == 0 ? 0x54bc48 : 0x67cf56
      )
    }
  }

  // Crisp white pitch lines and soccer goals.
  f.box(0, 0.051, -pitchD * 0.48, pitchW * 0.96, 0.004, 0.018 * u, kWhite)
  f.box(0, 0.051, pitchD * 0.48, pitchW * 0.96, 0.004, 0.018 * u, kWhite)
  f.box(-pitchW * 0.48, 0.051, 0, 0.018 * u, 0.004, pitchD * 0.96, kWhite)
  f.box(pitchW * 0.48, 0.051, 0, 0.018 * u, 0.004, pitchD * 0.96, kWhite)
  f.box(0, 0.051, 0, 0.016 * u, 0.004, pitchD * 0.96, kWhite)
  if lod < 2 {
    let circlePts = lod == 0 ? 12 : 8
    let circlePtsF = Float(circlePts)
    let cr = 0.2 * u
    for i in 0..<circlePts {
      let a = ((Float(i) + 0.5) / circlePtsF) * Float.pi * 2.0
      f.box(cos(a) * cr, 0.051, sin(a) * cr, 0.018 * u, 0.004, 0.12 * u, kWhite, -a)
    }
    // Penalty boxes and goal frames.
    for sgn: Float in [-1, 1] {
      let gx = sgn * pitchW * 0.48
      f.box(gx - sgn * 0.16 * u, 0.051, 0, 0.016 * u, 0.004, 0.52 * u, kWhite)
      f.box(gx - sgn * 0.08 * u, 0.051, -0.26 * u, 0.16 * u, 0.004, 0.016 * u, kWhite)
      f.box(gx - sgn * 0.08 * u, 0.051, 0.26 * u, 0.16 * u, 0.004, 0.016 * u, kWhite)
      f.box(gx, 0.08, -0.1 * u, 0.014 * u, 0.055, 0.014 * u, kWhite)
      f.box(gx, 0.08, 0.1 * u, 0.014 * u, 0.055, 0.014 * u, kWhite)
      f.box(gx, 0.106, 0, 0.014 * u, 0.014, 0.21 * u, kWhite)
    }
  }

  // Multi-tiered oval stadium bowl (segmented around the open pitch).
  let segs = lod == 0 ? 24 : (lod == 1 ? 16 : 12)
  let segsF = Float(segs)
  let tiers: [StadiumTier] =
    lod == 2
    ? [StadiumTier(rx: 1.46 * u, rz: 1.06 * u, d: 0.44 * u, h: 0.36, y: 0.2, col: kWhite)]
    : [
      StadiumTier(rx: 1.24 * u, rz: 0.86 * u, d: 0.22 * u, h: 0.14, y: 0.095, col: kPoliceBlue),
      StadiumTier(rx: 1.43 * u, rz: 1.05 * u, d: 0.24 * u, h: 0.26, y: 0.155, col: kRed),
      StadiumTier(rx: 1.62 * u, rz: 1.24 * u, d: 0.24 * u, h: 0.4, y: 0.225, col: 0xe6ecf2),
    ]

  for i in 0..<segs {
    let t = ((Float(i) + 0.5) / segsF) * Float.pi * 2.0
    let cs = cos(t)
    let sn = sin(t)
    for tr in tiers {
      let tx = -tr.rx * sn
      let tz = tr.rz * cs
      let angle = atan2(-tz, tx)
      let segW = (Float.pi * 2.0 * hypot(tr.rx * sn, tr.rz * cs)) / segsF
      f.box(tr.rx * cs, tr.y, tr.rz * sn, segW * 1.15, tr.h, tr.d, tr.col, angle)
    }
    if lod < 2 {
      let rxR = 1.45 * u
      let rzR = 1.07 * u
      let tx = -rxR * sn
      let tz = rzR * cs
      let angle = atan2(-tz, tx)
      let segW = (Float.pi * 2.0 * hypot(rxR * sn, rzR * cs)) / segsF
      f.box(rxR * cs, 0.44, rzR * sn, segW * 1.16, 0.036, 0.46 * u, kWhite, angle)
      f.box(rxR * cs, 0.462, rzR * sn, segW * 1.14, 0.016, 0.4 * u, kCyan, angle)
      if lod == 0 && i % 2 == 0 {
        let fx = 1.72 * u * cs
        let fz = 1.34 * u * sn
        f.box(fx, 0.24, fz, 0.05 * u, 0.42, 0.06 * u, kSlate, angle)
      }
    }
  }

  // Four corner stadium floodlight pylons.
  if lod < 2 {
    for sx: Float in [-1, 1] {
      for sz: Float in [-1, 1] {
        let lx = sx * 1.46 * u
        let lz = sz * 1.12 * u
        let aim = atan2(sz, sx)
        f.add("cylinder", lx, 0.48, lz, 0.06 * u, 0.88, 0.06 * u, kSlate)
        f.box(lx, 0.94, lz, 0.18 * u, 0.09, 0.08 * u, kDark, aim)
        if lod == 0 {
          f.add(
            "light",
            lx - sx * 0.03 * u,
            0.94,
            lz - sz * 0.03 * u,
            0.14 * u,
            0.07,
            0.05 * u,
            0xfff7d4,
            aim
          )
        }
      }
    }
  }

  // Corner trees and plaza lamps.
  for sx in [-1, 1] {
    for sz in [-1, 1] {
      let sxF = Float(sx)
      let szF = Float(sz)
      f.tree(sxF * 1.72 * u, szF * 1.72 * u, 0.46, 30 + sx * 7 + sz * 13)
      if lod == 0 {
        lampPost(f, sxF * 1.78 * u, szF * 0.42 * u, 0.16)
      }
    }
  }
}

// MARK: Zoo Animals and Campus

private func drawGiraffe(
  _ f: CivicFrame,
  _ lx: Float,
  _ lz: Float,
  _ angle: Float = 0.4,
  _ spotted: Bool = true
) {
  let c = cos(angle)
  let s = sin(angle)
  func px(_ dx: Float, _ dz: Float) -> Float { lx + dx * c + dz * s }
  func pz(_ dx: Float, _ dz: Float) -> Float { lz - dx * s + dz * c }
  let bodyCol: UInt32 = 0xefa635
  f.box(lx, 0.09, lz, 0.048, 0.044, 0.09, bodyCol, angle)
  f.box(px(0, 0.036), 0.16, pz(0, 0.036), 0.024, 0.12, 0.024, bodyCol, angle)
  f.box(px(0, 0.048), 0.222, pz(0, 0.048), 0.026, 0.022, 0.044, bodyCol, angle)
  for dx: Float in [-0.015, 0.015] {
    for dz: Float in [-0.032, 0.032] {
      f.box(px(dx, dz), 0.054, pz(dx, dz), 0.012, 0.048, 0.012, bodyCol, angle)
    }
  }
  if spotted {
    f.box(lx, 0.094, lz, 0.052, 0.022, 0.032, 0x844c24, angle)
  }
}

private func drawElephant(
  _ f: CivicFrame,
  _ lx: Float,
  _ lz: Float,
  _ scale: Float = 1.0,
  _ angle: Float = -0.5,
  _ details: Bool = true
) {
  let c = cos(angle)
  let s = sin(angle)
  func px(_ dx: Float, _ dz: Float) -> Float { lx + dx * c + dz * s }
  func pz(_ dx: Float, _ dz: Float) -> Float { lz - dx * s + dz * c }
  let gray: UInt32 = 0x84909b
  let y = 0.032 + 0.05 * scale
  f.box(lx, y, lz, 0.08 * scale, 0.068 * scale, 0.115 * scale, gray, angle)
  f.box(
    px(0, 0.062 * scale),
    y + 0.01 * scale,
    pz(0, 0.062 * scale),
    0.062 * scale,
    0.058 * scale,
    0.058 * scale,
    gray,
    angle
  )
  f.box(
    px(0, 0.092 * scale),
    y - 0.012 * scale,
    pz(0, 0.092 * scale),
    0.02 * scale,
    0.052 * scale,
    0.02 * scale,
    gray,
    angle
  )
  if details {
    f.box(
      px(0, 0.045 * scale),
      y + 0.016 * scale,
      pz(0, 0.045 * scale),
      0.11 * scale,
      0.048 * scale,
      0.014 * scale,
      0x9aa6b1,
      angle
    )
    for dx in [-0.026 * scale, 0.026 * scale] {
      for dz in [-0.04 * scale, 0.04 * scale] {
        f.box(
          px(dx, dz),
          0.032 + 0.016 * scale,
          pz(dx, dz),
          0.02 * scale,
          0.032 * scale,
          0.02 * scale,
          gray,
          angle
        )
      }
    }
  }
}

private func drawPenguin(
  _ f: CivicFrame,
  _ lx: Float,
  _ yBase: Float,
  _ lz: Float,
  _ angle: Float = 0
) {
  let c = cos(angle)
  let s = sin(angle)
  f.add("cylinder", lx, yBase + 0.028, lz, 0.03, 0.054, 0.03, 0x202731)
  f.box(lx + 0.008 * s, yBase + 0.026, lz + 0.008 * c, 0.018, 0.038, 0.018, kWhite, angle)
  f.box(lx + 0.018 * s, yBase + 0.045, lz + 0.018 * c, 0.01, 0.008, 0.016, 0xf27d24, angle)
}

private func drawFlamingo(
  _ f: CivicFrame,
  _ lx: Float,
  _ yBase: Float,
  _ lz: Float,
  _ angle: Float = 0.2
) {
  let pink: UInt32 = 0xf46898
  f.box(lx, yBase + 0.022, lz, 0.008, 0.044, 0.008, 0xf7a2be)
  f.box(lx, yBase + 0.048, lz, 0.024, 0.022, 0.038, pink, angle)
  f.box(
    lx + sin(angle) * 0.016,
    yBase + 0.072,
    lz + cos(angle) * 0.016,
    0.01,
    0.034,
    0.01,
    pink,
    angle
  )
}

/// 45: Zoo (3x3) with paths, themed animal enclosures, and original tiny animals.
private func zoo(_ f: CivicFrame) {
  let size = f.size
  let lod = f.lod
  let u = size / 3.0

  // Lush park lawn, cross-axial sandstone paths, and central fountain plaza.
  f.add("lawn", 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, 0x70c34c)
  f.add("paving", 0, 0.024, 0, 0.24 * u, 0.012, size - 0.05, 0xeedcb9)
  f.add("paving", 0, 0.025, 0, size - 0.05, 0.012, 0.24 * u, 0xeedcb9)
  f.add("cylinder", 0, 0.026, 0, 0.64 * u, 0.014, 0.64 * u, 0xf2e3c5)

  // Central plaza fountain and entrance gatehouse.
  f.add("cylinder", 0, 0.046, 0, 0.36 * u, 0.04, 0.36 * u, kWhite)
  f.add("cylinder", 0, 0.068, 0, 0.29 * u, 0.012, 0.29 * u, kPool)
  f.add("cylinder", 0, 0.11, 0, 0.055 * u, 0.08, 0.055 * u, kWhite)

  // Welcome zoo gatehouse (South entrance).
  f.box(-0.22 * u, 0.11, 1.36 * u, 0.08 * u, 0.18, 0.08 * u, kLimestone)
  f.box(0.22 * u, 0.11, 1.36 * u, 0.08 * u, 0.18, 0.08 * u, kLimestone)
  f.add("wood", 0, 0.21, 1.36 * u, 0.58 * u, 0.032, 0.16 * u, kCedar)
  f.add("gable", 0, 0.27, 1.36 * u, 0.62 * u, 0.09, 0.2 * u, kRed)

  // Quadrant enclosures: NW Savanna, NE Elephant, SE Penguin Cove, SW Flamingo Aviary.
  let nwX = -0.78 * u
  let nwZ = -0.78 * u
  let neX = 0.78 * u
  let neZ = -0.78 * u
  let seX = 0.78 * u
  let seZ = 0.76 * u
  let swX = -0.78 * u
  let swZ = 0.76 * u

  // Enclosure bases and water features.
  f.add("sand", nwX, 0.025, nwZ, 1.02 * u, 0.014, 1.02 * u, 0xe4c988)
  f.box(nwX + 0.24 * u, 0.034, nwZ + 0.24 * u, 0.34 * u, 0.008, 0.28 * u, kPool)

  f.add("sand", neX, 0.025, neZ, 1.02 * u, 0.014, 1.02 * u, 0xd4ba8b)
  f.box(neX - 0.18 * u, 0.034, neZ + 0.22 * u, 0.44 * u, 0.008, 0.36 * u, kPool)

  f.add("paving", seX, 0.025, seZ, 1.02 * u, 0.014, 0.98 * u, 0xdde8ef)
  f.box(seX, 0.034, seZ, 0.88 * u, 0.01, 0.84 * u, kPool)
  f.box(seX + 0.18 * u, 0.058, seZ - 0.16 * u, 0.38 * u, 0.044, 0.34 * u, 0xf2f8fc)
  f.box(seX - 0.18 * u, 0.05, seZ + 0.2 * u, 0.28 * u, 0.028, 0.24 * u, 0xe2f2fa)

  f.box(swX, 0.026, swZ, 0.96 * u, 0.012, 0.94 * u, 0x5ab248)
  f.box(swX + 0.1 * u, 0.034, swZ + 0.08 * u, 0.66 * u, 0.01, 0.62 * u, kPool)
  // Tropical aviary dome in SW corner.
  f.add("cylinder", swX - 0.26 * u, 0.075, swZ - 0.26 * u, 0.38 * u, 0.09, 0.38 * u, kCream)
  f.add("dome", swX - 0.26 * u, 0.21, swZ - 0.26 * u, 0.36 * u, 0.2, 0.36 * u, kLightGlass)

  if lod == 2 {
    drawGiraffe(f, nwX - 0.16 * u, nwZ - 0.1 * u, 0.4, false)
    drawElephant(f, neX + 0.12 * u, neZ - 0.12 * u, 1.1, -0.5, false)
    drawPenguin(f, seX + 0.18 * u, 0.08, seZ - 0.14 * u, 0.2)
    f.tree(nwX - 0.28 * u, nwZ - 0.28 * u, 0.46, 17)
    f.tree(neX + 0.28 * u, neZ - 0.28 * u, 0.46, 31)
    return
  }

  // Savanna acacia tree, boulders, and giraffes.
  f.add("cylinder", nwX - 0.26 * u, 0.14, nwZ - 0.24 * u, 0.036 * u, 0.24, 0.036 * u, 0x7d5638)
  f.add("bush", nwX - 0.26 * u, 0.27, nwZ - 0.24 * u, 0.38 * u, 0.1, 0.38 * u, 0x6cb03e)
  drawGiraffe(f, nwX + 0.08 * u, nwZ - 0.18 * u, 0.5, lod == 0)
  drawGiraffe(f, nwX - 0.14 * u, nwZ + 0.18 * u, -0.8, lod == 0)

  // Elephants and boulders.
  f.add("shrub", neX + 0.26 * u, 0.065, neZ - 0.28 * u, 0.2 * u, 0.1, 0.18 * u, 0x8f969e)
  drawElephant(f, neX + 0.1 * u, neZ - 0.06 * u, 1.1, -0.6, lod == 0)
  if lod == 0 {
    drawElephant(f, neX + 0.24 * u, neZ + 0.16 * u, 0.72, -1.1, true)
  }

  // Penguins on ice ledges.
  drawPenguin(f, seX + 0.14 * u, 0.08, seZ - 0.18 * u, 0.3)
  drawPenguin(f, seX + 0.26 * u, 0.08, seZ - 0.08 * u, -0.4)
  if lod == 0 {
    drawPenguin(f, seX - 0.16 * u, 0.064, seZ + 0.18 * u, 0.8)
    drawPenguin(f, seX - 0.24 * u, 0.064, seZ + 0.24 * u, 0.1)
  }

  // Flamingos in lagoon.
  drawFlamingo(f, swX + 0.08 * u, 0.038, swZ + 0.06 * u, 0.4)
  drawFlamingo(f, swX + 0.24 * u, 0.038, swZ - 0.04 * u, -0.7)
  if lod == 0 {
    drawFlamingo(f, swX + 0.18 * u, 0.038, swZ + 0.22 * u, 1.2)
    // Low timber fence posts along inner path corners and zebra.
    f.box(nwX + 0.22 * u, 0.062, nwZ - 0.02 * u, 0.034, 0.034, 0.068, kWhite, 0.3)
    f.box(nwX + 0.22 * u, 0.064, nwZ - 0.02 * u, 0.036, 0.036, 0.02, kDark, 0.3)
    let quads: [(Float, Float)] = [
      (nwX, nwZ),
      (neX, neZ),
      (seX, seZ),
      (swX, swZ),
    ]
    for (qx, qz) in quads {
      f.box(qx, 0.044, qz + 0.51 * u, 1.0 * u, 0.032, 0.02, kCedar)
      f.box(qx, 0.044, qz - 0.51 * u, 1.0 * u, 0.032, 0.02, kCedar)
    }
    f.add("lamp", 0, 0.165, 0, 0.036, 0.036, 0.036, 0xb5f8ff)
    if size >= 5 {
      // Extra wildlife, shade trees, and a visitor cafe pavilion for 5x5 / 6x6 zoos.
      drawGiraffe(f, nwX - 0.3 * u, nwZ + 0.02 * u, 1.1, true)
      drawElephant(f, neX - 0.22 * u, neZ - 0.22 * u, 0.95, 0.5, true)
      drawPenguin(f, seX + 0.04 * u, 0.08, seZ - 0.22 * u, -0.9)
      drawFlamingo(f, swX - 0.04 * u, 0.038, swZ + 0.2 * u, 0.2)
      // North visitor pavilion / cafe.
      f.add("wood", 0, 0.12, -1.28 * u, 0.44 * u, 0.18, 0.22 * u, kCream)
      f.add("gable", 0, 0.26, -1.28 * u, 0.5 * u, 0.11, 0.28 * u, 0x2f7d6d)
      for s in [-1, 1] {
        let sf = Float(s)
        f.tree(sf * 1.34 * u, -0.45 * u, 0.52, 41 + s * 7)
        f.tree(sf * 1.34 * u, 0.45 * u, 0.48, 59 + s * 5)
        f.tree(sf * 0.52 * u, -1.34 * u, 0.5, 73 + s * 3)
      }
    }
    bench(f, -0.26 * u, 0.22 * u, false)
    bench(f, 0.26 * u, -0.22 * u, false)
    lampPost(f, -0.15 * u, 0.96 * u, 0.15)
    lampPost(f, 0.15 * u, 0.96 * u, 0.15)
  }

  f.tree(-1.26 * u, -1.26 * u, 0.42, 17)
  f.tree(1.26 * u, -1.26 * u, 0.42, 31)
  f.tree(1.26 * u, 1.24 * u, 0.4, 47)
  f.tree(-1.26 * u, 1.24 * u, 0.4, 61)
}

// MARK: CivicBuildings Namespace

enum CivicBuildings {
  /// Builds original civic and cultural landmark campuses (kinds 38..45) and delegates monuments (52..61).
  static func civic(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ size: Int = 2,
    _ kind: Int = 38,
    _ lod: Int = 0,
    _ tree: TreeFn? = nil
  ) {
    let f = CivicFrame(b, x, z, size, lod, tree)
    if kind == 38 {
      cityHall(f)
    } else if kind == 39 {
      hospital(f)
    } else if kind == 40 {
      fireStation(f)
    } else if kind == 41 {
      policePrecinct(f)
    } else if kind == 42 {
      publicLibrary(f)
    } else if kind == 43 {
      scienceMuseum(f)
    } else if kind == 44 {
      stadium(f)
    } else if kind == 45 {
      zoo(f)
    } else {
      Monuments.drawMonument(b, x, z, size, kind, lod, tree)
    }
  }
}
