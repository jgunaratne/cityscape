import Foundation
import simd

// MARK: Landmark Terrain Protocol

protocol LandmarkTerrain {
  func bank(_ x: Double, _ z: Double) -> Double
}

extension Terrain: LandmarkTerrain {}

// MARK: File-Local Constants

private let kWhite: UInt32 = 0xfbf9e6
private let kCream: UInt32 = 0xf4ecda
private let kTrim: UInt32 = 0xe2e7df
private let kSlate: UInt32 = 0x3b4d5e
private let kDarkSteel: UInt32 = 0x2c3642
private let kAsphalt: UInt32 = 0x3c4554
private let kPaver: UInt32 = 0xbec3c7
private let kTurf: UInt32 = 0x5db048
private let kCedar: UInt32 = 0xc2844c
private let kBrick: UInt32 = 0xc45e42
private let kRed: UInt32 = 0xe84b27
private let kGold: UInt32 = 0xf2b534
private let kTeal: UInt32 = 0x2894aa
private let kGlass: UInt32 = 0x3596b4
private let kGlow: UInt32 = 0xffe9a6
private let kUp = Vec3(0, 1, 0)

private let kContainers: [UInt32] = [0xe45238, 0x258db5, 0xf2ab2e, 0x36a273, 0x3f69a8, 0xd87028]
private let kParasols: [UInt32] = [0xe8533b, 0x2692c2, 0xf4b62c, 0x36ad8a, 0xe86fa0]
private let kTowels: [UInt32] = [0x38bdd4, 0xf46d58, 0xffd54a, 0x57c785, 0xf085b2, 0xf79948]

private let kShoreYaw: [Float] = [Float.pi * 0.5, 0, -Float.pi * 0.5, Float.pi]

/// Matches Three.js `Quaternion.setFromEuler` with order `'YXZ'`.
@inline(__always)
private func quatFromEulerYXZ(_ x: Float, _ y: Float, _ z: Float) -> Quat {
  let c1 = cos(x * 0.5)
  let c2 = cos(y * 0.5)
  let c3 = cos(z * 0.5)
  let s1 = sin(x * 0.5)
  let s2 = sin(y * 0.5)
  let s3 = sin(z * 0.5)
  return simd_quatf(
    ix: s1 * c2 * c3 + c1 * s2 * s3,
    iy: c1 * s2 * c3 - s1 * c2 * s3,
    iz: c1 * c2 * s3 - s1 * s2 * c3,
    r: c1 * c2 * c3 + s1 * s2 * s3
  )
}

@inline(__always)
private func jsRoundInt(_ v: Float) -> Int {
  Int(floor(v + 0.5))
}

// MARK: Local Coordinate Frame

private struct LandmarkFrame {
  let b: RecipeBuilder
  let x: Int
  let z: Int
  let size: Int
  let sizeF: Float
  let half: Float
  let lod: Int
  private let cx: Float
  private let cz: Float
  private let yaw: Float
  private let c: Float
  private let s: Float
  private let shoreQ: Quat
  private let treeFn: TreeFn?

  init(
    b: RecipeBuilder,
    x: Int,
    z: Int,
    size: Int,
    lod: Int,
    tree: TreeFn?,
    shore: Int
  ) {
    self.b = b
    self.x = x
    self.z = z
    self.size = size
    let sf = Float(size)
    self.sizeF = sf
    self.half = sf * 0.5
    self.lod = lod
    self.cx = Float(x) + (sf - 1.0) * 0.5
    self.cz = Float(z) + (sf - 1.0) * 0.5
    let y = kShoreYaw[shore & 3]
    self.yaw = y
    self.c = round(cos(y))
    self.s = round(sin(y))
    self.shoreQ = quatFromAxisAngle(kUp, y)
    self.treeFn = tree
  }

  @inline(__always)
  private func wx(_ lx: Float, _ lz: Float) -> Float {
    cx + lx * c + lz * s
  }

  @inline(__always)
  private func wz(_ lx: Float, _ lz: Float) -> Float {
    cz - lx * s + lz * c
  }

  @inline(__always)
  func pt(_ lx: Float, _ y: Float, _ lz: Float) -> Vec3 {
    Vec3(wx(lx, lz), y, wz(lx, lz))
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
    if let rot = rot {
      b.add(shape, wx(lx, lz), y, wz(lx, lz), w, h, d, color, 0, quatMultiply(shoreQ, rot))
    } else {
      b.add(shape, wx(lx, lz), y, wz(lx, lz), w, h, d, color, yaw + angle)
    }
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
    b.rod(pt(ax, ay, az), pt(bx, by, bz), diam, color)
  }

  func tree(_ lx: Float, _ lz: Float, _ scale: Float, _ seed: Int) {
    guard let treeFn = treeFn else { return }
    treeFn(
      b,
      wx(lx, lz),
      wz(lx, lz),
      scale,
      cityHashF(x + jsRoundInt(lx * 7.0), z + jsRoundInt(lz * 7.0), seed),
      lod
    )
  }
}

// MARK: Shared Cargo and Port Props

private func drawContainer(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ y: Float,
  _ lz: Float,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ color: UInt32,
  _ angle: Float = 0
) {
  f.add("siding", lx, y, lz, w, h, d, color, angle)
  if f.lod == 0 {
    let dx = cos(angle) * (w * 0.495)
    let dz = -sin(angle) * (w * 0.495)
    f.box(lx + dx, y, lz + dz, 0.014, h * 0.86, d * 0.82, kDarkSteel, angle)
  }
}

private func drawContainerStack(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ cols: Int,
  _ rows: Int,
  _ levels: Int,
  _ seed: Int,
  _ cw: Float = 0.25,
  _ ch: Float = 0.095,
  _ cd: Float = 0.12
) {
  for r in stride(from: 0, to: rows, by: 1) {
    for c in stride(from: 0, to: cols, by: 1) {
      let cx = lx + (Float(c) - Float(cols - 1) * 0.5) * (cw + 0.04)
      let cz = lz + (Float(r) - Float(rows - 1) * 0.5) * (cd + 0.04)
      let h = cityHash(f.x + c * 3, f.z + r * 5, seed)
      let stack = f.lod == 2 ? max(1, levels - 1) : 1 + Int(floor(h * Double(levels)))
      for k in stride(from: 0, to: stack, by: 1) {
        let col = pick(kContainers, cityHash(c + k * 7, r + f.x, seed + k))
        drawContainer(f, cx, 0.045 + (Float(k) + 0.5) * ch, cz, cw, ch * 0.94, cd, col)
      }
    }
  }
}

private func drawForklift(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ angle: Float,
  _ hasCrate: Bool
) {
  let c = cos(angle)
  let s = sin(angle)
  func px(_ dx: Float, _ dz: Float) -> Float { lx + dx * c + dz * s }
  func pz(_ dx: Float, _ dz: Float) -> Float { lz - dx * s + dz * c }

  if f.lod == 2 {
    f.box(lx, 0.07, lz, 0.13, 0.08, 0.08, kGold, angle)
    return
  }

  // Chassis, rear counterweight, overhead guard.
  f.box(px(-0.01, 0), 0.062, pz(-0.01, 0), 0.11, 0.042, 0.076, kGold, angle)
  f.box(px(-0.052, 0), 0.074, pz(-0.052, 0), 0.036, 0.052, 0.074, kDarkSteel, angle)
  f.box(px(0, 0), 0.118, pz(0, 0), 0.075, 0.012, 0.068, kDarkSteel, angle)

  // Wheels, mast, forks, and optional wooden pallet crate.
  if f.lod == 0 {
    let wheelQ = quatFromEulerYXZ(Float.pi * 0.5, angle, 0)
    for wx: Float in [-0.04, 0.032] {
      for wz: Float in [-0.038, 0.038] {
        f.add("cylinder", px(wx, wz), 0.042, pz(wx, wz), 0.026, 0.016, 0.026, 0x1b2128, 0, wheelQ)
      }
    }
    for ox: Float in [-0.028, 0.028] {
      for oz: Float in [-0.026, 0.026] {
        f.box(px(ox, oz), 0.095, pz(ox, oz), 0.008, 0.045, 0.008, kDarkSteel, angle)
      }
    }
  }
  f.box(px(0.055, 0), 0.105, pz(0.055, 0), 0.014, 0.13, 0.052, kDarkSteel, angle)
  f.box(px(0.088, 0), 0.048, pz(0.088, 0), 0.056, 0.008, 0.044, 0x9aa4ad, angle)
  if hasCrate {
    f.add("wood", px(0.092, 0), 0.058, pz(0.092, 0), 0.058, 0.012, 0.058, kCedar, angle)
    f.box(px(0.092, 0), 0.084, pz(0.092, 0), 0.046, 0.04, 0.046, 0xd88848, angle)
  }
}

