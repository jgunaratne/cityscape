import Foundation
import simd

// MARK: Types

/// Minimal grid view consumed by `RoadCurves`, implemented by `City` and `ProxyBendGrid`.
protocol BendGrid {
  func bendType(at i: Int) -> Int
  func bendCrossing(at i: Int) -> Int
  func bendDir(at i: Int) -> Int
  var bendTerrain: Terrain { get }
}

extension City: BendGrid {
  @inline(__always) func bendType(at i: Int) -> Int { type.safe(i) }
  @inline(__always) func bendCrossing(at i: Int) -> Int { crossing.safe(i) }
  @inline(__always) func bendDir(at i: Int) -> Int { dir.safe(i) }
  @inline(__always) var bendTerrain: Terrain { terrain }
}

/// Sparse proxy grid used for elevated elbow rendering (e.g. `FreewayRender`).
struct ProxyBendGrid: BendGrid {
  var type: [Int: Int]
  var crossing: [Int: Int]?
  var dir: [Int: Int]?
  var terrain: Terrain

  init(
    type: [Int: Int],
    crossing: [Int: Int]? = nil,
    dir: [Int: Int]? = nil,
    terrain: Terrain
  ) {
    self.type = type
    self.crossing = crossing
    self.dir = dir
    self.terrain = terrain
  }

  @inline(__always) func bendType(at i: Int) -> Int { type[i] ?? 0 }
  @inline(__always) func bendCrossing(at i: Int) -> Int { crossing?[i] ?? 0 }
  @inline(__always) func bendDir(at i: Int) -> Int { dir?[i] ?? 0 }
  @inline(__always) var bendTerrain: Terrain { terrain }
}

struct BendMeta {
  var i: Int
  var x: Int
  var z: Int
  var type: Int
  var rail: Bool
  var sx: Int
  var sz: Int
  var cx: Float
  var cz: Float
  var radius: Float
  var ex: Int
  var ez: Int
  var neighbors: (Int, Int)
  var corner: String
}

struct SweepBend {
  var i: Int
  var x: Int
  var z: Int
  var type: Int
  var rail: Bool
  var sx: Int
  var sz: Int
  var cx: Float
  var cz: Float
  var radius: Float
  var ex: Int
  var ez: Int
  var neighbors: (Int, Int)
  var corner: String
  var east: Bool
  var north: Bool

  init(bend: BendMeta, east: Bool, north: Bool) {
    self.i = bend.i
    self.x = bend.x
    self.z = bend.z
    self.type = bend.type
    self.rail = bend.rail
    self.sx = bend.sx
    self.sz = bend.sz
    self.cx = bend.cx
    self.cz = bend.cz
    self.radius = bend.radius
    self.ex = bend.ex
    self.ez = bend.ez
    self.neighbors = bend.neighbors
    self.corner = bend.corner
    self.east = east
    self.north = north
  }
}

struct PathSample: Equatable {
  var x: Float
  var z: Float
  var heading: Float
}

// MARK: File-Local Palette and Helpers

private let kWhite: UInt32 = 0xfefef2
private let kRoadWhite: UInt32 = 0xfbf9e6
private let kRoadYellow: UInt32 = 0xffe091
private let kRoadTar: UInt32 = 0x536077
private let kStreetAsphalt: UInt32 = 0x425270
private let kStreetYellow: UInt32 = 0xffc140
private let kAvenueMedian: UInt32 = 0x8bb83e
private let kBridgeRed: UInt32 = 0xe84b27
private let kEmbankment: UInt32 = 0x8e99a3

private typealias ElevFn = (Float, Float) -> Float
private typealias ArcHeightFn = (Float, Float) -> Float

/// Matches Three.js `Quaternion.setFromEuler(Euler(0, yaw, pitch, 'YXZ'))`.
@inline(__always)
private func yawPitchQuat(_ yaw: Float, _ pitch: Float) -> Quat {
  let c2 = cos(yaw * 0.5)
  let s2 = sin(yaw * 0.5)
  let c3 = cos(pitch * 0.5)
  let s3 = sin(pitch * 0.5)
  return simd_quatf(ix: s2 * s3, iy: s2 * c3, iz: c2 * s3, r: c2 * c3)
}

/// Places a box centered on a sloped road segment, offsetting `localY` along the
/// tilted deck's true upward normal so stripes and barriers stay flush with the
/// asphalt instead of sinking or floating on steep grades.
private func addPitched(
  _ b: RecipeBuilder,
  _ shape: String,
  _ mx: Float,
  _ hm: Float,
  _ mz: Float,
  _ localY: Float,
  _ len: Float,
  _ h: Float,
  _ w: Float,
  _ color: UInt32,
  _ yaw: Float,
  _ pitch: Float
) {
  let sp = sin(pitch)
  let cp = cos(pitch)
  let cy = cos(yaw)
  let sy = sin(yaw)
  b.add(
    shape,
    mx - sp * localY * cy,
    hm + cp * localY,
    mz + sp * localY * sy,
    len,
    h,
    w,
    color,
    0,
    yawPitchQuat(yaw, pitch)
  )
}

/// Smooths interior height samples while keeping both shared tile-edge endpoints pinned.
private func smoothPinned(_ vals: [Float], _ passes: Int = 2) -> [Float] {
  var cur = vals
  let last = cur.count - 1
  if last < 2 { return cur }
  for _ in 0..<passes {
    var next = cur
    for k in 1..<last {
      next[k] = cur[k - 1] * 0.25 + cur[k] * 0.5 + cur[k + 1] * 0.25
    }
    cur = next
  }
  return cur
}

