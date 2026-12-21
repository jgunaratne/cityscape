import Foundation
import simd

// MARK: File-Local Types and Constants

private struct SurfaceBelow {
  var onWater: Bool
  var surfType: Int
  var surfCross: Int
  var roadEW: Bool
  var roadNS: Bool
  var railEW: Bool
  var railNS: Bool
  var wideRoad: Bool
  var hasRoad: Bool
  var hasRail: Bool
  var baseY: Float
}

private struct TrackDeckOpts {
  var skipNegO: Bool = false
  var skipPosO: Bool = false
  var yBias: Float = 0
}

private let kSurfaceRailTop: Float = 0.108

private let kConcreteDeck: UInt32 = 0xb6bfc4
private let kConcretePier: UInt32 = 0xaab5bb
private let kConcreteCap: UInt32 = 0x9aa4ae
private let kSteelDark: UInt32 = 0x455365
private let kSteelMid: UInt32 = 0x5c6d82
private let kIvory: UInt32 = 0xf4efe2
private let kRedOrange: UInt32 = 0xe85028
private let kBallast: UInt32 = 0x978d7b
private let kTie: UInt32 = 0x584331
private let kRail: UInt32 = 0xdfdacc
private let kSwitchRail: UInt32 = 0xe7e0cc
private let kCanopyGlass: UInt32 = 0x8ce3ed
private let kWarmLight: UInt32 = 0xfff0b8
private let kMaglevBeam: UInt32 = 0xe6edf2
private let kMaglevEdge: UInt32 = 0xcad6e0
private let kMaglevStator: UInt32 = 0x3b4d61
private let kMaglevGlow: UInt32 = 0x00e5ff

private let kAxisX = Vec3(1, 0, 0)
private let kAxisZ = Vec3(0, 0, 1)

@inline(__always)
private func isViaduct(_ v: Int) -> Bool {
  v == 46 || v == 18 || v == 62
}

// MARK: Local Geometry Helpers

@inline(__always)
private func addLocal(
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
  _ angle: Float = 0,
  _ rot: Quat? = nil
) {
  if along {
    b.add(shape, x + a, y, z + o, lenA, h, lenO, color, angle, rot)
  } else {
    b.add(shape, x + o, y, z + a, lenO, h, lenA, color, angle, rot)
  }
}

@inline(__always)
private func slopeQuat(_ along: Bool, _ theta: Float) -> Quat? {
  if theta == 0 { return nil }
  return along ? quatFromAxisAngle(kAxisZ, theta) : quatFromAxisAngle(kAxisX, -theta)
}

private func emitSpan(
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
  _ extend: Float = 0.008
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
    0,
    rot
  )
}

private func emitPatch(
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
    0,
    rot
  )
}

private func emitWedge(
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
    along
    ? (highPlus ? -Float.pi * 0.5 : Float.pi * 0.5)
    : (highPlus ? Float.pi : 0)
  let wx = along ? x + aMid : x
  let wz = along ? z : z + aMid
  b.add("wedge", wx, yBase + height * 0.5, wz, width, height, spanLen, color, angle)
}

// MARK: Surface Clearance and Piers

private func surfaceBelow(_ city: City, _ x: Int, _ z: Int, _ i: Int) -> SurfaceBelow {
  let onWater = terrainOf(city).water(x, z)
  let surfType = city.type.safe(i)
  let surfCross = city.crossing.safe(i)
  var roadEW = false
  var roadNS = false
  var railEW = false
  var railNS = false

  if surfCross == 1 {
    railEW = true
    roadNS = true
  } else if surfCross == 2 {
    railNS = true
    roadEW = true
  } else if RoadTopology.isStreet(surfType) {
    if surfType == 12 {
      if (city.dir.safe(i) % 2) == 0 {
        roadEW = true
      } else {
        roadNS = true
      }
    } else {
      let ew =
        (x > 0 && RoadTopology.isStreet(city.type.safe(i - 1)))
        || (x < kGridN - 1 && RoadTopology.isStreet(city.type.safe(i + 1)))
      let ns =
        (z > 0 && RoadTopology.isStreet(city.type.safe(i - kGridN)))
        || (z < kGridN - 1 && RoadTopology.isStreet(city.type.safe(i + kGridN)))
      if !ew && !ns {
        roadEW = true
      } else {
        roadEW = ew
        roadNS = ns
      }
    }
  } else if RoadTopology.isRail(surfType) {
    let ew =
      (x > 0 && RoadTopology.railAt(city, i - 1) && city.crossing.safe(i - 1) != 2)
      || (x < kGridN - 1 && RoadTopology.railAt(city, i + 1) && city.crossing.safe(i + 1) != 2)
    let ns =
      (z > 0 && RoadTopology.railAt(city, i - kGridN) && city.crossing.safe(i - kGridN) != 1)
      || (z < kGridN - 1 && RoadTopology.railAt(city, i + kGridN)
        && city.crossing.safe(i + kGridN) != 1)
    if !ew && !ns {
      railEW = true
    } else {
      railEW = ew
      railNS = ns
    }
  }

  let wideRoad = surfType == 12 || surfType == 13 || surfType == 14
  return SurfaceBelow(
    onWater: onWater,
    surfType: surfType,
    surfCross: surfCross,
    roadEW: roadEW,
    roadNS: roadNS,
    railEW: railEW,
    railNS: railNS,
    wideRoad: wideRoad,
    hasRoad: roadEW || roadNS,
    hasRail: railEW || railNS,
    baseY: onWater ? -0.35 : -0.02
  )
}

