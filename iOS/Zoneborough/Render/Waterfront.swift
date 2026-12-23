import Foundation
import simd

// MARK: Builder Protocol

protocol WaterfrontBuilder: RecipeBuilder {
  var wheel: Int? { get set }
}

extension Recipe: WaterfrontBuilder {}

// MARK: File-Local Constants

private let kXMin = 80
private let kXMax = 87
private let kZMin = 84
private let kZMax = 86
private let kStreetZ = 83

private let kWheelX: Float = 84.0
private let kWheelY: Float = 1.56
private let kWheelZ: Float = 84.5
private let kWheelR: Float = 1.18
private let kWheelYaw: Float = (22.0 * Float.pi) / 180.0

private let kCedar: [UInt32] = [0xc2844c, 0xb87943, 0xca8c52]
private let kStone: [UInt32] = [0xeae2cf, 0xe5ddc9]
private let kGondolas: [UInt32] = [0xee5a44, 0xf7b731, 0x2cb5d4, 0x45c486, 0x3b7dd8, 0xf47a5b]
private let kIron: UInt32 = 0x394657
private let kWhite: UInt32 = 0xfcfbf6
private let kCream: UInt32 = 0xf6f2e4
private let kTrim: UInt32 = 0xe3e8ed
private let kWarmGlow: UInt32 = 0xfff2ba
private let kUp = Vec3(0, 1, 0)

// Precompute the natural waterline z along x = 79.5 .. 87.5 (bank ~= 0.38).
private let kShoreStep: Float = 0.25
private let kShoreBaseX: Float = 79.5
private let kShoreCount = 33
private let kShoreLock = NSLock()
private var kShoreZ = [Float](repeating: 0, count: kShoreCount)
private var kShoreReady = false

// MARK: File-Local Helpers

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
private func isClear(_ city: City, _ x: Int, _ z: Int) -> Bool {
  if x < 0 || x >= kGridN || z < 0 || z >= kGridN { return false }
  let i = z * kGridN + x
  return city.type.safe(i) == 0
    && city.over.safe(i) == 0
    && city.bus.safe(i) == 0
    && city.under.safe(i) != 20
}

@inline(__always)
private func isBacked(_ city: City, _ x: Int) -> Bool {
  x >= 0 && x < kGridN && RoadTopology.isStreet(city.type.safe(kStreetZ * kGridN + x))
}

private func ensureShore(_ city: City) {
  kShoreLock.lock()
  if kShoreReady {
    kShoreLock.unlock()
    return
  }
  let terrain = terrainOf(city)
  for idx in 0..<kShoreCount {
    let x = Double(kShoreBaseX) + Double(idx) * Double(kShoreStep)
    var lo = 83.4
    var hi = 87.4
    for _ in 0..<12 {
      let mid = (lo + hi) * 0.5
      if terrain.bank(x, mid) > 0.38 {
        lo = mid
      } else {
        hi = mid
      }
    }
    kShoreZ[idx] = Float((lo + hi) * 0.5)
  }
  kShoreReady = true
  kShoreLock.unlock()
}

private func shoreZ(_ x: Float) -> Float {
  let u = max(Float(0), min(Float(kShoreCount) - 1.0001, (x - kShoreBaseX) / kShoreStep))
  let i = Int(floor(u))
  let f = u - Float(i)
  return kShoreZ[i] * (1.0 - f) + kShoreZ[i + 1] * f
}

@inline(__always)
private func boardwalkZ(_ x: Float) -> Float {
  min(Float(86.24), shoreZ(x) - 0.09)
}

private func strut(
  _ b: RecipeBuilder,
  _ a: Vec3,
  _ p: Vec3,
  _ thick: Float,
  _ color: UInt32
) {
  let v = p - a
  let len = vec3Length(v)
  if len < 1e-4 { return }
  let mid = vec3Lerp(a, p, 0.5)
  let rot = quatFromUnitVectors(kUp, v / len)
  b.box(mid.x, mid.y, mid.z, thick, len, thick, color, 0, rot)
}

