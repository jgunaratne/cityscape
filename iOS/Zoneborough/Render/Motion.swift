import Foundation
import simd

// MARK: Public Motion Types

struct CarRoute {
  var path: TransportPath
  var low: Float
  var high: Float
  var r: Float
  var t: Int
  var bus: Bool
  var variantHash: Float
  var paint: UInt32
}

enum MotionRoute {
  case car(CarRoute)
  case train(TrainLine)

  var path: TransportPath {
    switch self {
    case .car(let c): return c.path
    case .train(let tr): return tr.path
    }
  }

  var low: Float {
    switch self {
    case .car(let c): return c.low
    case .train(let tr): return tr.low
    }
  }

  var high: Float {
    switch self {
    case .car(let c): return c.high
    case .train(let tr): return tr.high
    }
  }

  var r: Float {
    switch self {
    case .car(let c): return c.r
    case .train(let tr): return tr.r
    }
  }

  var rail: Bool {
    switch self {
    case .car: return false
    case .train(let tr): return tr.rail
    }
  }

  var metro: Bool {
    switch self {
    case .car: return false
    case .train(let tr): return tr.metro
    }
  }
}

struct MotionTrain: Equatable {
  var x: Float
  var z: Float
  var heading: Float
  var underground: Bool
  var skyRail: Bool
  var index: Int?
  var elevated: Bool
  var fast: Bool

  init(point: PathPoint, fast: Bool) {
    self.x = point.x
    self.z = point.z
    self.heading = point.heading
    self.underground = point.underground
    self.skyRail = point.skyRail
    self.index = point.index
    self.elevated = point.elevated
    self.fast = fast
  }
}

/// Result of evaluating a piecewise station-to-station train schedule.
struct TrainMotionResult: Equatable {
  var pos: Float
  var forward: Bool
  var stopped: Bool
}

/// Custom single-color `VertexPNU` submesh produced for the instanced Metal pipeline.
struct MotionColoredMesh {
  let name: String
  let color: UInt32
  let mesh: MeshData
  let doubleSided: Bool
  let unlit: Bool
}

/// Per-frame transform and burner glow state for the sightseeing hot air balloon.
struct BalloonState {
  var visible: Bool = false
  var position: Vec3 = Vec3(0, 0, 0)
  var rotation: Quat = quatIdentity
  var modelMatrix: Mat4 = matrix_identity_float4x4
  var emissive: Vec3 = Vec3(0, 0, 0)
  var glow: Float = 0
  var flameVisible: Bool = false
  var flameScale: Float = 1
  var flameMatrix: Mat4 = matrix_identity_float4x4
  var skirtMatrix: Mat4 = matrix_identity_float4x4
}

// MARK: File-Local Types and Constants

private struct BirdFlock {
  var cx: Float
  var cz: Float
  var rx: Float
  var rz: Float
  var y: Float
  var count: Int
  var speed: Float
}

private struct BoatPath {
  var cx: Float
  var cz: Float
  var rx: Float
  var rz: Float
  var cosT: Float
  var sinT: Float
  var omega: Float
  var phase: Float
  var scale: Float
  var idx: Int
}

private struct WaterFeatures {
  var boats: [BoatPath]
  var flocks: [BirdFlock]
}

private struct RoadSample {
  var x: Int
  var z: Int
  var r: Float
  var kind: Int
  var score: Double
}

private let kPaints: [UInt32] = [
  0xeff4f8, 0xffb618, 0x23a6e0, 0x283b51, 0xee453f, 0x65c6ac, 0xfff3db, 0xc77d48,
]
private let kHullColors: [UInt32] = [
  0xfafcf8, 0x25496d, 0xe45740, 0x269492, 0xf2e7cd, 0x3b6078,
]
private let kSailAccents: [UInt32] = [
  0xf9a42b, 0x3fb2e5, 0xee5544, 0xfffcf4, 0x57c4a1,
]
private let kWhite: UInt32 = 0xfffbee
private let kDarkTrim: UInt32 = 0x222c38
private let kGlassDark: UInt32 = 0x21374a

private let kDayHeadLinear: Vec3 = srgbHexToLinear(0xcdd6c2)
private let kNightHeadLinear: Vec3 = srgbHexToLinear(0xfff6cf)
private let kDayTailLinear: Vec3 = srgbHexToLinear(0x9a1e1d)
private let kNightTailLinear: Vec3 = srgbHexToLinear(0xff2c22)

private let kBalloonGorePalette: [UInt32] = [0xff5536, 0xffe28a, 0x269cd8, 0xffe28a]
private let kBalloonEnvelopeColors: [UInt32] = [
  0x3b333d, 0xfff8e6, 0xff5536, 0xffe28a, 0x269cd8,
]
private let kBalloonSkirtColor: UInt32 = 0x3f3742
private let kBalloonFlameColor: UInt32 = 0xffb84d
private let kBalloonSandbags: [(Float, Float)] = [
  (-0.135, -0.06),
  (0.135, 0.06),
  (-0.06, 0.135),
  (0.06, -0.135),
]

private let kBayBoats: [(Int, Float, Float, Float, Float, Float)] = [
  (11, 114, 144, 3.8, 2.2, 1.04),
  (12, 126, 139, 4.4, 2.6, 0.96),
  (13, 133, 148, 3.2, 2.0, 0.88),
]

private let kBoatEllipseSizes: [(Double, Double)] = [
  (4.2, 2.2),
  (3.2, 1.7),
  (2.4, 1.3),
  (1.6, 0.9),
]

private let kAzureFlocks: [BirdFlock] = [
  BirdFlock(cx: 56, cz: riverF(56), rx: 4.5, rz: 2.2, y: 2.85, count: 5, speed: 0.38),
  BirdFlock(cx: 105, cz: riverF(105), rx: 5.0, rz: 2.3, y: 3.15, count: 6, speed: 0.34),
  BirdFlock(cx: 132, cz: 133, rx: 5.8, rz: 3.2, y: 3.4, count: 5, speed: 0.31),
]

private let kUpAxis = Vec3(0, 1, 0)
private let kZAxis = Vec3(0, 0, 1)
private let kStationDwell: Float = 1.6
private let kMegaHighwayLanes: [Float] = [0.092, 0.198, 0.305, 0.412]

// MARK: File-Local Math and Color Helpers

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
private func positiveModF(_ value: Float, _ period: Float) -> Float {
  guard period > 0 else { return 0 }
  let rem = value.truncatingRemainder(dividingBy: period)
  return rem < 0 ? rem + period : rem
}

@inline(__always)
private func linearChannelToSRGB(_ c: Float) -> Float {
  let v = clampF(c, 0, 1)
  return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055
}

/// Interpolates two linear-sRGB colors and encodes back to an sRGB `0xRRGGBB` hex,
/// matching Three.js `Color.lerp` followed by `Recipe.add`.
@inline(__always)
private func lerpLinearToHex(_ a: Vec3, _ b: Vec3, _ t: Float) -> UInt32 {
  let c = vec3Lerp(a, b, clampF(t, 0, 1))
  let r = UInt32(clampF(round(linearChannelToSRGB(c.x) * 255.0), 0, 255))
  let g = UInt32(clampF(round(linearChannelToSRGB(c.y) * 255.0), 0, 255))
  let bl = UInt32(clampF(round(linearChannelToSRGB(c.z) * 255.0), 0, 255))
  return (r << 16) | (g << 8) | bl
}

@inline(__always)
private func makeInstance(_ matrix: Mat4, _ hex: UInt32) -> InstanceData {
  let rgb = srgbHexToLinear(hex)
  return InstanceData(modelMatrix: matrix, color: Vec4(rgb.x, rgb.y, rgb.z, 1))
}

/// Marina and moored boat exclusion zone: x=80..87, z=84..86, plus red bridge at x=78.
@inline(__always)
private func inMarinaOrBridge(_ x: Float, _ z: Float) -> Bool {
  if x > 77.1 && x < 78.9 && z > 82.5 && z < 91.5 { return true }
  if x > 78.4 && x < 88.8 && z > 82.5 && z < 87.35 { return true }
  return false
}

/// Transform local `(lx, ly, lz)` into world space around `(ox, oy, oz)` rotated by `Y = rotY`.
@inline(__always)
private func localAdd(
  _ b: Recipe,
  _ shape: String,
  _ ox: Float,
  _ oy: Float,
  _ oz: Float,
  _ c: Float,
  _ s: Float,
  _ rotY: Float,
  _ lx: Float,
  _ ly: Float,
  _ lz: Float,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ color: UInt32
) {
  b.add(shape, ox + lx * c + lz * s, oy + ly, oz - lx * s + lz * c, w, h, d, color, rotY, nil)
}

@inline(__always)
private func localAxle(
  _ b: Recipe,
  _ ox: Float,
  _ oy: Float,
  _ oz: Float,
  _ c: Float,
  _ s: Float,
  _ rotY: Float,
  _ lx: Float,
  _ ly: Float,
  _ width: Float,
  _ diameter: Float
) {
  let q = quatFromEulerYXZ(Float.pi * 0.5, rotY, 0)
  b.add("cylinder", ox + lx * c, oy + ly, oz - lx * s, diameter, width, diameter, 0x1d232b, 0, q)
}

// MARK: Route and Water Feature Builders

/// A finite sample of commuters follows continuous streets, including curves.
private func makeCarRoute(_ city: City, _ sample: RoadSample) -> CarRoute {
  let x = sample.x
  let z = sample.z
  let t = sample.kind
  let i = z * kGridN + x
  var path = TransportRoutes.streetPath(city, i, TransportRender.axis(city, x, z, i, t), t)
  // Replace distance with travel time on road paths so cars linger on crowded segments,
  // including on elevated decks.
  var previous: Float = 0
  var time: Float = 0
  for k in 0..<path.ids.count {
    let j = path.ids[k]
    let isElev = (path.elevated?.safe(k) ?? 0) != 0
    let volume = Float(isElev ? city.elevatedTraffic.safe(j) : city.traffic.safe(j)) / 100.0
    let distance = path.ends[k] - previous
    previous = path.ends[k]
    time += distance * (1.0 + 3.5 * volume * volume)
    path.ends[k] = time
  }
  path.length = time
  let paintIdx = clamp(
    Int(floor(cityHash(z, x, 5) * Double(kPaints.count))),
    0,
    kPaints.count - 1
  )
  return CarRoute(
    path: path,
    low: 0,
    high: path.length,
    r: sample.r,
    t: t,
    bus: city.bus.safe(i) > 0,
    variantHash: cityHashF(x, z, 17),
    paint: kPaints[paintIdx]
  )
}