@inline(__always)
private func angleDelta(_ a: Float, _ b: Float) -> Float {
  var d = b - a
  let twoPi = Float.pi * 2.0
  while d > Float.pi { d -= twoPi }
  while d < -Float.pi { d += twoPi }
  return abs(d)
}

@inline(__always)
private func signInt(_ v: Int) -> Int {
  v > 0 ? 1 : (v < 0 ? -1 : 0)
}

@inline(__always)
private func normalizeZero(_ v: Float) -> Float {
  (v == 0 || !v.isFinite) ? 0 : v
}

// MARK: RoadCurves

enum RoadCurves {
  /// Returns ordered, 4-connected tile IDs on the 160x160 grid from `start` to `end`
  /// following a smooth quadratic Bezier sweep (`bend = 1` or `-1`), or a straight
  /// line when `start` and `end` are axis-aligned.
  static func curvedFootprint(_ start: Int, _ end: Int, _ bend: Int = 1) -> [Int] {
    if start < 0 || start >= kGridLen || end < 0 || end >= kGridLen { return [] }
    if start == end { return [start] }

    let x0 = start % kGridN
    let z0 = start / kGridN
    let x1 = end % kGridN
    let z1 = end / kGridN
    let dx = x1 - x0
    let dz = z1 - z0

    if dx == 0 || dz == 0 {
      let sx = signInt(dx)
      let sz = signInt(dz)
      var ids: [Int] = []
      var x = x0
      var z = z0
      while x != x1 || z != z1 {
        ids.append(z * kGridN + x)
        x += sx
        z += sz
      }
      ids.append(end)
      return ids
    }

    // Pick the bounding-box corner control point on the requested bend side so the
    // curve stays strictly in bounds and monotonic along both axes.
    let side = bend < 0 ? -1 : 1
    let useZCorner = dx * dz * side > 0
    let cx = Double(useZCorner ? x0 : x1)
    let cz = Double(useZCorner ? z1 : z0)
    let dx0 = Double(x0)
    let dz0 = Double(z0)
    let dx1 = Double(x1)
    let dz1 = Double(z1)

    let steps = max(8 * (abs(dx) + abs(dz)), 64)
    var ids: [Int] = [start]
    var curX = x0
    var curZ = z0

    for s in 1...steps {
      let t = Double(s) / Double(steps)
      let u = 1.0 - t
      let bx = u * u * dx0 + 2.0 * u * t * cx + t * t * dx1
      let bz = u * u * dz0 + 2.0 * u * t * cz + t * t * dz1
      let tx = Int(floor(bx + 0.5))
      let tz = Int(floor(bz + 0.5))

      while curX != tx || curZ != tz {
        let stepX = signInt(tx - curX)
        let stepZ = signInt(tz - curZ)
        if stepX != 0 && stepZ != 0 {
          let ex = bx - Double(curX + stepX)
          let ez0 = bz - Double(curZ)
          let ex0 = bx - Double(curX)
          let ez = bz - Double(curZ + stepZ)
          let errXFirst = ex * ex + ez0 * ez0
          let errZFirst = ex0 * ex0 + ez * ez
          if errXFirst <= errZFirst {
            curX += stepX
          } else {
            curZ += stepZ
          }
        } else if stepX != 0 {
          curX += stepX
        } else {
          curZ += stepZ
        }
        ids.append(curZ * kGridN + curX)
      }
    }

    return ids
  }

  private static func neighborConnects(
    _ city: BendGrid,
    _ j: Int,
    _ rail: Bool,
    _ isEW: Bool
  ) -> Bool {
    let cr = city.bendCrossing(at: j)
    if cr == 1 { return rail ? isEW : !isEW }
    if cr == 2 { return rail ? !isEW : isEW }
    let t = city.bendType(at: j)
    return rail ? RoadTopology.isRail(t) : RoadTopology.isStreet(t)
  }

  /// Returns corner metadata if tile `i` is an ordinary street (`1, 12, 13, 14`) or
  /// surface rail (`17`) with exactly two perpendicular same-network neighbors and
  /// is not a crossing, intersection, or station; otherwise `nil`.
  static func bendAt(_ city: BendGrid?, _ i: Int, _ rail: Bool) -> BendMeta? {
    guard let city = city, i >= 0, i < kGridLen else { return nil }
    if city.bendCrossing(at: i) != 0 { return nil }

    let t = city.bendType(at: i)
    if rail ? (t != 17) : !RoadTopology.isStreet(t) { return nil }

    let x = i % kGridN
    let z = i / kGridN
    var ew: [(dx: Int, id: Int)] = []
    var ns: [(dz: Int, id: Int)] = []

    if x < kGridN - 1 && neighborConnects(city, i + 1, rail, true) {
      ew.append((dx: 1, id: i + 1))
    }
    if x > 0 && neighborConnects(city, i - 1, rail, true) {
      ew.append((dx: -1, id: i - 1))
    }
    if z < kGridN - 1 && neighborConnects(city, i + kGridN, rail, false) {
      ns.append((dz: 1, id: i + kGridN))
    }
    if z > 0 && neighborConnects(city, i - kGridN, rail, false) {
      ns.append((dz: -1, id: i - kGridN))
    }

    if ew.count != 1 || ns.count != 1 { return nil }

    let sx = ew[0].dx
    let sz = ns[0].dz
    return BendMeta(
      i: i,
      x: x,
      z: z,
      type: t,
      rail: rail,
      sx: sx,
      sz: sz,
      cx: Float(x) + 0.5 * Float(sx),
      cz: Float(z) + 0.5 * Float(sz),
      radius: 0.5,
      ex: ew[0].id,
      ez: ns[0].id,
      neighbors: (ew[0].id, ns[0].id),
      corner: (sz > 0 ? "S" : "N") + (sx > 0 ? "E" : "W")
    )
  }