private func drawGantryCrane(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ shoreZ: Float,
  _ height: Float,
  _ boomOut: Float,
  _ boomBack: Float,
  _ accentCol: UInt32
) {
  let railZ0 = shoreZ - 0.52
  let railZ1 = shoreZ - 0.14
  let midZ = (railZ0 + railZ1) * 0.5
  let spanX: Float = 0.22
  let boomZ = (shoreZ + boomOut + (shoreZ - boomBack)) * 0.5
  let boomLen = boomOut + boomBack

  if f.lod == 2 {
    for dx: Float in [-0.1, 0.1] {
      f.box(lx + dx, height * 0.5, midZ, 0.04, height, 0.36, accentCol)
    }
    f.box(lx, height * 0.72, boomZ, 0.26, 0.05, boomLen, accentCol)
    return
  }

  // Portal legs and sill beams.
  for dx: Float in [-spanX * 0.5, spanX * 0.5] {
    f.box(lx + dx, 0.068, midZ, 0.038, 0.04, 0.44, kDarkSteel)
    f.rod(lx + dx, 0.08, railZ0, lx + dx, height, midZ - 0.11, 0.03, accentCol)
    f.rod(lx + dx, 0.08, railZ1, lx + dx, height, midZ + 0.11, 0.03, accentCol)
    if f.lod == 0 {
      f.rod(lx + dx, 0.08, railZ0, lx + dx, height * 0.65, railZ1, 0.014, kWhite)
      f.rod(lx + dx, 0.08, railZ1, lx + dx, height * 0.65, railZ0, 0.014, kWhite)
    }
  }

  // Crossbeams, machinery house, and cantilevered waterside boom.
  let beamY = height * 0.72
  f.box(lx, height, midZ, spanX + 0.04, 0.036, 0.25, accentCol)
  f.box(lx, height + 0.04, midZ - 0.06, 0.16, 0.07, 0.16, kWhite)
  for dx: Float in [-0.075, 0.075] {
    f.box(lx + dx, beamY, boomZ, 0.026, 0.038, boomLen, accentCol)
  }
  f.box(lx, beamY + 0.022, midZ, spanX + 0.03, 0.024, 0.26, kWhite)

  // Apex stay rods, hoist trolley, and suspended container.
  f.rod(
    lx - 0.075,
    height,
    midZ,
    lx - 0.075,
    beamY + 0.02,
    shoreZ + boomOut - 0.06,
    0.013,
    kDarkSteel
  )
  f.rod(
    lx + 0.075,
    height,
    midZ,
    lx + 0.075,
    beamY + 0.02,
    shoreZ + boomOut - 0.06,
    0.013,
    kDarkSteel
  )
  f.rod(
    lx - 0.075,
    height,
    midZ,
    lx - 0.075,
    beamY + 0.02,
    shoreZ - boomBack + 0.06,
    0.013,
    kDarkSteel
  )
  f.rod(
    lx + 0.075,
    height,
    midZ,
    lx + 0.075,
    beamY + 0.02,
    shoreZ - boomBack + 0.06,
    0.013,
    kDarkSteel
  )

  let trolleyZ = shoreZ + boomOut * 0.48
  f.box(lx, beamY - 0.025, trolleyZ, 0.14, 0.032, 0.1, kWhite)
  f.add("glass", lx, beamY - 0.06, trolleyZ + 0.03, 0.065, 0.042, 0.055, kGlass)
  if f.lod == 0 {
    f.rod(lx - 0.05, beamY - 0.03, trolleyZ, lx - 0.05, 0.36, trolleyZ, 0.008, kDarkSteel)
    f.rod(lx + 0.05, beamY - 0.03, trolleyZ, lx + 0.05, 0.36, trolleyZ, 0.008, kDarkSteel)
    f.box(lx, 0.355, trolleyZ, 0.13, 0.018, 0.07, kGold)
    drawContainer(f, lx, 0.305, trolleyZ, 0.22, 0.085, 0.1, 0x2692b8)
    f.add("lamp", lx, height + 0.095, midZ, 0.028, 0.028, 0.028, kRed)
  }
}

private func drawFreighter(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ length: Float,
  _ beam: Float
) {
  let hullLen = length * 0.8
  let bowLen = length * 0.22
  let bowX = lx + hullLen * 0.5 + bowLen * 0.5
  let bowQ = quatFromEulerXYZ(0, 0, -Float.pi * 0.5)

  // Lower red-oxide hull, navy freeboard, and sharp vertical-stem bow.
  f.box(lx, -0.18, lz, hullLen, 0.065, beam, 0xbd3e2f)
  f.box(lx, -0.115, lz, hullLen, 0.085, beam, 0x223b54)
  f.add("gable", bowX, -0.18, lz, 0.065, bowLen, beam, 0xbd3e2f, 0, bowQ)
  f.add("gable", bowX, -0.115, lz, 0.085, bowLen, beam, 0x223b54, 0, bowQ)
  f.box(lx, -0.068, lz, hullLen - 0.03, 0.016, beam * 0.94, 0x5c6672)

  // Aft superstructure, bridge wings, and funnel.
  let aftX = lx - hullLen * 0.38
  f.box(aftX, 0.01, lz, 0.22, 0.15, beam * 0.84, kWhite)
  f.box(aftX + 0.02, 0.11, lz, 0.16, 0.065, beam * 0.96, kWhite)
  f.add(f.lod == 0 ? "light" : "glass", aftX + 0.03, 0.112, lz, 0.15, 0.032, beam * 0.82, kGlow)
  f.add("cylinder", aftX - 0.07, 0.13, lz, 0.06, 0.1, 0.07, kRed)
  if f.lod < 2 {
    f.add("cylinder", aftX - 0.07, 0.185, lz, 0.062, 0.024, 0.072, kDarkSteel)
    f.rod(aftX + 0.02, 0.145, lz, aftX + 0.02, 0.26, lz, 0.012, kWhite)
    if f.lod == 0 {
      f.box(aftX + 0.02, 0.22, lz, 0.012, 0.012, 0.09, kWhite)
      f.add("lamp", aftX + 0.02, 0.275, lz, 0.024, 0.024, 0.024, kWhite)
      f.box(lx + hullLen * 0.48, -0.055, lz, 0.08, 0.03, beam * 0.72, kWhite)
    }
  }

  // Deck cargo containers.
  let bays = length > 1.7 ? 4 : 3
  let startX = aftX + 0.26
  let cw: Float = 0.24
  for bay in 0..<bays {
    for dz: Float in [-beam * 0.22, beam * 0.22] {
      let tiers = f.lod == 2 ? 1 : 1 + ((bay + (dz > 0 ? 1 : 0)) % 2)
      for t in 0..<tiers {
        let col = kContainers[(bay * 2 + t + (dz > 0 ? 3 : 0)) % kContainers.count]
        f.box(
          startX + Float(bay) * (cw + 0.025),
          -0.022 + Float(t) * 0.068,
          lz + dz,
          cw,
          0.064,
          beam * 0.38,
          col
        )
      }
    }
  }
}

// MARK: Seaport