// MARK: Props and Boats

private func lamppost(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ yaw: Float, _ lod: Int) {
  if lod > 1 { return }
  b.add("cylinder", x, 0.068, z, 0.044, 0.046, 0.044, kIron)
  b.add("cylinder", x, 0.255, z, 0.018, 0.34, 0.018, kIron)
  let ox = sin(yaw) * 0.025
  let oz = cos(yaw) * 0.025
  if lod == 0 {
    b.box(x + ox * 0.5, 0.422, z + oz * 0.5, 0.016, 0.014, 0.042, kIron, yaw)
  }
  b.add("lamp", x + ox, 0.44, z + oz, 0.056, 0.056, 0.056, kWarmGlow)
}

private func bench(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ angle: Float, _ lod: Int) {
  if lod > 0 { return }
  let bx = sin(angle) * -0.028
  let bz = cos(angle) * -0.028
  for s: Float in [-0.075, 0.075] {
    let lx = x + cos(angle) * s
    let lz = z - sin(angle) * s
    b.box(lx, 0.072, lz, 0.02, 0.048, 0.065, kIron, angle)
  }
  b.box(x, 0.102, z, 0.21, 0.018, 0.072, 0xc7894e, angle)
  b.box(x + bx, 0.132, z + bz, 0.21, 0.046, 0.015, 0xb67942, angle)
}

private func planterTree(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ scale: Float,
  _ color: UInt32,
  _ blossom: UInt32?,
  _ lod: Int
) {
  b.box(x, scale * 0.21 + 0.06, z, 0.06 * scale, 0.42 * scale, 0.06 * scale, 0x76533a)
  b.add(
    lod != 0 ? "shrub" : "leaf",
    x,
    scale * 0.56 + 0.06,
    z,
    0.72 * scale,
    0.76 * scale,
    0.7 * scale,
    color,
    x * 1.7
  )
  if lod == 0, let blossom = blossom {
    b.add("shrub", x + 0.12 * scale, 0.13, z + 0.1 * scale, 0.14, 0.11, 0.14, blossom, z)
  }
}

private func planterBed(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ w: Float,
  _ d: Float,
  _ angle: Float,
  _ lod: Int
) {
  b.box(x, 0.049, z, w, 0.034, d, 0xf1ebde, angle)
  b.box(x, 0.064, z, w - 0.07, 0.032, d - 0.07, 0x6ac04d, angle)
  if lod == 0 {
    b.add("shrub", x - w * 0.22, 0.102, z + 0.02, 0.11, 0.08, 0.11, 0x4eab45, x)
  }
}

private func parasolSet(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ stripeColor: UInt32,
  _ lod: Int
) {
  if lod == 2 { return }
  if lod == 0 {
    b.add("cylinder", x, 0.095, z, 0.024, 0.12, 0.024, kIron)
    b.add("cylinder", x, 0.162, z, 0.145, 0.018, 0.145, kCream)
    for side: Float in [-0.11, 0.11] {
      b.box(x + side, 0.072, z + 0.02, 0.052, 0.056, 0.052, 0xd4884c, side * 2.0)
    }
  }
  b.add("cylinder", x, 0.22, z, 0.016, 0.35, 0.016, 0xf3efe2)
  b.add("cone", x, 0.405, z, 0.42, 0.125, 0.42, lod == 0 ? kWhite : stripeColor)
  if lod == 0 {
    let slope = atan2(Float(0.125), Float(0.21))
    for k in 0..<4 {
      let a = (Float(k) * Float.pi) * 0.5
      let rot = quatFromEulerYXZ(slope, a, 0)
      b.box(
        x + sin(a) * 0.105,
        0.408,
        z + cos(a) * 0.105,
        0.076,
        0.014,
        0.215,
        stripeColor,
        0,
        rot
      )
    }
    b.add("leaf", x, 0.472, z, 0.032, 0.032, 0.032, stripeColor)
  }
}