private func buildWaterFeatures(_ city: City?) -> WaterFeatures {
  let terrain = terrainOf(city)
  let cx0 = Double(city?.center?.x ?? kGridMid)
  let cz0 = Double(city?.center?.z ?? kGridMid)
  let maxCoord = Double(kGridN - 2)

  struct Candidate {
    var x: Int
    var z: Int
    var score: Double
  }

  var candidates: [Candidate] = []
  for z in stride(from: 6, through: kGridN - 7, by: 4) {
    for x in stride(from: 6, through: kGridN - 7, by: 4) {
      let b = terrain.bank(x, z)
      if b < -0.9 {
        let distCenter = hypot(Double(x) - cx0, Double(z) - cz0)
        candidates.append(Candidate(x: x, z: z, score: min(3.5, -b) - distCenter * 0.06))
      }
    }
  }
  candidates.sort { $0.score > $1.score }

  var boats: [BoatPath] = []
  let minSpacing: Double = 14.0
  for cand in candidates {
    if boats.count >= 16 { break }
    let candX = Double(cand.x)
    let candZ = Double(cand.z)
    if boats.contains(where: { hypot(Double($0.cx) - candX, Double($0.cz) - candZ) < minSpacing }) {
      continue
    }

    var bestTheta: Double = 0
    var bestSpan = 0
    for a in 0..<8 {
      let theta = (Double(a) * Double.pi) / 8.0
      let dx = cos(theta)
      let dz = sin(theta)
      var span = 0
      for dir: Double in [-1, 1] {
        for r in 1...6 {
          let sx = candX + dx * dir * Double(r)
          let sz = candZ + dz * dir * Double(r)
          if sx < 2 || sx >= maxCoord || sz < 2 || sz >= maxCoord || terrain.bank(sx, sz) > -0.45 {
            break
          }
          span += 1
        }
      }
      if span > bestSpan {
        bestSpan = span
        bestTheta = theta
      }
    }

    let cosT = cos(bestTheta)
    let sinT = sin(bestTheta)
    var fit: (rx: Double, rz: Double)? = nil
    for (rx, rz) in kBoatEllipseSizes {
      var ok = true
      for s in 0..<16 {
        let ang = (Double(s) / 16.0) * Double.pi * 2.0
        let lx = cos(ang) * rx
        let lz = sin(ang) * rz
        let wx = candX + lx * cosT - lz * sinT
        let wz = candZ + lx * sinT + lz * cosT
        if wx < 2 || wx >= maxCoord || wz < 2 || wz >= maxCoord || terrain.bank(wx, wz) > -0.45 {
          ok = false
          break
        }
      }
      if ok {
        fit = (rx: rx, rz: rz)
        break
      }
    }
    guard let chosen = fit else { continue }
    let idx = boats.count
    let omega = (0.052 + Float(idx % 3) * 0.01) * (idx % 2 != 0 ? 1.0 : -1.0)
    boats.append(
      BoatPath(
        cx: Float(cand.x),
        cz: Float(cand.z),
        rx: Float(chosen.rx),
        rz: Float(chosen.rz),
        cosT: Float(cosT),
        sinT: Float(sinT),
        omega: omega,
        phase: Float(idx) * 1.7,
        scale: 0.78 + cityHashF(cand.x, cand.z, 26) * 0.34,
        idx: idx
      )
    )
  }

  var flocks: [BirdFlock] = []
  for boat in boats {
    if flocks.count >= 3 { break }
    if flocks.contains(where: { hypot($0.cx - boat.cx, $0.cz - boat.cz) < 28.0 }) { continue }
    flocks.append(
      BirdFlock(
        cx: boat.cx,
        cz: boat.cz,
        rx: min(Float(5.2), boat.rx + 1.5),
        rz: min(Float(3.2), boat.rz + 1.0),
        y: 2.9 + Float(flocks.count % 3) * 0.25,
        count: 5 + (flocks.count % 2),
        speed: 0.32 + Float(flocks.count) * 0.03
      )
    )
  }
  if flocks.isEmpty {
    let fy = Float(max(0.0, terrain.elevation(cx0, cz0))) + 3.2
    flocks.append(
      BirdFlock(cx: Float(cx0), cz: Float(cz0), rx: 5.0, rz: 3.0, y: fy, count: 5, speed: 0.34)
    )
  }
  return WaterFeatures(boats: boats, flocks: flocks)
}

// MARK: Entity Draw Helpers

private func drawVehicle(
  _ b: Recipe,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ heading: Float,
  _ c: Float,
  _ s: Float,
  _ kind: Int,
  _ paint: UInt32,
  _ variantHash: Float,
  _ lod: Int,
  _ lightsOn: Bool,
  _ headColor: UInt32,
  _ tailColor: UInt32
) {
  var len: Float = 0.27
  var width: Float = 0.118
  var headY: Float = 0.056
  var tailY: Float = 0.058
  var lightZ: Float = 0.04

  // Choose archetype deterministically: 0=sedan, 1=hatchback, 2=SUV, 3=taxi, 4=pickup, 5=van/truck.
  let vRoll = variantHash
  let archetype: Int
  if kind >= 14 {
    if vRoll < 0.24 {
      archetype = 5
    } else if vRoll < 0.45 {
      archetype = 2
    } else if vRoll < 0.62 {
      archetype = 4
    } else if vRoll < 0.74 {
      archetype = 3
    } else {
      archetype = 0
    }
  } else {
    if vRoll < 0.28 {
      archetype = 0
    } else if vRoll < 0.48 {
      archetype = 1
    } else if vRoll < 0.65 {
      archetype = 2
    } else if vRoll < 0.78 {
      archetype = 3
    } else if vRoll < 0.9 {
      archetype = 4
    } else {
      archetype = 5
    }
  }

  if lod == 2 {
    let bodyCol: UInt32 = archetype == 3 ? 0xf6be18 : paint
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.055, 0, 0.26, 0.075, 0.12, bodyCol)
    localAdd(b, "box", x, y, z, c, s, heading, -0.01, 0.1, 0, 0.13, 0.04, 0.1, kGlassDark)
    return
  }

  if archetype == 0 {
    // Sedan
    len = 0.27
    width = 0.118
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.082, 0.022, width + 0.008, 0.044)
      localAxle(b, x, y, z, c, s, heading, -0.082, 0.022, width + 0.008, 0.044)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.03, 0, 0.274, 0.022, 0.114, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.056, 0, 0.268, 0.044, width, paint)
    localAdd(b, "box", x, y, z, c, s, heading, -0.012, 0.092, 0, 0.142, 0.04, 0.102, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, -0.016, 0.116, 0, 0.106, 0.012, 0.098, paint)
  } else if archetype == 1 {
    // Compact hatchback
    len = 0.215
    width = 0.114
    lightZ = 0.038
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.065, 0.022, width + 0.008, 0.044)
      localAxle(b, x, y, z, c, s, heading, -0.065, 0.022, width + 0.008, 0.044)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.03, 0, 0.218, 0.02, 0.112, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.054, 0, 0.212, 0.042, width, paint)
    localAdd(b, "box", x, y, z, c, s, heading, -0.02, 0.09, 0, 0.13, 0.042, 0.1, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, -0.024, 0.115, 0, 0.104, 0.012, 0.096, paint)
  } else if archetype == 2 {
    // SUV / Wagon with roof rails
    len = 0.275
    width = 0.126
    headY = 0.062
    tailY = 0.064
    lightZ = 0.044
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.084, 0.024, width + 0.008, 0.048)
      localAxle(b, x, y, z, c, s, heading, -0.084, 0.024, width + 0.008, 0.048)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.034, 0, 0.278, 0.026, width + 0.002, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.065, 0, 0.272, 0.048, width, paint)
    localAdd(b, "box", x, y, z, c, s, heading, -0.022, 0.106, 0, 0.174, 0.044, 0.11, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, -0.026, 0.132, 0, 0.156, 0.012, 0.106, paint)
    if lod == 0 {
      for rz: Float in [-0.038, 0.038] {
        localAdd(b, "box", x, y, z, c, s, heading, -0.026, 0.141, rz, 0.13, 0.008, 0.01, 0xcfd9e2)
      }
    }
  } else if archetype == 3 {
    // City Taxi
    len = 0.265
    width = 0.118
    let cabYellow: UInt32 = 0xf6be18
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.08, 0.022, width + 0.008, 0.044)
      localAxle(b, x, y, z, c, s, heading, -0.08, 0.022, width + 0.008, 0.044)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.03, 0, 0.268, 0.022, 0.114, kDarkTrim)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.066, 0, 0.205, 0.012, 0.121, 0x1d2b3b)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.056, 0, 0.262, 0.044, width, cabYellow)
    localAdd(b, "box", x, y, z, c, s, heading, -0.01, 0.092, 0, 0.14, 0.04, 0.102, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, -0.014, 0.116, 0, 0.104, 0.012, 0.098, cabYellow)
    localAdd(
      b,
      lightsOn ? "light" : "box",
      x, y, z, c, s, heading,
      0.005, 0.128, 0,
      0.03, 0.018, 0.05,
      lightsOn ? 0xffe178 : 0xfff2b2
    )
  } else if archetype == 4 {
    // Pickup Truck
    len = 0.295
    width = 0.126
    headY = 0.062
    tailY = 0.062
    lightZ = 0.044
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.09, 0.024, width + 0.008, 0.048)
      localAxle(b, x, y, z, c, s, heading, -0.09, 0.024, width + 0.008, 0.048)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.034, 0, 0.298, 0.024, width, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0.064, 0, 0.292, 0.046, width, paint)
    localAdd(b, "box", x, y, z, c, s, heading, 0.022, 0.104, 0, 0.088, 0.042, 0.11, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, 0.02, 0.129, 0, 0.072, 0.012, 0.106, paint)
    localAdd(b, "box", x, y, z, c, s, heading, -0.076, 0.088, 0, 0.116, 0.008, 0.098, 0x353c46)
    if lod == 0 && variantHash > 0.84 {
      localAdd(b, "box", x, y, z, c, s, heading, -0.076, 0.106, 0, 0.064, 0.032, 0.072, 0xc79259)
    }
  } else if kind >= 14 {
    // Highway Box Truck
    len = 0.395
    width = 0.136
    headY = 0.058
    tailY = 0.064
    lightZ = 0.046
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.13, 0.025, width + 0.008, 0.05)
      localAxle(b, x, y, z, c, s, heading, -0.11, 0.025, width + 0.008, 0.05)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.036, 0, 0.395, 0.024, 0.126, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, 0.132, 0.084, 0, 0.106, 0.088, 0.128, paint)
    localAdd(b, "box", x, y, z, c, s, heading, 0.158, 0.104, 0, 0.06, 0.038, 0.13, kGlassDark)
    localAdd(b, "box", x, y, z, c, s, heading, 0.116, 0.142, 0, 0.054, 0.028, 0.116, paint)
    localAdd(b, "box", x, y, z, c, s, heading, -0.055, 0.108, 0, 0.264, 0.122, width, 0xf4f7fa)
    localAdd(
      b, "box", x, y, z, c, s, heading, -0.055, 0.082, 0, 0.266, 0.024, width + 0.003, paint
    )
  } else {
    // Delivery Van
    len = 0.285
    width = 0.126
    headY = 0.056
    tailY = 0.06
    lightZ = 0.044
    if lod == 0 {
      localAxle(b, x, y, z, c, s, heading, 0.088, 0.023, width + 0.008, 0.046)
      localAxle(b, x, y, z, c, s, heading, -0.088, 0.023, width + 0.008, 0.046)
      localAdd(b, "box", x, y, z, c, s, heading, 0, 0.032, 0, 0.288, 0.022, width - 0.004, kDarkTrim)
    }
    localAdd(b, "box", x, y, z, c, s, heading, -0.03, 0.094, 0, 0.194, 0.086, width, 0xf4f8fc)
    localAdd(b, "box", x, y, z, c, s, heading, -0.03, 0.076, 0, 0.196, 0.02, width + 0.003, paint)
    localAdd(b, "box", x, y, z, c, s, heading, 0.094, 0.072, 0, 0.068, 0.056, width - 0.004, paint)
    localAdd(b, "box", x, y, z, c, s, heading, 0.086, 0.102, 0, 0.056, 0.038, 0.114, kGlassDark)
  }

  // Separated directional headlights (+X) and taillights (-X).
  let frontX = len * 0.505
  let rearX = -len * 0.505
  if lightsOn {
    for lz: Float in [-lightZ, lightZ] {
      localAdd(b, "light", x, y, z, c, s, heading, frontX, headY, lz, 0.015, 0.018, 0.024, headColor)
      localAdd(b, "light", x, y, z, c, s, heading, rearX, tailY, lz, 0.014, 0.016, 0.024, tailColor)
    }
  } else if lod == 0 {
    for lz: Float in [-lightZ, lightZ] {
      localAdd(b, "box", x, y, z, c, s, heading, frontX, headY, lz, 0.012, 0.015, 0.022, 0xddeaf4)
      localAdd(b, "box", x, y, z, c, s, heading, rearX, tailY, lz, 0.012, 0.014, 0.022, 0x9e2422)
    }
  }
}