private func seaport(_ f: LandmarkFrame) {
  let size = f.size
  let sizeF = f.sizeF
  let half = f.half
  let lod = f.lod

  // Concrete quay deck and seawall skirt descending below water on all 4 sides.
  f.add("paving", 0, 0.025, 0, sizeF - 0.04, 0.05, sizeF - 0.04, 0xb2b8be)
  f.box(0, -0.14, 0, sizeF - 0.06, 0.28, sizeF - 0.06, 0x7e8790)
  f.add("asphalt", 0, 0.052, -half + 0.18, sizeF - 0.08, 0.008, 0.26, kAsphalt)

  // Quay rail and edge safety striping.
  if lod < 2 {
    f.box(0, 0.053, half - 0.14, sizeF - 0.1, 0.008, 0.024, kDarkSteel)
    f.box(0, 0.053, half - 0.52, sizeF - 0.1, 0.008, 0.024, kDarkSteel)
    f.box(0, 0.053, half - 0.04, sizeF - 0.08, 0.008, 0.036, kGold)
  }

  // Piers jutting slightly over water edge and moored container freighter(s).
  let pierXs: [Float]
  if size >= 6 {
    pierXs = [-half + 0.28, 0, half - 0.28]
  } else if size >= 3 {
    pierXs = [-half + 0.24, half - 0.24]
  } else {
    pierXs = [-half + 0.22]
  }
  for px in pierXs {
    f.add("wood", px, 0.005, half + 0.28, 0.26, 0.036, 0.62, kCedar)
    if lod < 2 {
      for dz: Float in [half + 0.18, half + 0.52] {
        for dx: Float in [-0.09, 0.09] {
          f.add("cylinder", px + dx, -0.16, dz, 0.036, 0.34, 0.036, 0x674329)
        }
      }
      if lod == 0 {
        f.add("lamp", px, 0.075, half + 0.56, 0.034, 0.034, 0.034, kGlow)
      }
    }
  }
  if size >= 6 {
    drawFreighter(f, -1.35, half + 0.42, 2.35, 0.52)
    drawFreighter(f, 1.38, half + 0.4, 2.15, 0.48)
  } else if size >= 4 {
    drawFreighter(f, 0.0, half + 0.4, 2.95, 0.5)
  } else {
    drawFreighter(
      f,
      size == 3 ? 0.04 : 0.14,
      half + 0.36,
      size == 3 ? 2.02 : 1.36,
      size == 3 ? 0.44 : 0.38
    )
  }

  // Ship-to-shore container gantry cranes.
  if size >= 6 {
    let cranes: [(Float, UInt32)] = [
      (-1.95, kRed),
      (-0.78, 0xdf6428),
      (0.78, kRed),
      (1.95, 0x2a7fb8),
    ]
    for (cx, col) in cranes {
      drawGantryCrane(f, cx, half, 1.18, 0.6, 0.82, col)
    }
  } else if size >= 4 {
    drawGantryCrane(f, -1.05, half, 1.1, 0.56, 0.76, kRed)
    drawGantryCrane(f, 0.0, half, 1.1, 0.56, 0.76, 0xdf6428)
    drawGantryCrane(f, 1.05, half, 1.1, 0.56, 0.76, kRed)
  } else if size == 3 {
    drawGantryCrane(f, -0.44, half, 1.02, 0.54, 0.72, kRed)
    drawGantryCrane(f, 0.56, half, 1.02, 0.54, 0.72, 0xdf6428)
  } else {
    drawGantryCrane(f, 0.16, half, 0.9, 0.5, 0.68, kRed)
  }

  // Port warehouses along the inland road.
  let whZ = -half + 0.58
  if size >= 6 {
    for wx: Float in [-1.85, -0.25, 1.2] {
      f.add("siding", wx, 0.2, whZ, 1.32, 0.3, 0.58, 0x5c7182)
      f.add("ironGable", wx, 0.41, whZ, 1.38, 0.13, 0.62, 0xd4dce2)
    }
  } else if size >= 4 {
    for wx: Float in [-1.05, 0.35] {
      f.add("siding", wx, 0.18, whZ, 1.2, 0.28, 0.52, 0x5c7182)
      f.add("ironGable", wx, 0.38, whZ, 1.26, 0.12, 0.56, 0xd4dce2)
    }
  } else {
    let whX: Float = size == 3 ? -0.78 : -0.46
    f.add("siding", whX, 0.16, -half + 0.52, size == 3 ? 1.12 : 0.84, 0.24, 0.42, 0x5c7182)
    f.add("ironGable", whX, 0.325, -half + 0.52, size == 3 ? 1.16 : 0.88, 0.11, 0.46, 0xd4dce2)
  }

  // Harbor control office / tower.
  let ctlX: Float = half - (size >= 4 ? 0.52 : 0.38)
  let ctlZ = -half + 0.48
  let ctlH: Float = size >= 4 ? 0.44 : 0.28
  f.add("house", ctlX, 0.03 + ctlH * 0.5, ctlZ, 0.36, ctlH, 0.32, kWhite)
  f.add("glass", ctlX, 0.03 + ctlH + 0.055, ctlZ, 0.42, 0.11, 0.36, kGlass)
  f.box(ctlX, 0.03 + ctlH + 0.12, ctlZ, 0.44, 0.03, 0.38, kSlate)
  if lod == 0 {
    f.rod(ctlX, 0.03 + ctlH + 0.14, ctlZ, ctlX, 0.03 + ctlH + 0.32, ctlZ, 0.014, kDarkSteel)
    f.add("lamp", ctlX, 0.03 + ctlH + 0.34, ctlZ, 0.028, 0.028, 0.028, kRed)
  }

  // Container stacks in the inland yard.
  if size >= 6 {
    var seed = 17
    for cz: Float in [-1.25, -0.25, 0.75, 1.55] {
      for cx: Float in [-1.85, -0.62, 0.62, 1.85] {
        seed += 13
        drawContainerStack(f, cx, cz, 3, 2, cz < 0 ? 3 : 2, seed)
      }
    }
  } else if size >= 4 {
    drawContainerStack(f, -1.05, -0.42, 3, 2, 3, 19)
    drawContainerStack(f, 0.15, -0.42, 3, 2, 3, 31)
    drawContainerStack(f, 1.15, -0.42, 2, 2, 2, 43)
    drawContainerStack(f, -1.05, 0.48, 3, 2, 2, 53)
    drawContainerStack(f, 0.15, 0.48, 3, 2, 3, 67)
    drawContainerStack(f, 1.15, 0.48, 2, 2, 2, 79)
  } else if size == 3 {
    drawContainerStack(f, 0.38, -0.42, 3, 3, 3, 19)
    drawContainerStack(f, -0.68, 0.14, 3, 2, 2, 37)
    drawContainerStack(f, 0.52, 0.18, 2, 2, 2, 53)
  } else {
    drawContainerStack(f, 0.28, -0.18, 2, 2, 2, 19)
    drawContainerStack(f, -0.48, 0.04, 2, 1, 2, 41)
  }

  if lod == 0 {
    for bx in stride(from: -half + 0.42, through: half - 0.18 + 1e-4, by: 0.55) {
      f.add("cylinder", bx, 0.075, half - 0.05, 0.028, 0.05, 0.028, kGold)
    }
    drawForklift(f, -0.05, -0.35, 0.4, true)
    if size >= 3 {
      drawForklift(f, 0.96, 0.12, -1.2, false)
    }
    if size >= 6 {
      drawForklift(f, -1.25, 0.22, 0.8, true)
    }
  }
}

// MARK: Airport