  private static func arcPoint(
    _ x: Float,
    _ z: Float,
    _ sx: Float,
    _ sz: Float,
    _ r: Float,
    _ phi: Float
  ) -> (px: Float, pz: Float, angle: Float) {
    let s = sin(phi)
    let c = cos(phi)
    return (
      px: x + (0.5 - r * s) * sx,
      pz: z + (0.5 - r * c) * sz,
      angle: atan2(-s * sz, -c * sx)
    )
  }

  private static func emitArcStrip(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ sx: Float,
    _ sz: Float,
    _ segs: Int,
    _ shape: String,
    _ y: Float,
    _ h: Float,
    _ latCenter: Float,
    _ width: Float,
    _ color: UInt32,
    _ rings: Int = 1,
    _ heightAt: ArcHeightFn? = nil
  ) {
    let rIn = max(Float(0.004), 0.5 - latCenter - width * 0.5)
    let rOut = 0.5 - latCenter + width * 0.5
    let dPhi = (Float.pi * 0.5) / Float(segs)
    let tanHalf = tan(dPhi * 0.5)
    let fRings = Float(rings)

    for ring in 0..<rings {
      let ra = rIn + (Float(ring) / fRings) * (rOut - rIn)
      let rb = rIn + (Float(ring + 1) / fRings) * (rOut - rIn)
      let rm = (ra + rb) * 0.5
      let rw = rb - ra
      let len = (rings > 1 ? 2.0 * (rm + rw * 0.3) : 2.0 * rb) * tanHalf

      for k in 0..<segs {
        let phi0 = Float(k) * dPhi
        let phi1 = Float(k + 1) * dPhi
        let phi = (Float(k) + 0.5) * dPhi
        let pt = arcPoint(x, z, sx, sz, rm, phi)
        let yBias = -(Float(k & 1) * 0.00025 + Float(ring & 1) * 0.00012)
        if let heightAt = heightAt {
          let h0 = heightAt(rm, phi0)
          let h1 = heightAt(rm, phi1)
          let hm = (h0 + h1) * 0.5
          let dh = h1 - h0
          let arcRun = max(rm, Float(0.35)) * dPhi
          let pitch = clampF(atan2(dh, arcRun), -0.45, 0.45)
          let len3D = len / max(Float(0.75), cos(pitch)) + 0.004
          addPitched(b, shape, pt.px, hm, pt.pz, y + yBias, len3D, h, rw, color, pt.angle, pitch)
        } else {
          b.add(shape, pt.px, y + yBias, pt.pz, len, h, rw, color, pt.angle)
        }
      }
    }
  }

  private static func emitArcDashes(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ sx: Float,
    _ sz: Float,
    _ shape: String,
    _ y: Float,
    _ h: Float,
    _ latCenter: Float,
    _ width: Float,
    _ color: UInt32,
    _ targetLen: Float,
    _ heightAt: ArcHeightFn? = nil
  ) {
    let r = 0.5 - latCenter
    let arcLen = r * Float.pi * 0.5
    let count = max(2, Int(floor(arcLen / (targetLen * 2.0) + 0.5)))
    let fCount = Float(count)
    let dashLen = min(targetLen, (arcLen / fCount) * 0.58)
    let halfDPhi = min(Float(0.2), dashLen / max(r * 2.0, Float(1e-3)))
    for k in 0..<count {
      let phi = ((Float(k) + 0.5) / fCount) * Float.pi * 0.5
      let pt = arcPoint(x, z, sx, sz, r, phi)
      if let heightAt = heightAt {
        let h0 = heightAt(r, max(Float(0), phi - halfDPhi))
        let h1 = heightAt(r, min(Float.pi * 0.5, phi + halfDPhi))
        let hm = (h0 + h1) * 0.5
        let dh = h1 - h0
        let run = max(max(r, Float(0.35)) * halfDPhi * 2.0, Float(1e-4))
        let pitch = clampF(atan2(dh, run), -0.45, 0.45)
        addPitched(
          b,
          shape,
          pt.px,
          hm,
          pt.pz,
          y,
          dashLen / max(Float(0.75), cos(pitch)),
          h,
          width,
          color,
          pt.angle,
          pitch
        )
      } else {
        b.add(shape, pt.px, y, pt.pz, dashLen, h, width, color, pt.angle)
      }
    }
  }