private func drawBus(
  _ b: Recipe,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ heading: Float,
  _ c: Float,
  _ s: Float,
  _ lod: Int,
  _ lightsOn: Bool,
  _ headColor: UInt32,
  _ tailColor: UInt32
) {
  let len: Float = 0.56
  let width: Float = 0.174
  if lod == 0 {
    localAxle(b, x, y, z, c, s, heading, 0.18, 0.029, width + 0.008, 0.058)
    localAxle(b, x, y, z, c, s, heading, -0.18, 0.029, width + 0.008, 0.058)
    localAdd(
      b, "box", x, y, z, c, s, heading, 0, 0.044, 0, len + 0.004, 0.032, width - 0.002, kDarkTrim
    )
  }
  localAdd(b, "box", x, y, z, c, s, heading, 0, 0.094, 0, len, 0.07, width, 0x1b88d6)
  localAdd(
    b, "box", x, y, z, c, s, heading, 0, 0.155, 0, len - 0.01, 0.056, width + 0.002, 0x1b3042
  )
  localAdd(
    b, "box", x, y, z, c, s, heading, 0, 0.196, 0, len - 0.014, 0.028, width - 0.006, 0xf3f7fb
  )

  if lod == 0 {
    for ax: Float in [-0.11, 0.11] {
      localAdd(b, "box", x, y, z, c, s, heading, ax, 0.218, 0, 0.11, 0.018, 0.1, 0xd6e0e8)
    }
  }
  if lightsOn || lod == 0 {
    let shape = lightsOn ? "light" : "box"
    let winCol: UInt32 = lightsOn ? 0xffe49c : 0x4b87a8
    for wx: Float in [-0.18, -0.06, 0.06, 0.18] {
      localAdd(b, shape, x, y, z, c, s, heading, wx, 0.156, 0, 0.086, 0.036, width + 0.005, winCol)
    }
    // Front destination sign.
    localAdd(
      b, shape, x, y, z, c, s, heading,
      0.278, 0.181, 0, 0.012, 0.018, 0.112,
      lightsOn ? 0x7ef2ff : 0x4ec8e6
    )
    // Separated headlights and taillights.
    let hCol: UInt32 = lightsOn ? headColor : 0xddeaf4
    let tCol: UInt32 = lightsOn ? tailColor : 0xa62624
    for lz: Float in [-0.058, 0.058] {
      localAdd(b, shape, x, y, z, c, s, heading, 0.283, 0.068, lz, 0.015, 0.02, 0.026, hCol)
      localAdd(b, shape, x, y, z, c, s, heading, -0.283, 0.072, lz, 0.015, 0.018, 0.026, tCol)
    }
  }
}

private func drawTrain(
  _ b: Recipe,
  _ city: City,
  _ path: TransportPath,
  _ pos: Float,
  _ forward: Bool,
  _ baseY: Float,
  _ cars: Int,
  _ metro: Bool,
  _ lod: Int,
  _ lightsOn: Bool,
  _ headColor: UInt32,
  _ tailColor: UInt32
) {
  let carLen: Float = 0.64
  let pitch: Float = 0.71
  let width: Float = 0.232
  let isMaglev = path.maglev > 0
  let isExpress = path.express > 0
  let bodyCol: UInt32 =
    isMaglev ? 0xf4f9ff : (isExpress ? 0xedf6fd : (metro ? 0x9b6ae8 : 0x15b8a8))
  let stripeCol: UInt32 =
    isMaglev ? 0x00c8ff : (isExpress ? 0xe33232 : (metro ? 0xf2ebff : 0xf4f8fb))
  let winCol: UInt32 = lightsOn ? (metro ? 0xf2dcff : 0xffe49c) : 0x569bb8
  let halfCars = Float(cars - 1) * 0.5
  let terrain = terrainOf(city)

  for idx in 0..<cars {
    let off = (halfCars - Float(idx)) * pitch
    let pt = TransportRoutes.pointOnPath(path, pos + (forward ? off : -off), forward, city)
    if pt.underground { continue }
    let cx = pt.x
    let cz = pt.z
    let heading = pt.heading
    let c = cos(heading)
    let s = sin(heading)
    let tileIndex = pt.index ?? 0
    let groundY = max(Float(0), terrain.elevationF(cx, cz))
    let y =
      groundY
      + baseY
      + (isMaglev ? 0.045 : 0)
      + (pt.skyRail ? ViaductRender.viaductHeight(city, cx, cz, tileIndex) : 0)
    if pt.skyRail && city.railRamps.safe(tileIndex) != 0 {
      let before = ViaductRender.viaductHeight(city, cx - 0.02 * c, cz + 0.02 * s, tileIndex)
      let after = ViaductRender.viaductHeight(city, cx + 0.02 * c, cz - 0.02 * s, tileIndex)
      b.pitch = RecipePitch(
        axis: Vec3(s, 0, c),
        angle: atan((after - before) / 0.04),
        x: cx,
        y: y,
        z: cz
      )
    }

    localAdd(b, "box", cx, y, cz, c, s, heading, 0, 0.028, 0, 0.6, 0.036, 0.185, kDarkTrim)
    if lod == 0 {
      for bx: Float in [-0.21, -0.14, 0.14, 0.21] {
        localAxle(b, cx, y, cz, c, s, heading, bx, 0.022, 0.2, 0.044)
      }
    }
    localAdd(b, "box", cx, y, cz, c, s, heading, 0, 0.088, 0, carLen, 0.09, width, bodyCol)
    localAdd(
      b, "box", cx, y, cz, c, s, heading,
      0, 0.14, 0, carLen + 0.004, 0.02, width + 0.004, stripeCol
    )
    localAdd(
      b, "box", cx, y, cz, c, s, heading,
      0, 0.178, 0, carLen - 0.012, 0.062, width - 0.004, kGlassDark
    )
    localAdd(
      b, "box", cx, y, cz, c, s, heading,
      0, 0.222, 0, carLen - 0.028, 0.024, width - 0.028, 0xe8eff5
    )

    if lod < 2 && (lightsOn || lod == 0) {
      let winShape = lightsOn ? "light" : "box"
      for wx: Float in [-0.21, -0.07, 0.07, 0.21] {
        localAdd(
          b, winShape, cx, y, cz, c, s, heading,
          wx, 0.178, 0, 0.086, 0.04, width + 0.002, winCol
        )
      }
    }
    if lod == 0 {
      for ax: Float in [-0.16, 0.16] {
        localAdd(b, "box", cx, y, cz, c, s, heading, ax, 0.242, 0, 0.12, 0.016, 0.11, 0x9aa7b6)
      }
      if idx == 0 {
        // Compact pantograph frame on lead carriage roof.
        localAdd(b, "box", cx, y, cz, c, s, heading, -0.03, 0.264, 0, 0.08, 0.028, 0.09, 0x4c5868)
        localAdd(b, "box", cx, y, cz, c, s, heading, -0.03, 0.28, 0, 0.022, 0.01, 0.14, 0x738192)
      }
    }
    if idx < cars - 1 {
      localAdd(b, "box", cx, y, cz, c, s, heading, -0.355, 0.122, 0, 0.08, 0.142, 0.162, 0x29323e)
    }
    if idx == 0 {
      // Streamlined front nose and directional twin headlights.
      localAdd(
        b, "box", cx, y, cz, c, s, heading,
        0.34, 0.095, 0, 0.058, 0.098, width - 0.018, bodyCol
      )
      localAdd(
        b, "box", cx, y, cz, c, s, heading,
        0.33, 0.174, 0, 0.052, 0.062, width - 0.028, kGlassDark
      )
      let hCol: UInt32 = lightsOn ? headColor : 0xfff8dc
      for lz: Float in [-0.064, 0.064] {
        localAdd(b, "light", cx, y, cz, c, s, heading, 0.372, 0.072, lz, 0.018, 0.024, 0.028, hCol)
      }
    }
    if idx == cars - 1 {
      // Rear tail endcap and directional twin red taillights.
      localAdd(
        b, "box", cx, y, cz, c, s, heading,
        -0.335, 0.095, 0, 0.045, 0.096, width - 0.018, bodyCol
      )
      let tailShape = lightsOn ? "light" : "box"
      let tCol: UInt32 = lightsOn ? tailColor : 0xb52422
      for lz: Float in [-0.064, 0.064] {
        localAdd(
          b, tailShape, cx, y, cz, c, s, heading, -0.36, 0.072, lz, 0.018, 0.022, 0.028, tCol
        )
      }
    }
    b.pitch = nil
  }
}