private func isClearSpot(
  _ surf: SurfaceBelow,
  _ lx: Float,
  _ lz: Float,
  _ halfW: Float = 0.045,
  _ halfD: Float = 0.045
) -> Bool {
  if abs(lx) + halfW > 0.49 || abs(lz) + halfD > 0.49 { return false }
  let roadHalf: Float = surf.wideRoad ? 0.43 : 0.295
  let railHalf: Float = 0.315
  if surf.roadEW && abs(lz) - halfD < roadHalf { return false }
  if surf.railEW && abs(lz) - halfD < railHalf { return false }
  if surf.roadNS && abs(lx) - halfW < roadHalf { return false }
  if surf.railNS && abs(lx) - halfW < railHalf { return false }
  return true
}

private func emitColumn(
  _ b: RecipeBuilder,
  _ wx: Float,
  _ wz: Float,
  _ baseY: Float,
  _ topY: Float,
  _ size: Float,
  _ lod: Int,
  _ useSteel: Bool = false
) {
  let h = topY - baseY
  if h <= 0.05 { return }
  let plinthTop: Float = baseY < -0.1 ? 0.08 : 0.14
  let plinthH = max(Float(0), min(h * 0.4, plinthTop - baseY))
  if plinthH > 0.04 {
    let pw = min(Float(0.14), size + 0.032)
    b.add("box", wx, baseY + plinthH * 0.5, wz, pw, plinthH, pw, kConcretePier)
    if lod == 0 {
      b.add("box", wx, baseY + plinthH - 0.015, wz, pw + 0.01, 0.028, pw + 0.01, kIvory)
    }
  }
  let shaftBase = baseY + plinthH
  let shaftH = topY - shaftBase
  if shaftH > 0.02 {
    b.add(
      "box",
      wx,
      shaftBase + shaftH * 0.5,
      wz,
      size,
      shaftH,
      size,
      useSteel ? kSteelDark : kConcretePier
    )
  }
}

@discardableResult
private func emitPortalBent(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ along: Bool,
  _ a: Float,
  _ surf: SurfaceBelow,
  _ capTop: Float,
  _ lod: Int
) -> Bool {
  let offsets: [Float] = (surf.hasRoad || surf.hasRail) ? [0.44, 0.42, 0.36] : [0.34, 0.41]
  let colSize: Float = surf.wideRoad ? 0.068 : 0.084
  let half = colSize * 0.5

  for oCol in offsets {
    let lxA = along ? a : -oCol
    let lzA = along ? -oCol : a
    let lxB = along ? a : oCol
    let lzB = along ? oCol : a
    if isClearSpot(surf, lxA, lzA, half, half) && isClearSpot(surf, lxB, lzB, half, half) {
      let capH: Float = 0.072
      let colTop = capTop - capH + 0.01
      let useSteel = surf.hasRoad || surf.hasRail
      emitColumn(b, x + lxA, z + lzA, surf.baseY, colTop, colSize, lod, useSteel)
      emitColumn(b, x + lxB, z + lzB, surf.baseY, colTop, colSize, lod, useSteel)
      let capW = min(Float(0.95), 2.0 * oCol + colSize + 0.02)
      addLocal(
        b,
        x,
        z,
        along,
        "box",
        a,
        capTop - capH * 0.5,
        0,
        0.115,
        capH,
        capW,
        useSteel ? kSteelDark : kConcreteCap
      )
      if lod < 2 {
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          a,
          capTop - capH * 0.5,
          0,
          0.125,
          0.026,
          min(Float(0.54), capW * 0.62),
          kRedOrange
        )
      }
      if lod == 0 {
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          a,
          capTop - capH + 0.01,
          0,
          0.12,
          0.018,
          capW + 0.01,
          kIvory
        )
      }
      return true
    }
  }
  return false
}

private func hasNeighborSupport(_ city: City, _ j: Int, _ along: Bool) -> Bool {
  if j < 0 || j >= kGridLen || !isViaduct(city.viaduct.safe(j)) { return false }
  if city.railRamps.safe(j) != 0 { return false }
  let jx = j % kGridN
  let jz = j / kGridN
  let s = surfaceBelow(city, jx, jz, j)
  return along ? !(s.roadNS || s.railNS) : !(s.roadEW || s.railEW)
}