  private static func drawCurvedRail(
    _ b: RecipeBuilder,
    _ city: BendGrid,
    _ x: Int,
    _ z: Int,
    _ bend: BendMeta,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let sx = Float(bend.sx)
    let sz = Float(bend.sz)
    let type = bend.type
    let bridge = city.bendTerrain.water(x, z)
    let segs = lod == 0 ? 10 : (lod == 1 ? 6 : 4)

    if bridge {
      emitArcStrip(
        b, fx, fz, sx, sz, segs, "box", -0.017, 0.116, 0, 0.96, 0xb2bcc2, lod < 2 ? 4 : 2
      )
      for edge: Float in [-0.395, 0.395] {
        let pt = arcPoint(fx, fz, sx, sz, 0.5 - edge, Float.pi * 0.25)
        b.add("box", pt.px, -0.115, pt.pz, 0.117, 0.33, 0.088, 0xaab5bb, pt.angle)
        b.add("box", pt.px, -0.29, pt.pz, 0.132, 0.32, 0.106, 0x4c5b70, pt.angle)
      }
      let center = arcPoint(fx, fz, sx, sz, 0.5, Float.pi * 0.25)
      b.add("box", center.px, -0.105, center.pz, 0.14, 0.064, 0.88, 0x4c5b70, center.angle)

      for side: Float in [-1, 1] {
        let rGirder: Float = 0.5 - side * 0.31
        let rGuard: Float = 0.5 - side * 0.448
        emitArcStrip(
          b, fx, fz, sx, sz, segs, "box", -0.102, 0.06, side * 0.31, 0.062, 0x4c5b70, 1
        )

        if lod < 2 {
          emitArcStrip(
            b, fx, fz, sx, sz, segs, "box", -0.185, 0.032, side * 0.31, 0.048, 0x1b7f8c, 1
          )
          let lowCount = 4
          for k in 0..<lowCount {
            let p0 = arcPoint(
              fx, fz, sx, sz, rGirder, (Float(k) / Float(lowCount)) * Float.pi * 0.5
            )
            let p1 = arcPoint(
              fx, fz, sx, sz, rGirder, (Float(k + 1) / Float(lowCount)) * Float.pi * 0.5
            )
            let y0: Float = (k % 2 == 0) ? -0.09 : -0.185
            let y1: Float = (k % 2 == 0) ? -0.185 : -0.09
            b.rod(Vec3(p0.px, y0, p0.pz), Vec3(p1.px, y1, p1.pz), 0.024, 0x4c5b70)
          }

          emitArcStrip(
            b, fx, fz, sx, sz, segs, "box", 0.06, 0.042, side * 0.448, 0.052, 0x4c5b70, 1
          )
          emitArcStrip(
            b, fx, fz, sx, sz, segs, "box", 0.335, 0.04, side * 0.448, 0.048, 0x15a6ae, 1
          )

          let postAngles: [Float] = [0.07, Float.pi / 6.0, Float.pi / 3.0, Float.pi * 0.5 - 0.07]
          for k in 0..<postAngles.count {
            let p = arcPoint(fx, fz, sx, sz, rGuard, postAngles[k])
            b.add("box", p.px, 0.197, p.pz, 0.038, 0.26, 0.042, 0x4c5b70, p.angle)
            if k < postAngles.count - 1 {
              let pNext = arcPoint(fx, fz, sx, sz, rGuard, postAngles[k + 1])
              let y0: Float = (k % 2 == 0) ? 0.065 : 0.33
              let y1: Float = (k % 2 == 0) ? 0.33 : 0.065
              b.rod(Vec3(p.px, y0, p.pz), Vec3(pNext.px, y1, pNext.pz), 0.028, 0x1b7f8c)
            }
          }
        } else {
          emitArcStrip(
            b, fx, fz, sx, sz, segs, "box", 0.064, 0.05, side * 0.448, 0.05, 0x1b7f8c, 1
          )
        }
      }
    }

    emitArcStrip(b, fx, fz, sx, sz, segs, "box", 0.033, 0.07, 0, 0.64, 0x978d7b, lod < 2 ? 3 : 2)
    if lod < 2 {
      for k in 0..<4 {
        let phi = ((Float(k) + 0.5) / 4.0) * Float.pi * 0.5
        let pt = arcPoint(fx, fz, sx, sz, 0.5, phi)
        b.add("box", pt.px, 0.072, pt.pz, 0.09, 0.021, 0.53, 0x584331, pt.angle)
      }
    }
    for side: Float in [-1, 1] {
      emitArcStrip(b, fx, fz, sx, sz, segs, "box", 0.089, 0.04, side * 0.155, 0.039, 0xdfdacc, 1)
    }
    if lod == 0, let recipe = b as? Recipe {
      recipe.trains.append((x: x, z: z, kind: type))
    }
  }