private func drawBird(
  _ b: Recipe,
  _ x: Float,
  _ y: Float,
  _ z: Float,
  _ heading: Float,
  _ bankAngle: Float,
  _ flap: Float,
  _ lod: Int
) {
  let c = cos(heading)
  let s = sin(heading)
  if lod == 0 {
    localAdd(b, "box", x, y, z, c, s, heading, 0, 0, 0, 0.075, 0.018, 0.022, 0xfbfdff)
  }
  for side: Float in [-1, 1] {
    let roll = bankAngle + side * flap
    let q = quatFromEulerYXZ(roll, heading, 0)
    let lz = side * 0.055
    b.add(
      "box",
      x + lz * s,
      y + sin(side * flap) * 0.042,
      z + lz * c,
      0.036,
      0.01,
      0.112,
      side > 0 ? 0xfbfdff : 0xeef5fa,
      0,
      q
    )
  }
}

// MARK: MotionSystem

/// Animates all dynamic city entities (vehicles, buses, trains, wind turbine rotors,
/// sailboats, seabird flocks, the waterfront observation wheel, the sightseeing
/// hot air balloon, ambient sky life, orca pods, and container ships) into reusable
/// `InstanceData` buffers for Metal instanced drawing.
final class MotionSystem {
  static let maxHulls: Int = 24
  static let maxSails: Int = 48
  static let balloonSkirtColor: UInt32 = kBalloonSkirtColor
  static let balloonFlameColor: UInt32 = kBalloonFlameColor

  /// Reusable per-frame recipe containing standard `ShapeLibrary` shapes
  /// (`"box"`, `"cone"`, `"cylinder"`, `"leaf"`, `"lamp"`, `"light"`).
  let recipe: Recipe = Recipe()

  /// Ambient hot air balloons, sightseeing blimps, and airport circuit airplanes.
  let skyLife: SkyLife = SkyLife()

  /// Animated orca pods swimming in open water.
  let orcas: OrcaPods = OrcaPods()

  /// Animated container ships cruising open-sea shipping lanes.
  let ships: ContainerShips = ContainerShips()

  /// Per-frame instances for `MotionSystem.makeHullMesh()` (capped at `maxHulls`).
  private(set) var hullInstances: [InstanceData] = []

  /// Per-frame instances for `MotionSystem.makeSailMesh()` (capped at `maxSails`, double-sided).
  private(set) var sailInstances: [InstanceData] = []

  /// Per-frame state for the sightseeing hot air balloon.
  private(set) var balloon: BalloonState = BalloonState()

  /// Per-frame instances aligned 1:1 with `MotionSystem.makeBalloonEnvelopeMeshes()`
  /// when `balloon.visible` is `true`, otherwise empty.
  private(set) var balloonEnvelopeInstances: [InstanceData] = []

  /// Per-frame instance for `MotionSystem.makeBalloonSkirtMesh()` (double-sided) when visible.
  private(set) var balloonSkirtInstance: InstanceData? = nil

  /// Per-frame instance for `MotionSystem.makeBalloonFlameMesh()` (unlit) when visible.
  private(set) var balloonFlameInstance: InstanceData? = nil

  private(set) var routes: [MotionRoute] = []
  private(set) var rotors: [(x: Int, z: Int)] = []
  private(set) var focusX: Float = Float(kGridMid)
  private(set) var focusZ: Float = Float(kGridMid)
  private(set) var hasDetail: Bool = true
  private(set) var wheel: Int? = nil
  private(set) var undergroundTrains: [MotionTrain] = []
  private(set) var city: City? = nil

  private var activeRotors: [(x: Int, z: Int)] = []
  private var waterTerrainId: ObjectIdentifier? = nil
  private var waterTerrainName: String? = nil
  private var waterFeatures: WaterFeatures? = nil
  private let balloonEnvelopeLinearColors: [Vec4]
  private let balloonSkirtLinearColor: Vec4
  private let balloonFlameLinearColor: Vec4

  // Precomputed local transforms for the 4 balloon suspension cables.
  private let balloonRopes: [(mid: Vec3, len: Float, rot: Quat)]

  init() {
    balloonEnvelopeLinearColors = kBalloonEnvelopeColors.map { hex in
      let rgb = srgbHexToLinear(hex)
      return Vec4(rgb.x, rgb.y, rgb.z, 1)
    }
    let skirtRGB = srgbHexToLinear(kBalloonSkirtColor)
    balloonSkirtLinearColor = Vec4(skirtRGB.x, skirtRGB.y, skirtRGB.z, 1)
    let flameRGB = srgbHexToLinear(kBalloonFlameColor)
    balloonFlameLinearColor = Vec4(flameRGB.x, flameRGB.y, flameRGB.z, 1)

    var ropes: [(mid: Vec3, len: Float, rot: Quat)] = []
    ropes.reserveCapacity(4)
    for dx: Float in [-1, 1] {
      for dz: Float in [-1, 1] {
        let a = Vec3(dx * 0.11, -0.89, dz * 0.11)
        let p = Vec3(dx * 0.18, -0.71, dz * 0.18)
        let dir = p - a
        let len = vec3Length(dir)
        ropes.append((mid: vec3Lerp(a, p, 0.5), len: len, rot: quatFromUnitVectors(kUpAxis, dir / len)))
      }
    }
    balloonRopes = ropes

    hullInstances.reserveCapacity(MotionSystem.maxHulls)
    sailInstances.reserveCapacity(MotionSystem.maxSails)
    balloonEnvelopeInstances.reserveCapacity(kBalloonEnvelopeColors.count)
  }

  // MARK: Procedural Custom Meshes

  /// Tapered sailboat hull (bow at `+X`, stern at `-X`, waterline at `Y = 0`)
  /// with outward-facing CCW triangle winding.
  static func makeHullMesh() -> MeshData {
    let stations: [(Float, Float, Float, Float, Float)] = [
      (-0.5, 0.34, 0.075, 0.015, -0.055),
      (-0.22, 0.48, 0.07, 0.005, -0.075),
      (0.06, 0.5, 0.072, 0.005, -0.08),
      (0.32, 0.3, 0.086, 0.02, -0.055),
      (0.56, 0.0, 0.105, 0.055, 0.015),
    ]
    let ringPts = 5
    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(stations.count * ringPts)
    let zeroN = Vec3(0, 0, 0)
    let lastStation = Float(stations.count - 1)
    for (si, st) in stations.enumerated() {
      let (x, w, yDeck, yChine, yKeel) = st
      let u = Float(si) / lastStation
      vertices.append(VertexPNU(position: Vec3(x, yDeck, w), normal: zeroN, uv: Vec2(u, 0.0)))
      vertices.append(
        VertexPNU(position: Vec3(x, yChine, w * 0.65), normal: zeroN, uv: Vec2(u, 0.25))
      )
      vertices.append(VertexPNU(position: Vec3(x, yKeel, 0), normal: zeroN, uv: Vec2(u, 0.5)))
      vertices.append(
        VertexPNU(position: Vec3(x, yChine, -w * 0.65), normal: zeroN, uv: Vec2(u, 0.75))
      )
      vertices.append(VertexPNU(position: Vec3(x, yDeck, -w), normal: zeroN, uv: Vec2(u, 1.0)))
    }
    for s in 0..<(stations.count - 1) {
      let a = UInt32(s * ringPts)
      let b = UInt32((s + 1) * ringPts)
      for k in 0..<(ringPts - 1) {
        let uk = UInt32(k)
        indices.append(a + uk)
        indices.append(a + uk + 1)
        indices.append(b + uk + 1)
        indices.append(a + uk)
        indices.append(b + uk + 1)
        indices.append(b + uk)
      }
      // Deck surface across top edge (indices 0 and 4).
      indices.append(a + 4)
      indices.append(b + 0)
      indices.append(b + 4)
      indices.append(a + 4)
      indices.append(a + 0)
      indices.append(b + 0)
    }
    // Transom stern cap (station 0, facing -X).
    indices.append(contentsOf: [0, 4, 3, 0, 3, 2, 0, 2, 1])
    var mesh = MeshData(vertices: vertices, indices: indices)
    mesh.computeVertexNormals()
    return mesh
  }