private func emitStraightPiers(
  _ b: RecipeBuilder,
  _ city: City,
  _ x: Float,
  _ z: Float,
  _ i: Int,
  _ along: Bool,
  _ surf: SurfaceBelow,
  _ capTop: Float,
  _ lod: Int
) {
  let perpBlocked = along ? (surf.roadNS || surf.railNS) : (surf.roadEW || surf.railEW)
  if !perpBlocked {
    emitPortalBent(b, x, z, along, 0, surf, capTop, lod)
    return
  }
  let step = along ? 1 : kGridN
  let supNeg = hasNeighborSupport(city, i - step, along)
  let supPos = hasNeighborSupport(city, i + step, along)
  if supNeg && supPos { return }

  let edges: [(Float, Bool)] = [(-0.41, supNeg), (0.41, supPos)]
  for (edgeA, supported) in edges where !supported {
    emitPortalBent(b, x, z, along, edgeA, surf, capTop, lod)
  }
}

// MARK: Track Deck, Curves, and Junctions

private func emitTrackDeck(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ along: Bool,
  _ a0: Float,
  _ a1: Float,
  _ yOff: Float,
  _ lod: Int,
  _ opts: TrackDeckOpts = TrackDeckOpts()
) {
  let len = a1 - a0
  let aMid = (a0 + a1) * 0.5
  let ySurf = kSurfaceRailTop + yOff + opts.yBias

  addLocal(b, x, z, along, "box", aMid, ySurf - 0.122, 0, len, 0.072, 0.78, kConcreteDeck)

  for side: Float in [-1, 1] {
    addLocal(b, x, z, along, "box", aMid, ySurf - 0.203, side * 0.3, len, 0.098, 0.062, kSteelDark)
    if lod == 0 {
      addLocal(
        b,
        x,
        z,
        along,
        "box",
        aMid,
        ySurf - 0.203,
        side * 0.334,
        len,
        0.024,
        0.012,
        kRedOrange
      )
    }
  }

  if lod == 0 {
    let ribs: [Float] = len > 0.7 ? [-0.34, 0, 0.34] : [aMid]
    for ra in ribs {
      if ra < a0 + 0.04 || ra > a1 - 0.04 { continue }
      addLocal(b, x, z, along, "box", ra, ySurf - 0.186, 0, 0.044, 0.062, 0.56, kSteelMid)
      for side: Float in [-1, 1] {
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          ra,
          ySurf - 0.203,
          side * 0.336,
          0.032,
          0.094,
          0.024,
          kSteelMid
        )
      }
    }
  }

  let parapets: [(Float, Bool)] = [(-1, opts.skipNegO), (1, opts.skipPosO)]
  for (side, skipSide) in parapets {
    if skipSide { continue }
    addLocal(b, x, z, along, "box", aMid, ySurf - 0.073, side * 0.372, len, 0.052, 0.064, kIvory)
    addLocal(
      b,
      x,
      z,
      along,
      "box",
      aMid,
      ySurf - 0.094,
      side * 0.408,
      len,
      0.054,
      0.032,
      kRedOrange
    )
    if lod == 0 {
      addLocal(b, x, z, along, "box", aMid, ySurf - 0.054, side * 0.408, len, 0.02, 0.038, kIvory)
      let posts: [Float] = len > 0.7 ? [-0.34, 0, 0.34] : [aMid]
      for pa in posts {
        if pa < a0 + 0.04 || pa > a1 - 0.04 { continue }
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          pa,
          ySurf - 0.074,
          side * 0.412,
          0.034,
          0.062,
          0.042,
          kSteelDark
        )
      }
    }
  }

  addLocal(b, x, z, along, "box", aMid, ySurf - 0.072, 0, len, 0.058, 0.58, kBallast)
  if lod < 2 {
    for k in -2...2 {
      let ta = Float(k) * 0.2
      if ta < a0 + 0.04 || ta > a1 - 0.04 { continue }
      addLocal(b, x, z, along, "box", ta, ySurf - 0.036, 0, 0.085, 0.021, 0.5, kTie)
    }
  }
  for side: Float in [-1, 1] {
    addLocal(b, x, z, along, "box", aMid, ySurf - 0.019, side * 0.155, len, 0.038, 0.039, kRail)
  }
}

@inline(__always)
private func arcPoint(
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

private func emitArcStrip(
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
  _ rings: Int = 1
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
      let phi = (Float(k) + 0.5) * dPhi
      let pt = arcPoint(x, z, sx, sz, rm, phi)
      let yBias = -(Float(k & 1) * 0.00025 + Float(ring & 1) * 0.00012)
      b.add(shape, pt.px, y + yBias, pt.pz, len, h, rw, color, pt.angle)
    }
  }
}

