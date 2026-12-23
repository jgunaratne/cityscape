import Foundation
import simd

// MARK: Types

struct RampInfo: Equatable {
  var link: FreewayLink
  var tileIndex: Int
}

// MARK: File-Local Constants

private let kGroundDeckTop: Float = 0.07
private let kAsphaltThick: Float = 0.048
private let kDeckThick: Float = 0.116

private let kTarFreeway: UInt32 = 0x425270
private let kWhiteLine: UInt32 = 0xfefef2
private let kYellowDivider: UInt32 = 0xffc140
private let kConcreteDeck: UInt32 = 0xb2bcc2
private let kConcretePier: UInt32 = 0xaab5bb
private let kConcreteAbut: UInt32 = 0xa2adb7
private let kConcreteWall: UInt32 = 0x9aa4ae
private let kConcreteRib: UInt32 = 0x85909b
private let kBarrier: UInt32 = 0xced4d5

private let kAxisX = Vec3(1, 0, 0)
private let kAxisZ = Vec3(0, 0, 1)
private let kDirs: [Int] = [1, -1, kGridN, -kGridN]

// MARK: FreewayRender

enum FreewayRender {
  static let ELEVATED_HEIGHT: Float = 0.86

  @inline(__always)
  static func freewayLink(_ city: City?, _ i: Int) -> FreewayLink? {
    RoadTopology.freewayLink(city, i)
  }

  private static func rampAt(_ city: City, _ i: Int) -> RampInfo? {
    if let direct = RoadTopology.freewayLink(city, i) {
      return RampInfo(link: direct, tileIndex: 0)
    }
    if city.over.safe(i) != 15 { return nil }
    for dir in kDirs {
      let adj = RoadTopology.stepInBounds(i, dir)
      if adj < 0 || city.over.safe(adj) != 15 { continue }
      if let link = RoadTopology.freewayLink(city, adj),
        link.tiles.count > 1,
        link.tiles[1] == i
      {
        return RampInfo(link: link, tileIndex: 1)
      }
    }
    return nil
  }

  private static func elevatedElbow(_ city: City, _ i: Int) -> (sx: Int, sz: Int)? {
    if i < 0 || i >= kGridLen { return nil }
    if city.over.safe(i) != 15 || city.crossing.safe(i) != 0 { return nil }
    let x = i % kGridN
    let z = i / kGridN
    var ew: [Int] = []
    var ns: [Int] = []
    if x < kGridN - 1 && city.over.safe(i + 1) == 15 { ew.append(1) }
    if x > 0 && city.over.safe(i - 1) == 15 { ew.append(-1) }
    if z < kGridN - 1 && city.over.safe(i + kGridN) == 15 { ns.append(1) }
    if z > 0 && city.over.safe(i - kGridN) == 15 { ns.append(-1) }
    if ew.count != 1 || ns.count != 1 { return nil }
    return (sx: ew[0], sz: ns[0])
  }

  /// Returns the Y height difference (0 to 0.86) of a freeway vehicle relative to
  /// the ground freeway deck (`y = 0.07`) at world position `(x, z)` moving along
  /// `along` (`true` for E-W, `false` for N-S).
  static func freewayHeight(
    _ city: City?,
    _ x: Float,
    _ z: Float,
    _ along: Bool? = nil
  ) -> Float {
    guard let city = city, x.isFinite, z.isFinite else { return 0 }
    let rx = floor(x + 0.5)
    let rz = floor(z + 0.5)
    let nF = Float(kGridN)
    guard rx >= 0, rx < nF, rz >= 0, rz < nF else { return 0 }
    let tx = Int(rx)
    let tz = Int(rz)
    let i = tz * kGridN + tx
    if city.over.safe(i) != 15 { return 0 }

    if let ramp = rampAt(city, i) {
      let link = ramp.link
      if let along = along, along != link.along { return 0 }
      let dirSign: Float =
        link.along ? (link.dir == 1 ? 1 : -1) : (link.dir == kGridN ? 1 : -1)
      let center = Float(link.along ? tx : tz)
      let coord = link.along ? x : z
      let s = clampF(coord - center, -0.5, 0.5)
      let u = clampF((Float(ramp.tileIndex) + 0.5 - dirSign * s) / Float(link.tiles.count), 0, 1)
      return ELEVATED_HEIGHT * u
    }

    let hasEW =
      (tx > 0 && city.over.safe(i - 1) == 15)
      || (tx < kGridN - 1 && city.over.safe(i + 1) == 15)
    let hasNS =
      (tz > 0 && city.over.safe(i - kGridN) == 15)
      || (tz < kGridN - 1 && city.over.safe(i + kGridN) == 15)
    if hasEW && hasNS { return ELEVATED_HEIGHT }
    let elevAlong = hasEW || !hasNS
    if let along = along, along != elevAlong { return 0 }
    return ELEVATED_HEIGHT
  }