  /// Cambered right-triangular sail (luff along `x = 0`, foot toward `-x`).
  /// Render with backface culling disabled (double-sided).
  static func makeSailMesh() -> MeshData {
    let cols = 4
    let rows = 4
    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity((rows + 1) * (cols + 1))
    indices.reserveCapacity(rows * cols * 6)
    let zeroN = Vec3(0, 0, 0)
    for r in 0...rows {
      let v = Float(r) / Float(rows)
      let chord = 1.0 - v + 0.08 * sin(v * Float.pi)
      let sinV = sin(v * Float.pi)
      for c in 0...cols {
        let u = Float(c) / Float(cols)
        let x = -u * chord
        let y = v
        let z = 0.14 * sin(u * Float.pi) * sinV * (1.0 - 0.25 * v)
        vertices.append(VertexPNU(position: Vec3(x, y, z), normal: zeroN, uv: Vec2(u, v)))
      }
    }
    let rowStride = cols + 1
    for r in 0..<rows {
      for c in 0..<cols {
        let a = UInt32(r * rowStride + c)
        let b = a + 1
        let d = a + UInt32(rowStride)
        let e = d + 1
        indices.append(contentsOf: [a, b, e, a, e, d])
      }
    }
    var mesh = MeshData(vertices: vertices, indices: indices)
    mesh.computeVertexNormals()
    return mesh
  }

  /// Lathed, scalloped 96x48 hot air balloon envelope split into 5 single-color
  /// `MeshData` parts (sharing smooth normals computed on the full envelope) so
  /// `CityRenderer` can draw it with the standard `VertexPNU` + `InstanceData` pipeline.
  static func makeBalloonEnvelopeMeshes() -> [MotionColoredMesh] {
    let profileSteps = 48
    let profileCount = profileSteps + 1
    let segments = 96

    var profile: [Vec2] = []
    profile.reserveCapacity(profileCount)
    for j in 0...profileSteps {
      let a = (Float(j) / Float(profileSteps)) * Float.pi
      let ca = cos(a)
      profile.append(Vec2(sin(a) * (0.62 - 0.14 * ca), 0.09 - 0.82 * ca))
    }

    var fullVerts: [VertexPNU] = []
    fullVerts.reserveCapacity((segments + 1) * profileCount)
    let zeroN = Vec3(0, 0, 0)
    for i in 0...segments {
      let u = Float(i) / Float(segments)
      let phi = u * Float.pi * 2.0
      let sp = sin(phi)
      let cp = cos(phi)
      let scale = 1.0 - 0.028 * cos((Float(i) / 6.0) * Float.pi * 2.0)
      for j in 0...profileSteps {
        let pt = profile[j]
        let v = Float(j) / Float(profileSteps)
        let pos = Vec3(pt.x * sp * scale, pt.y, pt.x * cp * scale)
        fullVerts.append(VertexPNU(position: pos, normal: zeroN, uv: Vec2(u, v)))
      }
    }

    var fullIndices: [UInt32] = []
    fullIndices.reserveCapacity(segments * profileSteps * 6)
    for i in 0..<segments {
      for j in 0..<profileSteps {
        let base = UInt32(j + i * profileCount)
        let a = base
        let b = base + UInt32(profileCount)
        let c = b + 1
        let d = base + 1
        fullIndices.append(contentsOf: [a, b, d, c, d, b])
      }
    }

    var fullMesh = MeshData(vertices: fullVerts, indices: fullIndices)
    fullMesh.computeVertexNormals()
    // Blend the phi = 0 and phi = 2*pi seam normals to avoid a shading crease.
    let seamOffset = segments * profileCount
    for j in 0...profileSteps {
      let avg = vec3Normalize(fullMesh.vertices[j].normal + fullMesh.vertices[seamOffset + j].normal)
      fullMesh.vertices[j].normal = avg
      fullMesh.vertices[seamOffset + j].normal = avg
    }

    var colorToBucket: [UInt32: Int] = [:]
    for (idx, hex) in kBalloonEnvelopeColors.enumerated() {
      colorToBucket[hex] = idx
    }
    var bucketVerts = Array(repeating: [VertexPNU](), count: kBalloonEnvelopeColors.count)
    var bucketIndices = Array(repeating: [UInt32](), count: kBalloonEnvelopeColors.count)
    var bucketRemap = Array(repeating: [Int: UInt32](), count: kBalloonEnvelopeColors.count)

    func appendVertex(_ bucket: Int, _ origIdx: Int) -> UInt32 {
      if let existing = bucketRemap[bucket][origIdx] {
        return existing
      }
      let next = UInt32(bucketVerts[bucket].count)
      bucketVerts[bucket].append(fullMesh.vertices[origIdx])
      bucketRemap[bucket][origIdx] = next
      return next
    }

    for i in 0..<segments {
      let gore = i / 6
      for j in 0..<profileSteps {
        let hex: UInt32
        if j < 5 {
          hex = 0x3b333d
        } else if j >= 26 && j <= 31 && (gore + j) % 2 == 0 {
          hex = 0xfff8e6
        } else if j > 43 {
          hex = 0xff5536
        } else {
          hex = kBalloonGorePalette[gore % kBalloonGorePalette.count]
        }
        guard let bucket = colorToBucket[hex] else { continue }
        let a = j + i * profileCount
        let b = a + profileCount
        let c = b + 1
        let d = a + 1
        let ia = appendVertex(bucket, a)
        let ib = appendVertex(bucket, b)
        let ic = appendVertex(bucket, c)
        let id = appendVertex(bucket, d)
        bucketIndices[bucket].append(contentsOf: [ia, ib, id, ic, id, ib])
      }
    }

    var result: [MotionColoredMesh] = []
    result.reserveCapacity(kBalloonEnvelopeColors.count)
    for (idx, hex) in kBalloonEnvelopeColors.enumerated() {
      result.append(
        MotionColoredMesh(
          name: "balloonEnvelope\(idx)",
          color: hex,
          mesh: MeshData(vertices: bucketVerts[idx], indices: bucketIndices[idx]),
          doubleSided: false,
          unlit: false
        )
      )
    }
    return result
  }

  /// Open-ended throat skirt collar for the sightseeing balloon (render double-sided).
  static func makeBalloonSkirtMesh() -> MeshData {
    Primitives.cylinder(
      radiusTop: 0.19,
      radiusBottom: 0.21,
      height: 0.07,
      radialSegments: 16,
      heightSegments: 1,
      openEnded: true
    )
  }

  /// Burner flame cone for the sightseeing balloon (render unlit).
  static func makeBalloonFlameMesh() -> MeshData {
    Primitives.cone(radius: 0.055, height: 0.16, radialSegments: 8)
  }

  // MARK: Train Schedule

  /// Piecewise station-to-station train schedule with smooth braking, station
  /// dwell pauses, and through-running across intermediate stations.
  static func trainMotion(
    _ path: TransportPath,
    _ t: Float,
    _ rate: Float,
    _ r: Float,
    _ halfLength: Float
  ) -> TrainMotionResult {
    let d = path.length
    let minPos: Float = path.loop ? 0 : min(halfLength, d * 0.5)
    let maxPos: Float = path.loop ? d : max(minPos, d - halfLength)
    let span: Float = max(Float(0.2), maxPos - minPos)
    guard let rawStops = path.stops, !rawStops.isEmpty else {
      let p = positiveModF(r * 172.0 + t * rate, path.loop ? span : 2.0 * span)
      let forward = path.loop || p < span
      let pos = (forward ? p : 2.0 * span - p) + minPos
      return TrainMotionResult(pos: pos, forward: forward, stopped: false)
    }

    var stops: [Float] = []
    stops.reserveCapacity(rawStops.count)
    for s in rawStops {
      let clamped = path.loop ? positiveModF(s, d) : clampF(s, minPos, maxPos)
      if !stops.contains(where: { abs($0 - clamped) < 0.15 }) {
        stops.append(clamped)
      }
    }
    stops.sort()

    struct Segment {
      var from: Float
      var to: Float
      var forward: Bool
      var duration: Float
      var dwell: Bool
    }
    var segs: [Segment] = []
    func pushMove(_ from: Float, _ to: Float, _ forward: Bool) {
      let dist = abs(to - from)
      if dist < 1e-4 { return }
      // Slight extra time for smooth deceleration/acceleration around stops.
      segs.append(
        Segment(from: from, to: to, forward: forward, duration: dist / rate + 0.35, dwell: false)
      )
    }
    func pushDwell(_ at: Float, _ forward: Bool) {
      segs.append(
        Segment(from: at, to: at, forward: forward, duration: kStationDwell, dwell: true)
      )
    }

    if path.loop {
      for k in 0..<stops.count {
        let a = stops[k]
        let next = stops[(k + 1) % stops.count]
        let target = next > a ? next : next + d
        pushDwell(a, true)
        pushMove(a, target, true)
      }
    } else {
      var forwardPoints: [Float] = [minPos]
      for s in stops where s > minPos + 0.05 && s < maxPos - 0.05 {
        forwardPoints.append(s)
      }
      forwardPoints.append(maxPos)
      let startHasStop = stops.contains { abs($0 - minPos) <= 0.15 }
      let endHasStop = stops.contains { abs($0 - maxPos) <= 0.15 }
      if startHasStop { pushDwell(minPos, true) }
      let lastIdx = forwardPoints.count - 1
      for k in 0..<lastIdx {
        pushMove(forwardPoints[k], forwardPoints[k + 1], true)
        if k + 1 < lastIdx { pushDwell(forwardPoints[k + 1], true) }
      }
      if endHasStop { pushDwell(maxPos, false) }
      for k in stride(from: lastIdx, to: 0, by: -1) {
        pushMove(forwardPoints[k], forwardPoints[k - 1], false)
        if k - 1 > 0 { pushDwell(forwardPoints[k - 1], false) }
      }
    }

    var total: Float = 0
    for seg in segs { total += seg.duration }
    if total <= 0 {
      return TrainMotionResult(pos: minPos, forward: true, stopped: true)
    }
    var rem = positiveModF(t + r * 37.0, total)
    for seg in segs {
      if rem <= seg.duration {
        if seg.dwell {
          return TrainMotionResult(pos: seg.from, forward: seg.forward, stopped: true)
        }
        let u = clampF(rem / seg.duration, 0, 1)
        // Smooth ease-in / ease-out so the train brakes cleanly into stations.
        let eased = u * u * (3.0 - 2.0 * u)
        let raw = seg.from + (seg.to - seg.from) * eased
        return TrainMotionResult(
          pos: path.loop ? positiveModF(raw, d) : raw,
          forward: seg.forward,
          stopped: false
        )
      }
      rem -= seg.duration
    }
    return TrainMotionResult(pos: minPos, forward: true, stopped: false)
  }

