import Foundation
import simd

// MARK: Public SkyLife Types

/// Custom `VertexPNU` mesh descriptor emitted by `SkyLife.makeMeshes()` for
/// instanced Metal drawing. Indexed 1:1 with `SkyLife.instances`.
struct SkyLifeMeshPart {
  let name: String
  let mesh: MeshData
  let doubleSided: Bool
  let unlit: Bool
  let castsShadow: Bool
  let maxInstances: Int
}

struct SkyLifeAirportAnchor: Equatable {
  var cx: Float
  var cz: Float
  var size: Int
}

/// Per-frame transform and burner glow state for an ambient hot air balloon.
struct SkyLifeBalloonState {
  var visible: Bool = false
  var position: Vec3 = Vec3(0, 0, 0)
  var rotation: Quat = quatIdentity
  var scale: Float = 1
  var modelMatrix: Mat4 = matrix_identity_float4x4
  var emissive: Vec3 = Vec3(0, 0, 0)
  var glow: Float = 0
  var flameVisible: Bool = false
  var flameScale: Float = 1
}

/// Per-frame transform and lighting state for a sightseeing blimp.
struct SkyLifeBlimpState {
  var visible: Bool = false
  var position: Vec3 = Vec3(0, 0, 0)
  var rotation: Quat = quatIdentity
  var scale: Float = 1
  var modelMatrix: Mat4 = matrix_identity_float4x4
  var propAngle: Float = 0
  var windowColor: UInt32 = 0x9cd6f5
  var beaconVisible: Bool = false
}

/// Per-frame transform and lighting state for an airport circuit airplane.
struct SkyLifePlaneState {
  var visible: Bool = false
  var position: Vec3 = Vec3(0, 0, 0)
  var rotation: Quat = quatIdentity
  var modelMatrix: Mat4 = matrix_identity_float4x4
  var livery: UInt32
  var strobeVisible: Bool = false
  var strobeColor: UInt32 = 0xffffff
}

// MARK: File-Local Specs and Constants

private struct BalloonSpec {
  let palette: (UInt32, UInt32, UInt32, UInt32)
  let cap: UInt32
  let ox: Float
  let oz: Float
  let rx: Float
  let rz: Float
  let alt: Float
  let scale: Float
  let speed: Float
  let phase: Float
}

private struct BlimpSpec {
  let hull: UInt32
  let stripe: UInt32
  let fin: UInt32
  let ox: Float
  let oz: Float
  let rx: Float
  let rz: Float
  let alt: Float
  let speed: Float
  let phase: Float
  let dir: Float
  let scale: Float
}

private let kBalloonSpecs: [BalloonSpec] = [
  BalloonSpec(
    palette: (0x24a87a, 0xfff3d1, 0xff6b52, 0xfff3d1),
    cap: 0x24a87a,
    ox: -22,
    oz: -16,
    rx: 2.4,
    rz: 1.6,
    alt: 6.1,
    scale: 0.92,
    speed: 0.032,
    phase: 1.4
  ),
  BalloonSpec(
    palette: (0x7b52d9, 0xffc94d, 0x3bb4e5, 0xffc94d),
    cap: 0x7b52d9,
    ox: 26,
    oz: 12,
    rx: 2.8,
    rz: 1.9,
    alt: 6.8,
    scale: 1.04,
    speed: 0.027,
    phase: 3.1
  ),
  BalloonSpec(
    palette: (0xff832b, 0xfcfaf2, 0x1e8f9e, 0xfcfaf2),
    cap: 0xff832b,
    ox: -16,
    oz: 24,
    rx: 2.1,
    rz: 1.5,
    alt: 5.4,
    scale: 0.84,
    speed: 0.036,
    phase: 4.8
  ),
]

private let kBlimpSpecs: [BlimpSpec] = [
  BlimpSpec(
    hull: 0x1f4e8c,
    stripe: 0xffc83d,
    fin: 0xffc83d,
    ox: 4,
    oz: -6,
    rx: 28,
    rz: 19,
    alt: 9.2,
    speed: 0.042,
    phase: 0.6,
    dir: 1,
    scale: 1.0
  ),
  BlimpSpec(
    hull: 0xf1f3f0,
    stripe: 0xd9483b,
    fin: 0x247b8c,
    ox: -8,
    oz: 10,
    rx: 34,
    rz: 24,
    alt: 10.6,
    speed: 0.031,
    phase: 3.7,
    dir: -1,
    scale: 0.88
  ),
]

private let kAirlineLiveries: [UInt32] = [
  0x1e78c8, 0xe0483e, 0x1f9d78, 0xf0a21a, 0x5c4ec9, 0x168f9c,
]

private let kBalloonEnvelopeSlotCount = 7
private let kBalloonThroatHex: UInt32 = 0x3b333d
private let kBalloonCheckerHex: UInt32 = 0xfff8e6

private let kUpAxis = Vec3(0, 1, 0)
private let kXAxis = Vec3(1, 0, 0)
private let kZAxis = Vec3(0, 0, 1)

/// Fixed slot indices shared between `SkyLife.makeMeshes()` and `SkyLife.instances`.
private enum MeshSlot: Int, CaseIterable {
  case balloonEnvelope0 = 0
  case balloonEnvelope1
  case balloonEnvelope2
  case balloonEnvelope3
  case balloonEnvelope4
  case balloonEnvelope5
  case balloonEnvelope6
  case balloonSkirt
  case balloonFlame
  case balloonBasket
  case balloonRim
  case balloonRopes

  case blimpHull
  case blimpStripe
  case blimpNose
  case blimpFins
  case blimpGondola
  case blimpWindows
  case blimpStruts
  case blimpProp
  case blimpBeacon

  case planeBody
  case planeBelly
  case planeAccent
  case planeWings
  case planeChrome
  case planeDark
  case planeNavPort
  case planeNavStarboard
  case planeStrobe
}

// MARK: File-Local Math and Color Helpers

@inline(__always)
private func linearColor4(_ hex: UInt32) -> Vec4 {
  let rgb = srgbHexToLinear(hex)
  return Vec4(rgb.x, rgb.y, rgb.z, 1)
}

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

// MARK: File-Local Geometry Builders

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

