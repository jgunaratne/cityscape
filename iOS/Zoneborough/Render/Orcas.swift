import Foundation
import simd

// MARK: Public Orca Types

struct OrcaPod: Equatable {
  var cx: Float
  var cz: Float
  var rx: Float
  var rz: Float
  var cosT: Float
  var sinT: Float
  var speed: Float
  var dir: Float
  var phase: Float
}

// MARK: File-Local Types and Constants

private struct OrcaMemberSpec {
  let scale: Float
  let bull: Bool
  let lat: Float
  let lag: Float
  let dive: Float
  let breach: Bool
}

private struct OrcaSpherePart {
  let localPos: Vec3
  let localRot: Quat
  let localScale: Vec3
  let color: Vec4
}

private struct OrcaRig {
  let scale: Float
  let bull: Bool
  let latOffset: Float
  let phaseLag: Float
  let divePhase: Float
  let canBreach: Bool
  let dorsalHeight: Float
  let dorsalPos: Vec3
  let dorsalRot: Quat
  let dorsalScale: Vec3
}

private struct OrcaCandidate {
  let x: Int
  let z: Int
  let score: Double
}

private let kWaterY: Float = -0.22
private let kMaxPods: Int = 3
private let kTwoPi: Float = .pi * 2.0
private let kZAxis = Vec3(0, 0, 1)

private let kBlackHex: UInt32 = 0x10151d
private let kWhiteHex: UInt32 = 0xf4f7fa
private let kSaddleHex: UInt32 = 0x8e9ba8
private let kRippleHex: UInt32 = 0xeef9ff
private let kSpoutHex: UInt32 = 0xf4fbff

private let kRippleLinear: Vec3 = srgbHexToLinear(kRippleHex)
private let kSpoutLinear: Vec3 = srgbHexToLinear(kSpoutHex)

private let kPodMembers: [OrcaMemberSpec] = [
  OrcaMemberSpec(scale: 1.08, bull: true, lat: 0, lag: 0, dive: 0, breach: false),
  OrcaMemberSpec(scale: 0.86, bull: false, lat: 0.62, lag: 0.22, dive: 1.35, breach: true),
  OrcaMemberSpec(scale: 0.58, bull: false, lat: -0.48, lag: 0.34, dive: 2.2, breach: true),
]

private let kPodLoopSizes: [(Float, Float)] = [
  (6.2, 3.4),
  (4.8, 2.2),
  (3.8, 1.5),
]

private let kPeduncleRot: Quat = quatFromAxisAngle(kZAxis, .pi * 0.5)
// Unit cone (radius 0.5, height 1) scaled before rotateZ(+pi/2) to match
// ConeGeometry(0.105, 0.36, 10).rotateZ(pi/2) with mesh.scale(1, 0.85, 0.65).
private let kPeduncleScale = Vec3(0.21 * 0.85, 0.36, 0.21 * 0.65)
private let kPedunclePos = Vec3(-0.16, 0, 0)

private let kFlukeSides: [(pos: Vec3, rot: Quat)] = [
  (Vec3(-0.34, 0.01, -0.1), quatFromYaw(0.45)),
  (Vec3(-0.34, 0.01, 0.1), quatFromYaw(-0.45)),
]