private func drawCurvedElbow(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ sx: Float,
  _ sz: Float,
  _ surf: SurfaceBelow,
  _ lod: Int,
  _ maglev: Bool = false
) {
  let segs =
    maglev
    ? (lod == 0 ? 14 : (lod == 1 ? 8 : 5))
    : (lod == 0 ? 10 : (lod == 1 ? 6 : 4))
  let ySurf = kSurfaceRailTop + ViaductRender.VIADUCT_HEIGHT
  let rings = lod < 2 ? 3 : 2

  if maglev {
    // Smooth curved elevated Maglev guideway with glowing cyan induction strips.
    emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.14, 0.14, 0, 0.72, kMaglevBeam, rings)
    emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.055, 0.036, 0, 0.2, kMaglevStator, 1)
    emitArcStrip(b, x, z, sx, sz, segs, "light", ySurf - 0.032, 0.016, 0, 0.085, kMaglevGlow, 1)
    for side: Float in [-1, 1] {
      emitArcStrip(
        b, x, z, sx, sz, segs, "box", ySurf - 0.045, 0.085, side * 0.34, 0.06, kMaglevEdge, 1
      )
      if lod < 2 {
        emitArcStrip(
          b, x, z, sx, sz, segs, "light", ySurf - 0.025, 0.018, side * 0.305, 0.024, kMaglevGlow, 1
        )
      }
    }
    let pt = arcPoint(x, z, sx, sz, 0.5, Float.pi * 0.25)
    let pierTop = ySurf - 0.21
    let pierBot = surf.baseY - (surf.onWater ? Float(0.35) : Float(0.05))
    let pierH = max(Float(0.1), pierTop - pierBot)
    b.add("cylinder", pt.px, pierBot + pierH * 0.5, pt.pz, 0.22, pierH, 0.22, kConcretePier)
    b.add("cylinder", pt.px, pierTop - 0.04, pt.pz, 0.36, 0.08, 0.36, kMaglevEdge)
    return
  }

  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.122, 0.072, 0, 0.78, kConcreteDeck, rings)

  for side: Float in [-1, 1] {
    emitArcStrip(
      b, x, z, sx, sz, segs, "box", ySurf - 0.203, 0.098, side * 0.3, 0.062, kSteelDark, 1
    )
    emitArcStrip(
      b, x, z, sx, sz, segs, "box", ySurf - 0.073, 0.052, side * 0.372, 0.064, kIvory, 1
    )
    emitArcStrip(
      b, x, z, sx, sz, segs, "box", ySurf - 0.094, 0.054, side * 0.408, 0.032, kRedOrange, 1
    )
    if lod == 0 {
      emitArcStrip(
        b, x, z, sx, sz, segs, "box", ySurf - 0.203, 0.024, side * 0.334, 0.012, kRedOrange, 1
      )
      emitArcStrip(
        b, x, z, sx, sz, segs, "box", ySurf - 0.054, 0.02, side * 0.408, 0.038, kIvory, 1
      )
    }
  }

  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.072, 0.058, 0, 0.58, kBallast, rings)
  if lod < 2 {
    for k in 0..<4 {
      let phi = ((Float(k) + 0.5) / 4.0) * Float.pi * 0.5
      let pt = arcPoint(x, z, sx, sz, 0.5, phi)
      b.add("box", pt.px, ySurf - 0.036, pt.pz, 0.085, 0.021, 0.5, kTie, pt.angle)
    }
  }
  for side: Float in [-1, 1] {
    emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.019, 0.038, side * 0.155, 0.039, kRail, 1)
  }

  let capTop = ySurf - 0.252
  let capH: Float = 0.072
  let colTop = capTop - capH + 0.01
  let useSteel = surf.hasRoad || surf.hasRail
  let colSize: Float = surf.wideRoad ? 0.068 : 0.084
  let half = colSize * 0.5

  for phi: Float in [Float.pi * 0.25, Float.pi * 0.14, Float.pi * 0.36] {
    let pIn = arcPoint(x, z, sx, sz, 0.18, phi)
    let pOut = arcPoint(x, z, sx, sz, 0.84, phi)
    if isClearSpot(surf, pIn.px - x, pIn.pz - z, half, half)
      && isClearSpot(surf, pOut.px - x, pOut.pz - z, half, half)
    {
      emitColumn(b, pIn.px, pIn.pz, surf.baseY, colTop, colSize, lod, useSteel)
      emitColumn(b, pOut.px, pOut.pz, surf.baseY, colTop, colSize, lod, useSteel)
      let pMid = arcPoint(x, z, sx, sz, 0.51, phi)
      b.add(
        "box",
        pMid.px,
        capTop - capH * 0.5,
        pMid.pz,
        0.115,
        capH,
        0.74,
        useSteel ? kSteelDark : kConcreteCap,
        pMid.angle
      )
      if lod < 2 {
        b.add(
          "box",
          pMid.px,
          capTop - capH * 0.5,
          pMid.pz,
          0.125,
          0.026,
          0.42,
          kRedOrange,
          pMid.angle
        )
      }
      break
    }
  }
}

private func drawSwitchRails(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ sx: Float,
  _ sz: Float,
  _ ySurf: Float,
  _ lod: Int
) {
  let segs = lod == 0 ? 6 : 4
  for side: Float in [-0.155, 0.155] {
    var prev: (x: Float, z: Float)? = nil
    for k in 0...segs {
      let phi = (Float(k) / Float(segs)) * Float.pi * 0.5
      let pt = arcPoint(x, z, sx, sz, 0.5 - side, phi)
      if let prev = prev {
        let dx = pt.px - prev.x
        let dz = pt.pz - prev.z
        b.add(
          "box",
          (pt.px + prev.x) * 0.5,
          ySurf - 0.009,
          (pt.pz + prev.z) * 0.5,
          hypot(dx, dz) + 0.01,
          0.018,
          0.028,
          kSwitchRail,
          atan2(-dz, dx)
        )
      }
      prev = (x: pt.px, z: pt.pz)
    }
  }
}