/// Appends `src` into `dst` transformed by `T * R * S` (requires positive scale components).
private func appendMesh(
  _ dst: inout MeshData,
  _ src: MeshData,
  position: Vec3 = Vec3(0, 0, 0),
  rotation: Quat = quatIdentity,
  scale: Vec3 = Vec3(1, 1, 1)
) {
  let base = UInt32(dst.vertices.count)
  let invS = Vec3(
    scale.x != 0 ? 1.0 / scale.x : 0,
    scale.y != 0 ? 1.0 / scale.y : 0,
    scale.z != 0 ? 1.0 / scale.z : 0
  )
  dst.vertices.reserveCapacity(dst.vertices.count + src.vertices.count)
  for v in src.vertices {
    let p = position + rotation.act(v.position * scale)
    let n = vec3Normalize(rotation.act(v.normal * invS))
    dst.vertices.append(VertexPNU(position: p, normal: n, uv: v.uv))
  }
  dst.indices.reserveCapacity(dst.indices.count + src.indices.count)
  for idx in src.indices {
    dst.indices.append(base + idx)
  }
}

/// Matches Three.js `LatheGeometry(points, segments)` for profiles ordered from bottom to top.
private func makeLathe(_ points: [Vec2], segments: Int) -> MeshData {
  let segs = max(3, segments)
  let count = points.count
  guard count >= 2 else { return MeshData(vertices: [], indices: []) }

  var vertices: [VertexPNU] = []
  vertices.reserveCapacity((segs + 1) * count)
  let zeroN = Vec3(0, 0, 0)
  let invRows = 1.0 / Float(count - 1)

  for i in 0...segs {
    let u = Float(i) / Float(segs)
    let phi = u * Float.pi * 2.0
    let sp = sin(phi)
    let cp = cos(phi)
    for j in 0..<count {
      let pt = points[j]
      let pos = Vec3(pt.x * sp, pt.y, pt.x * cp)
      vertices.append(VertexPNU(position: pos, normal: zeroN, uv: Vec2(u, Float(j) * invRows)))
    }
  }

  var indices: [UInt32] = []
  indices.reserveCapacity(segs * (count - 1) * 6)
  let strideU = UInt32(count)
  for i in 0..<segs {
    for j in 0..<(count - 1) {
      let a = UInt32(j + i * count)
      let b = a + strideU
      let c = b + 1
      let d = a + 1
      indices.append(a)
      indices.append(b)
      indices.append(d)
      indices.append(c)
      indices.append(d)
      indices.append(b)
    }
  }

  return MeshData(vertices: vertices, indices: indices)
}

private func blendLatheSeamNormals(_ mesh: inout MeshData, segments: Int, profileCount: Int) {
  let seamOffset = segments * profileCount
  guard mesh.vertices.count >= seamOffset + profileCount else { return }
  for j in 0..<profileCount {
    let avg = vec3Normalize(mesh.vertices[j].normal + mesh.vertices[seamOffset + j].normal)
    mesh.vertices[j].normal = avg
    mesh.vertices[seamOffset + j].normal = avg
  }
}

/// Matches Three.js `TorusGeometry(radius, tube, radialSegments, tubularSegments)`.
private func makeTorus(
  radius: Float,
  tube: Float,
  radialSegments: Int,
  tubularSegments: Int
) -> MeshData {
  let rSegs = max(3, radialSegments)
  let tSegs = max(3, tubularSegments)
  var vertices: [VertexPNU] = []
  vertices.reserveCapacity((rSegs + 1) * (tSegs + 1))

  for j in 0...rSegs {
    let vf = Float(j) / Float(rSegs)
    let v = vf * Float.pi * 2.0
    let cv = cos(v)
    let sv = sin(v)
    for i in 0...tSegs {
      let uf = Float(i) / Float(tSegs)
      let u = uf * Float.pi * 2.0
      let cu = cos(u)
      let su = sin(u)
      let ringR = radius + tube * cv
      let pos = Vec3(ringR * cu, ringR * su, tube * sv)
      let center = Vec3(radius * cu, radius * su, 0)
      let norm = vec3Normalize(pos - center)
      vertices.append(VertexPNU(position: pos, normal: norm, uv: Vec2(uf, vf)))
    }
  }

  var indices: [UInt32] = []
  indices.reserveCapacity(rSegs * tSegs * 6)
  let rowStride = tSegs + 1
  for j in 1...rSegs {
    for i in 1...tSegs {
      let a = UInt32(rowStride * j + i - 1)
      let b = UInt32(rowStride * (j - 1) + i - 1)
      let c = UInt32(rowStride * (j - 1) + i)
      let d = UInt32(rowStride * j + i)
      indices.append(a)
      indices.append(b)
      indices.append(d)
      indices.append(b)
      indices.append(c)
      indices.append(d)
    }
  }

  return MeshData(vertices: vertices, indices: indices)
}