  private static func drawCurvedRoad(
    _ b: RecipeBuilder,
    _ city: BendGrid,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ bend: BendMeta,
    _ lod: Int,
    _ elevFn: ElevFn? = nil
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let sx = Float(bend.sx)
    let sz = Float(bend.sz)
    let type = bend.type
    let bridge = city.bendTerrain.water(x, z)
    let highway = type == 14 || type == 47
    let mega = type == 47
    let roadWidth: Float = type == 1 ? 0.58 : (mega ? 1.0 : 0.94)
    let segs: Int =
      highway
      ? (lod == 0 ? 18 : (lod == 1 ? 10 : 6))
      : (lod == 0 ? 12 : (lod == 1 ? 7 : 4))

    let prevLift = b.lift
    var heightAt: ArcHeightFn? = nil
    if let elevFn = elevFn, !bridge {
      b.lift = 0
      var rawH: [Float] = []
      rawH.reserveCapacity(segs + 1)
      let fSegs = Float(segs)
      for k in 0...segs {
        let phi = (Float(k) / fSegs) * Float.pi * 0.5
        let p = arcPoint(fx, fz, sx, sz, 0.5, phi)
        let nx = -sin(phi) * sx
        let nz = -cos(phi) * sz
        rawH.append(GradedRoad.roadDeckHeight(elevFn, p.px, p.pz, nx, nz, roadWidth))
      }
      let smoothH = smoothPinned(rawH, 3)
      // Keep the entire cross-section level at each phi so both tile-edge seams
      // match neighboring straight/curved roads with zero vertical tear.
      let sampleArcHeight: ArcHeightFn = { _, phi in
        let f = clampF((phi / (Float.pi * 0.5)) * fSegs, 0, fSegs)
        let k0 = min(segs - 1, Int(floor(f)))
        let frac = f - Float(k0)
        return smoothH[k0] + (smoothH[k0 + 1] - smoothH[k0]) * frac
      }
      heightAt = sampleArcHeight

      // Smooth, pitched curved embankment skirt hugging the bend directly under the deck.
      let embSegs = segs
      let dPhi = (Float.pi * 0.5) / Float(embSegs)
      let tanHalf = tan(dPhi * 0.5)
      let embW = roadWidth + 0.02
      let rIn = max(Float(0.01), 0.5 - embW * 0.5)
      let rOut: Float = 0.5 + embW * 0.5
      let rm = (rIn + rOut) * 0.5
      let rw = rOut - rIn
      for k in 0..<embSegs {
        let phi0 = Float(k) * dPhi
        let phi1 = Float(k + 1) * dPhi
        let phi = (Float(k) + 0.5) * dPhi
        let p = arcPoint(fx, fz, sx, sz, rm, phi)
        let pIn = arcPoint(fx, fz, sx, sz, rIn, phi)
        let pOut = arcPoint(fx, fz, sx, sz, rOut, phi)
        let h0 = sampleArcHeight(rm, phi0)
        let h1 = sampleArcHeight(rm, phi1)
        let hm = (h0 + h1) * 0.5
        let gMid = max(Float(0), elevFn(p.px, p.pz))
        let gIn = max(Float(0), elevFn(pIn.px, pIn.pz))
        let gOut = max(Float(0), elevFn(pOut.px, pOut.pz))
        let minG = min(min(gMid, min(gIn, gOut)), min(h0, h1))
        let botY = max(Float(-0.2), minG - 0.55)
        let embH = hm - botY
        if embH > 0.04 {
          let pitch = clampF(atan2(h1 - h0, 0.5 * dPhi), -0.45, 0.45)
          let len = (2.0 * rOut * tanHalf) / max(Float(0.75), cos(pitch)) + 0.008
          addPitched(
            b, "box", p.px, hm, p.pz, 0.02 - embH * 0.5, len, embH, rw, kEmbankment, p.angle, pitch
          )
        }
      }
    }
    defer { b.lift = prevLift }

    if type == 1 {
      emitArcStrip(
        b,
        fx,
        fz,
        sx,
        sz,
        segs,
        bridge ? "box" : "paving",
        bridge ? -0.032 : 0.018,
        bridge ? 0.154 : 0.043,
        0,
        bridge ? 0.72 : 0.83,
        bridge ? 0xd8d3b9 : 0xc7c9bb,
        lod < 2 ? 3 : 2,
        heightAt
      )
      emitArcStrip(
        b,
        fx,
        fz,
        sx,
        sz,
        segs,
        "asphalt",
        0.046,
        0.015,
        0,
        0.57,
        kRoadTar,
        lod < 2 ? 3 : 2,
        heightAt
      )
      if lod < 2 {
        emitArcDashes(
          b, fx, fz, sx, sz, "box", 0.056, 0.006, 0, 0.021, kRoadYellow, 0.15, heightAt
        )
        if lod == 0 {
          for side: Float in [-1, 1] {
            emitArcStrip(
              b,
              fx,
              fz,
              sx,
              sz,
              segs,
              "box",
              0.055,
              0.005,
              side * 0.257,
              0.014,
              kRoadWhite,
              1,
              heightAt
            )
          }
        }
        if bridge {
          let pt = arcPoint(fx, fz, sx, sz, 0.5, Float.pi * 0.25)
          b.add("box", pt.px, -0.22, pt.pz, 0.17, 0.28, 0.51, 0x9caaac, pt.angle)
          for side: Float in [-1, 1] {
            emitArcStrip(
              b,
              fx,
              fz,
              sx,
              sz,
              segs,
              "box",
              0.103,
              0.103,
              side * 0.341,
              0.042,
              kBridgeRed,
              1
            )
          }
        }
      }
      return
    }

    // Ordinary streets 12 (ONE_WAY), 13 (AVENUE), 14 (FREEWAY), 47 (MEGA_HIGHWAY).
    if bridge {
      emitArcStrip(
        b, fx, fz, sx, sz, segs, "box", -0.017, 0.116, 0, 0.96, 0xb2bcc2, lod < 2 ? 4 : 2
      )
      for edge: Float in [-0.395, 0.395] {
        let pt = arcPoint(fx, fz, sx, sz, 0.5 - edge, Float.pi * 0.25)
        b.add("box", pt.px, -0.115, pt.pz, 0.117, 0.33, 0.088, 0xaab5bb, pt.angle)
      }
    }
    let deckRings = highway ? (lod == 0 ? 6 : (lod == 1 ? 4 : 2)) : (lod < 2 ? 4 : 2)
    emitArcStrip(
      b,
      fx,
      fz,
      sx,
      sz,
      segs,
      "asphalt",
      0.046,
      0.048,
      0,
      mega ? 1.0 : 0.94,
      mega ? 0x384660 : kStreetAsphalt,
      deckRings,
      heightAt
    )
    if lod == 2 { return }

    if mega {
      for side: Float in [-1, 1] {
        emitArcStrip(
          b, fx, fz, sx, sz, segs, "box", 0.114, 0.09, side * 0.482, 0.036, 0xced4d5, 1, heightAt
        )
        emitArcStrip(
          b, fx, fz, sx, sz, segs, "box", 0.074, 0.007, side * 0.452, 0.011, kWhite, 1, heightAt
        )
        for lane: Float in [0.145, 0.252, 0.359] {
          emitArcDashes(
            b, fx, fz, sx, sz, "box", 0.074, 0.008, side * lane, 0.012, kWhite, 0.145, heightAt
          )
        }
        emitArcStrip(
          b, fx, fz, sx, sz, segs, "box", 0.075, 0.009, side * 0.034, 0.012, 0xffc140, 1, heightAt
        )
      }
      emitArcStrip(
        b, fx, fz, sx, sz, segs, "box", 0.104, 0.068, 0, 0.04, 0xb8c2ca, 1, heightAt
      )
      return
    }

    for side: Float in [-1, 1] {
      if bridge || type == 14 {
        emitArcStrip(
          b, fx, fz, sx, sz, segs, "box", 0.112, 0.086, side * 0.454, 0.043, 0xced4d5, 1, heightAt
        )
      }
      emitArcStrip(
        b, fx, fz, sx, sz, segs, "box", 0.074, 0.007, side * 0.407, 0.014, kWhite, 1, heightAt
      )
      if type != 12 {
        emitArcDashes(
          b, fx, fz, sx, sz, "box", 0.074, 0.008, side * 0.213, 0.018, kWhite, 0.16, heightAt
        )
      }
    }

    if type == 12 {
      let dir = city.bendDir(at: i)
      let reverse =
        (dir == 0 && bend.sx == 1)
        || (dir == 2 && bend.sx == -1)
        || (dir == 1 && bend.sz == -1)
        || (dir == 3 && bend.sz == 1)
      let pt = arcPoint(fx, fz, sx, sz, 0.5, Float.pi * 0.25)
      let ay: Float = heightAt?(0.5, Float.pi * 0.25) ?? 0
      let flowAngle = reverse ? pt.angle + Float.pi : pt.angle
      let c = cos(flowAngle)
      let s = sin(flowAngle)
      b.add(
        "box", pt.px - 0.07 * c, ay + 0.077, pt.pz + 0.07 * s, 0.44, 0.01, 0.059, kWhite, flowAngle
      )
      for k in 0..<5 {
        let fk = Float(k)
        let off: Float = 0.087 + fk * 0.04
        b.add(
          "box",
          pt.px + off * c,
          ay + 0.077,
          pt.pz - off * s,
          0.044,
          0.011,
          0.272 - fk * 0.052,
          kWhite,
          flowAngle
        )
      }
    } else {
      emitArcStrip(
        b,
        fx,
        fz,
        sx,
        sz,
        segs,
        "box",
        0.082,
        0.027,
        0,
        type == 13 ? 0.076 : 0.045,
        type == 13 ? kAvenueMedian : kStreetYellow,
        1,
        heightAt
      )
    }
  }

