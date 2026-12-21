import Foundation
import simd

// MARK: Public Ship Types

struct ShippingLane: Equatable {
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

private struct ContainerBox {
  let pos: Vec3
  let color: UInt32
}

private struct ShipRig {
  let hullColor: UInt32
  let hullLinear: Vec4
  let funnelColor: UInt32
  let containers: [ContainerBox]
}

private struct LaneCandidate {
  let x: Int
  let z: Int
  let score: Double
}

private let kWaterY: Float = -0.22
private let kMaxShips: Int = 4
private let kTwoPi: Float = .pi * 2.0
private let kWakeOpacity: Float = 0.38

private let kHullColors: [UInt32] = [0x1c2f4a, 0x263440, 0x1b4d4f, 0x3b2838]
private let kFunnelColors: [UInt32] = [0xe05232, 0x2386c8, 0xf0a824, 0x20947a]
private let kContainerColors: [UInt32] = [
  0xd94336, 0x2478bd, 0xeb8f24, 0x26947c, 0xf0ede4, 0x3d6385, 0xc9a227, 0x5c7d47,
]

private let kBootHex: UInt32 = 0xa62c24
private let kDeckHex: UInt32 = 0x54606c
private let kWhiteHex: UInt32 = 0xf4f6f8
private let kBridgeWinDayHex: UInt32 = 0x26435c
private let kBridgeWinNightHex: UInt32 = 0xffe49e
private let kMastheadHex: UInt32 = 0xfff6d6
private let kPortNavHex: UInt32 = 0xff3b30
private let kStarboardNavHex: UInt32 = 0x30e87a
private let kWakeHex: UInt32 = 0xeaf8ff

private let kWakeColor: Vec4 = {
  let rgb = srgbHexToLinear(kWakeHex)
  return Vec4(rgb.x, rgb.y, rgb.z, kWakeOpacity)
}()

private let kLaneSizes: [(Float, Float)] = [
  (11.0, 5.5),
  (8.0, 4.0),
  (5.5, 2.4),
]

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

/// Rotates mesh positions and normals about the Y axis, matching Three.js `BufferGeometry.rotateY`.
private func rotateMeshY(_ mesh: inout MeshData, _ angle: Float) {
  let c = cos(angle)
  let s = sin(angle)
  for i in mesh.vertices.indices {
    let p = mesh.vertices[i].position
    mesh.vertices[i].position = Vec3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c)
    let n = mesh.vertices[i].normal
    mesh.vertices[i].normal = vec3Normalize(Vec3(n.x * c + n.z * s, n.y, -n.x * s + n.z * c))
  }
}

/// Rotates mesh positions and normals about the Z axis, matching Three.js `BufferGeometry.rotateZ`.
private func rotateMeshZ(_ mesh: inout MeshData, _ angle: Float) {
  let c = cos(angle)
  let s = sin(angle)
  for i in mesh.vertices.indices {
    let p = mesh.vertices[i].position
    mesh.vertices[i].position = Vec3(p.x * c - p.y * s, p.x * s + p.y * c, p.z)
    let n = mesh.vertices[i].normal
    mesh.vertices[i].normal = vec3Normalize(Vec3(n.x * c - n.y * s, n.x * s + n.y * c, n.z))
  }
}

@inline(__always)
private func emitPart(
  _ recipe: Recipe,
  _ shape: String,
  _ origin: Vec3,
  _ rot: Quat,
  _ localPos: Vec3,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ color: UInt32
) {
  let wp = origin + rot.act(localPos)
  recipe.add(shape, wp.x, wp.y, wp.z, w, h, d, color, 0, rot)
}