private func mooredSailboat(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ s: Float,
  _ heading: Float,
  _ accent: UInt32,
  _ rigged: Bool,
  _ lod: Int
) {
  let y: Float = -0.165
  b.add("leaf", x, y, z, 0.86 * s, 0.21 * s, 0.33 * s, 0xfffbee, heading)
  b.box(x, y + 0.074 * s, z, 0.47 * s, 0.072 * s, 0.23 * s, 0xb87643, heading)
  if lod < 2 {
    b.box(
      x + cos(heading) * 0.04 * s,
      y + 0.12 * s,
      z - sin(heading) * 0.04 * s,
      0.22 * s,
      0.068 * s,
      0.15 * s,
      kCream,
      heading
    )
    b.add("cylinder", x, y + 0.54 * s, z, 0.021 * s, 0.96 * s, 0.021 * s, 0x4b5361)
  }
  if rigged && lod < 2 {
    for side: Float in [-1, 1] {
      let u = side * 0.14 * s
      let rot = quatFromEulerYXZ(0, heading, side * 0.24)
      b.add(
        "cone",
        x + cos(heading) * u,
        y + (side < 0 ? 0.52 : 0.47) * s,
        z - sin(heading) * u,
        0.36 * s,
        (side < 0 ? 0.88 : 0.7) * s,
        0.088 * s,
        side < 0 ? 0xfffbee : accent,
        0,
        rot
      )
    }
  } else if lod == 0 {
    // Furled boom sail tidy along deck.
    b.box(
      x - cos(heading) * 0.16 * s,
      y + 0.22 * s,
      z + sin(heading) * 0.16 * s,
      0.34 * s,
      0.036 * s,
      0.044 * s,
      accent,
      heading
    )
  }
}

// MARK: Waterfront Sections

private func drawBoardwalkAndPromenade(_ b: RecipeBuilder, _ city: City, _ lod: Int) {
  let terrain = terrainOf(city)
  for x in kXMin...kXMax {
    if !isBacked(city, x) { continue }

    let fx = Float(x)
    let bz = boardwalkZ(fx)
    let bzL = boardwalkZ(fx - 0.5)
    let bzR = boardwalkZ(fx + 0.5)
    let ang = -atan2(bzR - bzL, Float(1))
    let bzTile = max(kZMin, min(kZMax, Int(floor(bz + 0.5))))

    // Stone promenade infill per clear dry-land tile between street z=83 and the boardwalk.
    for z in kZMin...kZMax {
      if !isClear(city, x, z) || terrain.water(x, z) { continue }
      let fz = Float(z)
      let tileTop: Float = z == kZMin ? 83.46 : fz - 0.5
      let tileBot = min(fz + 0.5, bz - 0.18)
      let span = tileBot - tileTop
      if span <= 0.06 { continue }
      let checker = (x + z) & 1
      b.add(
        "paving",
        fx,
        0.018 + Float(checker) * 0.0015,
        (tileTop + tileBot) * 0.5,
        0.99,
        0.04,
        span,
        kStone[checker]
      )
    }

    // Timber boardwalk deck and seawall along the shoreline curve.
    if !isClear(city, x, bzTile) { continue }
    let dx = cos(ang)
    let dz = -sin(ang)
    let nx = sin(ang)
    let nz = cos(ang)
    let step = Float(x & 1) * 0.0025

    b.add("wood", fx, 0.054 + step, bz, 1.05, 0.036, 0.52, kCedar[x % kCedar.count], ang)

    if lod < 2 {
      // Stone quay seawall grounding the boardwalk into the river bed.
      b.box(fx + nx * 0.11, -0.18 + step, bz + nz * 0.11, 1.05, 0.46, 0.24, 0xa5a192, ang)
      for s: Float in [-0.34, 0.34] {
        b.add(
          "cylinder",
          fx + dx * s + nx * 0.23,
          -0.24,
          bz + dz * s + nz * 0.23,
          0.044,
          0.62,
          0.044,
          0x6b4528
        )
      }
    }

    // Continuous water-side timber railing (left open at marina ramp x=81 and wheel deck x=84).
    if lod == 0 && x != 81 && x != 84 {
      b.box(fx + nx * 0.24, 0.05 + step, bz + nz * 0.24, 1.04, 0.05, 0.032, 0x87542d, ang)
      for s: Float in [-0.34, 0.34] {
        b.box(
          fx + dx * s + nx * 0.23,
          0.105,
          bz + dz * s + nz * 0.23,
          0.026,
          0.075,
          0.026,
          0x7a4c2b,
          ang
        )
      }
      b.box(fx + nx * 0.23, 0.145 + step, bz + nz * 0.23, 1.04, 0.018, 0.024, 0xd8a872, ang)
    }
  }
}