  // Adjacent, opposing quarter turns form the diagonal part of a long sweep.
  // Share a tangent across their seam instead of rendering a chain of S-bends.
  private static func diagonal(_ city: BendGrid, _ bend: BendMeta?) -> SweepBend? {
    let terrain = city.bendTerrain
    guard let bend = bend, !terrain.water(bend.x, bend.z) else { return nil }
    let a = bendAt(city, bend.ex, bend.rail)
    let b = bendAt(city, bend.ez, bend.rail)
    let east = a.map { $0.sz == -bend.sz && !terrain.water($0.x, $0.z) } ?? false
    let north = b.map { $0.sx == -bend.sx && !terrain.water($0.x, $0.z) } ?? false
    return (east || north) ? SweepBend(bend: bend, east: east, north: north) : nil
  }

  private static func onSweep(_ b: SweepBend, _ t: Float) -> PathSample {
    let fx = Float(b.x)
    let fz = Float(b.z)
    let sx = Float(b.sx)
    let sz = Float(b.sz)
    let u: Float = 1.0 - t
    let ax: Float = 0.5 - (b.east ? 0.5 : 0.76) / 3.0
    let az: Float = b.east ? (1.0 / 6.0) : 0.0
    let bx: Float = b.north ? (1.0 / 6.0) : 0.0
    let bz: Float = 0.5 - (b.north ? 0.5 : 0.76) / 3.0
    let px = 0.5 * u * u * u + 3.0 * ax * u * u * t + 3.0 * bx * u * t * t
    let pz = 0.5 * t * t * t + 3.0 * az * u * u * t + 3.0 * bz * u * t * t
    let dx = (ax - 0.5) * u * u + 2.0 * (bx - ax) * u * t - bx * t * t
    let dz = az * u * u + 2.0 * (bz - az) * u * t + (0.5 - bz) * t * t
    return PathSample(
      x: fx + sx * px,
      z: fz + sz * pz,
      heading: atan2(-dz * sz, dx * sx)
    )
  }