private func drawJet(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ angle: Float,
  _ tailColor: UInt32,
  _ bodyLen: Float = 0.72
) {
  let c = cos(angle)
  let s = sin(angle)
  func px(_ dx: Float, _ dz: Float) -> Float { lx + dx * c + dz * s }
  func pz(_ dx: Float, _ dz: Float) -> Float { lz - dx * s + dz * c }

  let y: Float = 0.115
  let fuseQ = quatFromEulerYXZ(0, angle, -Float.pi * 0.5)

  // Fuselage and nose cone.
  f.add("cylinder", lx, y, lz, 0.095, bodyLen, 0.095, kWhite, 0, fuseQ)
  f.add(
    "cone",
    px(bodyLen * 0.5 + 0.075, 0),
    y - 0.008,
    pz(bodyLen * 0.5 + 0.075, 0),
    0.092,
    0.16,
    0.092,
    kWhite,
    0,
    fuseQ
  )

  // Swept wings and underwing engines.
  for side: Float in [-1, 1] {
    let wa = angle - side * 0.34
    let wx = px(-0.02, side * 0.19)
    let wz = pz(-0.02, side * 0.19)
    f.box(wx, y - 0.015, wz, 0.14, 0.016, 0.34, 0xe7ecf0, wa)
    if f.lod < 2 {
      f.add(
        "cylinder",
        px(0.02, side * 0.14),
        y - 0.036,
        pz(0.02, side * 0.14),
        0.038,
        0.1,
        0.038,
        0xcad3dc,
        0,
        fuseQ
      )
      // Wingtip winglets.
      if f.lod == 0 {
        f.box(
          px(-0.08, side * 0.34),
          y + 0.008,
          pz(-0.08, side * 0.34),
          0.035,
          0.035,
          0.012,
          tailColor,
          wa
        )
      }
    }
    // Horizontal tailplane.
    f.box(
      px(-bodyLen * 0.44, side * 0.075),
      y + 0.015,
      pz(-bodyLen * 0.44, side * 0.075),
      0.065,
      0.012,
      0.12,
      kWhite,
      angle - side * 0.28
    )
  }

  // Vertical tail fin.
  f.add(
    "wedge",
    px(-bodyLen * 0.42, 0),
    y + 0.105,
    pz(-bodyLen * 0.42, 0),
    0.018,
    0.14,
    0.12,
    tailColor,
    angle - Float.pi * 0.5
  )

  if f.lod == 0 {
    // Cockpit windshield and landing gear struts.
    f.add(
      "glass",
      px(bodyLen * 0.45, 0),
      y + 0.02,
      pz(bodyLen * 0.45, 0),
      0.045,
      0.026,
      0.068,
      0x1b374d,
      angle
    )
    f.box(
      px(bodyLen * 0.32, 0),
      0.055,
      pz(bodyLen * 0.32, 0),
      0.016,
      0.05,
      0.016,
      kDarkSteel,
      angle
    )
    f.box(px(-0.02, -0.09), 0.055, pz(-0.02, -0.09), 0.016, 0.05, 0.016, kDarkSteel, angle)
    f.box(px(-0.02, 0.09), 0.055, pz(-0.02, 0.09), 0.016, 0.05, 0.016, kDarkSteel, angle)
  }
}

private func internationalAirport(_ f: LandmarkFrame) {
  let size = f.size
  let sizeF = f.sizeF
  let lod = f.lod
  let h = f.half

  f.add("lawn", 0, 0.009, 0, sizeF - 0.02, 0.018, sizeF - 0.02, kTurf)
  f.add("paving", 0, 0.025, -h * 0.37, sizeF - 0.28, h * 0.005, h * 1.07, kPaver)
  let runway = h - 0.82

  func strip(_ z: Float) {
    f.add("asphalt", 0, 0.03, z, sizeF - 0.26, 0.022, 0.84, kAsphalt)
    for side: Float in [-1, 1] {
      f.box(0, 0.045, z + side * 0.374, sizeF - 0.36, 0.008, 0.018, kWhite)
      if lod == 0 {
        for x in stride(from: -h + 0.23, to: h - 0.2, by: 0.32) {
          f.add("lamp", x, 0.06, z + side * 0.43, 0.042, 0.033, 0.042, 0x94ebff)
        }
      }
      for k in -3...3 {
        f.box(side * (h - 0.34), 0.046, z + 0.09 * Float(k), 0.24, 0.009, 0.044, kWhite)
      }
      for offset: Float in [-0.2, 0.2] {
        f.box(side * (h - 1.03), 0.046, z + offset, 0.31, 0.009, 0.085, kWhite)
      }
    }
    for x in stride(from: -h + 0.78, to: h - 0.62, by: 0.48) {
      f.box(x, 0.046, z, 0.236, 0.01, 0.034, kWhite)
    }
  }

  strip(runway)
  let taxi = runway - 1.08
  f.add("asphalt", 0, 0.036, taxi, sizeF - 0.55, 0.015, 0.33, kSlate)
  f.box(0, 0.046, taxi, sizeF - 0.68, 0.006, 0.022, kGold)
  for x: Float in [-h + 0.47, 0, h - 0.47] {
    f.add("asphalt", x, 0.035, taxi + 0.37, 0.35, 0.012, 0.88, kSlate)
    f.box(x, 0.046, taxi + 0.33, 0.021, 0.008, 0.68, kGold)
  }

  let front = -h + 0.67
  f.add("glass", -0.52, 0.27, front, sizeF - 2.05, 0.47, 0.83, kGlass)
  f.add("siding", -0.52, 0.53, front, sizeF - 1.82, 0.091, 1.04, kWhite)
  f.box(-0.52, 0.31, front + 0.448, sizeF - 1.96, 0.04, 0.088, kTeal)

  let gates = size - 2
  for k in stride(from: 0, to: gates, by: 1) {
    let x = -h + 0.98 + Float(k)
    f.box(x, 0.595, front, 0.68, 0.09, 0.73, kTrim)
    f.add("glass", x, 0.18, front + 0.63, 0.14, 0.16, 0.55, kGlass)
    f.box(x, 0.27, front + 0.63, 0.17, 0.03, 0.56, kWhite)
    if k % 3 != 1 || size >= 8 {
      drawJet(f, x, front + 1.52, Float.pi * 0.5, kContainers[k % kContainers.count], 0.84)
    }
    if lod < 2 {
      f.box(x, 0.05, front + 2.18, 0.02, 0.009, 0.55, kGold)
      f.add("light", x, 0.31, front + 0.461, 0.64, 0.041, 0.02, kGlow)
      f.box(x + 0.32, 0.08, front + 0.95, 0.125, 0.09, 0.245, 0xffad33)
    }
  }

  if size >= 8 {
    f.add("asphalt", -0.3, 0.04, 0.23, sizeF - 1.3, 0.018, 0.36, kSlate)
    f.box(-0.3, 0.054, 0.23, sizeF - 1.4, 0.014, 0.023, kGold)
    drawJet(f, 1.32, 0.23, Float.pi, 0x735bc0, 1.07)
  }
  if size >= 10 {
    // Second parallel runway and extra widebody jet for 10x10 international hubs.
    strip(runway - 2.35)
    drawJet(f, h * 0.24, runway - 2.35, Float.pi, 0x1e78c8, 1.38)
    drawJet(f, -2.15, 0.23, 0, 0x1f9d78, 1.12)
  }
  drawJet(f, -h * 0.36, runway, 0, kRed, 1.33)
  drawJet(f, h * 0.42, taxi, Float.pi, kTeal, 0.92)

  let tx = h - 0.94
  f.add("cylinder", tx, 0.76, front, 0.34, 1.46, 0.34, kCream)
  f.add("cylinder", tx, 1.42, front, 0.63, 0.12, 0.63, kSlate)
  f.add("roundGlass", tx, 1.64, front, 0.61, 0.32, 0.61, kGlass)
  f.add("cylinder", tx, 1.83, front, 0.76, 0.08, 0.76, kWhite)
  f.rod(tx, 1.87, front, tx, 2.23, front, 0.024, kDarkSteel)
  f.add("lamp", tx, 2.24, front, 0.054, 0.054, 0.054, kRed)

  for side: Float in [-1, 1] {
    let x = tx + 0.32 * side
    f.add("siding", x, 0.194, front + 1.25, 0.6, 0.31, 1.08, kTrim)
    f.add("dome", x, 0.443, front + 1.25, 0.6, 0.2, 1.1, kSlate)
    f.box(x, 0.19, front + 1.791, 0.48, 0.27, 0.04, kDarkSteel)
  }
  if lod == 0 {
    for x in stride(from: -h + 0.21, to: h - 0.1, by: 0.35) {
      f.tree(x, -h + 0.14, 0.23, 120)
    }
  }
}