  // MARK: Refresh and Update

  private func clearRecipe() {
    let keys = Array(recipe.data.keys)
    for key in keys {
      recipe.data[key]?.instances.removeAll(keepingCapacity: true)
    }
    recipe.lift = 0
    recipe.pitch = nil
  }

  func refresh(_ city: City, _ list: [Recipe]) {
    self.city = city
    skyLife.refresh(city)
    orcas.refresh(city)
    ships.refresh(city)
    let tId = ObjectIdentifier(city.terrain)
    let tName = city.terrainId.isEmpty ? "azure" : city.terrainId
    if waterTerrainId != tId || waterTerrainName != tName {
      waterTerrainId = tId
      waterTerrainName = tName
      waterFeatures = isAzure(city) ? nil : buildWaterFeatures(city)
    }

    wheel = list.first(where: { $0.wheel != nil })?.wheel

    var samples: [RoadSample] = []
    for chunk in list {
      for road in chunk.roads {
        let x = road.x
        let z = road.z
        let r = road.r
        let kind = road.kind
        let i = z * kGridN + x
        let level = kind == 15 ? city.elevatedTraffic.safe(i) : city.traffic.safe(i)
        // Empty infrastructure generates no commuters. At most 175 representative
        // cars, biased toward busy streets.
        let amount =
          (city.bus.safe(i) != 0 ? 1.0 : 0.0) + (level > 0 ? 0.06 + Double(level) * 0.022 : 0.0)
        var k = 0
        while Double(k) < amount {
          if Double(k) + Double(r) < amount {
            let nr = Float((Double(r) + Double(k) * 0.43).truncatingRemainder(dividingBy: 1.0))
            let score = Double(level) * (0.35 + cityHash(x, z, k))
            samples.append(RoadSample(x: x, z: z, r: nr, kind: kind, score: score))
          }
          k += 1
        }
      }
    }

    samples.sort { $0.score > $1.score }
    routes.removeAll(keepingCapacity: true)
    for sample in samples.prefix(175) {
      let carRoute = makeCarRoute(city, sample)
      if carRoute.high > carRoute.low {
        routes.append(.car(carRoute))
      }
    }

    var origins: [Int] = []
    for chunk in list {
      for tr in chunk.trains {
        origins.append(
          tr.z * kGridN + tr.x + (tr.kind == 46 || tr.kind == 62 ? 2 * kGridLen : 0)
        )
      }
    }
    for chunk in list {
      for m in chunk.metro {
        let j = m.z * kGridN + m.x + (m.kind == 46 || m.kind == 62 ? 2 * kGridLen : 0)
        origins.append(city.portals.safe(j) != 0 ? j : j + kGridLen)
      }
    }
    for line in TransportRoutes.trainLines(city, origins) {
      routes.append(.train(line))
    }

    rotors.removeAll(keepingCapacity: true)
    for chunk in list {
      rotors.append(contentsOf: chunk.rotors)
    }

    // Estimate view focus from visible detailed chunks for distance LOD.
    var sx: Float = 0
    var sz: Float = 0
    var sw: Float = 0
    var nearCount = 0
    for chunk in list {
      if chunk.lod == 0 { nearCount += 1 }
      let weight: Float = chunk.lod == 0 ? 4 : (chunk.lod == 1 ? 2 : 1)
      if let firstRoad = chunk.roads.first {
        sx += Float(firstRoad.x) * weight
        sz += Float(firstRoad.z) * weight
        sw += weight
      } else if let firstRotor = chunk.rotors.first {
        sx += Float(firstRotor.x) * weight
        sz += Float(firstRotor.z) * weight
        sw += weight
      } else if let firstRail = (chunk.metro.isEmpty ? chunk.trains.first : chunk.metro.first) {
        sx += Float(firstRail.x) * weight
        sz += Float(firstRail.z) * weight
        sw += weight
      }
    }
    focusX = sw > 0 ? sx / sw : Float(city.center?.x ?? kGridMid)
    focusZ = sw > 0 ? sz / sw : Float(city.center?.z ?? kGridMid)
    hasDetail = list.isEmpty || nearCount > 0

    if list.isEmpty {
      hullInstances.removeAll(keepingCapacity: true)
      sailInstances.removeAll(keepingCapacity: true)
      undergroundTrains.removeAll(keepingCapacity: true)
      clearRecipe()
    }

    if rotors.count > 120 {
      let fx = focusX
      let fz = focusZ
      activeRotors = Array(
        rotors.sorted { a, b in
          let da = (Float(a.x) - fx) * (Float(a.x) - fx) + (Float(a.z) - fz) * (Float(a.z) - fz)
          let db = (Float(b.x) - fx) * (Float(b.x) - fx) + (Float(b.z) - fz) * (Float(b.z) - fz)
          return da < db
        }.prefix(120)
      )
    } else {
      activeRotors = rotors
    }
  }