private func drawMarina(_ b: RecipeBuilder, _ city: City, _ lod: Int) {
  let pierX: Float = 81.25
  if !isBacked(city, 81) || !isClear(city, 81, 84) { return }

  // Timber ramp connecting boardwalk down to low marina pier.
  let rampRot = quatFromEulerYXZ(0.225, 0, 0)
  b.add("wood", pierX, -0.004, 84.42, 0.32, 0.034, 0.64, 0xbe824b, 0, rampRot)

  if isClear(city, 81, 85) {
    b.add("wood", pierX, -0.094, 85.15, 0.28, 0.038, 0.88, 0xb57945)
    if lod < 2 {
      for px: Float in [pierX - 0.12, pierX + 0.12] {
        for pz: Float in [84.82, 85.42] {
          b.add("cylinder", px, -0.27, pz, 0.04, 0.54, 0.04, 0x674329)
        }
      }
    }
    // West and east finger slips butted cleanly against main pier edges.
    if isClear(city, 80, 85) {
      b.add("wood", 80.835, -0.098, 85.08, 0.54, 0.036, 0.15, 0xb57945)
      if lod == 0 {
        b.add("cylinder", 80.6, -0.24, 85.08, 0.04, 0.6, 0.04, 0x674329)
      }
    }
    if isClear(city, 82, 85) {
      b.add("wood", 81.665, -0.098, 85.22, 0.54, 0.036, 0.15, 0xb57945)
      if lod == 0 {
        b.add("cylinder", 81.9, -0.24, 85.22, 0.04, 0.6, 0.04, 0x674329)
      }
    }
  }

  // Outer pier bay at z=86 (stays <= 86.35, clear of moving river sailboats).
  if isClear(city, 81, 85) && isClear(city, 81, 86) {
    b.add("wood", pierX, -0.096, 85.89, 0.28, 0.038, 0.6, 0xb57945)
    b.add("wood", pierX + 0.04, -0.093, 86.28, 0.68, 0.038, 0.18, 0xb57945)
    if lod < 2 {
      for px: Float in [pierX - 0.26, pierX + 0.34] {
        b.add("cylinder", px, -0.24, 86.28, 0.044, 0.62, 0.044, 0x674329)
        if lod == 0 {
          b.add("lamp", px, 0.09, 86.28, 0.04, 0.04, 0.04, kWarmGlow)
        }
      }
    }
    if isClear(city, 80, 86) {
      b.add("wood", 80.835, -0.099, 85.9, 0.54, 0.036, 0.15, 0xb57945)
    }
  }

  // Moored sailboats tucked into the slips.
  if isClear(city, 80, 85) && isClear(city, 81, 85) && isBacked(city, 80) {
    mooredSailboat(b, 80.66, 85.42, 0.62, -0.14, 0xee593f, false, lod)
  }
  if isClear(city, 82, 85) && isClear(city, 82, 84) && isBacked(city, 82) {
    mooredSailboat(b, 81.94, 85.62, 0.68, 0.16, 0x25a9c9, true, lod)
  }
  if isClear(city, 80, 86)
    && isClear(city, 81, 86)
    && isClear(city, 81, 85)
    && isBacked(city, 80)
  {
    mooredSailboat(b, 80.7, 86.22, 0.58, -0.06, 0xf5a623, true, lod)
  }
}