private func airport(_ f: LandmarkFrame) {
  if f.size >= 6 {
    internationalAirport(f)
    return
  }
  let lod = f.lod

  // Turf airfield, paved terminal apron, and full-width runway.
  f.add("lawn", 0, 0.012, 0, 2.94, 0.024, 2.94, kTurf)
  f.add("paving", -0.32, 0.028, -0.38, 1.56, 0.022, 1.16, 0x9aa2ab)
  f.add("asphalt", 0, 0.032, 0.78, 2.92, 0.022, 0.74, kAsphalt)

  // Taxiway connectors and yellow centerlines.
  for tx: Float in [-0.95, 0.25] {
    f.add("asphalt", tx, 0.03, 0.3, 0.22, 0.02, 0.36, kAsphalt)
    if lod < 2 {
      f.box(tx, 0.043, 0.25, 0.016, 0.005, 0.42, kGold)
    }
  }
  if lod < 2 {
    f.box(-0.35, 0.042, 0.04, 1.22, 0.005, 0.016, kGold)
  }

  // Runway markings: edge stripes, threshold piano keys, aiming bars, and dashed centerline.
  for rz: Float in [0.46, 1.1] {
    f.box(0, 0.045, rz, 2.86, 0.005, 0.022, kWhite)
  }
  for endX: Float in [-1.32, 1.32] {
    let step: Float = lod == 2 ? 0.16 : 0.09
    for kz in stride(from: Float(0.54), through: Float(1.02) + 1e-4, by: step) {
      f.box(endX, 0.045, kz, 0.16, 0.005, 0.04, kWhite)
    }
    if lod < 2 {
      for side: Float in [-0.14, 0.14] {
        f.box(endX * 0.68, 0.045, 0.78 + side, 0.18, 0.005, 0.045, kWhite)
      }
    }
  }
  for cx in stride(from: Float(-1.04), through: Float(1.04) + 1e-4, by: 0.26) {
    f.box(cx, 0.045, 0.78, 0.13, 0.005, 0.024, kWhite)
  }

  // Modern sweeping terminal building, glass concourse, and 2 jetbridges.
  f.box(-0.38, 0.12, -1.08, 1.46, 0.18, 0.46, kCream)
  f.add("glass", -0.38, 0.14, -0.86, 1.38, 0.14, 0.06, kGlass)
  f.box(-0.38, 0.23, -1.04, 1.56, 0.042, 0.56, 0xf2f6f8)
  f.add("wedge", -0.38, 0.28, -1.04, 1.48, 0.075, 0.48, 0xd8e2e8, Float.pi)
  if lod == 0 {
    f.add("light", -0.38, 0.18, -0.825, 1.24, 0.024, 0.014, kGlow)
    f.box(-0.38, 0.13, -1.34, 0.94, 0.024, 0.12, kTeal)
  }
  for jx: Float in [-0.74, -0.02] {
    f.box(jx, 0.125, -0.7, 0.075, 0.065, 0.26, kTrim)
    if lod < 2 {
      f.box(jx, 0.06, -0.6, 0.032, 0.08, 0.032, kDarkSteel)
    }
  }

  // Air Traffic Control (ATC) Tower.
  let tx: Float = 0.94
  let tz: Float = -1.02
  f.box(tx, 0.08, tz, 0.34, 0.12, 0.34, kCream)
  f.add("cylinder", tx, 0.54, tz, 0.17, 0.86, 0.17, 0xede6d6)
  f.add("cylinder", tx, 0.99, tz, 0.28, 0.06, 0.28, kTrim)
  f.add("glass", tx, 1.09, tz, 0.3, 0.14, 0.3, kGlass)
  f.add("cylinder", tx, 1.175, tz, 0.35, 0.035, 0.35, kWhite)
  if lod < 2 {
    f.add("light", tx, 1.09, tz, 0.24, 0.07, 0.24, kGlow)
    f.rod(tx, 1.19, tz, tx, 1.4, tz, 0.016, kDarkSteel)
    if lod == 0 {
      for i in 0..<4 {
        let a = Float(i) * Float.pi * 0.5
        f.box(tx + cos(a) * 0.09, 0.54, tz + sin(a) * 0.09, 0.025, 0.84, 0.025, kWhite)
      }
      f.box(tx + 0.07, 1.24, tz, 0.09, 0.032, 0.022, kWhite)
      f.add("lamp", tx, 1.42, tz, 0.03, 0.03, 0.03, kRed)
    }
  }

  // Arched maintenance hangar and aviation fuel tanks.
  f.add("siding", 1.04, 0.14, -0.26, 0.58, 0.22, 0.5, 0xd4dce2)
  f.add("dome", 1.04, 0.31, -0.26, 0.56, 0.13, 0.48, kSlate)
  if lod < 2 {
    f.box(0.75, 0.11, -0.26, 0.02, 0.16, 0.36, kDarkSteel)
    for fz: Float in [-0.66, -0.82] {
      f.add("cylinder", 1.24, 0.09, fz, 0.13, 0.12, 0.13, kWhite)
    }
  }

  // Two commercial jets: one docked at gate, one lined up on runway.
  drawJet(f, -0.68, -0.34, 0.32, kRed, 0.66)
  drawJet(f, -0.78, 0.78, 0, kTeal, 0.76)

  if lod == 0 {
    for lx in stride(from: Float(-1.2), through: Float(1.2) + 1e-4, by: 0.4) {
      f.add("lamp", lx, 0.052, 0.44, 0.024, 0.024, 0.024, 0xa8f2ff)
      f.add("lamp", lx, 0.052, 1.12, 0.024, 0.024, 0.024, 0xa8f2ff)
    }
    f.tree(-1.2, -1.22, 0.4, 71)
    f.tree(0.52, -1.22, 0.38, 73)
  }
}

// MARK: Shipping Yard

private func drawWarehouseRow(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ doors: Int,
  _ roofCol: UInt32
) {
  f.add("siding", lx, h * 0.5 + 0.03, lz, w, h, d, 0x6f8191)
  f.box(lx, h + 0.04, lz, w + 0.04, 0.024, d + 0.04, kTrim)
  if f.lod < 2 {
    let monitors = max(2, Int(floor(w / 0.45)))
    let monitorsF = Float(monitors)
    for m in 0..<monitors {
      let mx = lx + (Float(m) - Float(monitors - 1) * 0.5) * (w / monitorsF) * 0.85
      f.add(
        "sawtooth",
        mx,
        h + 0.085,
        lz,
        d * 0.78,
        0.07,
        (w / monitorsF) * 0.65,
        roofCol,
        Float.pi * 0.5
      )
    }
  }
  let frontZ = lz + d * 0.5 + 0.008
  let span = w * 0.86
  let doorsF = Float(doors)
  for i in stride(from: 0, to: doors, by: 1) {
    let dx = lx + (Float(i) - Float(doors - 1) * 0.5) * (span / doorsF)
    let dw = min(Float(0.22), (span / doorsF) * 0.68)
    let dh = min(Float(0.18), h * 0.66)
    f.box(dx, dh * 0.5 + 0.035, frontZ, dw + 0.025, dh + 0.02, 0.018, kDarkSteel)
    f.box(dx, dh * 0.5 + 0.035, frontZ + 0.006, dw, dh, 0.016, 0xd8dfe6)
    if f.lod == 0 {
      f.box(dx, dh + 0.06, frontZ + 0.03, dw + 0.04, 0.016, 0.06, kTeal)
      f.add("light", dx, dh + 0.048, frontZ + 0.02, dw * 0.5, 0.016, 0.016, kGlow)
    }
  }
}