  func update(t: Float, mode: String, transit: Bool, night: Float = 0, trainsOnly: Bool = false) {
    clearRecipe()
    hullInstances.removeAll(keepingCapacity: true)
    sailInstances.removeAll(keepingCapacity: true)
    undergroundTrains.removeAll(keepingCapacity: true)
    balloonEnvelopeInstances.removeAll(keepingCapacity: true)
    balloonSkirtInstance = nil
    balloonFlameInstance = nil

    let b = recipe
    let nightAmt = clampF(night, 0, 1)
    let lightsOn = nightAmt > 0.05
    let headColor: UInt32
    let tailColor: UInt32
    if lightsOn {
      let k = min(Float(1), (nightAmt - 0.05) / 0.55)
      headColor = lerpLinearToHex(kDayHeadLinear, kNightHeadLinear, k)
      tailColor = lerpLinearToHex(kDayTailLinear, kNightTailLinear, k)
    } else {
      headColor = 0xcdd6c2
      tailColor = 0x9a1e1d
    }

    let flat2D = mode == "2D"
    let fx = focusX
    let fz = focusZ
    let azure = isAzure(city)
    let terrain = terrainOf(city)

    // Commuter vehicles, buses, and trains.
    if let city = city {
      for rObj in routes {
        let path: TransportPath
        let r: Float
        let rail: Bool
        let metro: Bool
        let kind: Int
        let bus: Bool
        let carInfo: CarRoute?

        switch rObj {
        case .car(let cr):
          if trainsOnly { continue }
          path = cr.path
          r = cr.r
          rail = false
          metro = false
          kind = cr.t
          bus = cr.bus
          carInfo = cr
        case .train(let tl):
          path = tl.path
          r = tl.r
          rail = tl.rail
          metro = tl.metro
          kind = 0
          bus = false
          carInfo = nil
        }

        if metro && !transit { continue }
        let d = path.length
        let isTrain = rail || metro
        let speedMul: Float =
          isTrain
          ? 2.85 * (1.0 + path.express * 1.22 + path.maglev * 1.25)
          : (kind >= 14 ? 1.85 : (bus ? 0.92 : 1.0))
        let rate = (0.52 + r * 0.32) * speedMul
        let cars = d >= 8 ? 3 : (d >= 4 ? 2 : 1)
        let halfLength: Float = isTrain ? (Float(cars) * 0.71 - 0.07) * 0.5 : 0
        let forward: Bool
        let pos: Float
        if isTrain {
          let tm = MotionSystem.trainMotion(path, t, rate, r, halfLength)
          forward = tm.forward
          pos = tm.pos
        } else {
          let span = path.loop ? d : max(Float(0.2), d - 2.0 * halfLength)
          let cyclic = path.loop || kind == 12
          let p = positiveModF(r * 172.0 + t * rate, cyclic ? span : 2.0 * span)
          forward = cyclic || p < span
          pos = (forward ? p : 2.0 * span - p) + (path.loop ? 0 : halfLength)
        }
        let sample = TransportRoutes.pointOnPath(path, pos, forward, city)
        let heading = sample.heading
        let dx = sample.x - fx
        let dz = sample.z - fz
        let dist2 = dx * dx + dz * dz
        if dist2 > 3600 { continue }
        let lod = (flat2D || !hasDetail || dist2 > 1400) ? 2 : (dist2 > 480 ? 1 : 0)

        if isTrain {
          if transit {
            let halfCars = Float(cars - 1) * 0.5
            let dirSign: Float = forward ? 1 : -1
            let isFast = path.express > 0
            for k in 0..<cars {
              let car = TransportRoutes.pointOnPath(
                path,
                pos + (halfCars - Float(k)) * 0.71 * dirSign,
                forward,
                city
              )
              undergroundTrains.append(MotionTrain(point: car, fast: isFast))
            }
          }
          if metro || trainsOnly { continue }
          drawTrain(
            b,
            city,
            path,
            pos,
            forward,
            rail ? 0.108 : 0.04,
            cars,
            metro,
            lod,
            lightsOn,
            headColor,
            tailColor
          )
          continue
        }

        guard let cr = carInfo else { continue }
        let c = cos(heading)
        let s = sin(heading)
        let along = abs(c) > 0.707
        let mx = Int(floor(sample.x + 0.5))
        let mz = Int(floor(sample.z + 0.5))
        let deck =
          (mx >= 0 && mx < kGridN && mz >= 0 && mz < kGridN)
          ? city.type.safe(mz * kGridN + mx)
          : 0
        // Vehicles vanish cleanly while driving through high-hill road tunnels.
        if !sample.elevated && GradedRoad.isHillTunnel(city, mx, mz, deck) { continue }
        let lane: Float
        if bus {
          lane = 0.132
        } else if sample.elevated {
          lane = cr.variantHash > 0.5 ? 0.307 : 0.115
        } else if deck == 47 {
          let laneIdx = ((Int(floor(cr.variantHash * 4.0)) % 4) + 4) % 4
          lane = kMegaHighwayLanes[laneIdx]
        } else {
          lane = RoadTransitions.laneOffset(city, sample.x, sample.z, along, cr.variantHash)
        }
        let x = sample.x + s * lane
        let z = sample.z + c * lane
        let height =
          sample.elevated
          ? FreewayRender.freewayHeight(city, sample.x, sample.z, along)
          : TransportRender.roadHeight(city, sample.x, sample.z, along)
        let groundY = max(Float(0), terrain.elevationF(sample.x, sample.z))
        let y: Float = groundY + (!sample.elevated && deck == 1 ? 0.054 : 0.07) + height
        // Tilt the full vehicle (including lights and wheels) with the deck or hillside grade.
        if height > 0 {
          let before: Float
          let after: Float
          if sample.elevated {
            before = FreewayRender.freewayHeight(
              city, sample.x - 0.025 * c, sample.z + 0.025 * s, along
            )
            after = FreewayRender.freewayHeight(
              city, sample.x + 0.025 * c, sample.z - 0.025 * s, along
            )
          } else {
            before = TransportRender.roadHeight(
              city, sample.x - 0.025 * c, sample.z + 0.025 * s, along
            )
            after = TransportRender.roadHeight(
              city, sample.x + 0.025 * c, sample.z - 0.025 * s, along
            )
          }
          if abs(after - before) > 0.001 {
            b.pitch = RecipePitch(
              axis: Vec3(s, 0, c),
              angle: atan((after - before) / 0.05),
              x: x,
              y: y,
              z: z
            )
          }
        } else if groundY > 0.02 {
          let before = max(Float(0), terrain.elevationF(sample.x - 0.12 * c, sample.z + 0.12 * s))
          let after = max(Float(0), terrain.elevationF(sample.x + 0.12 * c, sample.z - 0.12 * s))
          if abs(after - before) > 0.004 {
            b.pitch = RecipePitch(
              axis: Vec3(s, 0, c),
              angle: atan((after - before) / 0.24),
              x: x,
              y: y,
              z: z
            )
          }
        }
        if bus {
          drawBus(b, x, y, z, heading, c, s, lod, lightsOn, headColor, tailColor)
        } else {
          drawVehicle(
            b, x, y, z, heading, c, s, kind, cr.paint, cr.variantHash, lod, lightsOn,
            headColor, tailColor
          )
        }
        b.pitch = nil
      }
    }

    // The subway canvas consumes only the carriage positions. No surface meshes are visible.
    if trainsOnly { return }

    // Wind turbine rotors and subtle aviation beacon.
    for rotor in activeRotors {
      let rx = Float(rotor.x)
      let rz = Float(rotor.z)
      let dx = rx - fx
      let dz = rz - fz
      let dist2 = dx * dx + dz * dz
      let gy = max(Float(0), terrain.elevationF(rx, rz))
      b.add("leaf", rx, gy + 2.0, rz + 0.215, 0.158, 0.158, 0.16, kWhite)
      for k in 0..<3 {
        let a = t * 1.45 + rx + (2.0 * Float.pi * Float(k)) / 3.0
        let q = quatFromAxisAngle(kZAxis, a)
        b.add(
          "leaf",
          rx + cos(a) * 0.59,
          gy + 2.0 + sin(a) * 0.59,
          rz + 0.209,
          1.18,
          0.106,
          0.057,
          kWhite,
          0,
          q
        )
      }
      if dist2 < 1800 && (lightsOn || dist2 < 700) {
        let pulse = 0.5 + 0.5 * sin(t * 2.6 + rx * 0.7 + rz * 0.3)
        if pulse > 0.45 {
          b.add(
            "lamp",
            rx,
            gy + 2.11,
            rz + 0.12,
            0.048,
            0.048,
            0.048,
            lightsOn ? 0xff2b22 : 0xd83832
          )
        }
      }
    }

    var features = waterFeatures
    if !azure && features == nil {
      waterTerrainId = city.map { ObjectIdentifier($0.terrain) }
      waterTerrainName = city.flatMap { $0.terrainId.isEmpty ? nil : $0.terrainId } ?? "azure"
      let built = buildWaterFeatures(city)
      waterFeatures = built
      features = built
    }

    // Sailboats along river/bay (Azure) or open water bodies on other maps.
    if azure {
      let midF = Float(kGridMid)
      for i in -7...7 {
        let fi = Float(i)
        // Shift i=0 boat east of the marina/bridge zone or keep well south in channel.
        let baseX = midF + fi * 9.6 + (i == 0 ? 2.4 : 2.1)
        let omega: Float = 0.052 + Float(i % 3) * 0.006
        let amp: Float = 1.6
        let phase = t * omega + fi * 2.9
        var bx = baseX + sin(phase) * amp
        let vx = cos(phase) * amp * omega

        // Avoid bridge piers around x=78 and marina x=80..87, z=84..86.
        if bx > 76.5 && bx < 79.4 {
          bx = bx < 78.0 ? 76.4 : 79.6
        }
        let rz = riverF(bx)
        var bz = rz + cos(fi * 4.0 + t * 0.03) * 0.68
        if bx > 78.2 && bx < 89.0 {
          bz = max(bz, max(rz + 0.52, Float(87.6)))
        }
        // Approximate river tangent derivative for bow alignment.
        let drz = (riverF(bx + 0.2) - riverF(bx - 0.2)) / 0.4
        let vz = drz * vx - sin(fi * 4.0 + t * 0.03) * 0.68 * 0.03

        if !inMarinaOrBridge(bx, bz) {
          placeBoat(
            b: b,
            terrain: terrain,
            t: t,
            flat2D: flat2D,
            lightsOn: lightsOn,
            fx: fx,
            fz: fz,
            bx: bx,
            bz: bz,
            vx: vx,
            vz: vz,
            s: 0.76 + cityHashF(i, 26) * 0.36,
            idx: i,
            hullCol: kHullColors[abs(i) % kHullColors.count],
            sailCol: kSailAccents[abs(i + 2) % kSailAccents.count]
          )
        }
      }

      // Open-bay sailboats in the SE sea.
      for (j, cx, cz, rx, rz, s) in kBayBoats {
        let ang = t * (0.065 + Float(j % 3) * 0.01) + Float(j) * 1.7
        let bx = cx + cos(ang) * rx
        let bz = cz + sin(ang) * rz
        let vx = -sin(ang) * rx
        let vz = cos(ang) * rz
        placeBoat(
          b: b,
          terrain: terrain,
          t: t,
          flat2D: flat2D,
          lightsOn: lightsOn,
          fx: fx,
          fz: fz,
          bx: bx,
          bz: bz,
          vx: vx,
          vz: vz,
          s: s,
          idx: j,
          hullCol: kHullColors[j % kHullColors.count],
          sailCol: kSailAccents[j % kSailAccents.count]
        )
      }
    } else if let features = features {
      for bInfo in features.boats {
        let ang = t * bInfo.omega + bInfo.phase
        let lx = cos(ang) * bInfo.rx
        let lz = sin(ang) * bInfo.rz
        let bx = bInfo.cx + lx * bInfo.cosT - lz * bInfo.sinT
        let bz = bInfo.cz + lx * bInfo.sinT + lz * bInfo.cosT
        let dlx = -sin(ang) * bInfo.rx * bInfo.omega
        let dlz = cos(ang) * bInfo.rz * bInfo.omega
        let vx = dlx * bInfo.cosT - dlz * bInfo.sinT
        let vz = dlx * bInfo.sinT + dlz * bInfo.cosT
        placeBoat(
          b: b,
          terrain: terrain,
          t: t,
          flat2D: flat2D,
          lightsOn: lightsOn,
          fx: fx,
          fz: fz,
          bx: bx,
          bz: bz,
          vx: vx,
          vz: vz,
          s: bInfo.scale,
          idx: bInfo.idx,
          hullCol: kHullColors[bInfo.idx % kHullColors.count],
          sailCol: kSailAccents[(bInfo.idx + 2) % kSailAccents.count]
        )
      }
    }

    // Subtle seabird flocks over river bends and bay.
    let flocks = azure ? kAzureFlocks : (features?.flocks ?? kAzureFlocks)
    if !flat2D && hasDetail {
      for (f, fl) in flocks.enumerated() {
        let dx = fl.cx - fx
        let dz = fl.cz - fz
        let dist2 = dx * dx + dz * dz
        if dist2 > 2700 { continue }
        let birdLod = dist2 > 750 ? 1 : 0
        let ff = Float(f)
        for k in 0..<fl.count {
          let fk = Float(k)
          let phase = t * fl.speed + ff * 2.1 + fk * 0.42
          let bx = fl.cx + cos(phase) * fl.rx + sin(phase * 2.0) * 0.55
          let bz = fl.cz + sin(phase) * fl.rz + cos(phase * 1.7) * 0.35
          let vx = -sin(phase) * fl.rx + cos(phase * 2.0) * 1.1
          let vz = cos(phase) * fl.rz - sin(phase * 1.7) * 0.595
          let by = fl.y + sin(t * 0.9 + fk * 1.3) * 0.16 + Float(k % 3) * 0.12
          let heading = atan2(-vz, vx)
          // Alternate between wingbeats and graceful soaring glides.
          let glideWave = max(Float(0), sin(t * 0.7 + fk * 1.9 + ff))
          let flap = (0.28 + 0.36 * sin(t * 8.2 + fk * 2.4)) * (0.25 + 0.75 * glideWave)
          drawBird(b, bx, by, bz, heading, sin(phase) * 0.18, flap, birdLod)
        }
      }
    }

    // Waterfront observation wheel spokes and gondolas.
    if let wheelLod = wheel {
      WaterfrontRender.rotateWheel(b, wheelLod, t)
    }

    // Sightseeing hot air balloon with burner pulse and dusk/night lantern glow.
    let skyCx = Float(azure ? kGridMid : (city?.center?.x ?? kGridMid))
    let skyCz = Float(azure ? kGridMid : (city?.center?.z ?? kGridMid))
    balloon.visible = !flat2D
    if !flat2D {
      let bx = skyCx + 5.64 + sin(t * 0.038) * 1.15
      let bz = skyCz - 3.48 + cos(t * 0.055) * 0.65
      let groundY: Float = azure ? 0 : max(Float(0), terrain.elevationF(bx, bz))
      let pos = Vec3(bx, groundY + 5.63 + sin(0.31 * t) * 0.2, bz)
      let rot = quatFromEulerXYZ(sin(t * 0.42) * 0.035, t * 0.06, cos(t * 0.37) * 0.04)
      let model = mat4Compose(position: pos, rotation: rot, scale: Vec3(1, 1, 1))
      let burst = pow(max(Float(0), sin(t * 0.85)), 8.0)
      let glow = max(nightAmt * 0.45, burst * (0.45 + 0.55 * nightAmt))
      let flameVisible = burst > 0.12 || nightAmt > 0.15
      let flameScale = 0.65 + burst * 0.95 + nightAmt * 0.25
      let skirtMat = mat4Compose(
        position: pos + rot.act(Vec3(0, -0.71, 0)),
        rotation: rot,
        scale: Vec3(1, 1, 1)
      )
      let flameMat = mat4Compose(
        position: pos + rot.act(Vec3(0, -0.72, 0)),
        rotation: rot,
        scale: Vec3(repeating: flameScale)
      )

      balloon.position = pos
      balloon.rotation = rot
      balloon.modelMatrix = model
      balloon.glow = glow
      balloon.emissive = Vec3(glow * 0.75, glow * 0.34, glow * 0.08)
      balloon.flameVisible = flameVisible
      balloon.flameScale = flameScale
      balloon.skirtMatrix = skirtMat
      balloon.flameMatrix = flameMat

      for col in balloonEnvelopeLinearColors {
        balloonEnvelopeInstances.append(InstanceData(modelMatrix: model, color: col))
      }
      balloonSkirtInstance = InstanceData(modelMatrix: skirtMat, color: balloonSkirtLinearColor)
      if flameVisible {
        balloonFlameInstance = InstanceData(modelMatrix: flameMat, color: balloonFlameLinearColor)
      }

      // Emit standard-shape balloon gondola hardware directly into the reusable recipe.
      emitBalloonBox(b, pos, rot, Vec3(0, -0.81, 0), 0.12, 0.04, 0.12, 0x454f5e)
      emitBalloonBox(b, pos, rot, Vec3(0, -0.99, 0), 0.25, 0.18, 0.25, 0x9b5a2d)
      emitBalloonBox(b, pos, rot, Vec3(0, -0.895, 0), 0.275, 0.035, 0.275, 0x56311d)
      for (sbx, sbz) in kBalloonSandbags {
        emitBalloonBox(b, pos, rot, Vec3(sbx, -0.97, sbz), 0.04, 0.06, 0.03, 0xd8be8c)
      }
      for rope in balloonRopes {
        let wp = pos + rot.act(rope.mid)
        let wr = rot * rope.rot
        b.add("cylinder", wp.x, wp.y, wp.z, 0.015, rope.len, 0.015, 0x51372c, 0, wr)
      }
    } else {
      balloon.flameVisible = false
      balloon.glow = 0
      balloon.emissive = Vec3(0, 0, 0)
    }

    skyLife.update(
      t: t,
      nightAmt: nightAmt,
      flat2D: flat2D,
      cx: skyCx,
      cz: skyCz,
      elevFn: { x, z in terrain.elevationF(x, z) }
    )
    orcas.update(t: t, city: city, into: b)
    ships.update(t: t, nightAmt: nightAmt, city: city, into: b)
  }