/// Shared unit-sphere (radius 0.5, diameter 1) body parts for an orca (forward is +X).
private let kOrcaSphereParts: [OrcaSpherePart] = {
  let blackRGB = srgbHexToLinear(kBlackHex)
  let whiteRGB = srgbHexToLinear(kWhiteHex)
  let saddleRGB = srgbHexToLinear(kSaddleHex)
  let black = Vec4(blackRGB.x, blackRGB.y, blackRGB.z, 1)
  let white = Vec4(whiteRGB.x, whiteRGB.y, whiteRGB.z, 1)
  let saddle = Vec4(saddleRGB.x, saddleRGB.y, saddleRGB.z, 1)

  var parts: [OrcaSpherePart] = []
  parts.reserveCapacity(9)

  // Streamlined torso: SphereGeometry(0.18) scaled (2.55, 0.92, 0.84).
  parts.append(
    OrcaSpherePart(
      localPos: Vec3(0, 0, 0),
      localRot: quatIdentity,
      localScale: Vec3(0.36 * 2.55, 0.36 * 0.92, 0.36 * 0.84),
      color: black
    )
  )

  // Crisp white belly and lower jaw: SphereGeometry(0.165) scaled (2.15, 0.58, 0.72).
  parts.append(
    OrcaSpherePart(
      localPos: Vec3(0.05, -0.068, 0),
      localRot: quatIdentity,
      localScale: Vec3(0.33 * 2.15, 0.33 * 0.58, 0.33 * 0.72),
      color: white
    )
  )

  // White oval eye patches, white flank patches, and paddle pectoral flippers.
  for s: Float in [-1, 1] {
    parts.append(
      OrcaSpherePart(
        localPos: Vec3(0.24, 0.055, s * 0.118),
        localRot: quatFromEulerXYZ(0, s * -0.24, -0.18),
        localScale: Vec3(0.104 * 1.75, 0.104 * 0.62, 0.104 * 0.32),
        color: white
      )
    )
    parts.append(
      OrcaSpherePart(
        localPos: Vec3(-0.14, -0.02, s * 0.125),
        localRot: quatFromEulerXYZ(0, 0, 0.25),
        localScale: Vec3(0.136 * 1.5, 0.136 * 0.68, 0.136 * 0.3),
        color: white
      )
    )
    parts.append(
      OrcaSpherePart(
        localPos: Vec3(0.08, -0.08, s * 0.2),
        localRot: quatFromEulerXYZ(s * 0.42, -s * 0.38, -0.12),
        localScale: Vec3(0.17 * 1.15, 0.17 * 0.22, 0.17 * 2.0),
        color: black
      )
    )
  }

  // Grey-white saddle patch right behind the dorsal fin: SphereGeometry(0.095).
  parts.append(
    OrcaSpherePart(
      localPos: Vec3(-0.17, 0.105, 0),
      localRot: quatIdentity,
      localScale: Vec3(0.19 * 1.25, 0.19 * 0.42, 0.19 * 0.92),
      color: saddle
    )
  )

  return parts
}()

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

private func makeOrcaRig(
  scale: Float,
  bull: Bool,
  latOffset: Float,
  phaseLag: Float,
  divePhase: Float,
  canBreach: Bool
) -> OrcaRig {
  // Tall dorsal fin (taller and straighter on adult bulls).
  let finH: Float = bull ? 0.38 : 0.24
  return OrcaRig(
    scale: scale,
    bull: bull,
    latOffset: latOffset,
    phaseLag: phaseLag,
    divePhase: divePhase,
    canBreach: canBreach,
    dorsalHeight: finH,
    dorsalPos: Vec3(-0.02, 0.12 + finH * 0.44, 0),
    dorsalRot: quatFromAxisAngle(kZAxis, bull ? 0.14 : 0.34),
    dorsalScale: Vec3(0.22 * 1.35, finH, 0.22 * 0.28)
  )
}

private func buildSeaMask(_ city: City) -> [UInt8] {
  var mask = [UInt8](repeating: 0, count: kGridLen)
  let terrain = terrainOf(city)
  var queue = [Int32](repeating: 0, count: kGridLen)
  var head = 0
  var tail = 0

  func push(_ x: Int, _ z: Int) {
    let i = z * kGridN + x
    if mask[i] != 0 || !terrain.water(x, z) { return }
    mask[i] = 1
    queue[tail] = Int32(i)
    tail += 1
  }

  for k in 0..<kGridN {
    push(k, 0)
    push(k, kGridN - 1)
    push(0, k)
    push(kGridN - 1, k)
  }

  while head < tail {
    let cur = Int(queue[head])
    head += 1
    let x = cur % kGridN
    let z = cur / kGridN
    if x > 0 { push(x - 1, z) }
    if x + 1 < kGridN { push(x + 1, z) }
    if z > 0 { push(x, z - 1) }
    if z + 1 < kGridN { push(x, z + 1) }
  }

  return mask
}

private func isClearSea(_ city: City, _ sea: [UInt8], _ x: Float, _ z: Float) -> Bool {
  let tx = Int(floor(x + 0.5))
  let tz = Int(floor(z + 0.5))
  if tx < 1 || tx >= kGridN - 1 || tz < 1 || tz >= kGridN - 1 { return false }
  let i = tz * kGridN + tx
  if sea[i] == 0 || !terrainOf(city).water(tx, tz) { return false }
  return city.type.safe(i) == 0 && city.over.safe(i) == 0 && city.viaduct.safe(i) == 0
}