  private static func drawSweep(
    _ b: RecipeBuilder,
    _ bend: SweepBend,
    _ lod: Int,
    _ elevFn: ElevFn? = nil
  ) {
    let type = bend.type
    let rail = bend.rail
    let x = bend.x
    let z = bend.z
    let highway = !rail && (type == 14 || type == 47)
    let mega = !rail && type == 47
    let roadWidth: Float = rail ? 0.64 : (type == 1 ? 0.58 : (mega ? 1.0 : 0.94))
    let n: Int =
      highway
      ? (lod == 0 ? 16 : (lod == 1 ? 10 : 4))
      : (lod == 0 ? 12 : (lod == 1 ? 8 : 4))
    let points = (0...n).map { onSweep(bend, Float($0) / Float(n)) }
    let gradedElev: ElevFn? = rail ? nil : elevFn
    let heights: [Float]? = gradedElev.map { fn in
      smoothPinned(
        points.map { p in
          GradedRoad.roadDeckHeight(fn, p.x, p.z, sin(p.heading), cos(p.heading), roadWidth)
        },
        3
      )
    }
    let prevLift = b.lift
    if let fn = gradedElev, let heights = heights {
      b.lift = 0
      // Continuous pitched embankment skirt underneath the diagonal sweep (no flat stair-steps).
      let hw = roadWidth * 0.5 + 0.01
      let step = max(1, n / 8)
      for k in stride(from: 0, to: n, by: step) {
        let k1 = min(n, k + step)
        let p0 = points[k]
        let p1 = points[k1]
        let mx = (p0.x + p1.x) * 0.5
        let mz = (p0.z + p1.z) * 0.5
        let dx = p1.x - p0.x
        let dz = p1.z - p0.z
        let segLen = hypot(dx, dz)
        if segLen < 1e-4 { continue }
        let nx = sin(p0.heading)
        let nz = cos(p0.heading)
        let h0 = heights[k]
        let h1 = heights[k1]
        let hm = (h0 + h1) * 0.5
        let gMid = max(Float(0), fn(mx, mz))
        let gLeft = max(Float(0), fn(mx - nx * hw, mz - nz * hw))
        let gRight = max(Float(0), fn(mx + nx * hw, mz + nz * hw))
        let minG = min(min(gMid, min(gLeft, gRight)), min(h0, h1))
        let botY = max(Float(-0.2), minG - 0.55)
        let embH = hm - botY
        if embH > 0.04 {
          let turn = angleDelta(p0.heading, p1.heading)
          let yaw = atan2(-dz, dx)
          let pitch = clampF(atan2(h1 - h0, segLen), -0.45, 0.45)
          let len3D = (segLen + 0.015 + turn * hw * 0.6) / max(Float(0.75), cos(pitch))
          addPitched(
            b, "box", mx, hm, mz, 0.02 - embH * 0.5, len3D, embH, hw * 2.0, kEmbankment, yaw, pitch
          )
        }
      }
    }
    defer {
      if gradedElev != nil { b.lift = prevLift }
    }

    func stripe(
      _ shape: String,
      _ offset: Float,
      _ y: Float,
      _ width: Float,
      _ height: Float,
      _ color: UInt32,
      _ dashed: Bool = false,
      _ rings: Int = 1
    ) {
      let rw = width / Float(rings)
      for ring in 0..<rings {
        let lat = offset - width * 0.5 + (Float(ring) + 0.5) * rw
        var prev: (u: Float, v: Float, heading: Float, h: Float, k: Int)? = nil
        for k in 0...n {
          let p = points[k]
          let u = p.x + sin(p.heading) * lat
          let v = p.z + cos(p.heading) * lat
          let hk: Float = heights?[k] ?? 0
          guard let pr = prev else {
            prev = (u: u, v: v, heading: p.heading, h: hk, k: k)
            continue
          }
          let dx = u - pr.u
          let dz = v - pr.v
          // Guard against inner-edge offset-curve cusps where a wide highway's
          // half-width exceeds the local radius of curvature: skip backward-folding
          // samples so yaw never flips 180 degrees (which would invert pitch on hills).
          let pPrev = points[pr.k]
          let cdx = p.x - pPrev.x
          let cdz = p.z - pPrev.z
          let cLen = max(Float(1e-4), hypot(cdx, cdz))
          let forward = (dx * cdx + dz * cdz) / cLen
          if forward <= 0.002 && k < n { continue }

          if !dashed || ((k * 4) / n) % 2 == 0 {
            let segDist = hypot(dx, dz)
            if segDist > 1e-4 && forward > 0 {
              let turn = angleDelta(pr.heading, p.heading)
              let pad: Float = dashed ? 0 : 0.006 + turn * rw * 0.55
              let yBias = -(Float(k & 1) * 0.0002 + Float(ring & 1) * 0.0001)
              let yaw = atan2(-dz, dx)
              let mx = (u + pr.u) * 0.5
              let mz = (v + pr.v) * 0.5
              if heights != nil {
                let dh = hk - pr.h
                let hm = (hk + pr.h) * 0.5
                let pitch = clampF(atan2(dh, max(segDist, cLen * 0.65)), -0.45, 0.45)
                let len3D = segDist / max(Float(0.75), cos(pitch)) + pad
                addPitched(b, shape, mx, hm, mz, y + yBias, len3D, height, rw, color, yaw, pitch)
              } else {
                b.add(shape, mx, y + yBias, mz, segDist + pad, height, rw, color, yaw)
              }
            }
          }
          prev = (u: u, v: v, heading: p.heading, h: hk, k: k)
        }
      }
    }

    if rail {
      stripe("box", 0, 0.033, 0.64, 0.07, 0x978d7b, false, lod < 2 ? 3 : 2)
      if lod == 0 {
        for k in stride(from: 1, to: n, by: 2) {
          let p = points[k]
          b.box(p.x, 0.072, p.z, 0.09, 0.021, 0.53, 0x584331, p.heading)
        }
        if let recipe = b as? Recipe {
          recipe.trains.append((x: x, z: z, kind: type))
        }
      }
      for side: Float in [-1, 1] {
        stripe("box", side * 0.155, 0.089, 0.039, 0.04, 0xdfdacc)
      }
    } else {
      let narrow = type == 1
      let deckRings = highway ? (lod == 0 ? 5 : (lod == 1 ? 3 : 2)) : (lod < 2 ? 3 : 2)
      if !highway {
        stripe("paving", 0, 0.018, narrow ? 0.83 : 0.98, 0.043, 0xc7c9bb, false, deckRings)
      }
      stripe(
        "asphalt",
        0,
        0.046,
        narrow ? 0.57 : (mega ? 1.0 : 0.94),
        narrow ? 0.015 : 0.048,
        narrow ? kRoadTar : (mega ? 0x384660 : kStreetAsphalt),
        false,
        deckRings
      )
      if lod < 2 {
        let top: Float = narrow ? 0.056 : 0.074
        if mega {
          for side: Float in [-1, 1] {
            stripe("box", side * 0.482, 0.114, 0.036, 0.09, 0xced4d5)
            stripe("box", side * 0.452, top, 0.011, 0.007, kWhite)
            for lane: Float in [0.145, 0.252, 0.359] {
              stripe("box", side * lane, top, 0.012, 0.008, kWhite, true)
            }
            stripe("box", side * 0.034, top + 0.001, 0.012, 0.009, kStreetYellow)
          }
          stripe("box", 0, 0.104, 0.04, 0.068, 0xb8c2ca)
        } else {
          for side: Float in [-1, 1] {
            stripe("box", side * (narrow ? 0.257 : 0.405), top, 0.016, 0.005, kWhite)
            if !narrow && type != 12 {
              stripe("box", side * 0.21, top, 0.016, 0.005, kWhite, true)
            }
            if type == 14 {
              stripe("box", side * 0.454, 0.112, 0.043, 0.086, 0xced4d5)
            }
          }
          if type != 12 {
            stripe(
              "box",
              0,
              type == 13 ? 0.082 : top,
              type == 13 ? 0.076 : (type == 14 ? 0.045 : 0.024),
              type == 13 ? 0.027 : 0.008,
              type == 13 ? kAvenueMedian : (type == 14 ? kStreetYellow : kRoadYellow),
              narrow
            )
          }
        }
      }
    }
  }