  @inline(__always)
  private func emitBalloonBox(
    _ b: Recipe,
    _ origin: Vec3,
    _ rot: Quat,
    _ localPos: Vec3,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32
  ) {
    let wp = origin + rot.act(localPos)
    b.add("box", wp.x, wp.y, wp.z, w, h, d, color, 0, rot)
  }

  private func placeBoat(
    b: Recipe,
    terrain: Terrain,
    t: Float,
    flat2D: Bool,
    lightsOn: Bool,
    fx: Float,
    fz: Float,
    bx: Float,
    bz: Float,
    vx: Float,
    vz: Float,
    s: Float,
    idx: Int,
    hullCol: UInt32,
    sailCol: UInt32
  ) {
    if terrain.bankF(bx, bz) >= -0.3 { return }
    // Don't draw a mast through a player-built crossing, including rail.
    let zLo = Int(floor(bz - 0.55 + 0.5))
    let zHi = Int(floor(bz + 0.55 + 0.5))
    let xLo = Int(floor(bx - 0.55 + 0.5))
    let xHi = Int(floor(bx + 0.55 + 0.5))
    for z in stride(from: zLo, through: zHi, by: 1) {
      for x in stride(from: xLo, through: xHi, by: 1) {
        if x < 0 || x >= kGridN || z < 0 || z >= kGridN { return }
        if let city = city {
          let i = z * kGridN + x
          let tileType = city.type.safe(i)
          if city.over.safe(i) != 0
            || city.viaduct.safe(i) != 0
            || TransportRender.isRail(tileType)
            || TransportRender.isStreet(tileType)
          {
            return
          }
        }
      }
    }
    if hullInstances.count >= MotionSystem.maxHulls
      || sailInstances.count + 1 >= MotionSystem.maxSails
    {
      return
    }
    let dx = bx - fx
    let dz = bz - fz
    let dist2 = dx * dx + dz * dz
    if dist2 > 4200 { return }
    let boatLod = (flat2D || !hasDetail || dist2 > 1400) ? 2 : (dist2 > 500 ? 1 : 0)

    let fIdx = Float(idx)
    let heading = atan2(-vz, vx)
    let bob: Float = flat2D ? 0 : sin(t * 2.15 + fIdx * 1.7) * 0.015
    let pitch: Float = flat2D ? 0 : cos(t * 1.85 + fIdx * 2.3) * 0.035
    let heel: Float = flat2D ? 0 : 0.075 + sin(t * 1.35 + fIdx * 1.1) * 0.04
    let y: Float = -0.205 + bob

    let hc = cos(heading)
    let hs = sin(heading)

    let q = quatFromEulerYXZ(heel, heading, pitch)
    let hullMat = mat4Compose(
      position: Vec3(bx, y, bz),
      rotation: q,
      scale: Vec3(0.92 * s, s, 0.35 * s)
    )
    hullInstances.append(makeInstance(hullMat, hullCol))

    // Cabin deck and mast.
    b.add("box", bx, y + 0.08 * s, bz, 0.34 * s, 0.045 * s, 0.17 * s, 0xfaf7ef, 0, q)
    let mastOff = q.act(Vec3(0, 0.56 * s, 0))
    b.add(
      "cylinder",
      bx + mastOff.x,
      y + mastOff.y,
      bz + mastOff.z,
      0.02 * s,
      1.02 * s,
      0.02 * s,
      0x525e6d,
      0,
      q
    )

    // Boom and fluttering masthead pennant.
    let trim = sin(t * 0.7 + fIdx * 2.1) * 0.14
    let qMain = quatFromEulerYXZ(heel, heading + trim, pitch)
    if boatLod == 0 {
      let boomOff = qMain.act(Vec3(-0.2 * s, 0.2 * s, 0))
      b.add(
        "box",
        bx + boomOff.x,
        y + boomOff.y,
        bz + boomOff.z,
        0.44 * s,
        0.018 * s,
        0.018 * s,
        0x4b5563,
        0,
        qMain
      )

      let penOff = q.act(Vec3(-0.04 * s, 1.08 * s, 0))
      b.add(
        "box",
        bx + penOff.x,
        y + penOff.y,
        bz + penOff.z,
        0.08 * s,
        0.026 * s,
        0.008 * s,
        idx % 2 != 0 ? 0xee453f : 0xffb618,
        heading + sin(t * 6.5 + fIdx) * 0.22
      )
    }

    // Mainsail (aft of mast).
    let mainOff = qMain.act(Vec3(0.02 * s, 0.2 * s, 0))
    let mainMat = mat4Compose(
      position: Vec3(bx + mainOff.x, y + mainOff.y, bz + mainOff.z),
      rotation: qMain,
      scale: Vec3(0.47 * s, 0.86 * s, s)
    )
    sailInstances.append(makeInstance(mainMat, 0xfffdf6))

    // Foresail / jib (forward of mast).
    let qJib = quatFromEulerYXZ(-heel, heading + Float.pi + trim * 0.75, -pitch)
    let jibOff = qJib.act(Vec3(-0.04 * s, 0.17 * s, 0))
    let jibMat = mat4Compose(
      position: Vec3(bx + jibOff.x, y + jibOff.y, bz + jibOff.z),
      rotation: qJib,
      scale: Vec3(0.39 * s, 0.78 * s, 0.8 * s)
    )
    sailInstances.append(makeInstance(jibMat, sailCol))

    // Foam wake trail behind stern.
    if boatLod == 0 {
      for w in 0..<4 {
        let phase = positiveModF(t * 0.9 + fIdx * 0.37 + Float(w) * 0.25, 1.0)
        let back = -(0.46 + phase * 0.82) * s
        let spread = (0.04 + phase * 0.17) * s
        let fadeSize = (1.0 - phase * 0.55) * s
        let foamCol: UInt32 = w % 2 == 0 ? 0xf2fbff : 0xc6f3f8
        for side: Float in [-1, 1] {
          let lz = side * spread
          b.add(
            "box",
            bx + back * hc + lz * hs,
            -0.214,
            bz - back * hs + lz * hc,
            0.11 * fadeSize,
            0.008,
            0.036 * fadeSize,
            foamCol,
            heading + side * 0.24
          )
        }
      }
    }

    // Warm masthead lamp at dusk and night.
    if lightsOn {
      let lampOff = q.act(Vec3(0, 1.09 * s, 0))
      b.add(
        "lamp",
        bx + lampOff.x,
        y + lampOff.y,
        bz + lampOff.z,
        0.04 * s,
        0.04 * s,
        0.04 * s,
        0xffe088
      )
    }
  }
}