private func loopFits(
  _ city: City,
  _ sea: [UInt8],
  _ cx: Float,
  _ cz: Float,
  _ rx: Float,
  _ rz: Float,
  _ cosT: Float,
  _ sinT: Float
) -> Bool {
  let terrain = terrainOf(city)
  let samples = 16
  for k in 0..<samples {
    let a = (Float(k) / Float(samples)) * kTwoPi
    let lx = cos(a) * rx
    let lz = sin(a) * rz
    let wx = cx + lx * cosT - lz * sinT
    let wz = cz + lx * sinT + lz * cosT
    // Stay strictly in deep, open sea (never small lakes or narrow rivers).
    if terrain.bank(Double(wx), Double(wz)) > -2.3 || !isClearSea(city, sea, wx, wz) {
      return false
    }
  }
  return true
}

private func findOrcaPods(_ city: City, _ sea: [UInt8]) -> [OrcaPod] {
  let terrain = terrainOf(city)
  let cx0 = Double(city.center?.x ?? kGridMid)
  let cz0 = Double(city.center?.z ?? kGridMid)

  var candidates: [OrcaCandidate] = []
  for z in stride(from: 8, through: kGridN - 9, by: 4) {
    for x in stride(from: 8, through: kGridN - 9, by: 4) {
      if sea[z * kGridN + x] == 0 { continue }
      let b = terrain.bank(x, z)
      if b < -2.6 {
        let dist = hypot(Double(x) - cx0, Double(z) - cz0)
        // Prefer wide open sea reasonably close to the coast.
        candidates.append(OrcaCandidate(x: x, z: z, score: min(6.0, -b) * 1.4 - dist * 0.045))
      }
    }
  }
  candidates.sort { $0.score > $1.score }

  var pods: [OrcaPod] = []
  for cand in candidates {
    if pods.count >= kMaxPods { break }
    let fx = Float(cand.x)
    let fz = Float(cand.z)
    if pods.contains(where: { p in
      let dx = p.cx - fx
      let dz = p.cz - fz
      return sqrt(dx * dx + dz * dz) < 26.0
    }) {
      continue
    }

    var placed = false
    for (rx, rz) in kPodLoopSizes {
      for a in 0..<4 {
        let theta = (Float(a) * .pi) / 4.0
        let cosT = cos(theta)
        let sinT = sin(theta)
        if loopFits(city, sea, fx, fz, rx, rz, cosT, sinT) {
          let idx = pods.count
          pods.append(
            OrcaPod(
              cx: fx,
              cz: fz,
              rx: rx,
              rz: rz,
              cosT: cosT,
              sinT: sinT,
              speed: 0.14 + Float(idx % 2) * 0.025,
              dir: idx % 2 == 0 ? 1.0 : -1.0,
              phase: Float(idx) * 2.1
            )
          )
          placed = true
          break
        }
      }
      if placed { break }
    }
  }
  return pods
}

// MARK: OrcaPods

/// Animated open-sea orca pods. Emits dorsal fins, tail peduncles, and flukes
/// into a caller-supplied `Recipe` (`"cone"` and `"box"`), smooth body spheres
/// into `sphereInstances`, and translucent unlit surface ripples and blowhole
/// spouts (with per-instance opacity in `color.w`) into `rippleInstances` and
/// `spoutInstances`.
final class OrcaPods {
  static let maxPods: Int = kMaxPods
  static let membersPerPod: Int = 3
  static let maxOrcas: Int = kMaxPods * 3
  static let maxSpheres: Int = maxOrcas * 9
  static let maxRipples: Int = maxOrcas
  static let maxSpouts: Int = maxOrcas

  private(set) var pods: [OrcaPod] = []
  private(set) var sphereInstances: [InstanceData] = []
  private(set) var rippleInstances: [InstanceData] = []
  private(set) var spoutInstances: [InstanceData] = []

  private let rigs: [OrcaRig]
  private var seaMask: [UInt8]?
  private weak var lastCity: City?
  private weak var lastTerrain: Terrain?
  private var lastRev: Int = -1

  init() {
    var built: [OrcaRig] = []
    built.reserveCapacity(OrcaPods.maxOrcas)
    for p in 0..<kMaxPods {
      for m in kPodMembers {
        built.append(
          makeOrcaRig(
            scale: m.scale,
            bull: m.bull,
            latOffset: m.lat,
            phaseLag: m.lag,
            divePhase: m.dive + Float(p) * 1.7,
            canBreach: m.breach
          )
        )
      }
    }
    self.rigs = built
    sphereInstances.reserveCapacity(OrcaPods.maxSpheres)
    rippleInstances.reserveCapacity(OrcaPods.maxRipples)
    spoutInstances.reserveCapacity(OrcaPods.maxSpouts)
  }

  // MARK: Custom Mesh Builders