  /// Emits smooth quarter-circle curved geometry (or a shared-tangent diagonal sweep)
  /// for tile `(x, z)` if `bendAt(city, i, rail)` is non-nil. Returns `true` when emitted.
  @discardableResult
  static func drawBend(
    _ b: RecipeBuilder,
    _ city: BendGrid,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ rail: Bool,
    _ lod: Int = 0,
    _ elevFn: ((Float, Float) -> Float)? = nil
  ) -> Bool {
    guard let bend = bendAt(city, i, rail) else { return false }
    if let sweep = diagonal(city, bend) {
      drawSweep(b, sweep, lod, elevFn)
      return true
    }
    if rail {
      drawCurvedRail(b, city, x, z, bend, lod)
    } else {
      drawCurvedRoad(b, city, x, z, i, bend, lod, elevFn)
    }
    return true
  }

  /// Samples `(x, z, heading)` at `fraction` in `[0, 1]` along the centerline of tile `i`
  /// from adjacent tile `from` to adjacent tile `to`. Uses a quarter-circle arc between
  /// edge midpoints when `from` and `to` meet at a right angle, otherwise straight.
  static func sampleBend(
    _ city: BendGrid?,
    _ i: Int,
    _ rail: Bool,
    _ from: Int?,
    _ to: Int?,
    _ fraction: Float
  ) -> PathSample {
    let t = clampF(fraction.isFinite ? fraction : 0, 0, 1)
    let ix = i % kGridN
    let iz = i / kGridN
    let fix = Float(ix)
    let fiz = Float(iz)

    let validFrom = from.flatMap { ($0 >= 0 && $0 < kGridLen) ? $0 : nil }
    let validTo = to.flatMap { ($0 >= 0 && $0 < kGridLen) ? $0 : nil }
    let fx = validFrom.map { ($0 % kGridN) - ix } ?? 0
    let fz = validFrom.map { ($0 / kGridN) - iz } ?? 0
    let tx = validTo.map { ($0 % kGridN) - ix } ?? 0
    let tz = validTo.map { ($0 / kGridN) - iz } ?? 0
    let adjFrom = abs(fx) + abs(fz) == 1
    let adjTo = abs(tx) + abs(tz) == 1

    let ffx = Float(fx)
    let ffz = Float(fz)
    let ftx = Float(tx)
    let ftz = Float(tz)

    if adjFrom && adjTo && fx * tx + fz * tz == 0 {
      if let city = city, let sweep = diagonal(city, bendAt(city, i, rail)) {
        let reversed = from == sweep.ez
        var point = onSweep(sweep, reversed ? 1.0 - t : t)
        if reversed { point.heading += Float.pi }
        return point
      }
      let cx = fix + 0.5 * (ffx + ftx)
      let cz = fiz + 0.5 * (ffz + ftz)
      let u0x: Float = -0.5 * ftx
      let u0z: Float = -0.5 * ftz
      let u1x: Float = -0.5 * ffx
      let u1z: Float = -0.5 * ffz
      let phi = t * Float.pi * 0.5
      let c = cos(phi)
      let s = sin(phi)
      let x = cx + u0x * c + u1x * s
      let z = cz + u0z * c + u1z * s
      let dx = -u0x * s + u1x * c
      let dz = -u0z * s + u1z * c
      return PathSample(x: x, z: z, heading: normalizeZero(atan2(-dz, dx)))
    }

    let p0x = adjFrom ? fix + 0.5 * ffx : fix
    let p0z = adjFrom ? fiz + 0.5 * ffz : fiz
    let p1x = adjTo ? fix + 0.5 * ftx : fix
    let p1z = adjTo ? fiz + 0.5 * ftz : fiz
    var dx = p1x - p0x
    var dz = p1z - p0z
    if dx == 0 && dz == 0 {
      if adjTo {
        dx = ftx
        dz = ftz
      } else if adjFrom {
        dx = -ffx
        dz = -ffz
      } else {
        dx = 1
      }
    }
    return PathSample(
      x: p0x + (p1x - p0x) * t,
      z: p0z + (p1z - p0z) * t,
      heading: normalizeZero(atan2(-dz, dx))
    )
  }
}