  @inline(__always)
  private static func addLocal(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ shape: String,
    _ a: Float,
    _ y: Float,
    _ o: Float,
    _ lenA: Float,
    _ h: Float,
    _ lenO: Float,
    _ color: UInt32,
    _ rot: Quat? = nil
  ) {
    if along {
      b.add(shape, x + a, y, z + o, lenA, h, lenO, color, 0, rot)
    } else {
      b.add(shape, x + o, y, z + a, lenO, h, lenA, color, 0, rot)
    }
  }

  @inline(__always)
  private static func slopeQuat(_ along: Bool, _ theta: Float) -> Quat? {
    if theta == 0 { return nil }
    return along ? quatFromAxisAngle(kAxisZ, theta) : quatFromAxisAngle(kAxisX, -theta)
  }

  private static func emitSpan(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ shape: String,
    _ a0: Float,
    _ a1: Float,
    _ ySurf0: Float,
    _ ySurf1: Float,
    _ yOff: Float,
    _ o: Float,
    _ thick: Float,
    _ width: Float,
    _ color: UInt32,
    _ extend: Float = 0.018
  ) {
    let da = a1 - a0
    let dy = ySurf1 - ySurf0
    let slopeLen = hypot(da, dy)
    let c = da / slopeLen
    let s = dy / slopeLen
    let aMid = (a0 + a1) * 0.5 - s * yOff
    let yMid = (ySurf0 + ySurf1) * 0.5 + c * yOff
    let rot = slopeQuat(along, dy == 0 ? 0 : atan2(dy, da))
    addLocal(
      b,
      x,
      z,
      along,
      shape,
      aMid,
      yMid,
      o,
      slopeLen + (dy == 0 ? 0 : extend),
      thick,
      width,
      color,
      rot
    )
  }

  private static func emitPatch(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ shape: String,
    _ a: Float,
    _ a0: Float,
    _ a1: Float,
    _ ySurf0: Float,
    _ ySurf1: Float,
    _ yOff: Float,
    _ o: Float,
    _ len: Float,
    _ thick: Float,
    _ width: Float,
    _ color: UInt32
  ) {
    let da = a1 - a0
    let dy = ySurf1 - ySurf0
    let slopeLen = hypot(da, dy)
    let c = da / slopeLen
    let s = dy / slopeLen
    let t = (a - a0) / da
    let ySurf = ySurf0 + dy * t
    let rot = slopeQuat(along, dy == 0 ? 0 : atan2(dy, da))
    addLocal(
      b,
      x,
      z,
      along,
      shape,
      a - s * yOff,
      ySurf + c * yOff,
      o,
      len,
      thick,
      width,
      color,
      rot
    )
  }

  private static func emitWedge(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ aMid: Float,
    _ yBase: Float,
    _ spanLen: Float,
    _ height: Float,
    _ width: Float,
    _ highPlus: Bool,
    _ color: UInt32
  ) {
    if height <= 0.002 { return }
    let angle: Float =
      along ? (highPlus ? -Float.pi * 0.5 : Float.pi * 0.5) : (highPlus ? Float.pi : 0)
    let wx = along ? x + aMid : x
    let wz = along ? z : z + aMid
    b.add("wedge", wx, yBase + height * 0.5, wz, width, height, spanLen, color, angle)
  }

  private static func emitEmbankment(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ a0: Float,
    _ a1: Float,
    _ ySurf0: Float,
    _ ySurf1: Float,
    _ lod: Int
  ) {
    let yBase: Float = -0.01
    let h0 = max(Float(0), ySurf0 - 0.08 - yBase)
    let h1 = max(Float(0), ySurf1 - 0.08 - yBase)
    let span = a1 - a0
    let aMid = (a0 + a1) * 0.5
    let wallW: Float = 0.86
    let hBase = min(h0, h1)
    if hBase > 0.004 {
      addLocal(
        b,
        x,
        z,
        along,
        "box",
        aMid,
        yBase + hBase * 0.5,
        0,
        span,
        hBase,
        wallW,
        kConcreteWall
      )
    }
    let dh = abs(h1 - h0)
    if dh > 0.004 {
      emitWedge(b, x, z, along, aMid, yBase + hBase, span, dh, wallW, h1 > h0, kConcreteWall)
    }
    if lod == 0 {
      for pa: Float in [a0 + span * 0.25, a0 + span * 0.75] {
        let t = (pa - a0) / span
        let hp = h0 + (h1 - h0) * t
        if hp > 0.08 {
          addLocal(
            b,
            x,
            z,
            along,
            "box",
            pa,
            yBase + hp * 0.5,
            0,
            0.055,
            hp,
            wallW + 0.028,
            kConcreteRib
          )
        }
      }
    }
  }