private func makeContainerShip(_ seed: Int) -> ShipRig {
  let hullColor = kHullColors[seed % kHullColors.count]
  let hullRGB = srgbHexToLinear(hullColor)
  let funnelColor = kFunnelColors[seed % kFunnelColors.count]

  // Dense, colorful multi-tier stacks of shipping containers (forward is +X).
  var containers: [ContainerBox] = []
  containers.reserveCapacity(48)
  var k = seed * 7 + 3
  for bay in 0..<4 {
    let bx: Float = -0.32 + Float(bay) * 0.42
    for col in 0..<4 {
      let bz: Float = -0.2 + Float(col) * 0.133
      let tiers = 2 + ((k + bay + col) % 2)
      for tier in 0..<tiers {
        k = (k * 17 + 5) % 97
        containers.append(
          ContainerBox(
            pos: Vec3(bx, 0.3 + Float(tier) * 0.118, bz),
            color: kContainerColors[k % kContainerColors.count]
          )
        )
      }
    }
  }

  return ShipRig(
    hullColor: hullColor,
    hullLinear: Vec4(hullRGB.x, hullRGB.y, hullRGB.z, 1),
    funnelColor: funnelColor,
    containers: containers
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
  if tx < 2 || tx >= kGridN - 2 || tz < 2 || tz >= kGridN - 2 { return false }
  let i = tz * kGridN + tx
  let terrain = terrainOf(city)
  // Strictly open sea connected to the map boundary (never small lakes or narrow rivers).
  if sea[i] == 0 || !terrain.water(tx, tz) || terrain.bank(Double(x), Double(z)) > -2.5 {
    return false
  }
  return city.type.safe(i) == 0 && city.over.safe(i) == 0 && city.viaduct.safe(i) == 0
}

private func laneFits(
  _ city: City,
  _ sea: [UInt8],
  _ cx: Float,
  _ cz: Float,
  _ rx: Float,
  _ rz: Float,
  _ cosT: Float,
  _ sinT: Float
) -> Bool {
  for k in 0..<20 {
    let a = (Float(k) / 20.0) * kTwoPi
    let lx = cos(a) * rx
    let lz = sin(a) * rz
    if !isClearSea(city, sea, cx + lx * cosT - lz * sinT, cz + lx * sinT + lz * cosT) {
      return false
    }
  }
  return true
}

private func findShippingLanes(_ city: City, _ sea: [UInt8], _ wanted: Int) -> [ShippingLane] {
  let terrain = terrainOf(city)
  let cx0 = Double(city.center?.x ?? kGridMid)
  let cz0 = Double(city.center?.z ?? kGridMid)

  var cands: [LaneCandidate] = []
  for z in stride(from: 10, through: kGridN - 11, by: 6) {
    for x in stride(from: 10, through: kGridN - 11, by: 6) {
      if sea[z * kGridN + x] == 0 { continue }
      let b = terrain.bank(x, z)
      if b < -2.8 {
        let dist = hypot(Double(x) - cx0, Double(z) - cz0)
        cands.append(LaneCandidate(x: x, z: z, score: min(8.0, -b) * 2.0 - dist * 0.03))
      }
    }
  }
  cands.sort { $0.score > $1.score }

  var lanes: [ShippingLane] = []
  for c in cands {
    if lanes.count >= wanted { break }
    let fx = Float(c.x)
    let fz = Float(c.z)
    if lanes.contains(where: { l in
      let dx = l.cx - fx
      let dz = l.cz - fz
      return sqrt(dx * dx + dz * dz) < 20.0
    }) {
      continue
    }

    var placed = false
    for (rx, rz) in kLaneSizes {
      for a in 0..<4 {
        let theta = (Float(a) * .pi) / 4.0
        let cosT = cos(theta)
        let sinT = sin(theta)
        if laneFits(city, sea, fx, fz, rx, rz, cosT, sinT) {
          let idx = lanes.count
          lanes.append(
            ShippingLane(
              cx: fx,
              cz: fz,
              rx: rx,
              rz: rz,
              cosT: cosT,
              sinT: sinT,
              speed: 0.045 + Float(idx % 2) * 0.01,
              dir: idx % 2 == 0 ? 1.0 : -1.0,
              phase: Float(idx) * 1.85
            )
          )
          placed = true
          break
        }
      }
      if placed { break }
    }
  }
  return lanes
}

// MARK: ContainerShips

/// Animated open-sea container ships spawned when the city has seaports.
/// Emits hull, deck, containers, superstructure, funnel, mast, bridge windows,
/// and navigation lights into a caller-supplied `Recipe` (`"box"`, `"cylinder"`,
/// `"light"`, `"lamp"`), tapered 4-sided bows into `bowInstances`, and
/// translucent stern foam wakes (opacity `0.38` in `color.w`) into `wakeInstances`.
final class ContainerShips {
  static let maxShips: Int = kMaxShips
  static let wakeOpacity: Float = kWakeOpacity

  private(set) var lanes: [ShippingLane] = []
  private(set) var bowInstances: [InstanceData] = []
  private(set) var wakeInstances: [InstanceData] = []

  private let rigs: [ShipRig]
  private var seaMask: [UInt8]?
  private weak var lastCity: City?
  private weak var lastTerrain: Terrain?
  private var lastRev: Int = -1

  init() {
    var built: [ShipRig] = []
    built.reserveCapacity(kMaxShips)
    for i in 0..<kMaxShips {
      built.append(makeContainerShip(i))
    }
    self.rigs = built
    bowInstances.reserveCapacity(kMaxShips)
    wakeInstances.reserveCapacity(kMaxShips)
  }

  // MARK: Custom Mesh Builders

  /// Tapered 4-sided flared bow matching
  /// `ConeGeometry(0.45, 0.62, 4).rotateY(pi / 4).rotateZ(-pi / 2)` scaled `(1, 0.52, 1)`.
  /// Render opaque with the solid instanced material.
  static func makeBowMesh() -> MeshData {
    var mesh = Primitives.cone(radius: 0.45, height: 0.62, radialSegments: 4)
    rotateMeshY(&mesh, .pi * 0.25)
    rotateMeshZ(&mesh, -.pi * 0.5)
    mesh.scale(1.0, 0.52, 1.0)
    return mesh
  }

  /// Horizontal stern foam wake quad matching `PlaneGeometry(1.9, 0.66).rotateX(-pi / 2)`.
  /// Render unlit, alpha-blended with depth writes disabled using `InstanceData.color.w` (0.38).
  static func makeWakeMesh() -> MeshData {
    var mesh = Primitives.plane(width: 1.9, height: 0.66)
    mesh.rotateX(-.pi * 0.5)
    return mesh
  }

  // MARK: Refresh and Update

  func refresh(_ city: City?) {
    guard let city = city else {
      lanes.removeAll(keepingCapacity: true)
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
    let ports = city.stats.seaports
    if ports <= 0 {
      lanes.removeAll(keepingCapacity: true)
      return
    }
    if let mask = seaMask {
      lanes = findShippingLanes(city, mask, min(kMaxShips, ports * 2))
    } else {
      lanes.removeAll(keepingCapacity: true)
    }
  }

  func update(t: Float, nightAmt: Float, city: City?, into recipe: Recipe) {
    bowInstances.removeAll(keepingCapacity: true)
    wakeInstances.removeAll(keepingCapacity: true)

    guard let city = city, let mask = seaMask, !lanes.isEmpty else { return }

    let bridgeWinColor: UInt32 = nightAmt > 0.25 ? kBridgeWinNightHex : kBridgeWinDayHex

    for i in 0..<min(kMaxShips, lanes.count) {
      let rig = rigs[i]
      let lane = lanes[i]
      let fi = Float(i)

      let a = t * lane.speed * lane.dir + lane.phase
      let cosA = cos(a)
      let sinA = sin(a)
      let lx = cosA * lane.rx
      let lz = sinA * lane.rz
      let wx = lane.cx + lx * lane.cosT - lz * lane.sinT
      let wz = lane.cz + lx * lane.sinT + lz * lane.cosT

      if !isClearSea(city, mask, wx, wz) {
        continue
      }

      let dlx = -sinA * lane.rx * lane.dir
      let dlz = cosA * lane.rz * lane.dir
      let vx = dlx * lane.cosT - dlz * lane.sinT
      let vz = dlx * lane.sinT + dlz * lane.cosT

      let pos = Vec3(wx, kWaterY + sin(t * 0.9 + fi * 1.4) * 0.014, wz)
      let rot = quatFromEulerYXZ(
        sin(t * 0.7 + fi) * 0.022,
        atan2(-vz, vx),
        cos(t * 0.55 + fi) * 0.012
      )

      // Red anti-fouling waterline boot-top and main steel hull.
      emitPart(recipe, "box", pos, rot, Vec3(-0.08, -0.01, 0), 2.35, 0.08, 0.62, kBootHex)
      emitPart(recipe, "box", pos, rot, Vec3(-0.08, 0.12, 0), 2.35, 0.22, 0.64, rig.hullColor)

      // Tapered flared bow.
      let bowMat = mat4Compose(
        position: pos + rot.act(Vec3(1.38, 0.13, 0)),
        rotation: rot,
        scale: Vec3(1, 1, 1)
      )
      bowInstances.append(InstanceData(modelMatrix: bowMat, color: rig.hullLinear))

      // Main deck.
      emitPart(recipe, "box", pos, rot, Vec3(-0.08, 0.235, 0), 2.26, 0.02, 0.58, kDeckHex)

      // Multi-tier shipping container stacks.
      for box in rig.containers {
        emitPart(recipe, "box", pos, rot, box.pos, 0.38, 0.115, 0.125, box.color)
      }

      // White stern superstructure, wide navigation bridge, and unlit bridge windows.
      emitPart(recipe, "box", pos, rot, Vec3(-0.88, 0.46, 0), 0.46, 0.46, 0.52, kWhiteHex)
      emitPart(recipe, "box", pos, rot, Vec3(-0.84, 0.74, 0), 0.3, 0.13, 0.68, kWhiteHex)
      emitPart(recipe, "light", pos, rot, Vec3(-0.84, 0.75, 0), 0.315, 0.055, 0.64, bridgeWinColor)

      // Funnel / smokestack behind the bridge.
      emitPart(recipe, "box", pos, rot, Vec3(-1.04, 0.82, 0), 0.22, 0.28, 0.2, rig.funnelColor)

      // Radar mast and navigation lights.
      emitPart(recipe, "cylinder", pos, rot, Vec3(-0.82, 0.96, 0), 0.035, 0.32, 0.035, kWhiteHex)
      if nightAmt > 0.2 || sin(t * 2.4 + fi) > 0.3 {
        emitPart(recipe, "lamp", pos, rot, Vec3(-0.82, 1.13, 0), 0.072, 0.072, 0.072, kMastheadHex)
      }
      emitPart(recipe, "lamp", pos, rot, Vec3(-0.84, 0.78, -0.35), 0.056, 0.056, 0.056, kPortNavHex)
      emitPart(
        recipe, "lamp", pos, rot, Vec3(-0.84, 0.78, 0.35), 0.056, 0.056, 0.056, kStarboardNavHex
      )

      // Soft translucent white stern foam wake.
      let ws: Float = 0.92 + sin(t * 2.2 + fi) * 0.08
      let wakeMat = mat4Compose(
        position: pos + rot.act(Vec3(-2.05, 0.012, 0)),
        rotation: rot,
        scale: Vec3(ws, 1, 1)
      )
      wakeInstances.append(InstanceData(modelMatrix: wakeMat, color: kWakeColor))
    }
  }
}