private func emitCornerFillet(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ sx: Float,
  _ sz: Float,
  _ ySurf: Float,
  _ lod: Int
) {
  let segs = lod == 0 ? 8 : (lod == 1 ? 5 : 3)
  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.122, 0.072, 0.16, 0.44, kConcreteDeck, 2)
  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.073, 0.052, 0.372, 0.064, kIvory, 1)
  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.094, 0.054, 0.408, 0.032, kRedOrange, 1)
  emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.203, 0.098, 0.3, 0.062, kSteelDark, 1)
  if lod == 0 {
    emitArcStrip(b, x, z, sx, sz, segs, "box", ySurf - 0.054, 0.02, 0.408, 0.038, kIvory, 1)
  }
}

private func drawJunctionViaduct(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ connE: Bool,
  _ connW: Bool,
  _ connS: Bool,
  _ connN: Bool,
  _ surf: SurfaceBelow,
  _ lod: Int
) {
  let vh = ViaductRender.VIADUCT_HEIGHT
  let ySurf = kSurfaceRailTop + vh
  let ewFull = connE && connW
  let nsFull = connN && connS
  let isFourWay = ewFull && nsFull

  if isFourWay {
    emitTrackDeck(
      b, x, z, true, -0.5, 0.5, vh, lod,
      TrackDeckOpts(skipNegO: true, skipPosO: true)
    )
    emitTrackDeck(
      b, x, z, false, -0.5, 0.5, vh, lod,
      TrackDeckOpts(skipNegO: true, skipPosO: true, yBias: -0.0005)
    )
  } else if ewFull {
    let bSign = connS ? 1 : -1
    emitTrackDeck(
      b, x, z, true, -0.5, 0.5, vh, lod,
      TrackDeckOpts(skipNegO: bSign < 0, skipPosO: bSign > 0)
    )
    emitTrackDeck(
      b,
      x,
      z,
      false,
      bSign > 0 ? 0.04 : -0.5,
      bSign > 0 ? 0.5 : -0.04,
      vh,
      lod,
      TrackDeckOpts(skipNegO: true, skipPosO: true, yBias: -0.0005)
    )
  } else {
    let bSign = connE ? 1 : -1
    emitTrackDeck(
      b, x, z, false, -0.5, 0.5, vh, lod,
      TrackDeckOpts(skipNegO: bSign < 0, skipPosO: bSign > 0)
    )
    emitTrackDeck(
      b,
      x,
      z,
      true,
      bSign > 0 ? 0.04 : -0.5,
      bSign > 0 ? 0.5 : -0.04,
      vh,
      lod,
      TrackDeckOpts(skipNegO: true, skipPosO: true, yBias: -0.0005)
    )
  }

  var corners: [(Float, Float)] = []
  if connE && connS { corners.append((1, 1)) }
  if connW && connS { corners.append((-1, 1)) }
  if connE && connN { corners.append((1, -1)) }
  if connW && connN { corners.append((-1, -1)) }

  for (sx, sz) in corners {
    emitCornerFillet(b, x, z, sx, sz, ySurf, lod)
    drawSwitchRails(b, x, z, sx, sz, ySurf, lod)
  }

  if lod == 0, let first = corners.first {
    let (sx, sz) = first
    b.add("box", x + sx * 0.27, ySurf - 0.028, z + sz * 0.27, 0.068, 0.046, 0.068, kRedOrange)
    b.add("box", x + sx * 0.27, ySurf + 0.002, z + sz * 0.27, 0.044, 0.016, 0.044, kIvory)
  }

  let capTop = ySurf - 0.252
  let capH: Float = 0.072
  let colTop = capTop - capH + 0.01
  let useSteel = surf.hasRoad || surf.hasRail
  let colSize: Float = surf.wideRoad ? 0.068 : 0.084
  let half = colSize * 0.5
  let off: Float = surf.wideRoad ? 0.44 : 0.37
  var placedCount = 0

  let spots: [(Float, Float)] = [(-off, -off), (off, -off), (-off, off), (off, off)]
  for (cx, cz) in spots {
    if isClearSpot(surf, cx, cz, half, half) {
      emitColumn(b, x + cx, z + cz, surf.baseY, colTop, colSize, lod, useSteel)
      placedCount += 1
    }
  }
  if placedCount >= 2 {
    let capColor = useSteel ? kSteelDark : kConcreteCap
    b.add("box", x, capTop - capH * 0.5, z, off * 2.0 + 0.06, capH, 0.11, capColor)
    b.add("box", x, capTop - capH * 0.5, z, 0.11, capH, off * 2.0 + 0.06, capColor)
  }
}

// MARK: Ramps and Stations