private func shippingYard(_ f: LandmarkFrame) {
  let size = f.size
  let sizeF = f.sizeF
  let half = f.half
  let lod = f.lod

  f.add("paving", 0, 0.018, 0, sizeF - 0.04, 0.036, sizeF - 0.04, 0xa8aeb3)

  // Forklift circulation aisle and warehouse along back edge.
  let whW: Float = size == 1 ? 0.86 : (size == 2 ? 1.78 : 2.72)
  let whD: Float = size == 1 ? 0.34 : (size == 2 ? 0.54 : 0.68)
  let whH: Float = size == 1 ? 0.24 : (size == 2 ? 0.32 : 0.38)
  let whZ = -half + whD * 0.5 + 0.06
  let doors = size == 1 ? 3 : (size == 2 ? 5 : 7)

  f.add("asphalt", 0, 0.038, whZ + whD * 0.5 + 0.17, sizeF - 0.1, 0.008, 0.28, kAsphalt)
  drawWarehouseRow(f, 0, whZ, whW, whH, whD, doors, 0xb8ccd6)

  // Colorful container stacks and forklifts.
  if size == 1 {
    drawContainerStack(f, -0.04, 0.26, 2, 2, 2, 11, 0.28, 0.09, 0.13)
    drawForklift(f, 0.26, 0.02, -2.5, true)
  } else if size == 2 {
    drawContainerStack(f, -0.44, 0.48, 2, 2, 3, 21, 0.28, 0.095, 0.13)
    drawContainerStack(f, 0.44, 0.48, 2, 2, 2, 33, 0.28, 0.095, 0.13)
    drawForklift(f, -0.15, -0.04, 0.25, true)
    drawForklift(f, 0.56, 0.02, -2.1, false)
    if lod < 2 {
      f.box(-0.56, 0.11, -0.02, 0.14, 0.12, 0.28, kWhite)
      f.box(-0.56, 0.045, -0.02, 0.13, 0.03, 0.26, kDarkSteel)
    }
  } else {
    drawContainerStack(f, -0.82, 0.42, 3, 2, 3, 29, 0.28, 0.1, 0.13)
    drawContainerStack(f, 0.18, 0.42, 3, 2, 3, 47, 0.28, 0.1, 0.13)
    drawContainerStack(f, 0.98, 0.48, 2, 3, 2, 61, 0.26, 0.1, 0.13)
    drawForklift(f, -0.46, -0.22, 0.15, true)
    drawForklift(f, 0.56, -0.24, -1.65, true)
    drawForklift(f, -0.12, 0.94, 0.9, false)

    // Yard rubber-tired gantry crane straddling the main stack.
    let gx: Float = -0.78
    let gz: Float = 0.42
    for dx: Float in [-0.46, 0.46] {
      f.rod(gx + dx, 0.04, gz - 0.24, gx + dx, 0.56, gz - 0.24, 0.028, kGold)
      f.rod(gx + dx, 0.04, gz + 0.24, gx + dx, 0.56, gz + 0.24, 0.028, kGold)
    }
    f.box(gx, 0.56, gz - 0.24, 0.98, 0.036, 0.036, kGold)
    f.box(gx, 0.56, gz + 0.24, 0.98, 0.036, 0.036, kGold)
    f.box(gx + 0.12, 0.58, gz, 0.12, 0.04, 0.52, kDarkSteel)

    if lod < 2 {
      for tx: Float in [-0.88, 0.24] {
        f.box(tx, 0.115, -0.4, 0.14, 0.12, 0.3, kWhite)
        f.box(tx, 0.115, -0.19, 0.13, 0.09, 0.1, kRed)
      }
    }
  }

  if lod == 0 {
    for fx: Float in [-half + 0.08, half - 0.08] {
      f.add("cylinder", fx, 0.24, half - 0.08, 0.022, 0.42, 0.022, kDarkSteel)
      f.add("lamp", fx, 0.46, half - 0.08, 0.042, 0.042, 0.042, kGlow)
    }
    if size >= 2 {
      f.box(half - 0.18, 0.09, half - 0.14, 0.18, 0.12, 0.14, kWhite)
      f.add("glass", half - 0.18, 0.1, half - 0.07, 0.14, 0.06, 0.02, kGlass)
    }
  }
}

// MARK: Public Beach

private func drawParasol(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ color: UInt32,
  _ seed: Float
) {
  if f.lod == 2 {
    f.add("cone", lx, 0.18, lz, 0.26, 0.12, 0.26, color)
    return
  }
  f.add("cylinder", lx, 0.12, lz, 0.015, 0.22, 0.015, kWhite)
  f.add("cone", lx, 0.24, lz, 0.28, 0.09, 0.28, f.lod == 0 ? kWhite : color)
  if f.lod == 0 {
    let slope = atan2(Float(0.09), Float(0.14))
    for k in 0..<4 {
      let a = Float(k) * Float.pi * 0.5 + seed
      let rot = quatFromEulerYXZ(slope, a, 0)
      f.box(
        lx + sin(a) * 0.068,
        0.242,
        lz + cos(a) * 0.068,
        0.052,
        0.01,
        0.14,
        color,
        0,
        rot
      )
    }
  }
}

private func drawTowel(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ color: UInt32,
  _ angle: Float
) {
  f.box(lx, 0.046, lz, 0.095, 0.01, 0.18, color, angle)
  if f.lod == 0 {
    f.box(
      lx + sin(angle) * 0.065,
      0.055,
      lz + cos(angle) * 0.065,
      0.075,
      0.016,
      0.032,
      kWhite,
      angle
    )
  }
}

private func drawLifeguardStand(_ f: LandmarkFrame, _ lx: Float, _ lz: Float) {
  let s: Float = f.size == 1 ? 0.85 : 1.08
  if f.lod == 2 {
    f.box(lx, 0.16 * s, lz, 0.22 * s, 0.22 * s, 0.22 * s, kWhite)
    f.add("wedge", lx, 0.31 * s, lz, 0.26 * s, 0.08 * s, 0.26 * s, kRed)
    return
  }
  let deckY = 0.21 * s
  // Splayed wooden stilts.
  for dx: Float in [-1, 1] {
    for dz: Float in [-1, 1] {
      f.rod(
        lx + dx * 0.11 * s,
        0.03,
        lz + dz * 0.11 * s,
        lx + dx * 0.085 * s,
        deckY,
        lz + dz * 0.085 * s,
        0.02,
        kWhite
      )
    }
  }
  // Elevated deck, booth walls, sloped coral-red lifeguard roof, and back ladder.
  f.box(lx, deckY, lz, 0.24 * s, 0.025, 0.24 * s, kCedar)
  f.box(lx, deckY + 0.075 * s, lz - 0.03 * s, 0.19 * s, 0.13 * s, 0.15 * s, kWhite)
  f.add("wedge", lx, deckY + 0.175 * s, lz, 0.25 * s, 0.075 * s, 0.25 * s, kRed)
  if f.lod == 0 {
    f.box(lx, deckY + 0.055 * s, lz + 0.105 * s, 0.23 * s, 0.016, 0.016, kWhite)
    f.box(lx + 0.11 * s, deckY + 0.07 * s, lz + 0.05 * s, 0.018, 0.05, 0.05, kRed)
    f.rod(lx - 0.04 * s, 0.03, lz - 0.15 * s, lx - 0.04 * s, deckY, lz - 0.11 * s, 0.014, kCedar)
    f.rod(lx + 0.04 * s, 0.03, lz - 0.15 * s, lx + 0.04 * s, deckY, lz - 0.11 * s, 0.014, kCedar)
    f.add("lamp", lx, deckY + 0.23 * s, lz - 0.08 * s, 0.024, 0.024, 0.024, kGlow)
  }
}