  private static func emitRampPiers(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ a: Float,
    _ deckTop: Float,
    _ lod: Int
  ) {
    let baseY: Float = -0.28
    let pierTop = deckTop - 0.04
    let h = pierTop - baseY
    if h <= 0.05 { return }
    for side: Float in [-1, 1] {
      addLocal(
        b,
        x,
        z,
        along,
        "box",
        a,
        baseY + h * 0.5,
        side * 0.395,
        0.117,
        h,
        0.088,
        kConcretePier
      )
    }
    if lod < 2 {
      addLocal(b, x, z, along, "box", a, pierTop - 0.04, 0, 0.11, 0.07, 0.9, kConcreteRib)
    }
  }

  private static func emitRampGeometry(
    _ b: RecipeBuilder,
    _ x: Int,
    _ z: Int,
    _ ramp: RampInfo,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let link = ramp.link
    let tileIndex = ramp.tileIndex
    let along = link.along
    let lenTiles = link.tiles.count
    let fLenTiles = Float(lenTiles)
    let fTileIndex = Float(tileIndex)
    let dirSign: Float = along ? (link.dir == 1 ? 1 : -1) : (link.dir == kGridN ? 1 : -1)

    func hAt(_ a: Float) -> Float {
      ELEVATED_HEIGHT * ((fTileIndex + 0.5 - dirSign * a) / fLenTiles)
    }
    let hMinus = hAt(-0.5)
    let hPlus = hAt(0.5)
    let ySurf0 = kGroundDeckTop + hMinus
    let ySurf1 = kGroundDeckTop + hPlus

    emitSpan(
      b,
      fx,
      fz,
      along,
      "asphalt",
      -0.5,
      0.5,
      ySurf0,
      ySurf1,
      -kAsphaltThick * 0.5,
      0,
      kAsphaltThick,
      0.94,
      kTarFreeway
    )
    emitSpan(
      b,
      fx,
      fz,
      along,
      "box",
      -0.5,
      0.5,
      ySurf0,
      ySurf1,
      -0.087,
      0,
      kDeckThick,
      0.96,
      kConcreteDeck
    )

    if lenTiles == 1 {
      let lowEnd = dirSign * 0.5
      let highEnd = -dirSign * 0.5
      let midY = (ySurf0 + ySurf1) * 0.5
      let eA0 = min(lowEnd, Float(0))
      let eA1 = max(lowEnd, Float(0))
      let eY0 = dirSign == 1 ? midY : ySurf0
      let eY1 = dirSign == 1 ? ySurf1 : midY
      emitEmbankment(b, fx, fz, along, eA0, eA1, eY0, eY1, lod)
      let abutH = midY - 0.07
      if abutH > 0.05 {
        addLocal(
          b, fx, fz, along, "box", 0, -0.01 + abutH * 0.5, 0, 0.11, abutH, 0.92, kConcreteAbut
        )
      }
      let pA = highEnd * 0.68
      let pTop = ySurf0 + (ySurf1 - ySurf0) * (pA + 0.5)
      emitRampPiers(b, fx, fz, along, pA, pTop, lod)
    } else if tileIndex == 0 {
      emitEmbankment(b, fx, fz, along, -0.5, 0.5, ySurf0, ySurf1, lod)
      let highA = -dirSign * 0.445
      let highY = ySurf0 + (ySurf1 - ySurf0) * (highA + 0.5)
      let abutH = highY - 0.07
      if abutH > 0.05 {
        addLocal(
          b,
          fx,
          fz,
          along,
          "box",
          highA,
          -0.01 + abutH * 0.5,
          0,
          0.11,
          abutH,
          0.94,
          kConcreteAbut
        )
      }
    } else {
      emitRampPiers(b, fx, fz, along, 0, (ySurf0 + ySurf1) * 0.5, lod)
      let highA = -dirSign * 0.36
      let highY = ySurf0 + (ySurf1 - ySurf0) * (highA + 0.5)
      emitRampPiers(b, fx, fz, along, highA, highY, lod)
    }

    if lod == 2 { return }

    for side: Float in [-1, 1] {
      emitSpan(
        b,
        fx,
        fz,
        along,
        "box",
        -0.5,
        0.5,
        ySurf0,
        ySurf1,
        0.042,
        side * 0.454,
        0.086,
        0.043,
        kBarrier,
        0.012
      )
      emitSpan(
        b,
        fx,
        fz,
        along,
        "box",
        -0.5,
        0.5,
        ySurf0,
        ySurf1,
        0.004,
        side * 0.407,
        0.007,
        0.014,
        kWhiteLine,
        0.006
      )
      for k in -1...1 {
        emitPatch(
          b,
          fx,
          fz,
          along,
          "box",
          Float(k) * 0.333,
          -0.5,
          0.5,
          ySurf0,
          ySurf1,
          0.004,
          side * 0.213,
          0.163,
          0.008,
          0.018,
          kWhiteLine
        )
      }
    }
    emitSpan(
      b,
      fx,
      fz,
      along,
      "box",
      -0.5,
      0.5,
      ySurf0,
      ySurf1,
      0.012,
      0,
      0.027,
      0.045,
      kYellowDivider,
      0.006
    )
  }