@inline(__always)
private func wheelPoint(_ r: Float, _ theta: Float, _ sideOffset: Float) -> Vec3 {
  let nx = sin(kWheelYaw)
  let nz = cos(kWheelYaw)
  let tx = cos(kWheelYaw)
  let tz = -sin(kWheelYaw)
  let c = cos(theta) * r
  return Vec3(
    kWheelX + tx * c + nx * sideOffset,
    kWheelY + sin(theta) * r,
    kWheelZ + tz * c + nz * sideOffset
  )
}

private func drawObservationWheel(_ b: RecipeBuilder, _ city: City, _ lod: Int) {
  if !isBacked(city, 84) || !isClear(city, 84, 84) || !isClear(city, 84, 85) { return }
  // Avoid overlapping tall player towers or elevated freeways on immediate flanking plots.
  if city.over.safe(84 * kGridN + 83) != 0
    || city.over.safe(84 * kGridN + 85) != 0
    || city.level.safe(84 * kGridN + 83) > 1
    || city.level.safe(84 * kGridN + 85) > 1
  {
    return
  }

  let nx = sin(kWheelYaw)
  let nz = cos(kWheelYaw)
  let tx = cos(kWheelYaw)
  let tz = -sin(kWheelYaw)

  // Pier plaza and boarding platform beneath the wheel.
  b.add("wood", kWheelX, 0.058, kWheelZ, 1.38, 0.044, 0.78, 0xc4864d, kWheelYaw)
  b.box(kWheelX, 0.11, kWheelZ, 1.04, 0.06, 0.54, 0xf2ece0, kWheelYaw)
  if lod == 0 {
    // Twin small ticket/boarding kiosks flanking the entry queue.
    for dir: Float in [-1, 1] {
      let kx = kWheelX + tx * dir * 0.44 - nx * 0.2
      let kz = kWheelZ + tz * dir * 0.44 - nz * 0.2
      b.box(kx, 0.19, kz, 0.13, 0.12, 0.13, kWhite, kWheelYaw)
      b.box(kx, 0.265, kz, 0.16, 0.025, 0.16, 0x2cb5d4, kWheelYaw)
    }
  }

  // Twin A-frame support legs and central axle.
  let sideA: Float = 0.155
  for s: Float in [-sideA, sideA] {
    let hub = wheelPoint(0, 0, s)
    let footL = Vec3(
      kWheelX - tx * 0.45 + nx * (s * 1.18),
      0.12,
      kWheelZ - tz * 0.45 + nz * (s * 1.18)
    )
    let footR = Vec3(
      kWheelX + tx * 0.45 + nx * (s * 1.18),
      0.12,
      kWheelZ + tz * 0.45 + nz * (s * 1.18)
    )
    b.rod(footL, hub, 0.042, kWhite)
    b.rod(footR, hub, 0.042, kWhite)
    if lod == 0 {
      let midL = vec3Lerp(footL, hub, 0.44)
      let midR = vec3Lerp(footR, hub, 0.44)
      b.rod(midL, midR, 0.022, kTrim)
    }
  }
  b.rod(wheelPoint(0, 0, -0.2), wheelPoint(0, 0, 0.2), 0.072, kTrim)
  if lod < 2 {
    let cap = wheelPoint(0, 0, 0.205)
    b.add("lamp", cap.x, cap.y, cap.z, 0.085, 0.085, 0.085, kWarmGlow)
  }

  // Twin circular white rims.
  let rimSegs = lod == 0 ? 20 : (lod == 1 ? 14 : 8)
  let rimSides: [Float] = lod == 2 ? [0] : [-0.095, 0.095]
  let rimThick: Float = lod == 2 ? 0.044 : 0.028
  let fRimSegs = Float(rimSegs)
  for side in rimSides {
    for k in 0..<rimSegs {
      let a0 = (Float(k) / fRimSegs) * Float.pi * 2.0
      let a1 = (Float(k + 1) / fRimSegs) * Float.pi * 2.0
      b.rod(wheelPoint(kWheelR, a0, side), wheelPoint(kWheelR, a1, side), rimThick, kWhite)
    }
  }

  // The frame, footings and circular rims stay in the scenery cache.
  // Only the spokes and cabins need fresh transforms as the wheel turns.
  if lod < 2 {
    if let wb = b as? WaterfrontBuilder {
      wb.wheel = lod
    }
  } else {
    WaterfrontRender.rotateWheel(b, 2, 0)
  }
}