private func publicBeach(_ f: LandmarkFrame, _ terrain: LandmarkTerrain) {
  let size = f.size
  let sizeF = f.sizeF
  let half = f.half
  let lod = f.lod

  // Sand is shaded onto the actual terrain, not a floating square slab.
  // Sink the beach props by the thickness of the former raised foundation.
  f.b.lift = -0.029

  // Flanking rocky cove headlands curving inward at water corners.
  for side: Float in [-1, 1] {
    let rx = side * (half - 0.22)
    f.add("shrub", rx, 0.055, half - 0.16, 0.22, 0.13, 0.22, 0x999588, side)
    f.add("shrub", rx - side * 0.08, -0.02, half + 0.04, 0.18, 0.1, 0.18, 0x848075, side * 2.0)
    if lod == 0 {
      f.add("shrub", rx, 0.05, half - 0.34, 0.14, 0.08, 0.14, 0x67a948, side * 0.7)
    }
  }

  // Inland boardwalk and coastal landscaping.
  f.add("wood", 0, 0.048, -half + 0.13, sizeF - 0.08, 0.028, 0.22, kCedar)
  f.tree(-half + 0.24, -half + 0.24, 0.38, 17)
  if size >= 2 { f.tree(half - 0.24, -half + 0.24, 0.4, 23) }
  if size == 3 { f.tree(0, -half + 0.22, 0.36, 31) }

  // Lifeguard stand overlooking the water.
  drawLifeguardStand(f, size == 1 ? -0.18 : -half * 0.36, 0.04)

  // Parasols and colorful beach towels.
  let spots: [(Float, Float)]
  if size == 1 {
    spots = [
      (0.18, -0.02),
      (0.14, 0.26),
    ]
  } else if size == 2 {
    spots = [
      (-0.58, 0.46),
      (-0.08, 0.42),
      (0.44, 0.38),
      (0.54, -0.18),
      (-0.52, -0.34),
    ]
  } else {
    spots = [
      (-1.02, 0.56),
      (-0.48, 0.62),
      (0.06, 0.52),
      (0.62, 0.58),
      (1.04, 0.42),
      (-0.95, -0.24),
      (-0.08, -0.32),
      (0.92, -0.22),
    ]
  }

  for (idx, spot) in spots.enumerated() {
    let px = spot.0
    let pz = spot.1
    let pCol = kParasols[idx % kParasols.count]
    let tCol = kTowels[idx % kTowels.count]
    drawParasol(f, px, pz, pCol, Float(idx) * 0.7)
    if lod < 2 {
      drawTowel(f, px + 0.09, pz + 0.11, tCol, Float((idx % 3) - 1) * 0.35)
      if lod == 0 && idx % 2 == 0 {
        drawTowel(f, px - 0.09, pz + 0.12, kTowels[(idx + 2) % kTowels.count], -0.25)
      }
    }
  }

  // Swim pier and beach cabana / volleyball court on size 2 and 3.
  if size >= 2 {
    // Trace along the rotated beach frontage, so even a receding diagonal
    // shoreline has a continuous walkway from the sand into shallow water.
    let pierX: Float = size == 3 ? 0.36 : 0.24
    let start = half - 0.27
    var waterline = start
    while waterline < half + 0.86 {
      let point = f.pt(pierX, 0, waterline)
      if terrain.bank(Double(point.x), Double(point.z)) < 0.025 { break }
      waterline += 0.04
    }
    let end = waterline + 0.32
    f.add("wood", pierX, 0.062, (start + end) * 0.5, 0.2, 0.036, end - start, kCedar)
    if lod < 2 {
      for dx: Float in [-0.075, 0.075] {
        for dz: Float in [waterline, end - 0.04] {
          f.add("cylinder", pierX + dx, -0.102, dz, 0.03, 0.415, 0.03, 0x674329)
        }
      }
    }

    // Beachfront snack/rental cabana along boardwalk.
    let cx: Float = size == 3 ? -0.68 : 0.46
    let cz = -half + 0.26
    f.box(cx, 0.12, cz, 0.44, 0.14, 0.24, kWhite)
    f.add("roof", cx, 0.23, cz, 0.48, 0.09, 0.28, kTeal)
    if lod == 0 {
      f.add("light", cx, 0.11, cz + 0.122, 0.26, 0.05, 0.015, kGlow)
    }

    // Beach volleyball net.
    if lod < 2 {
      let vx: Float = size == 3 ? 0.44 : 0.14
      let vz: Float = -0.34
      for dx: Float in [-0.2, 0.2] {
        f.add("cylinder", vx + dx, 0.1, vz, 0.018, 0.14, 0.018, kWhite)
      }
      f.box(vx, 0.135, vz, 0.4, 0.05, 0.012, kWhite)
    }
  }
}

// MARK: High School

private func highSchool(_ f: LandmarkFrame) {
  let size = f.size
  let sizeF = f.sizeF
  let half = f.half
  let lod = f.lod

  // Campus lawn and front plaza.
  f.add("lawn", 0, 0.01, 0, sizeF - 0.04, 0.02, sizeF - 0.04, 0x6ab84a)
  f.add("paving", -half * 0.24, 0.024, -half + 0.52, sizeF * 0.54, 0.016, 0.78, 0xd8d2c2)

  // Secondary academic building (rear-left).
  let scW: Float = size == 3 ? 1.48 : 1.02
  let scD: Float = size == 3 ? 0.54 : 0.44
  let scH: Float = size == 3 ? 0.38 : 0.3
  let scX = -half + scW * 0.5 + 0.14
  let scZ = -half + 0.42

  f.add("house", scX, scH * 0.5 + 0.03, scZ, scW, scH, scD, kBrick)
  f.box(scX, scH + 0.042, scZ, scW + 0.04, 0.024, scD + 0.04, kWhite)
  f.add("gable", scX, scH + 0.115, scZ, scW + 0.06, 0.13, scD + 0.06, kSlate)

  // Central portico and clock cupola.
  f.box(scX, scH * 0.48 + 0.03, scZ + scD * 0.5 + 0.04, 0.28, scH * 0.9, 0.1, kCream)
  f.add("gable", scX, scH + 0.075, scZ + scD * 0.5 + 0.04, 0.3, 0.08, 0.14, kWhite, Float.pi * 0.5)
  f.box(scX, scH + 0.21, scZ, 0.16, 0.12, 0.16, kWhite)
  f.add("roof", scX, scH + 0.31, scZ, 0.19, 0.1, 0.19, 0x3b869e)

  if lod == 0 {
    for dx: Float in [-0.09, 0.09] {
      f.add(
        "cylinder",
        scX + dx,
        scH * 0.44 + 0.03,
        scZ + scD * 0.5 + 0.095,
        0.022,
        scH * 0.82,
        0.022,
        kWhite
      )
    }
    f.add("light", scX, 0.1, scZ + scD * 0.5 + 0.092, 0.09, 0.09, 0.015, kGlow)
    f.rod(
      scX + 0.26,
      0.03,
      scZ + scD * 0.5 + 0.18,
      scX + 0.26,
      0.46,
      scZ + scD * 0.5 + 0.18,
      0.012,
      kWhite
    )
    f.box(scX + 0.3, 0.42, scZ + scD * 0.5 + 0.18, 0.07, 0.04, 0.008, kRed)
  }

  // Attached gymnasium with vaulted barrel roof (rear-right).
  let gyW: Float = size == 3 ? 0.92 : 0.64
  let gyD: Float = size == 3 ? 0.66 : 0.52
  let gyH: Float = size == 3 ? 0.3 : 0.24
  let gyX = half - gyW * 0.5 - 0.12
  let gyZ = -half + 0.46
  f.add("house", gyX, gyH * 0.5 + 0.03, gyZ, gyW, gyH, gyD, 0xb85840)
  let vaultQ = quatFromEulerXYZ(0, 0, Float.pi * 0.5)
  f.add("cylinder", gyX, gyH + 0.03, gyZ, gyD * 0.94, gyW * 0.96, 0.22, 0x4b5f73, 0, vaultQ)
  if lod < 2 {
    f.box((scX + scW * 0.5 + (gyX - gyW * 0.5)) * 0.5, 0.14, gyZ - 0.04, 0.22, 0.18, 0.2, kGlass)
  }

  // Athletics field: terracotta oval running track, green infield, and bleachers.
  let fZ: Float = size == 3 ? 0.64 : 0.42
  let trW: Float = size == 3 ? 1.62 : 1.06
  let trD: Float = size == 3 ? 0.92 : 0.68
  let trackCol: UInt32 = 0xc9523b
  f.box(0, 0.025, fZ, trW, 0.016, trD, trackCol)
  for side: Float in [-1, 1] {
    f.add("cylinder", side * trW * 0.5, 0.025, fZ, trD, 0.016, trD, trackCol)
  }
  let inW = trW - 0.06
  let inD = trD - 0.26
  f.add("lawn", 0, 0.031, fZ, inW, 0.014, inD, 0x48a846)
  for side: Float in [-1, 1] {
    f.add("cylinder", side * inW * 0.5, 0.031, fZ, inD, 0.014, inD, 0x48a846)
  }

  if lod < 2 {
    // White field yard stripes and goalposts.
    let stripes = (lod == 0 && size == 3) ? 5 : 3
    for i in 0..<stripes {
      let sx = (Float(i) - Float(stripes - 1) * 0.5) * (inW * 0.2)
      f.box(sx, 0.04, fZ, 0.014, 0.005, inD * 0.86, kWhite)
    }
    for side: Float in [-1, 1] {
      let gx = side * (inW * 0.5 + 0.05)
      f.box(gx, 0.085, fZ, 0.012, 0.09, 0.012, kGold)
      if lod == 0 {
        f.box(gx, 0.11, fZ, 0.012, 0.012, 0.11, kGold)
      }
    }
    // Bleachers along north sideline.
    let blW: Float = size == 3 ? 1.15 : 0.78
    let blZ = fZ - trD * 0.5 - 0.12
    f.box(0, 0.05, blZ, blW, 0.04, 0.14, 0xcad0d6)
    if lod == 0 {
      f.box(0, 0.085, blZ - 0.03, blW, 0.05, 0.08, 0xdce1e6)
      if size == 3 {
        // Stadium floodlights and yellow school bus.
        for lx: Float in [-1.05, 1.05] {
          f.add("cylinder", lx, 0.24, blZ - 0.04, 0.02, 0.42, 0.02, kDarkSteel)
          f.add("lamp", lx, 0.46, blZ - 0.04, 0.05, 0.032, 0.026, kGlow)
        }
        f.box(-0.92, 0.075, -0.02, 0.26, 0.09, 0.09, kGold)
        f.box(-0.84, 0.095, -0.02, 0.16, 0.03, 0.094, kDarkSteel)
      }
    }
  }

  f.tree(-half + 0.26, half - 0.26, 0.4, 5)
  f.tree(half - 0.26, half - 0.26, 0.38, 9)
  if size == 3 && lod == 0 {
    f.tree(-half + 0.26, 0.08, 0.36, 13)
  }
}