/// Matches `makeSweptFin` in `skyLife.ts`: a beveled, extruded trapezoid centered on `z = 0`.
private func makeSweptFin(
  rootChord: Float,
  tipChord: Float,
  span: Float,
  sweep: Float,
  thickness: Float
) -> MeshData {
  // CCW trapezoid in the XY plane when viewed from +Z.
  let contour: [Vec2] = [
    Vec2(rootChord * 0.5, 0),
    Vec2(-sweep + tipChord * 0.5, span),
    Vec2(-sweep - tipChord * 0.5, span),
    Vec2(-rootChord * 0.5, 0),
  ]
  let nPts = contour.count

  // Outward unit normal for each CCW edge.
  var edgeNormals: [Vec2] = []
  edgeNormals.reserveCapacity(nPts)
  for k in 0..<nPts {
    let e = contour[(k + 1) % nPts] - contour[k]
    let len = max(Float(1e-6), simd_length(e))
    edgeNormals.append(Vec2(e.y / len, -e.x / len))
  }

  // Mitered outward offset vector at each corner.
  var miters: [Vec2] = []
  miters.reserveCapacity(nPts)
  for k in 0..<nPts {
    let nPrev = edgeNormals[(k + nPts - 1) % nPts]
    let nCurr = edgeNormals[k]
    let bis = nPrev + nCurr
    let denom = max(Float(0.25), simd_dot(bis, nCurr))
    miters.append(bis / denom)
  }

  let halfD = thickness * 0.5
  let bevelT = thickness * 0.42
  let bevelS = thickness * 0.45
  let bevelSegs = 2

  struct BevelRing {
    let offset: Float
    let z: Float
    let nr: Float
    let nz: Float
  }

  var rings: [BevelRing] = []
  rings.reserveCapacity((bevelSegs + 1) * 2)

  // Back bevel (-Z cap out to full thickness).
  for b in 0...bevelSegs {
    let angle = (Float(b) / Float(bevelSegs)) * (Float.pi * 0.5)
    let sa = sin(angle)
    let ca = cos(angle)
    let rawR = bevelT * sa
    let rawZ = -bevelS * ca
    let nLen = max(Float(1e-6), sqrt(rawR * rawR + rawZ * rawZ))
    rings.append(
      BevelRing(
        offset: bevelS * sa,
        z: -halfD - bevelT * ca,
        nr: rawR / nLen,
        nz: rawZ / nLen
      )
    )
  }

  // Front bevel (full thickness in to +Z cap).
  for b in 0...bevelSegs {
    let angle = (Float(b) / Float(bevelSegs)) * (Float.pi * 0.5)
    let sa = sin(angle)
    let ca = cos(angle)
    let rawR = bevelT * ca
    let rawZ = bevelS * sa
    let nLen = max(Float(1e-6), sqrt(rawR * rawR + rawZ * rawZ))
    rings.append(
      BevelRing(
        offset: bevelS * ca,
        z: halfD + bevelT * sa,
        nr: rawR / nLen,
        nz: rawZ / nLen
      )
    )
  }

  var vertices: [VertexPNU] = []
  var indices: [UInt32] = []

  // Front cap (+Z).
  let frontZ = halfD + bevelT
  let frontBase = UInt32(vertices.count)
  for p in contour {
    vertices.append(VertexPNU(position: Vec3(p.x, p.y, frontZ), normal: Vec3(0, 0, 1), uv: p))
  }
  indices.append(contentsOf: [
    frontBase, frontBase + 1, frontBase + 2,
    frontBase, frontBase + 2, frontBase + 3,
  ])

  // Back cap (-Z).
  let backZ = -halfD - bevelT
  let backBase = UInt32(vertices.count)
  for p in contour {
    vertices.append(VertexPNU(position: Vec3(p.x, p.y, backZ), normal: Vec3(0, 0, -1), uv: p))
  }
  indices.append(contentsOf: [
    backBase, backBase + 2, backBase + 1,
    backBase, backBase + 3, backBase + 2,
  ])

  // Bevel and side strips, unshared per edge for crisp trapezoid corners.
  let ringCount = rings.count
  for k in 0..<nPts {
    let kNext = (k + 1) % nPts
    let en = edgeNormals[k]
    for r in 0..<(ringCount - 1) {
      let r0 = rings[r]
      let r1 = rings[r + 1]
      let p00 = contour[k] + miters[k] * r0.offset
      let p01 = contour[kNext] + miters[kNext] * r0.offset
      let p11 = contour[kNext] + miters[kNext] * r1.offset
      let p10 = contour[k] + miters[k] * r1.offset
      let n0 = Vec3(en.x * r0.nr, en.y * r0.nr, r0.nz)
      let n1 = Vec3(en.x * r1.nr, en.y * r1.nr, r1.nz)
      let v0 = Float(r) / Float(ringCount - 1)
      let v1 = Float(r + 1) / Float(ringCount - 1)

      let base = UInt32(vertices.count)
      vertices.append(VertexPNU(position: Vec3(p00.x, p00.y, r0.z), normal: n0, uv: Vec2(0, v0)))
      vertices.append(VertexPNU(position: Vec3(p01.x, p01.y, r0.z), normal: n0, uv: Vec2(1, v0)))
      vertices.append(VertexPNU(position: Vec3(p11.x, p11.y, r1.z), normal: n1, uv: Vec2(1, v1)))
      vertices.append(VertexPNU(position: Vec3(p10.x, p10.y, r1.z), normal: n1, uv: Vec2(0, v1)))
      indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }
  }

  return MeshData(vertices: vertices, indices: indices)
}

/// Lathed, scalloped 48x28 balloon envelope split into 7 semantic color-slot
/// submeshes (0=throat, 1=checker, 2=cap, 3..6=palette[0..3]) sharing smooth
/// normals computed on the full envelope.
private func makeBalloonEnvelopeSlotMeshes() -> [MeshData] {
  let rows = 28
  let cols = 48
  let profileCount = rows + 1

  var profile: [Vec2] = []
  profile.reserveCapacity(profileCount)
  for j in 0...rows {
    let a = (Float(j) / Float(rows)) * Float.pi
    let ca = cos(a)
    profile.append(Vec2(sin(a) * (0.62 - 0.14 * ca), 0.09 - 0.82 * ca))
  }

  var fullMesh = makeLathe(profile, segments: cols)
  for i in 0...cols {
    let bulge = 1.0 - 0.028 * cos((Float(i) / 3.0) * Float.pi * 2.0)
    for j in 0...rows {
      let k = i * profileCount + j
      fullMesh.vertices[k].position.x *= bulge
      fullMesh.vertices[k].position.z *= bulge
    }
  }
  fullMesh.computeVertexNormals()
  blendLatheSeamNormals(&fullMesh, segments: cols, profileCount: profileCount)

  var bucketVerts = Array(repeating: [VertexPNU](), count: kBalloonEnvelopeSlotCount)
  var bucketIndices = Array(repeating: [UInt32](), count: kBalloonEnvelopeSlotCount)
  var bucketRemap = Array(repeating: [Int: UInt32](), count: kBalloonEnvelopeSlotCount)

  func appendVertex(_ bucket: Int, _ origIdx: Int) -> UInt32 {
    if let existing = bucketRemap[bucket][origIdx] {
      return existing
    }
    let next = UInt32(bucketVerts[bucket].count)
    bucketVerts[bucket].append(fullMesh.vertices[origIdx])
    bucketRemap[bucket][origIdx] = next
    return next
  }

  for i in 0..<cols {
    let gore = i / 3
    for j in 0..<rows {
      let slot: Int
      if j < 3 {
        slot = 0
      } else if j >= 15 && j <= 18 && (gore + j) % 2 == 0 {
        slot = 1
      } else if j > rows - 3 {
        slot = 2
      } else {
        slot = 3 + (gore % 4)
      }
      let a = j + i * profileCount
      let b = a + profileCount
      let c = b + 1
      let d = a + 1
      let ia = appendVertex(slot, a)
      let ib = appendVertex(slot, b)
      let ic = appendVertex(slot, c)
      let id = appendVertex(slot, d)
      bucketIndices[slot].append(contentsOf: [ia, ib, id, ic, id, ib])
    }
  }

  var result: [MeshData] = []
  result.reserveCapacity(kBalloonEnvelopeSlotCount)
  for slot in 0..<kBalloonEnvelopeSlotCount {
    result.append(MeshData(vertices: bucketVerts[slot], indices: bucketIndices[slot]))
  }
  return result
}