private func drawRamp(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ramp: Int,
  _ surf: SurfaceBelow,
  _ lod: Int
) {
  let along = abs(ramp) == 1
  let dirSign: Float = ramp > 0 ? 1 : -1
  let vh = ViaductRender.VIADUCT_HEIGHT
  let yMinus = kSurfaceRailTop + vh * (0.5 + dirSign * 0.5)
  let yPlus = kSurfaceRailTop + vh * (0.5 - dirSign * 0.5)

  emitSpan(b, x, z, along, "box", -0.5, 0.5, yMinus, yPlus, -0.122, 0, 0.072, 0.78, kConcreteDeck)
  emitSpan(b, x, z, along, "box", -0.5, 0.5, yMinus, yPlus, -0.072, 0, 0.058, 0.58, kBallast)

  if lod < 2 {
    for k in -2...2 {
      emitPatch(
        b,
        x,
        z,
        along,
        "box",
        Float(k) * 0.2,
        -0.5,
        0.5,
        yMinus,
        yPlus,
        -0.036,
        0,
        0.085,
        0.021,
        0.5,
        kTie
      )
    }
  }

  for side: Float in [-1, 1] {
    emitSpan(
      b, x, z, along, "box", -0.5, 0.5, yMinus, yPlus, -0.019, side * 0.155, 0.038, 0.039, kRail
    )
    emitSpan(
      b, x, z, along, "box", -0.5, 0.5, yMinus, yPlus, -0.073, side * 0.372, 0.052, 0.064, kIvory
    )
    emitSpan(
      b,
      x,
      z,
      along,
      "box",
      -0.5,
      0.5,
      yMinus,
      yPlus,
      -0.094,
      side * 0.408,
      0.054,
      0.032,
      kRedOrange
    )
    if lod == 0 {
      emitSpan(
        b, x, z, along, "box", -0.5, 0.5, yMinus, yPlus, -0.054, side * 0.408, 0.02, 0.038, kIvory
      )
    }
  }

  let highA0: Float = dirSign > 0 ? -0.5 : 0
  let highA1: Float = dirSign > 0 ? 0 : 0.5
  let highY0: Float = dirSign > 0 ? yMinus : (yMinus + yPlus) * 0.5
  let highY1: Float = dirSign > 0 ? (yMinus + yPlus) * 0.5 : yPlus
  for side: Float in [-1, 1] {
    emitSpan(
      b,
      x,
      z,
      along,
      "box",
      highA0,
      highA1,
      highY0,
      highY1,
      -0.203,
      side * 0.3,
      0.098,
      0.062,
      kSteelDark
    )
  }

  let highEdgeA = -dirSign * 0.35
  let highEdgeY = yMinus + (yPlus - yMinus) * (highEdgeA + 0.5)
  emitPortalBent(b, x, z, along, highEdgeA, surf, highEdgeY - 0.252, lod)

  if surf.onWater {
    let midY = (yMinus + yPlus) * 0.5
    emitPortalBent(b, x, z, along, 0, surf, midY - 0.16, lod)
  } else {
    let lowA0: Float = dirSign > 0 ? 0 : -0.46
    let lowA1: Float = dirSign > 0 ? 0.46 : 0
    let lowMid = (lowA0 + lowA1) * 0.5
    let midH = max(Float(0.02), (yMinus + yPlus) * 0.5 - 0.14)
    emitWedge(b, x, z, along, lowMid, -0.01, 0.46, midH, 0.74, dirSign < 0, kConcretePier)
    addLocal(b, x, z, along, "box", 0, -0.01 + midH * 0.5, 0, 0.09, midH, 0.76, kConcreteCap)
  }
}

private func drawStationStairs(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ along: Bool,
  _ surf: SurfaceBelow,
  _ ySurf: Float,
  _ lod: Int
) {
  let perpBlocked = along ? (surf.roadNS || surf.railNS) : (surf.roadEW || surf.railEW)
  if surf.onWater || (perpBlocked && surf.wideRoad) { return }

  if perpBlocked {
    for sa: Float in [-0.41, 0.41] {
      for so: Float in [-0.41, 0.41] {
        let lx = along ? sa : so
        let lz = along ? so : sa
        if !isClearSpot(surf, lx, lz, 0.055, 0.055) { continue }
        b.add("box", x + lx, 0.44, z + lz, 0.11, 0.88, 0.11, kIvory)
        b.add("box", x + lx, 0.84, z + lz, 0.12, 0.08, 0.12, kRedOrange)
        if lod < 2 {
          b.add("box", x + lx, 0.46, z + lz, 0.05, 0.56, 0.114, kCanopyGlass)
        }
      }
    }
    return
  }

  let oStair: Float = surf.wideRoad ? 0.445 : 0.425
  let wStair: Float = surf.wideRoad ? 0.075 : 0.105
  let yGround: Float = 0.025
  let yTop = ySurf - 0.03

  for side: Float in [-1, 1] {
    let o = side * oStair
    addLocal(b, x, z, along, "box", -0.38, 0.02, o, 0.16, 0.04, wStair + 0.015, kIvory)
    addLocal(b, x, z, along, "box", 0.38, ySurf - 0.07, o, 0.15, 0.1, wStair + 0.01, kIvory)

    emitSpan(
      b, x, z, along, "box", -0.34, 0.34, yGround, yTop, -0.02, o, 0.045, wStair, kSteelDark
    )
    emitSpan(
      b,
      x,
      z,
      along,
      "box",
      -0.34,
      0.34,
      yGround,
      yTop,
      0.085,
      o + side * (wStair * 0.42),
      0.018,
      0.018,
      kRedOrange
    )

    if lod < 2 {
      let steps = lod == 0 ? 7 : 4
      for k in 0..<steps {
        let t = (Float(k) + 0.5) / Float(steps)
        let sa: Float = -0.32 + t * 0.64
        let sy = yGround + t * (yTop - yGround) + 0.012
        addLocal(b, x, z, along, "box", sa, sy, o, 0.095, 0.026, wStair - 0.01, kIvory)
      }
    }

    if lod == 0 {
      let lx: Float = along ? 0 : o
      let lz: Float = along ? o : 0
      if isClearSpot(surf, lx, lz, 0.025, 0.025) {
        let midY = (yGround + yTop) * 0.5 - 0.02
        let postH = midY - surf.baseY
        if postH > 0.05 {
          addLocal(
            b, x, z, along, "box", 0, surf.baseY + postH * 0.5, o, 0.04, postH, 0.04, kSteelDark
          )
        }
      }
    }
  }
}