// MARK: University

private func drawColonnade(
  _ f: LandmarkFrame,
  _ lx: Float,
  _ lz: Float,
  _ len: Float,
  _ alongX: Bool
) {
  let w: Float = alongX ? len : 0.18
  let d: Float = alongX ? 0.18 : len
  f.box(lx, 0.21, lz, w, 0.032, d, kCream)
  f.add(
    "gable",
    lx,
    0.255,
    lz,
    alongX ? len : 0.2,
    0.06,
    alongX ? 0.2 : len,
    kSlate,
    alongX ? 0 : Float.pi * 0.5
  )
  if f.lod == 2 {
    f.box(lx, 0.11, lz, w * 0.85, 0.17, d * 0.85, kCream)
    return
  }
  let spacing: Float = f.lod == 0 ? 0.16 : 0.26
  let cols = max(2, jsRoundInt(len / spacing))
  let colsF = Float(cols)
  for i in 0..<cols {
    let off = (Float(i) - Float(cols - 1) * 0.5) * (len / colsF)
    for s: Float in [-0.065, 0.065] {
      let cx = alongX ? lx + off : lx + s
      let cz = alongX ? lz + s : lz + off
      f.add("cylinder", cx, 0.11, cz, 0.024, 0.17, 0.024, kWhite)
    }
  }
}

private func university(_ f: LandmarkFrame) {
  let lod = f.lod

  // Grand landscaped quadrangle and travertine walkways.
  f.add("lawn", 0, 0.012, 0, 2.94, 0.024, 2.94, 0x5ab246)
  f.add("paving", 0, 0.026, 0.12, 2.38, 0.016, 2.28, 0xe7decb)
  for sx: Float in [-0.52, 0.52] {
    for sz: Float in [-0.14, 0.74] {
      f.add("lawn", sx, 0.036, sz, 0.68, 0.014, 0.62, 0x4ba342)
    }
  }

  // Central quad fountain.
  f.add("cylinder", 0, 0.048, 0.3, 0.44, 0.04, 0.44, kWhite)
  f.add("cylinder", 0, 0.068, 0.3, 0.36, 0.014, 0.36, 0x3ec4e0)
  if lod < 2 {
    f.add("cylinder", 0, 0.12, 0.3, 0.06, 0.1, 0.06, kWhite)
  }

  // Central domed rotunda / great hall (north side of quad).
  let rx: Float = 0
  let rz: Float = -0.88
  f.box(rx, 0.055, rz + 0.04, 1.38, 0.06, 0.86, kCream)
  f.add("roundHouse", rx, 0.27, rz, 0.78, 0.38, 0.78, kCream)
  f.add("house", rx - 0.46, 0.23, rz, 0.42, 0.3, 0.52, kCream)
  f.add("house", rx + 0.46, 0.23, rz, 0.42, 0.3, 0.52, kCream)
  f.add("gable", rx - 0.46, 0.43, rz, 0.46, 0.11, 0.56, kSlate)
  f.add("gable", rx + 0.46, 0.43, rz, 0.46, 0.11, 0.56, kSlate)

  // Portico pediment and columns facing the quadrangle.
  f.box(rx, 0.41, rz + 0.42, 0.52, 0.035, 0.2, kWhite)
  f.add("gable", rx, 0.48, rz + 0.42, 0.54, 0.11, 0.22, kWhite, Float.pi * 0.5)
  if lod < 2 {
    for i in -2...2 {
      f.add("cylinder", rx + Float(i) * 0.1, 0.23, rz + 0.49, 0.032, 0.32, 0.032, kWhite)
    }
  }

  // Drum, central verdigris copper dome, and cupola lantern.
  f.add("cylinder", rx, 0.55, rz, 0.68, 0.18, 0.68, kCream)
  if lod < 2 {
    f.add("cylinder", rx, 0.55, rz, 0.69, 0.08, 0.69, kGlass)
    if lod == 0 {
      f.add("light", rx, 0.55, rz, 0.66, 0.055, 0.66, kGlow)
    }
  }
  f.add("dome", rx, 0.81, rz, 0.66, 0.34, 0.66, 0x3f9c88)
  f.add("cylinder", rx, 1.02, rz, 0.12, 0.09, 0.12, kWhite)
  f.add("cone", rx, 1.1, rz, 0.14, 0.08, 0.14, 0x3f9c88)
  if lod == 0 {
    f.add("lamp", rx, 1.155, rz, 0.032, 0.032, 0.032, kGlow)
  }

  // Flanking academic halls (brick and limestone collegiate wings).
  for side: Float in [-1, 1] {
    let hx = side * 1.08
    let hz: Float = 0.28
    f.add("house", hx, 0.21, hz, 0.52, 0.36, 1.32, kBrick)
    f.box(hx, 0.4, hz, 0.55, 0.03, 1.35, kCream)
    f.add("gable", hx, 0.49, hz, 1.38, 0.15, 0.58, kSlate, Float.pi * 0.5)
    if lod < 2 {
      // Pedimented hall entry facing quad.
      f.box(hx - side * 0.27, 0.19, hz, 0.08, 0.32, 0.34, kCream)
      f.add("gable", hx - side * 0.27, 0.39, hz, 0.36, 0.08, 0.1, kWhite)
      if side == -1 {
        f.box(hx, 0.62, hz, 0.16, 0.14, 0.16, kWhite)
        f.add("roof", hx, 0.75, hz, 0.18, 0.12, 0.18, 0x3f9c88)
      }
    }
  }

  // Colonnades linking rotunda wings to academic halls and south gallery.
  drawColonnade(f, -0.84, -0.62, 0.56, true)
  drawColonnade(f, 0.84, -0.62, 0.56, true)
  drawColonnade(f, -0.68, 1.12, 0.64, true)
  drawColonnade(f, 0.68, 1.12, 0.64, true)

  // Front memorial gate and campus trees.
  for side: Float in [-0.22, 0.22] {
    f.box(side, 0.14, 1.32, 0.09, 0.22, 0.09, kCream)
    if lod == 0 {
      f.add("lamp", side, 0.27, 1.32, 0.038, 0.038, 0.038, kGlow)
    }
  }
  f.tree(-1.2, -1.18, 0.42, 81)
  f.tree(1.2, -1.18, 0.42, 83)
  f.tree(-1.2, 1.18, 0.4, 87)
  f.tree(1.2, 1.18, 0.4, 89)
}

// MARK: Landmarks Namespace

enum Landmarks {
  static func landmark(
    _ b: RecipeBuilder,
    _ x: Int,
    _ z: Int,
    _ size: Int = 1,
    _ kind: Int = 23,
    _ lod: Int = 0,
    _ tree: TreeFn? = nil,
    _ shore: Int = 1,
    _ terrain: LandmarkTerrain = terrainFor()
  ) {
    let f = LandmarkFrame(
      b: b,
      x: x,
      z: z,
      size: size,
      lod: lod,
      tree: tree,
      shore: (kind == 23 || kind == 26) ? shore : 1
    )
    if kind == 23 {
      seaport(f)
    } else if kind == 24 {
      airport(f)
    } else if kind == 25 {
      shippingYard(f)
    } else if kind == 26 {
      let lift = b.lift
      publicBeach(f, terrain)
      b.lift = lift
    } else if kind == 27 {
      highSchool(f)
    } else if kind == 28 {
      university(f)
    }
  }
}