private func makeBalloonRopesMesh() -> MeshData {
  var merged = MeshData(vertices: [], indices: [])
  for dx: Float in [-1, 1] {
    for dz: Float in [-1, 1] {
      let a = Vec3(dx * 0.11, -0.89, dz * 0.11)
      let b = Vec3(dx * 0.18, -0.71, dz * 0.18)
      let dir = b - a
      let len = vec3Length(dir)
      let rope = Primitives.cylinder(
        radiusTop: 0.008,
        radiusBottom: 0.007,
        height: len,
        radialSegments: 5
      )
      let rot = quatFromUnitVectors(kUpAxis, vec3Normalize(dir))
      appendMesh(&merged, rope, position: vec3Lerp(a, b, 0.5), rotation: rot)
    }
  }
  return merged
}

private func makePlaneFuselageMesh() -> MeshData {
  let fusePts: [Vec2] = [
    Vec2(0.0, -1.48),
    Vec2(0.022, -1.42),
    Vec2(0.055, -1.24),
    Vec2(0.098, -0.98),
    Vec2(0.134, -0.72),
    Vec2(0.15, -0.45),
    Vec2(0.152, 0.72),
    Vec2(0.146, 0.9),
    Vec2(0.126, 1.04),
    Vec2(0.092, 1.16),
    Vec2(0.05, 1.25),
    Vec2(0.018, 1.3),
    Vec2(0.0, 1.32),
  ]
  let segments = 28
  var fuse = makeLathe(fusePts, segments: segments)
  // Rotate so Lathe +Y axis becomes +X (nose forward), then gently upsweep the tail cone.
  rotateMeshZ(&fuse, -Float.pi * 0.5)
  for i in fuse.vertices.indices {
    let fx = fuse.vertices[i].position.x
    if fx < -0.55 {
      let t = (-0.55 - fx) / 0.93
      fuse.vertices[i].position.y += t * t * 0.085
    } else if fx > 0.95 {
      let t = (fx - 0.95) / 0.37
      fuse.vertices[i].position.y -= t * t * 0.025
    }
  }
  fuse.computeVertexNormals()
  blendLatheSeamNormals(&fuse, segments: segments, profileCount: fusePts.count)
  return fuse
}

// MARK: SkyLife

/// Ambient sky traffic (extra hot air balloons, sightseeing blimps, and airport
/// circuit airplanes) emitting reusable `InstanceData` arrays for Metal instanced drawing.
final class SkyLife {
  static let maxBalloons = 3
  static let maxBlimps = 2
  static let maxPlanes = 6

  private(set) var balloons: [SkyLifeBalloonState]
  private(set) var blimps: [SkyLifeBlimpState]
  private(set) var planes: [SkyLifePlaneState]
  private(set) var airports: [SkyLifeAirportAnchor] = []

  /// Per-frame instance payloads indexed 1:1 with `SkyLife.makeMeshes()`.
  private(set) var instances: [[InstanceData]]
  /// `true` when at least one mesh slot contains an instance after the last `update`.
  private(set) var hasVisibleInstances: Bool = false

  private weak var lastCity: City? = nil
  private var lastRev: Int = -1

  // Precomputed linear-sRGB colors.
  private let balloonSlotColors: [[Vec3]]
  private let balloonSkirtColor = linearColor4(0x3f3742)
  private let balloonFlameColor = linearColor4(0xffb84d)
  private let balloonBasketColor = linearColor4(0x9b5a2d)
  private let balloonRimColor = linearColor4(0x56311d)
  private let balloonRopeColor = linearColor4(0x51372c)

  private let blimpHullColors: [Vec4]
  private let blimpStripeColors: [Vec4]
  private let blimpFinColors: [Vec4]
  private let blimpNoseColor = linearColor4(0xd6dce2)
  private let blimpGondolaColor = linearColor4(0x2b3644)
  private let blimpWindowDayColor = linearColor4(0x9cd6f5)
  private let blimpWindowNightColor = linearColor4(0xffe49e)
  private let blimpStrutColor = linearColor4(0x9aa4ae)
  private let blimpBladeColor = linearColor4(0x1d232b)
  private let blimpBeaconColor = linearColor4(0xff3b30)

  private let planeBodyColor = linearColor4(0xf8fafc)
  private let planeBellyColor = linearColor4(0xdce3ea)
  private let planeWingColor = linearColor4(0xd6dde5)
  private let planeChromeColor = linearColor4(0xe6ecf2)
  private let planeDarkColor = linearColor4(0x1b2735)
  private let planeNavPortColor = linearColor4(0xff3b30)
  private let planeNavStarboardColor = linearColor4(0x30e87a)
  private let planeStrobeDayColor = linearColor4(0xffffff)
  private let planeStrobeNightColor = linearColor4(0xfff5d6)
  private let planeLiveryColors: [Vec4]

  init() {
    balloons = kBalloonSpecs.map { spec in
      var st = SkyLifeBalloonState()
      st.scale = spec.scale
      return st
    }
    blimps = kBlimpSpecs.map { spec in
      var st = SkyLifeBlimpState()
      st.scale = spec.scale
      return st
    }
    var initialPlanes: [SkyLifePlaneState] = []
    var liveryColors: [Vec4] = []
    initialPlanes.reserveCapacity(SkyLife.maxPlanes)
    liveryColors.reserveCapacity(SkyLife.maxPlanes)
    for i in 0..<SkyLife.maxPlanes {
      let hex = kAirlineLiveries[i % kAirlineLiveries.count]
      initialPlanes.append(SkyLifePlaneState(livery: hex))
      liveryColors.append(linearColor4(hex))
    }
    planes = initialPlanes
    planeLiveryColors = liveryColors

    let throatLin = srgbHexToLinear(kBalloonThroatHex)
    let checkerLin = srgbHexToLinear(kBalloonCheckerHex)
    balloonSlotColors = kBalloonSpecs.map { spec in
      [
        throatLin,
        checkerLin,
        srgbHexToLinear(spec.cap),
        srgbHexToLinear(spec.palette.0),
        srgbHexToLinear(spec.palette.1),
        srgbHexToLinear(spec.palette.2),
        srgbHexToLinear(spec.palette.3),
      ]
    }

    blimpHullColors = kBlimpSpecs.map { linearColor4($0.hull) }
    blimpStripeColors = kBlimpSpecs.map { linearColor4($0.stripe) }
    blimpFinColors = kBlimpSpecs.map { linearColor4($0.fin) }

    instances = Array(repeating: [], count: MeshSlot.allCases.count)
    for slot in MeshSlot.allCases {
      instances[slot.rawValue].reserveCapacity(SkyLife.maxPlanes)
    }
  }