private func drawStation(
  _ b: RecipeBuilder,
  _ city: City,
  _ x: Float,
  _ z: Float,
  _ i: Int,
  _ along: Bool,
  _ surf: SurfaceBelow,
  _ lod: Int
) {
  let vh = ViaductRender.VIADUCT_HEIGHT
  let ySurf = kSurfaceRailTop + vh
  emitTrackDeck(
    b, x, z, along, -0.5, 0.5, vh, lod,
    TrackDeckOpts(skipNegO: true, skipPosO: true)
  )

  for side: Float in [-1, 1] {
    addLocal(b, x, z, along, "box", 0, ySurf - 0.04, side * 0.355, 0.96, 0.145, 0.23, kIvory)
    addLocal(b, x, z, along, "box", 0, ySurf - 0.165, side * 0.37, 0.94, 0.075, 0.14, kSteelDark)
    addLocal(b, x, z, along, "box", 0, ySurf + 0.036, side * 0.256, 0.96, 0.012, 0.032, kRedOrange)
    if lod < 2 {
      addLocal(b, x, z, along, "box", 0, ySurf - 0.055, side * 0.468, 0.96, 0.09, 0.022, kRedOrange)
    }
    if lod == 0 {
      addLocal(b, x, z, along, "box", 0, ySurf + 0.08, side * 0.455, 0.94, 0.018, 0.024, kIvory)
    }
    for j: Float in [-0.36, 0.36] {
      addLocal(b, x, z, along, "box", j, ySurf + 0.26, side * 0.44, 0.044, 0.48, 0.044, kSteelDark)
    }
  }

  addLocal(b, x, z, along, "box", 0, ySurf + 0.515, 0, 0.94, 0.048, 0.96, kIvory)
  for side: Float in [-1, 1] {
    addLocal(b, x, z, along, "box", 0, ySurf + 0.515, side * 0.468, 0.95, 0.068, 0.034, kRedOrange)
  }
  if lod < 2 {
    for end: Float in [-0.46, 0.46] {
      addLocal(b, x, z, along, "box", end, ySurf + 0.515, 0, 0.034, 0.068, 0.94, kRedOrange)
    }
    addLocal(b, x, z, along, "box", 0, ySurf + 0.602, 0, 0.82, 0.022, 0.08, kRedOrange)
  }
  addLocal(b, x, z, along, "box", 0, ySurf + 0.565, 0, 0.8, 0.062, 0.4, kCanopyGlass)

  if lod == 0 {
    for j: Float in [-0.36, 0, 0.36] {
      addLocal(b, x, z, along, "box", j, ySurf + 0.48, 0, 0.036, 0.042, 0.9, kSteelMid)
    }
    for side: Float in [-1, 1] {
      addLocal(b, x, z, along, "box", 0, ySurf + 0.26, side * 0.468, 0.28, 0.085, 0.024, kRedOrange)
      addLocal(b, x, z, along, "box", 0, ySurf + 0.26, side * 0.471, 0.22, 0.05, 0.026, kIvory)
      for j: Float in [-0.24, 0.24] {
        addLocal(
          b, x, z, along, "light", j, ySurf + 0.482, side * 0.32, 0.09, 0.018, 0.055, kWarmLight
        )
      }
    }
  }

  emitStraightPiers(b, city, x, z, i, along, surf, ySurf - 0.252, lod)
  drawStationStairs(b, x, z, along, surf, ySurf, lod)
}

// MARK: ViaductRender

enum ViaductRender {
  static let VIADUCT_HEIGHT: Float = 0.82