private func drawCafeAndDetails(_ b: RecipeBuilder, _ city: City, _ lod: Int) {
  // West promenade garden and seating (x=80..83).
  if isBacked(city, 80) && isClear(city, 80, 84) {
    planterBed(b, 79.95, 83.61, 0.46, 0.24, 0, lod)
    planterTree(b, 79.95, 83.61, 0.54, 0x58b447, 0xffa4b8, lod)
    lamppost(b, 80.38, 83.68, 0.1, lod)
  }
  if isBacked(city, 81) && isClear(city, 81, 84) {
    bench(b, 80.72, 83.64, -0.05, lod)
  }
  if isBacked(city, 82) && isClear(city, 82, 84) {
    lamppost(b, 82.06, 83.95, -0.35, lod)
    planterBed(b, 82.46, 83.74, 0.44, 0.34, -0.1, lod)
    planterTree(b, 82.46, 83.74, 0.48, 0x45a358, 0xffd764, lod)
  }
  if isBacked(city, 83) && isClear(city, 83, 84) {
    bench(b, 82.82, 84.28, -0.42, lod)
    lamppost(b, 83.22, 84.42, -0.38, lod)
  }

  // East promenade garden, cafe kiosk and striped parasols (x=85..87).
  if isBacked(city, 85) && isClear(city, 85, 84) {
    planterBed(b, 85.22, 83.76, 0.46, 0.36, 0, lod)
    planterTree(b, 85.22, 83.76, 0.54, 0x53ae45, 0xffa6be, lod)
  }
  if isBacked(city, 85) && isClear(city, 85, 85) {
    lamppost(b, 85.08, 85.18, -0.35, lod)
    bench(b, 85.36, 85.05, -0.38, lod)
  }

  // Coastal cafe kiosk on (86, 84).
  if isBacked(city, 86) && isClear(city, 86, 84) {
    let ka: Float = -0.22
    let kx: Float = 86.26
    let kz: Float = 83.98
    b.box(kx, 0.175, kz, 0.66, 0.27, 0.42, 0xfaf5e6, ka)
    b.box(kx, 0.325, kz, 0.72, 0.036, 0.48, 0x3b4e60, ka)
    b.add("roof", kx, 0.405, kz, 0.68, 0.13, 0.44, 0xe35d3c, ka)
    if lod < 2 {
      let fx = sin(ka) * 0.21
      let fz = cos(ka) * 0.21
      b.add("light", kx + fx, 0.165, kz + fz, 0.44, 0.1, 0.04, 0xffe8a3, ka)
      if lod == 0 {
        let awRot = quatFromEulerYXZ(0.38, ka, 0)
        for s in -2...2 {
          let fs = Float(s)
          let ox = cos(ka) * (fs * 0.105) + sin(ka) * 0.26
          let oz = -sin(ka) * (fs * 0.105) + cos(ka) * 0.26
          b.box(
            kx + ox,
            0.255,
            kz + oz,
            0.098,
            0.015,
            0.16,
            (s % 2 != 0) ? kWhite : 0xe35d3c,
            0,
            awRot
          )
        }
      }
    }
  }

  // Striped cafe parasols on (86, 85) and (87, 86).
  if isBacked(city, 86) && isClear(city, 86, 85) {
    parasolSet(b, 85.68, 84.78, 0xe35d3c, lod)
    parasolSet(b, 86.28, 85.26, 0x258db3, lod)
  }
  if isBacked(city, 86) && isClear(city, 86, 86) {
    lamppost(b, 86.05, 85.78, -0.45, lod)
  }
  if isBacked(city, 87) && isClear(city, 87, 84) {
    planterBed(b, 87.12, 83.92, 0.48, 0.42, 0, lod)
    planterTree(b, 87.12, 83.92, 0.6, 0x459f50, 0xffd764, lod)
  }
  if isBacked(city, 87) && isClear(city, 87, 85) {
    parasolSet(b, 86.88, 85.36, 0xe35d3c, lod)
  }
  if isBacked(city, 87) && isClear(city, 87, 86) {
    bench(b, 86.68, 85.9, -0.35, lod)
    lamppost(b, 87.14, 85.96, -0.2, lod)
    planterTree(b, 87.22, 85.62, 0.45, 0x73bc43, 0xffa6be, lod)
  }
}