  // MARK: Static Mesh Construction

  /// Builds all shared `VertexPNU` meshes for balloons, blimps, and airplanes.
  /// The returned array order matches `SkyLife.instances`.
  static func makeMeshes() -> [SkyLifeMeshPart] {
    var parts: [SkyLifeMeshPart] = []
    parts.reserveCapacity(MeshSlot.allCases.count)

    // 1. Balloon meshes (shared across all 3 balloons).
    let envMeshes = makeBalloonEnvelopeSlotMeshes()
    for (idx, mesh) in envMeshes.enumerated() {
      parts.append(
        SkyLifeMeshPart(
          name: "skyBalloonEnvelope\(idx)",
          mesh: mesh,
          doubleSided: false,
          unlit: false,
          castsShadow: false,
          maxInstances: maxBalloons
        )
      )
    }

    var skirt = Primitives.cylinder(
      radiusTop: 0.19,
      radiusBottom: 0.21,
      height: 0.07,
      radialSegments: 12,
      heightSegments: 1,
      openEnded: true
    )
    skirt.translate(0, -0.71, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBalloonSkirt",
        mesh: skirt,
        doubleSided: true,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBalloons
      )
    )

    let flame = Primitives.cone(radius: 0.055, height: 0.16, radialSegments: 8)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBalloonFlame",
        mesh: flame,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxBalloons
      )
    )

    var basket = Primitives.box(width: 0.25, height: 0.18, depth: 0.25)
    basket.translate(0, -0.99, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBalloonBasket",
        mesh: basket,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBalloons
      )
    )

    var rim = Primitives.box(width: 0.275, height: 0.035, depth: 0.275)
    rim.translate(0, -0.895, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBalloonRim",
        mesh: rim,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBalloons
      )
    )

    parts.append(
      SkyLifeMeshPart(
        name: "skyBalloonRopes",
        mesh: makeBalloonRopesMesh(),
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBalloons
      )
    )

    // 2. Blimp meshes (forward is +X, shared across both blimps).
    var blimpHull = Primitives.sphere(radius: 0.55, widthSegments: 28, heightSegments: 18)
    blimpHull.scale(3.1, 1.0, 1.0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpHull",
        mesh: blimpHull,
        doubleSided: false,
        unlit: false,
        castsShadow: true,
        maxInstances: maxBlimps
      )
    )

    var blimpStripe = Primitives.sphere(
      radius: 0.558,
      widthSegments: 28,
      heightSegments: 10,
      phiStart: 0,
      phiLength: Float.pi * 2.0,
      thetaStart: Float.pi * 0.42,
      thetaLength: Float.pi * 0.16
    )
    blimpStripe.scale(3.04, 1.0, 1.0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpStripe",
        mesh: blimpStripe,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    var blimpNose = Primitives.sphere(radius: 0.18, widthSegments: 12, heightSegments: 10)
    blimpNose.scale(0.9, 1.0, 1.0)
    blimpNose.translate(1.62, 0, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpNose",
        mesh: blimpNose,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    var blimpFins = MeshData(vertices: [], indices: [])
    let vFinBox = Primitives.box(width: 0.72, height: 0.48, depth: 0.045)
    let hFinBox = Primitives.box(width: 0.72, height: 0.045, depth: 0.48)
    for s: Float in [-1, 1] {
      appendMesh(
        &blimpFins,
        vFinBox,
        position: Vec3(-1.26, s * 0.42, 0),
        rotation: quatFromAxisAngle(kZAxis, s * -0.22)
      )
      appendMesh(
        &blimpFins,
        hFinBox,
        position: Vec3(-1.26, 0, s * 0.42),
        rotation: quatFromAxisAngle(kUpAxis, s * 0.22)
      )
    }
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpFins",
        mesh: blimpFins,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    var blimpGondola = Primitives.box(width: 0.86, height: 0.24, depth: 0.28)
    blimpGondola.translate(0.08, -0.62, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpGondola",
        mesh: blimpGondola,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    var blimpWindows = Primitives.box(width: 0.66, height: 0.08, depth: 0.295)
    blimpWindows.translate(0.1, -0.59, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpWindows",
        mesh: blimpWindows,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    var blimpStruts = MeshData(vertices: [], indices: [])
    let strutBox = Primitives.box(width: 0.08, height: 0.04, depth: 0.14)
    for s: Float in [-1, 1] {
      appendMesh(&blimpStruts, strutBox, position: Vec3(-0.14, -0.62, s * 0.19))
    }
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpStruts",
        mesh: blimpStruts,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    let blimpProp = Primitives.box(width: 0.02, height: 0.22, depth: 0.035)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpProp",
        mesh: blimpProp,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxBlimps * 2
      )
    )

    var blimpBeacon = Primitives.sphere(radius: 0.055, widthSegments: 8, heightSegments: 8)
    blimpBeacon.translate(-0.2, 0.58, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyBlimpBeacon",
        mesh: blimpBeacon,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxBlimps
      )
    )

    // 3. Airplane meshes (forward is +X, merged by color role, shared across all 6 planes).
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneBody",
        mesh: makePlaneFuselageMesh(),
        doubleSided: false,
        unlit: false,
        castsShadow: true,
        maxInstances: maxPlanes
      )
    )

    var planeBelly = Primitives.sphere(radius: 0.16, widthSegments: 16, heightSegments: 10)
    planeBelly.scale(2.8, 0.52, 1.08)
    planeBelly.translate(0.04, -0.1, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneBelly",
        mesh: planeBelly,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )

    var planeAccent = MeshData(vertices: [], indices: [])
    var planeWings = MeshData(vertices: [], indices: [])
    var planeChrome = MeshData(vertices: [], indices: [])
    var planeDark = MeshData(vertices: [], indices: [])

    // Curved wrap-around cockpit windshield visor.
    let visor = Primitives.cylinder(
      radiusTop: 0.118,
      radiusBottom: 0.138,
      height: 0.13,
      radialSegments: 14,
      heightSegments: 1,
      openEnded: true,
      thetaStart: -Float.pi * 0.36,
      thetaLength: Float.pi * 0.72
    )
    appendMesh(
      &planeDark,
      visor,
      position: Vec3(1.01, 0.048, 0),
      rotation: quatFromEulerXYZ(0, Float.pi * 0.5, -0.58)
    )

    // Smooth livery cheatline and cabin windows along both sides.
    var cheatline = Primitives.cylinder(
      radiusTop: 0.1545,
      radiusBottom: 0.1545,
      height: 1.32,
      radialSegments: 24,
      heightSegments: 1,
      openEnded: true
    )
    rotateMeshZ(&cheatline, Float.pi * 0.5)
    appendMesh(
      &planeAccent,
      cheatline,
      position: Vec3(0.14, 0.005, 0),
      scale: Vec3(1, 0.22, 1)
    )

    let winBox = Primitives.box(width: 0.036, height: 0.028, depth: 0.308)
    for k in 0..<10 {
      appendMesh(&planeDark, winBox, position: Vec3(-0.42 + Float(k) * 0.125, 0.042, 0))
    }

    // Tapered, beveled, swept airfoil wings, winglets, stabilizers, and turbofans.
    let wingGeo = makeSweptFin(
      rootChord: 0.54, tipChord: 0.16, span: 1.34, sweep: 0.52, thickness: 0.022
    )
    let hStabGeo = makeSweptFin(
      rootChord: 0.28, tipChord: 0.1, span: 0.48, sweep: 0.26, thickness: 0.014
    )
    let wingletGeo = makeSweptFin(
      rootChord: 0.15, tipChord: 0.055, span: 0.19, sweep: 0.09, thickness: 0.01
    )
    let pylonGeo = Primitives.box(width: 0.28, height: 0.09, depth: 0.032)
    var nacelleGeo = Primitives.cylinder(
      radiusTop: 0.082, radiusBottom: 0.072, height: 0.34, radialSegments: 18
    )
    rotateMeshZ(&nacelleGeo, Float.pi * 0.5)
    var lipGeo = makeTorus(radius: 0.076, tube: 0.011, radialSegments: 8, tubularSegments: 18)
    rotateMeshY(&lipGeo, Float.pi * 0.5)
    var fanGeo = Primitives.cylinder(
      radiusTop: 0.068, radiusBottom: 0.068, height: 0.025, radialSegments: 14
    )
    rotateMeshZ(&fanGeo, Float.pi * 0.5)
    var exhaustGeo = Primitives.cone(radius: 0.052, height: 0.12, radialSegments: 12)
    rotateMeshZ(&exhaustGeo, Float.pi * 0.5)

    for s: Float in [-1, 1] {
      let wingRotX: Float = s > 0 ? (Float.pi * 0.5 - 0.065) : (-Float.pi * 0.5 + 0.065)
      appendMesh(
        &planeWings,
        wingGeo,
        position: Vec3(0.2, -0.045, s * 0.11),
        rotation: quatFromAxisAngle(kXAxis, wingRotX)
      )
      appendMesh(
        &planeAccent,
        wingletGeo,
        position: Vec3(-0.32, 0.04, s * 1.44),
        rotation: quatFromAxisAngle(kXAxis, s * 0.24)
      )

      let ex: Float = 0.22
      let ey: Float = -0.145
      let ez: Float = s * 0.52
      appendMesh(
        &planeWings,
        pylonGeo,
        position: Vec3(ex - 0.04, ey + 0.075, ez),
        rotation: quatFromAxisAngle(kZAxis, -0.18)
      )
      appendMesh(&planeAccent, nacelleGeo, position: Vec3(ex, ey, ez))
      appendMesh(&planeChrome, lipGeo, position: Vec3(ex + 0.168, ey, ez))
      appendMesh(&planeDark, fanGeo, position: Vec3(ex + 0.155, ey, ez))
      appendMesh(&planeChrome, exhaustGeo, position: Vec3(ex - 0.22, ey, ez))

      let hStabRotX: Float = s > 0 ? (Float.pi * 0.5 - 0.05) : (-Float.pi * 0.5 + 0.05)
      appendMesh(
        &planeWings,
        hStabGeo,
        position: Vec3(-1.14, 0.075, s * 0.04),
        rotation: quatFromAxisAngle(kXAxis, hStabRotX)
      )
    }

    // Tapered, beveled, swept vertical tail fin.
    let vFinGeo = makeSweptFin(
      rootChord: 0.56, tipChord: 0.2, span: 0.56, sweep: 0.34, thickness: 0.018
    )
    appendMesh(&planeAccent, vFinGeo, position: Vec3(-1.02, 0.09, 0))

    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneAccent",
        mesh: planeAccent,
        doubleSided: false,
        unlit: false,
        castsShadow: true,
        maxInstances: maxPlanes
      )
    )
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneWings",
        mesh: planeWings,
        doubleSided: false,
        unlit: false,
        castsShadow: true,
        maxInstances: maxPlanes
      )
    )
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneChrome",
        mesh: planeChrome,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneDark",
        mesh: planeDark,
        doubleSided: false,
        unlit: false,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )

    var navPort = Primitives.sphere(radius: 0.03, widthSegments: 8, heightSegments: 8)
    navPort.translate(-0.3, 0.045, -1.45)
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneNavPort",
        mesh: navPort,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )

    var navStarboard = Primitives.sphere(radius: 0.03, widthSegments: 8, heightSegments: 8)
    navStarboard.translate(-0.3, 0.045, 1.45)
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneNavStarboard",
        mesh: navStarboard,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )

    var strobe = Primitives.sphere(radius: 0.034, widthSegments: 8, heightSegments: 8)
    strobe.translate(-1.35, 0.66, 0)
    parts.append(
      SkyLifeMeshPart(
        name: "skyPlaneStrobe",
        mesh: strobe,
        doubleSided: false,
        unlit: true,
        castsShadow: false,
        maxInstances: maxPlanes
      )
    )

    return parts
  }

  // MARK: Refresh and Update

  func refresh(_ city: City?) {
    guard let city = city else {
      airports.removeAll(keepingCapacity: true)
      lastCity = nil
      lastRev = -1
      return
    }
    if city === lastCity && city.revision == lastRev {
      return
    }
    lastCity = city
    lastRev = city.revision

    var found: [SkyLifeAirportAnchor] = []
    if city.stats.airports > 0 {
      for i in 0..<kGridLen {
        if city.type.safe(i) == TILE.AIRPORT {
          let siteCode = city.site.safe(i)
          if Sites.isAnchor(siteCode) {
            let size = Sites.siteSize(siteCode)
            let half = Float(size - 1) * 0.5
            found.append(
              SkyLifeAirportAnchor(
                cx: Float(i % kGridN) + half,
                cz: Float(i / kGridN) + half,
                size: size
              )
            )
            if found.count >= 3 { break }
          }
        }
      }
    }
    airports = found
  }

  func update(
    t: Float,
    nightAmt: Float,
    flat2D: Bool,
    cx: Float,
    cz: Float,
    elevFn: (Float, Float) -> Float
  ) {
    for i in instances.indices {
      instances[i].removeAll(keepingCapacity: true)
    }

    if flat2D {
      for i in balloons.indices {
        balloons[i].visible = false
        balloons[i].flameVisible = false
        balloons[i].glow = 0
        balloons[i].emissive = Vec3(0, 0, 0)
      }
      for i in blimps.indices {
        blimps[i].visible = false
        blimps[i].beaconVisible = false
      }
      for i in planes.indices {
        planes[i].visible = false
        planes[i].strobeVisible = false
      }
      hasVisibleInstances = false
      return
    }

    // 1. Extra hot air balloons floating over other neighborhoods.
    for i in kBalloonSpecs.indices {
      let spec = kBalloonSpecs[i]
      let a = t * spec.speed + spec.phase
      let bx = cx + spec.ox + sin(a) * spec.rx
      let bz = cz + spec.oz + cos(a * 1.35) * spec.rz
      let gy = max(Float(0), elevFn(bx, bz))
      let pos = Vec3(bx, gy + spec.alt + sin(t * 0.29 + spec.phase) * 0.26, bz)
      let rot = quatFromEulerXYZ(
        sin(t * 0.38 + spec.phase) * 0.035,
        t * 0.05 + spec.phase,
        cos(t * 0.33 + spec.phase) * 0.04
      )
      let s = spec.scale
      let model = mat4Compose(position: pos, rotation: rot, scale: Vec3(repeating: s))

      let burst = pow(max(Float(0), sin(t * 0.78 + spec.phase * 1.7)), Float(8))
      let glow = max(nightAmt * 0.45, burst * (0.45 + 0.55 * nightAmt))
      let flameVisible = burst > 0.12 || nightAmt > 0.15
      let fs = 0.65 + burst * 0.95 + nightAmt * 0.25
      let emissive = Vec3(glow * 0.75, glow * 0.34, glow * 0.08)

      balloons[i].visible = true
      balloons[i].position = pos
      balloons[i].rotation = rot
      balloons[i].scale = s
      balloons[i].modelMatrix = model
      balloons[i].glow = glow
      balloons[i].emissive = emissive
      balloons[i].flameVisible = flameVisible
      balloons[i].flameScale = fs

      // Bake burner/night lantern glow into per-instance linear color so all 3
      // balloons share a single instanced draw per envelope slot.
      let glowTint = Vec3(1, 1, 1) + emissive * 1.4
      let slotColors = balloonSlotColors[i]
      for slot in 0..<kBalloonEnvelopeSlotCount {
        let rgb = slotColors[slot] * glowTint
        instances[MeshSlot.balloonEnvelope0.rawValue + slot].append(
          InstanceData(modelMatrix: model, color: Vec4(rgb.x, rgb.y, rgb.z, 1))
        )
      }
      instances[MeshSlot.balloonSkirt.rawValue].append(
        InstanceData(modelMatrix: model, color: balloonSkirtColor)
      )
      instances[MeshSlot.balloonBasket.rawValue].append(
        InstanceData(modelMatrix: model, color: balloonBasketColor)
      )
      instances[MeshSlot.balloonRim.rawValue].append(
        InstanceData(modelMatrix: model, color: balloonRimColor)
      )
      instances[MeshSlot.balloonRopes.rawValue].append(
        InstanceData(modelMatrix: model, color: balloonRopeColor)
      )
      if flameVisible {
        let flameMat = mat4Compose(
          position: pos + rot.act(Vec3(0, -0.72 * s, 0)),
          rotation: rot,
          scale: Vec3(repeating: s * fs)
        )
        instances[MeshSlot.balloonFlame.rawValue].append(
          InstanceData(modelMatrix: flameMat, color: balloonFlameColor)
        )
      }
    }

    // 2. Sightseeing blimps cruising lazily across the skyline.
    let propAngle = t * 14.0
    let propLocalRot = quatFromAxisAngle(kXAxis, propAngle)
    let blimpWinNight = nightAmt > 0.25
    let blimpWinHex: UInt32 = blimpWinNight ? 0xffe49e : 0x9cd6f5
    let blimpWinColor = blimpWinNight ? blimpWindowNightColor : blimpWindowDayColor

    for i in kBlimpSpecs.indices {
      let spec = kBlimpSpecs[i]
      let a = t * spec.speed * spec.dir + spec.phase
      let x = cx + spec.ox + cos(a) * spec.rx
      let z = cz + spec.oz + sin(a) * spec.rz
      let vx = -sin(a) * spec.rx * spec.dir
      let vz = cos(a) * spec.rz * spec.dir
      let gy = max(Float(0), elevFn(x, z))
      let y = gy + spec.alt + sin(t * 0.22 + spec.phase) * 0.3
      let pos = Vec3(x, y, z)
      let yaw = atan2(-vz, vx)
      let rot = quatFromEulerYXZ(
        spec.dir * 0.04,
        yaw,
        cos(t * 0.22 + spec.phase) * 0.025
      )
      let s = spec.scale
      let scaleVec = Vec3(repeating: s)
      let model = mat4Compose(position: pos, rotation: rot, scale: scaleVec)
      let beaconVisible = sin(t * 3.2 + spec.phase) > 0.2

      blimps[i].visible = true
      blimps[i].position = pos
      blimps[i].rotation = rot
      blimps[i].scale = s
      blimps[i].modelMatrix = model
      blimps[i].propAngle = propAngle
      blimps[i].windowColor = blimpWinHex
      blimps[i].beaconVisible = beaconVisible

      instances[MeshSlot.blimpHull.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpHullColors[i])
      )
      instances[MeshSlot.blimpStripe.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpStripeColors[i])
      )
      instances[MeshSlot.blimpNose.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpNoseColor)
      )
      instances[MeshSlot.blimpFins.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpFinColors[i])
      )
      instances[MeshSlot.blimpGondola.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpGondolaColor)
      )
      instances[MeshSlot.blimpWindows.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpWinColor)
      )
      instances[MeshSlot.blimpStruts.rawValue].append(
        InstanceData(modelMatrix: model, color: blimpStrutColor)
      )
      let propRot = rot * propLocalRot
      for side: Float in [-1, 1] {
        let propMat = mat4Compose(
          position: pos + rot.act(Vec3(-0.2 * s, -0.62 * s, side * 0.26 * s)),
          rotation: propRot,
          scale: scaleVec
        )
        instances[MeshSlot.blimpProp.rawValue].append(
          InstanceData(modelMatrix: propMat, color: blimpBladeColor)
        )
      }
      if beaconVisible {
        instances[MeshSlot.blimpBeacon.rawValue].append(
          InstanceData(modelMatrix: model, color: blimpBeaconColor)
        )
      }
    }

    hasVisibleInstances = true

    // 3. Airplanes flying circuits and approaches when the city has an airport.
    if airports.isEmpty {
      for i in planes.indices {
        planes[i].visible = false
        planes[i].strobeVisible = false
      }
      return
    }

    let strobeNight = nightAmt > 0.3
    let strobeHex: UInt32 = strobeNight ? 0xfff5d6 : 0xffffff
    let strobeColor = strobeNight ? planeStrobeNightColor : planeStrobeDayColor
    let unitScale = Vec3(1, 1, 1)

    var slot = 0
    for ai in airports.indices {
      if slot >= planes.count { break }
      let ap = airports[ai]
      let count = ap.size >= 8 ? 3 : 2
      let apGround = max(Float(0), elevFn(ap.cx, ap.cz))
      let fai = Float(ai)
      let fCount = Float(count)

      for k in 0..<count {
        if slot >= planes.count { break }
        let planeIdx = slot
        slot += 1
        let fk = Float(k)
        let dir: Float = (ai + k) % 2 == 0 ? 1 : -1
        let rx: Float = 30.0 + fk * 11.0 + fai * 5.0
        let rz: Float = 18.0 + fk * 7.0 + fai * 4.0
        let speed: Float = 0.14 - fk * 0.018
        let phase = t * speed * dir + fk * ((Float.pi * 2.0) / fCount) + fai * 1.9

        // Offset the oval so the southern tangent passes right over the airport runway.
        let loopZ = ap.cz - rz
        let cp = cos(phase)
        let sp = sin(phase)
        let x = ap.cx + cp * rx
        let z = loopZ + sp * rz
        let vx = -sp * rx * dir * speed
        let vz = cp * rz * dir * speed

        // Smooth descent near phase = +PI/2 (right over the airport) and climb to cruise.
        let nearRunway = 0.5 + 0.5 * sp
        let cruiseAlt: Float = 11.2 + fk * 2.1 + fai * 1.2
        let minAlt: Float = k == 0 ? 0.85 : (3.2 + fk * 1.4)
        let dip = pow(nearRunway, Float(3.2))
        let terrainY = max(apGround, max(Float(0), elevFn(x, z)))
        let y = max(terrainY + 0.7, apGround + cruiseAlt - (cruiseAlt - minAlt) * dip)

        // Derivative of altitude for realistic climb/descent pitch.
        let dNear = 0.5 * cp * dir * speed
        let vy =
          -(cruiseAlt - minAlt) * 3.2 * pow(max(nearRunway, Float(1e-4)), Float(2.2)) * dNear
        let horizSpeed = max(Float(0.01), sqrt(vx * vx + vz * vz))
        let yaw = atan2(-vz, vx)
        let pitch = clampF(atan2(vy, horizSpeed), -0.28, 0.32)
        // Bank gracefully into the curved ends of the oval, level wings over the runway.
        let bank = dir * 0.24 * abs(cp)

        let pos = Vec3(x, y, z)
        let rot = quatFromEulerYXZ(bank, yaw, pitch)
        let model = mat4Compose(position: pos, rotation: rot, scale: unitScale)
        // `slot` is already post-incremented, matching `this.planes[slot++]` in skyLife.ts.
        let strobeVisible = sin(t * 6.5 + Float(slot) * 2.1) > 0.72

        planes[planeIdx].visible = true
        planes[planeIdx].position = pos
        planes[planeIdx].rotation = rot
        planes[planeIdx].modelMatrix = model
        planes[planeIdx].strobeVisible = strobeVisible
        planes[planeIdx].strobeColor = strobeHex

        instances[MeshSlot.planeBody.rawValue].append(
          InstanceData(modelMatrix: model, color: planeBodyColor)
        )
        instances[MeshSlot.planeBelly.rawValue].append(
          InstanceData(modelMatrix: model, color: planeBellyColor)
        )
        instances[MeshSlot.planeAccent.rawValue].append(
          InstanceData(modelMatrix: model, color: planeLiveryColors[planeIdx])
        )
        instances[MeshSlot.planeWings.rawValue].append(
          InstanceData(modelMatrix: model, color: planeWingColor)
        )
        instances[MeshSlot.planeChrome.rawValue].append(
          InstanceData(modelMatrix: model, color: planeChromeColor)
        )
        instances[MeshSlot.planeDark.rawValue].append(
          InstanceData(modelMatrix: model, color: planeDarkColor)
        )
        instances[MeshSlot.planeNavPort.rawValue].append(
          InstanceData(modelMatrix: model, color: planeNavPortColor)
        )
        instances[MeshSlot.planeNavStarboard.rawValue].append(
          InstanceData(modelMatrix: model, color: planeNavStarboardColor)
        )
        if strobeVisible {
          instances[MeshSlot.planeStrobe.rawValue].append(
            InstanceData(modelMatrix: model, color: strobeColor)
          )
        }
      }
    }

    for i in slot..<planes.count {
      planes[i].visible = false
      planes[i].strobeVisible = false
    }
  }
}