  /// Returns the vertical Y offset (0 to 0.82) above ordinary surface rail top
  /// (0.108) for an elevated viaduct tile `i` at fractional world coordinates `(x, z)`.
  static func viaductHeight(
    _ city: City?,
    _ x: Float,
    _ z: Float,
    _ i: Int? = nil
  ) -> Float {
    guard let city = city else { return 0 }
    let id: Int
    if let provided = i {
      if provided < 0 || provided >= kGridLen { return 0 }
      id = provided
    } else {
      guard x.isFinite && z.isFinite else { return 0 }
      let tx = Int(floor(x + 0.5))
      let tz = Int(floor(z + 0.5))
      if tx < 0 || tx >= kGridN || tz < 0 || tz >= kGridN { return 0 }
      id = tz * kGridN + tx
    }

    if !isViaduct(city.viaduct.safe(id)) { return 0 }
    let ramp = city.railRamps.safe(id)
    if ramp == 0 { return VIADUCT_HEIGHT }

    if ramp == 1 || ramp == -1 || ramp == kGridN || ramp == -kGridN {
      let tx = Float(id % kGridN)
      let tz = Float(id / kGridN)
      let along = abs(ramp) == 1
      let dirSign: Float = ramp > 0 ? 1 : -1
      let s = clampF(along ? x - tx : z - tz, -0.5, 0.5)
      return VIADUCT_HEIGHT * clampF(0.5 - dirSign * s, 0, 1)
    }

    return VIADUCT_HEIGHT
  }

  /// Draws elevated railway viaduct track (`city.viaduct[i] == 46`), maglev
  /// guideway (`city.viaduct[i] == 62`), or station (`city.viaduct[i] == 18`)
  /// onto recipe builder `b` at tile `(x, z)` / index `i`.
  static func drawViaduct(
    _ b: RecipeBuilder?,
    _ city: City?,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int = 0
  ) {
    guard let b = b, let city = city, i >= 0, i < kGridLen else { return }
    let v = city.viaduct.safe(i)
    if !isViaduct(v) { return }

    let fx = Float(x)
    let fz = Float(z)
    let surf = surfaceBelow(city, x, z, i)
    let ramp = city.railRamps.safe(i)
    if ramp == 1 || ramp == -1 || ramp == kGridN || ramp == -kGridN {
      drawRamp(b, fx, fz, ramp, surf, lod)
      return
    }

    let connE = x < kGridN - 1 && isViaduct(city.viaduct.safe(i + 1))
    let connW = x > 0 && isViaduct(city.viaduct.safe(i - 1))
    let connS = z < kGridN - 1 && isViaduct(city.viaduct.safe(i + kGridN))
    let connN = z > 0 && isViaduct(city.viaduct.safe(i - kGridN))

    if v == 18 {
      let along = connE || connW || !(connN || connS)
      drawStation(b, city, fx, fz, i, along, surf, lod)
      return
    }

    let isMaglev = v == 62
    let deg = (connE ? 1 : 0) + (connW ? 1 : 0) + (connS ? 1 : 0) + (connN ? 1 : 0)
    if deg == 2 && connE != connW && connS != connN {
      drawCurvedElbow(b, fx, fz, connE ? 1 : -1, connS ? 1 : -1, surf, lod, isMaglev)
      return
    }

    if deg >= 3 {
      drawJunctionViaduct(b, fx, fz, connE, connW, connS, connN, surf, lod)
      if isMaglev && lod < 2 {
        let ySurf = kSurfaceRailTop + VIADUCT_HEIGHT
        if connE || connW {
          b.add("light", fx, ySurf + 0.015, fz, 0.96, 0.016, 0.085, kMaglevGlow)
        }
        if connN || connS {
          b.add("light", fx, ySurf + 0.015, fz, 0.085, 0.016, 0.96, kMaglevGlow)
        }
      }
      return
    }

    let along = connE || connW || !(connN || connS)
    let ySurf = kSurfaceRailTop + VIADUCT_HEIGHT
    if isMaglev {
      // Sleek elevated Maglev concrete monorail/U-guideway with glowing cyan induction strips.
      addLocal(b, fx, fz, along, "box", 0, ySurf - 0.14, 0, 1.0, 0.14, 0.72, kMaglevBeam)
      addLocal(b, fx, fz, along, "box", 0, ySurf - 0.055, 0, 1.0, 0.036, 0.2, kMaglevStator)
      addLocal(b, fx, fz, along, "light", 0, ySurf - 0.032, 0, 0.98, 0.016, 0.085, kMaglevGlow)
      for side: Float in [-1, 1] {
        addLocal(
          b, fx, fz, along, "box", 0, ySurf - 0.045, side * 0.34, 1.0, 0.085, 0.06, kMaglevEdge
        )
        if lod < 2 {
          addLocal(
            b, fx, fz, along, "light", 0, ySurf - 0.025, side * 0.305, 0.96, 0.018, 0.024,
            kMaglevGlow
          )
        }
      }
      emitStraightPiers(b, city, fx, fz, i, along, surf, ySurf - 0.21, lod)
      return
    }
    emitTrackDeck(b, fx, fz, along, -0.5, 0.5, VIADUCT_HEIGHT, lod)

    if deg == 1 && lod < 2 {
      let dir: Float = (connE || connS) ? -1 : 1
      addLocal(b, fx, fz, along, "box", dir * 0.43, ySurf - 0.04, 0, 0.06, 0.08, 0.54, kRedOrange)
      addLocal(b, fx, fz, along, "box", dir * 0.43, ySurf + 0.01, 0, 0.04, 0.025, 0.42, kIvory)
    }

    emitStraightPiers(b, city, fx, fz, i, along, surf, ySurf - 0.252, lod)
  }
}