  /// Unit-diameter smooth sphere (radius 0.5) for orca torso, belly, patches, and flippers.
  static func makeSphereMesh() -> MeshData {
    Primitives.sphere(radius: 0.5, widthSegments: 16, heightSegments: 12)
  }

  /// Horizontal water-surface foam ripple ring matching
  /// `RingGeometry(0.16, 0.25, 18).rotateX(-pi / 2)`. Render unlit, double-sided,
  /// alpha-blended with depth writes disabled using `InstanceData.color.w`.
  static func makeRippleMesh() -> MeshData {
    let innerRadius: Float = 0.16
    let outerRadius: Float = 0.25
    let thetaSegments = 18
    let strideCount = thetaSegments + 1

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(strideCount * 2)
    indices.reserveCapacity(thetaSegments * 6)

    for radius in [innerRadius, outerRadius] {
      for i in 0...thetaSegments {
        let seg = (Float(i) / Float(thetaSegments)) * kTwoPi
        let x = radius * cos(seg)
        let y = radius * sin(seg)
        let uv = Vec2((x / outerRadius + 1.0) * 0.5, (y / outerRadius + 1.0) * 0.5)
        vertices.append(VertexPNU(position: Vec3(x, y, 0), normal: Vec3(0, 0, 1), uv: uv))
      }
    }

    for i in 0..<thetaSegments {
      let a = UInt32(i)
      let b = UInt32(i + strideCount)
      let c = UInt32(i + strideCount + 1)
      let d = UInt32(i + 1)
      indices.append(a)
      indices.append(b)
      indices.append(d)
      indices.append(b)
      indices.append(c)
      indices.append(d)
    }

    var mesh = MeshData(vertices: vertices, indices: indices)
    mesh.rotateX(-.pi * 0.5)
    return mesh
  }

  /// Inverted misty blowhole spout cone matching
  /// `ConeGeometry(0.09, 0.28, 8).rotateX(pi)`. Render unlit, alpha-blended
  /// with depth writes disabled using `InstanceData.color.w`.
  static func makeSpoutMesh() -> MeshData {
    var mesh = Primitives.cone(radius: 0.09, height: 0.28, radialSegments: 8)
    mesh.rotateX(.pi)
    return mesh
  }

  // MARK: Refresh and Update

  func refresh(_ city: City?) {
    guard let city = city else {
      pods.removeAll(keepingCapacity: true)
      lastCity = nil
      lastTerrain = nil
      lastRev = -1
      return
    }
    let terrain = city.terrain
    if city === lastCity && terrain === lastTerrain && city.revision == lastRev {
      return
    }
    if terrain !== lastTerrain || seaMask == nil {
      seaMask = buildSeaMask(city)
    }
    lastCity = city
    lastTerrain = terrain
    lastRev = city.revision
    if let mask = seaMask {
      pods = findOrcaPods(city, mask)
    } else {
      pods.removeAll(keepingCapacity: true)
    }
  }