// MARK: WaterfrontRender

enum WaterfrontRender {
  static func rotateWheel(_ b: RecipeBuilder, _ lod: Int, _ time: Float) {
    let phase: Float = 0.13 + time * 0.124
    let rimSides: [Float] = lod == 2 ? [0] : [-0.095, 0.095]
    // Slender radial spokes plus inner chordal ring.
    let spokeCount = lod == 0 ? 12 : (lod == 1 ? 8 : 4)
    let fSpokeCount = Float(spokeCount)
    for side in rimSides {
      for k in 0..<spokeCount {
        let a = (Float(k) / fSpokeCount) * Float.pi * 2.0 + phase
        strut(
          b,
          wheelPoint(0.04, a, side),
          wheelPoint(kWheelR - 0.01, a, side),
          lod == 2 ? 0.024 : 0.014,
          kWhite
        )
        if lod == 0 {
          let aNext = (Float(k + 1) / fSpokeCount) * Float.pi * 2.0 + phase
          strut(b, wheelPoint(0.76, a, side), wheelPoint(0.76, aNext, side), 0.013, kTrim)
        }
      }
    }

    // Suspended colored gondolas (hanging vertically downward).
    if lod == 2 { return }
    let gonCount = lod == 0 ? 12 : 8
    let fGonCount = Float(gonCount)
    for k in 0..<gonCount {
      let a = (Float(k) / fGonCount) * Float.pi * 2.0 + phase
      let p = wheelPoint(kWheelR, a, 0)
      let col = kGondolas[k % kGondolas.count]
      b.box(p.x, p.y, p.z, 0.015, 0.015, 0.19, kTrim, kWheelYaw)
      b.box(p.x, p.y - 0.036, p.z, 0.013, 0.062, 0.013, kTrim)
      b.box(p.x, p.y - 0.072, p.z, 0.132, 0.02, 0.132, kWhite, kWheelYaw)
      b.box(p.x, p.y - 0.124, p.z, 0.116, 0.088, 0.116, col, kWheelYaw)
      if lod == 0 {
        b.add("light", p.x, p.y - 0.106, p.z, 0.122, 0.032, 0.122, 0xfff0b8, kWheelYaw)
        let node = wheelPoint(kWheelR, a, 0.112)
        b.add("lamp", node.x, node.y, node.z, 0.034, 0.034, 0.034, kWarmGlow)
      }
    }
  }

  static func reservesShore(_ city: City, _ x: Int, _ z: Int) -> Bool {
    if !isAzure(city) { return false }
    if x < kXMin || x > kXMax || z < kZMin || z > kZMax { return false }
    return isClear(city, x, z) && isBacked(city, x)
  }

  static func waterfront(
    _ b: RecipeBuilder,
    _ city: City,
    _ x0: Int,
    _ z0: Int,
    _ lod: Int
  ) {
    if !isAzure(city) || x0 != 80 || z0 != 80 { return }
    ensureShore(city)
    drawBoardwalkAndPromenade(b, city, lod)
    drawMarina(b, city, lod)
    drawObservationWheel(b, city, lod)
    drawCafeAndDetails(b, city, lod)
  }
}