  private static func emitElbowSupport(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ sx: Int,
    _ sz: Int,
    _ segs: Int,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let fsx = Float(sx)
    let fsz = Float(sz)
    if !terrainOf(city).water(x, z) {
      let rings = lod < 2 ? 4 : 2
      let fRings = Float(rings)
      let rIn: Float = 0.02
      let rOut: Float = 0.98
      let dPhi = (Float.pi * 0.5) / Float(segs)
      let tanHalf = tan(dPhi * 0.5)
      for ring in 0..<rings {
        let ra = rIn + (Float(ring) / fRings) * (rOut - rIn)
        let rb = rIn + (Float(ring + 1) / fRings) * (rOut - rIn)
        let rm = (ra + rb) * 0.5
        let rw = rb - ra
        let len = 2.0 * (rm + rw * 0.3) * tanHalf
        for k in 0..<segs {
          let phi = (Float(k) + 0.5) * dPhi
          let s = sin(phi)
          let c = cos(phi)
          let px = fx + (0.5 - rm * s) * fsx
          let pz = fz + (0.5 - rm * c) * fsz
          let angle = atan2(-s * fsz, -c * fsx)
          let yBias = -(Float(k & 1) * 0.00025 + Float(ring & 1) * 0.00012)
          b.add("box", px, -0.017 + yBias, pz, len, kDeckThick, rw, kConcreteDeck, angle)
        }
      }
    }
    let phi = Float.pi * 0.25
    let s = sin(phi)
    let c = cos(phi)
    let angle = atan2(-s * fsz, -c * fsx)
    for edge: Float in [-0.395, 0.395] {
      let r = 0.5 - edge
      let px = fx + (0.5 - r * s) * fsx
      let pz = fz + (0.5 - r * c) * fsz
      b.add("box", px, 0.315 - ELEVATED_HEIGHT, pz, 0.117, 1.19, 0.088, kConcretePier, angle)
    }
  }

  private static func emitElevatedElbow(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ elbow: (sx: Int, sz: Int),
    _ lod: Int
  ) -> Bool {
    let typeProxy: [Int: Int] = [
      i: 14,
      i + 1: (x < kGridN - 1 && city.over.safe(i + 1) == 15) ? 14 : 0,
      i - 1: (x > 0 && city.over.safe(i - 1) == 15) ? 14 : 0,
      i + kGridN: (z < kGridN - 1 && city.over.safe(i + kGridN) == 15) ? 14 : 0,
      i - kGridN: (z > 0 && city.over.safe(i - kGridN) == 15) ? 14 : 0,
    ]
    let proxyCity = ProxyBendGrid(
      type: typeProxy,
      crossing: nil,
      dir: nil,
      terrain: terrainOf(city)
    )
    if RoadCurves.bendAt(proxyCity, i, false) == nil { return false }

    let segs = lod == 0 ? 18 : (lod == 1 ? 10 : 6)
    let prevLift = b.lift
    b.lift = prevLift + ELEVATED_HEIGHT
    defer { b.lift = prevLift }
    emitElbowSupport(b, city, x, z, elbow.sx, elbow.sz, segs, lod)
    RoadCurves.drawBend(b, proxyCity, x, z, i, false, lod)
    return true
  }

  /// Emits tapered sloping ramp geometry or 90-degree elevated elbow geometry
  /// on `city.over[i] == 15` tiles. Returns `true` if normal `infrastructure(..., 15)`
  /// should be skipped, `false` otherwise.
  @discardableResult
  static func freewayRamp(
    _ b: RecipeBuilder?,
    _ city: City?,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int = 0
  ) -> Bool {
    guard let b = b, let city = city, i >= 0, i < kGridLen else {
      return false
    }
    if city.over.safe(i) != 15 { return false }

    if let ramp = rampAt(city, i) {
      emitRampGeometry(b, x, z, ramp, lod)
      return true
    }

    if let elbow = elevatedElbow(city, i) {
      return emitElevatedElbow(b, city, x, z, i, elbow, lod)
    }

    return false
  }
}