  func update(t: Float, city: City?, into recipe: Recipe) {
    sphereInstances.removeAll(keepingCapacity: true)
    rippleInstances.removeAll(keepingCapacity: true)
    spoutInstances.removeAll(keepingCapacity: true)

    guard let city = city, let mask = seaMask, !pods.isEmpty else { return }

    let perPod = kPodMembers.count
    let cycleRate: Float = 0.62

    for p in 0..<min(kMaxPods, pods.count) {
      let pod = pods[p]
      for m in 0..<perPod {
        let rig = rigs[p * perPod + m]

        let a = (t * pod.speed - rig.phaseLag) * pod.dir + pod.phase
        let cosA = cos(a)
        let sinA = sin(a)
        let lx = cosA * pod.rx
        let lz = sinA * pod.rz
        let dlx = -sinA * pod.rx * pod.dir * pod.speed
        let dlz = cosA * pod.rz * pod.dir * pod.speed

        let vx = dlx * pod.cosT - dlz * pod.sinT
        let vz = dlx * pod.sinT + dlz * pod.cosT
        let spd = max(Float(0.01), sqrt(vx * vx + vz * vz))
        let nx = -vz / spd
        let nz = vx / spd

        let wx = pod.cx + lx * pod.cosT - lz * pod.sinT + nx * rig.latOffset
        let wz = pod.cz + lx * pod.sinT + lz * pod.cosT + nz * rig.latOffset

        if !isClearSea(city, mask, wx, wz) {
          continue
        }

        // Graceful surfacing / porpoising cycle, with an occasional playful breach.
        let u = t * cycleRate + rig.divePhase
        let cycleIdx = Int(floor(u / kTwoPi))
        let breaching = rig.canBreach && (((cycleIdx % 4) + 4) % 4 == 1)
        let s = sin(u)
        let c = cos(u)
        let amp: Float = breaching ? 0.34 : 0.16
        let baseY: Float = kWaterY - (breaching ? 0.08 : 0.12)
        let y = baseY + s * amp
        let vy = c * amp * cycleRate

        let yaw = atan2(-vz, vx)
        let pitch = clampF(atan2(vy, spd), -0.55, 0.6)
        let roll = pod.dir * 0.12 + (breaching && s > 0 ? sin(u * 2.0) * 0.18 : 0)

        let gs = rig.scale
        let groupPos = Vec3(wx, y, wz)
        let groupRot = quatFromEulerYXZ(roll, yaw, pitch)

        // Smooth sphere body parts.
        for part in kOrcaSphereParts {
          let wp = groupPos + groupRot.act(part.localPos * gs)
          let wr = groupRot * part.localRot
          let mat = mat4Compose(position: wp, rotation: wr, scale: part.localScale * gs)
          sphereInstances.append(InstanceData(modelMatrix: mat, color: part.color))
        }

        // Dorsal fin.
        let dorsalPos = groupPos + groupRot.act(rig.dorsalPos * gs)
        let dorsalRot = groupRot * rig.dorsalRot
        let dorsalScale = rig.dorsalScale * gs
        recipe.add(
          "cone",
          dorsalPos.x,
          dorsalPos.y,
          dorsalPos.z,
          dorsalScale.x,
          dorsalScale.y,
          dorsalScale.z,
          kBlackHex,
          0,
          dorsalRot
        )

        // Articulated tail stock and horizontal flukes.
        let tailAngle = sin(t * 4.4 + rig.divePhase) * 0.32
        let tailPos = groupPos + groupRot.act(Vec3(-0.34 * gs, 0, 0))
        let tailRot = groupRot * quatFromAxisAngle(kZAxis, tailAngle)

        let pedPos = tailPos + tailRot.act(kPedunclePos * gs)
        let pedRot = tailRot * kPeduncleRot
        let pedScale = kPeduncleScale * gs
        recipe.add(
          "cone",
          pedPos.x,
          pedPos.y,
          pedPos.z,
          pedScale.x,
          pedScale.y,
          pedScale.z,
          kBlackHex,
          0,
          pedRot
        )

        for fluke in kFlukeSides {
          let fp = tailPos + tailRot.act(fluke.pos * gs)
          let fr = tailRot * fluke.rot
          recipe.add(
            "box",
            fp.x,
            fp.y,
            fp.z,
            0.12 * gs,
            0.022 * gs,
            0.22 * gs,
            kBlackHex,
            0,
            fr
          )
        }

        // Expanding foam ripple ring while breaking the surface.
        let above = y + 0.1 * gs - kWaterY
        if above > -0.04 {
          let rawPulse = (u / kTwoPi).truncatingRemainder(dividingBy: 1.0)
          let pulse = rawPulse < 0 ? rawPulse + 1.0 : rawPulse
          let ringScale =
            (0.9 + max(Float(0), s) * (breaching ? 2.4 : 1.45) + pulse * 0.25) * gs
          let opacity = clampF((above + 0.04) * 2.1, 0, 0.68)
          if opacity > 0 {
            let mat = mat4Compose(
              position: Vec3(wx, kWaterY + 0.012, wz),
              rotation: quatIdentity,
              scale: Vec3(ringScale, 1, ringScale)
            )
            rippleInstances.append(
              InstanceData(
                modelMatrix: mat,
                color: Vec4(kRippleLinear.x, kRippleLinear.y, kRippleLinear.z, opacity)
              )
            )
          }
        }

        // Brief misty blowhole spout right as the orca crests on a normal breath.
        if !breaching && s > 0.72 && c > -0.35 {
          let k = (s - 0.72) / 0.28
          let opacity = 0.55 * k
          if opacity > 0 {
            let sp = (0.6 + k * 0.75) * gs
            let mat = mat4Compose(
              position: Vec3(
                wx + (vx / spd) * 0.16 * gs,
                kWaterY + (0.14 + k * 0.16) * gs,
                wz + (vz / spd) * 0.16 * gs
              ),
              rotation: quatIdentity,
              scale: Vec3(sp, sp * 1.15, sp)
            )
            spoutInstances.append(
              InstanceData(
                modelMatrix: mat,
                color: Vec4(kSpoutLinear.x, kSpoutLinear.y, kSpoutLinear.z, opacity)
              )
            )
          }
        }
      }
    }
  }
}
