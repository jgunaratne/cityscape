import Foundation
import simd

// MARK: Types

enum MissingArm: String, Equatable, Hashable {
  case N
  case S
  case E
  case W
}

struct JunctionMeta: Equatable {
  var i: Int
  var x: Int
  var z: Int
  var high: Bool
  var missing: MissingArm
  var theta: Float
  var selfType: Int
  var leftType: Int
  var rightType: Int
  var branchType: Int
  var armL: Int
  var armR: Int
  var armB: Int
}

private struct JunctionSpec {
  var i: Int
  var x: Int
  var z: Int
  var high: Bool
  var missing: MissingArm
  var theta: Float
  var selfType: Int
  var leftType: Int
  var rightType: Int
  var branchType: Int
  var armL: Int
  var armR: Int
  var armB: Int
  var isStreet1: Bool
  var isOneWay: Bool
  var isAvenue: Bool
  var isFreeway: Bool
  var throughW: Float
  var halfThrough: Float
  var branchW: Float
  var halfBranch: Float
  var branchNarrow: Bool
  var leftNarrow: Bool
  var rightNarrow: Bool
  var oEdgeL: Float
  var oEdgeR: Float
  var hasBarrier: Bool
}

private struct Transform2D {
  let x: Float
  let z: Float
  let theta: Float
  let cosT: Float
  let sinT: Float

  init(x: Float, z: Float, theta: Float) {
    self.x = x
    self.z = z
    self.theta = theta
    self.cosT = cos(theta)
    self.sinT = sin(theta)
  }

  @inline(__always)
  func toWorld(_ a: Float, _ o: Float) -> (Float, Float) {
    (x + a * cosT + o * sinT, z - a * sinT + o * cosT)
  }

  @inline(__always)
  func emit(
    _ b: RecipeBuilder,
    _ shape: String,
    _ a: Float,
    _ y: Float,
    _ o: Float,
    _ wa: Float,
    _ h: Float,
    _ wo: Float,
    _ color: UInt32,
    _ alpha: Float = 0
  ) {
    let (wx, wz) = toWorld(a, o)
    b.add(shape, wx, y, wz, wa, h, wo, color, theta + alpha)
  }
}

private struct SurfaceCorridor {
  var occupied: Bool
  var ew: Bool
  var ns: Bool
  var clearEW: Float
  var clearNS: Float
}

// MARK: File-Local Palette and Helpers

private let kRoadAsphalt: UInt32 = 0x536077
private let kStreetAsphalt: UInt32 = 0x425270
private let kPaving: UInt32 = 0xc7c9bb
private let kCurbAccent: UInt32 = 0xdadcd0
private let kRoadWhite: UInt32 = 0xfbf9e6
private let kWhiteLine: UInt32 = 0xfefef2
private let kRoadYellow: UInt32 = 0xffe091
private let kYellowDivider: UInt32 = 0xffc140
private let kAvenueMedian: UInt32 = 0x8bb83e
private let kBarrier: UInt32 = 0xced4d5
private let kConcreteDeck: UInt32 = 0xb2bcc2
private let kConcretePier: UInt32 = 0xaab5bb
private let kConcreteCap: UInt32 = 0x9aa4ae
private let kSteelTransfer: UInt32 = 0x85909b
private let kBridgeDeckRoad: UInt32 = 0xd8d3b9
private let kBridgePierRoad: UInt32 = 0x9caaac
private let kBridgeRed: UInt32 = 0xe84b27

private let kElevatedPierCandidates: [(Float, Float, Float, Float)] = [
  (-0.34, -0.395, 0.117, 0.088),
  (0.34, -0.395, 0.117, 0.088),
  (-0.395, 0.34, 0.088, 0.117),
  (0.395, 0.34, 0.088, 0.117),
]

private let kWideBridgePiers: [(Float, Float)] = [
  (-0.34, -0.395),
  (0.34, -0.395),
  (-0.395, 0.34),
  (0.395, 0.34),
]

@inline(__always)
private func signF(_ v: Float) -> Float {
  v > 0 ? 1 : (v < 0 ? -1 : 0)
}

@inline(__always)
private func neighborConnects(_ city: City, _ j: Int, _ isHigh: Bool, _ isEW: Bool) -> Bool {
  if isHigh { return city.over.safe(j) == 15 }
  let cr = city.crossing.safe(j)
  if cr == 1 { return !isEW }
  if cr == 2 { return isEW }
  return RoadTopology.isStreet(city.type.safe(j))
}

@inline(__always)
private func armRoadType(_ city: City, _ j: Int) -> Int {
  let t = city.type.safe(j)
  return RoadTopology.isStreet(t) ? t : 1
}

private func emitFilletCurve(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ side: Float,
  _ aEdge: Float,
  _ oEdge: Float,
  _ segs: Int,
  _ shape: String,
  _ y: Float,
  _ h: Float,
  _ thickness: Float,
  _ color: UInt32,
  _ yBias: Float = 0
) {
  let rx: Float = 0.5 - aEdge
  let ro: Float = 0.5 - oEdge
  let fSegs = Float(segs)
  for k in 0..<segs {
    let phi0 = (Float(k) / fSegs) * Float.pi * 0.5
    let phi1 = (Float(k + 1) / fSegs) * Float.pi * 0.5
    let a0 = side * (0.5 - rx * sin(phi0))
    let o0 = 0.5 - ro * cos(phi0)
    let a1 = side * (0.5 - rx * sin(phi1))
    let o1 = 0.5 - ro * cos(phi1)
    let da = a1 - a0
    let dO = o1 - o0
    let len = hypot(da, dO) + thickness * 0.35 + 0.004
    let alpha = atan2(-dO, da)
    tf.emit(
      b,
      shape,
      (a0 + a1) * 0.5,
      y - Float(k & 1) * yBias,
      (o0 + o1) * 0.5,
      len,
      h,
      thickness,
      color,
      alpha
    )
  }
}

private func surfaceCorridor(_ city: City, _ x: Int, _ z: Int, _ i: Int) -> SurfaceCorridor {
  let st = city.type.safe(i)
  let cross = city.crossing.safe(i)
  if cross != 0 {
    return SurfaceCorridor(occupied: true, ew: true, ns: true, clearEW: 0.48, clearNS: 0.48)
  }
  if RoadTopology.isRail(st) {
    let ew =
      (x > 0 && RoadTopology.railAt(city, i - 1) && city.crossing.safe(i - 1) != 2)
      || (x < kGridN - 1 && RoadTopology.railAt(city, i + 1) && city.crossing.safe(i + 1) != 2)
    let ns =
      (z > 0 && RoadTopology.railAt(city, i - kGridN) && city.crossing.safe(i - kGridN) != 1)
      || (z < kGridN - 1
        && RoadTopology.railAt(city, i + kGridN)
        && city.crossing.safe(i + kGridN) != 1)
    let clear: Float = st == 18 ? 0.5 : 0.33
    return SurfaceCorridor(
      occupied: true,
      ew: ew || !ns,
      ns: ns,
      clearEW: clear,
      clearNS: clear
    )
  }
  if RoadTopology.isStreet(st) {
    var ew: Bool
    let ns: Bool
    if st == 12 {
      ew = (city.dir.safe(i) % 2) == 0
      ns = !ew
    } else {
      ew =
        (x > 0 && RoadTopology.isStreet(city.type.safe(i - 1)) && city.crossing.safe(i - 1) != 1)
        || (x < kGridN - 1
          && RoadTopology.isStreet(city.type.safe(i + 1))
          && city.crossing.safe(i + 1) != 1)
      ns =
        (z > 0
          && RoadTopology.isStreet(city.type.safe(i - kGridN))
          && city.crossing.safe(i - kGridN) != 2)
        || (z < kGridN - 1
          && RoadTopology.isStreet(city.type.safe(i + kGridN))
          && city.crossing.safe(i + kGridN) != 2)
      if !ew && !ns { ew = true }
    }
    let clear: Float = st == 1 ? 0.42 : 0.48
    return SurfaceCorridor(occupied: true, ew: ew, ns: ns, clearEW: clear, clearNS: clear)
  }
  return SurfaceCorridor(occupied: false, ew: false, ns: false, clearEW: 0, clearNS: 0)
}

@inline(__always)
private func isPierClear(
  _ x: Float,
  _ z: Float,
  _ corr: SurfaceCorridor,
  _ px: Float,
  _ pz: Float,
  _ halfPier: Float
) -> Bool {
  if !corr.occupied { return true }
  if corr.ew && abs(pz - z) < corr.clearEW + halfPier { return false }
  if corr.ns && abs(px - x) < corr.clearNS + halfPier { return false }
  return true
}

private func emitElevatedSupport(
  _ b: RecipeBuilder,
  _ city: City,
  _ x: Int,
  _ z: Int,
  _ i: Int,
  _ tf: Transform2D,
  _ h: Float,
  _ lod: Int
) {
  // Continuous T deck (through + branch + corner deck pads).
  tf.emit(b, "box", 0, h - 0.017, 0, 1, 0.116, 0.96, kConcreteDeck)
  tf.emit(b, "box", 0, h - 0.0172, 0.25, 0.96, 0.116, 0.5, kConcreteDeck)
  if lod < 2 {
    for side: Float in [-1, 1] {
      emitFilletCurve(b, tf, side, 0.47, 0.47, 3, "box", h - 0.0174, 0.116, 0.04, kConcreteDeck)
    }
  }

  let corr = surfaceCorridor(city, x, z, i)
  let fx = Float(x)
  let fz = Float(z)
  let pierY = h * 0.5 - 0.115
  let pierH = h + 0.33

  var anyAdjusted = false
  var emittedCount = 0
  for (a, o, wa, wo) in kElevatedPierCandidates {
    let (px, pz) = tf.toWorld(a, o)
    let halfMax = max(wa, wo) * 0.5
    if isPierClear(fx, fz, corr, px, pz, halfMax) {
      tf.emit(b, "box", a, pierY, o, wa, pierH, wo, kConcretePier)
      emittedCount += 1
      continue
    }
    anyAdjusted = true
    // Try straddling outside narrow surface corridors (e.g. rail 17 or street 1).
    let slim: Float = 0.076
    let altA = signF(a) * 0.46
    let altO = signF(o) * 0.46
    let (ax, az) = tf.toWorld(altA, altO)
    if isPierClear(fx, fz, corr, ax, az, slim * 0.5) {
      tf.emit(b, "box", altA, pierY, altO, slim, pierH, slim, kConcretePier)
      emittedCount += 1
    }
  }

  if lod < 2 && (anyAdjusted || emittedCount < 4) {
    // Under-deck transfer cross-girders spanning clear above surface traffic.
    tf.emit(b, "box", 0, h - 0.09, -0.36, 0.96, 0.056, 0.09, kSteelTransfer)
    tf.emit(b, "box", 0, h - 0.09, 0.34, 0.96, 0.056, 0.09, kSteelTransfer)
    tf.emit(b, "box", 0, h - 0.09, 0.15, 0.09, 0.056, 0.66, kConcreteCap)
  }
}

private func emitBridgeSupport(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ segs: Int,
  _ lod: Int
) {
  if spec.isStreet1 {
    tf.emit(b, "box", 0, -0.032, 0, 1, 0.154, 0.72, kBridgeDeckRoad)
    tf.emit(b, "box", 0, -0.0323, 0.25, 0.72, 0.154, 0.5, kBridgeDeckRoad)
    tf.emit(b, "box", 0, -0.22, 0, 0.17, 0.28, 0.51, kBridgePierRoad)
    if lod < 2 {
      for side: Float in [-1, 1] {
        emitFilletCurve(
          b,
          tf,
          side,
          0.36,
          0.36,
          segs,
          "box",
          -0.0326,
          0.154,
          0.08,
          kBridgeDeckRoad
        )
      }
      tf.emit(b, "box", 0, 0.103, -0.341, 1, 0.103, 0.042, kBridgeRed)
      for side: Float in [-1, 1] {
        emitFilletCurve(b, tf, side, 0.341, 0.341, segs, "box", 0.103, 0.103, 0.042, kBridgeRed)
      }
    }
    return
  }

  // Wide arterial water bridge (12, 13, 14).
  tf.emit(b, "box", 0, -0.017, 0, 1, 0.116, 0.96, kConcreteDeck)
  tf.emit(b, "box", 0, -0.0172, 0.25, 0.96, 0.116, 0.5, kConcreteDeck)
  for (a, o) in kWideBridgePiers {
    tf.emit(b, "box", a, -0.115, o, 0.117, 0.33, 0.088, kConcretePier)
  }
}

private func emitGroundPaving(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ segs: Int
) {
  if spec.isStreet1 {
    // Through paving (stops at -0.415 on missing side) + branch paving.
    tf.emit(b, "paving", 0, 0.018, 0, 1, 0.043, 0.83, kPaving)
    tf.emit(b, "paving", 0, 0.0178, 0.25, 0.83, 0.043, 0.5, kPaving)
    for side: Float in [-1, 1] {
      emitFilletCurve(b, tf, side, 0.415, 0.415, segs, "paving", 0.0176, 0.043, 0.06, kPaving)
    }
    return
  }

  // Sidewalk paving under narrow branch neck when joining a wide road.
  if spec.branchNarrow {
    tf.emit(b, "paving", 0, 0.018, 0.44, 0.83, 0.043, 0.12, kPaving)
  }
  if spec.leftNarrow {
    tf.emit(b, "paving", -0.44, 0.018, 0, 0.12, 0.043, 0.83, kPaving)
  }
  if spec.rightNarrow {
    tf.emit(b, "paving", 0.44, 0.018, 0, 0.12, 0.043, 0.83, kPaving)
  }
}

private func emitTaperedNeck(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ sideSign: Float,
  _ isBranch: Bool,
  _ yHigh: Float,
  _ hHigh: Float,
  _ yLow: Float,
  _ hLow: Float,
  _ wHigh: Float,
  _ wLow: Float,
  _ color: UInt32
) {
  let steps = 4
  let fSteps: Float = 4
  let span: Float = 0.16
  let stepLen = span / fSteps
  for k in 0..<steps {
    let fk = Float(k) + 0.5
    let t = fk / fSteps
    let pos = sideSign * (0.5 - span + fk * stepLen)
    let w = wHigh + (wLow - wHigh) * t
    let y = yHigh + (yLow - yHigh) * t
    let thick = hHigh + (hLow - hHigh) * t
    if isBranch {
      tf.emit(b, "asphalt", 0, y, pos, w, thick, stepLen + 0.004, color)
    } else {
      tf.emit(b, "asphalt", pos, y, 0, stepLen + 0.004, thick, w, color)
    }
  }
}

private func emitAsphaltAndFillets(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ h: Float,
  _ segs: Int
) {
  let color = spec.isStreet1 ? kRoadAsphalt : kStreetAsphalt
  let yAsph = h + 0.046
  let tAsph: Float = spec.isStreet1 ? 0.015 : 0.048

  // Continuous through asphalt.
  if !spec.leftNarrow && !spec.rightNarrow {
    tf.emit(b, "asphalt", 0, yAsph, 0, 1, tAsph, spec.throughW, color)
  } else {
    let aMin: Float = spec.leftNarrow ? -0.34 : -0.5
    let aMax: Float = spec.rightNarrow ? 0.34 : 0.5
    tf.emit(b, "asphalt", (aMin + aMax) * 0.5, yAsph, 0, aMax - aMin, tAsph, spec.throughW, color)
    if spec.leftNarrow {
      emitTaperedNeck(b, tf, -1, false, yAsph, tAsph, 0.046, 0.015, 0.94, 0.57, color)
    }
    if spec.rightNarrow {
      emitTaperedNeck(b, tf, 1, false, yAsph, tAsph, 0.046, 0.015, 0.94, 0.57, color)
    }
  }

  // Branch asphalt (with smooth neck transition if a narrow street branches off wide).
  if !spec.branchNarrow {
    tf.emit(b, "asphalt", 0, yAsph - 0.0002, 0.25, spec.branchW, tAsph, 0.5, color)
  } else {
    tf.emit(b, "asphalt", 0, yAsph - 0.0002, 0.17, spec.branchW, tAsph, 0.34, color)
    emitTaperedNeck(b, tf, 1, true, yAsph, tAsph, 0.046, 0.015, 0.64, 0.57, color)
  }

  // Smoothly curved corner fillets filling the inner throat on both sides of the branch.
  let fSegs = Float(segs)
  for side: Float in [-1, 1] {
    let oEdge = side < 0 ? spec.oEdgeL : spec.oEdgeR
    let aEdge = spec.halfBranch
    let rx: Float = 0.5 - aEdge
    let ro: Float = 0.5 - oEdge
    if rx <= 0.002 || ro <= 0.002 { continue }

    for k in 0..<segs {
      let phi0 = (Float(k) / fSegs) * Float.pi * 0.5
      let phi1 = (Float(k + 1) / fSegs) * Float.pi * 0.5
      let phiM = (phi0 + phi1) * 0.5
      let o0 = 0.5 - ro * cos(phi0)
      let o1 = 0.5 - ro * cos(phi1)
      let aOuter = side * (0.5 - rx * sin(phiM))
      let aInner = side * max(Float(0.05), aEdge - 0.03)
      let spanA = abs(aOuter - aInner)
      let spanO = abs(o1 - o0) + 0.004
      tf.emit(
        b,
        "asphalt",
        (aOuter + aInner) * 0.5,
        yAsph - 0.0003 - Float(k & 1) * 0.00015,
        (o0 + o1) * 0.5,
        spanA,
        tAsph,
        spanO,
        color
      )
    }
    emitFilletCurve(
      b,
      tf,
      side,
      aEdge - 0.012,
      oEdge - 0.012,
      segs,
      "asphalt",
      yAsph - 0.00025,
      tAsph,
      0.024,
      color,
      0.00012
    )
  }
}

private func emitMissingSideEdge(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ h: Float,
  _ bridge: Bool,
  _ lod: Int
) {
  if spec.hasBarrier {
    tf.emit(b, "box", 0, h + 0.112, -0.454, 1, 0.086, 0.043, kBarrier)
    if lod < 2 {
      tf.emit(b, "box", 0, h + 0.074, -0.407, 1, 0.007, 0.014, kWhiteLine)
    }
    return
  }

  if spec.isStreet1 {
    if !bridge {
      // Sidewalk strip + raised curb lip along missing fourth side (strictly inside -0.415).
      tf.emit(b, "paving", 0, 0.024, -0.35, 1, 0.055, 0.13, kCurbAccent)
      if lod < 2 {
        tf.emit(b, "box", 0, 0.054, -0.292, 1, 0.008, 0.016, 0xe5e6da)
      }
    }
    if lod < 2 {
      tf.emit(b, "box", 0, 0.055, -0.257, 1, 0.005, 0.014, kRoadWhite)
    }
    return
  }

  // Wide avenue (13) or one-way (12) on land: raised sidewalk curb edge on missing side.
  if !bridge {
    tf.emit(b, "paving", 0, h + 0.044, -0.484, 1, 0.064, 0.032, kPaving)
  } else {
    tf.emit(b, "box", 0, h + 0.112, -0.454, 1, 0.086, 0.043, kBarrier)
  }
  if lod < 2 {
    tf.emit(b, "box", 0, h + 0.074, -0.407, 1, 0.007, 0.014, kWhiteLine)
  }
}

private func emitCurvedCornerEdges(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ h: Float,
  _ segs: Int,
  _ lod: Int
) {
  let edgeY = h + (spec.isStreet1 ? 0.055 : 0.074)
  let edgeH: Float = spec.isStreet1 ? 0.005 : 0.007
  let edgeCol = spec.isStreet1 ? kRoadWhite : kWhiteLine

  for side: Float in [-1, 1] {
    let narrowSide = side < 0 ? spec.leftNarrow : spec.rightNarrow
    let oLine: Float = (spec.isStreet1 || narrowSide) ? 0.257 : 0.407
    let aLine: Float = (spec.isStreet1 || spec.branchNarrow) ? 0.257 : 0.407
    if lod < 2 {
      emitFilletCurve(b, tf, side, aLine, oLine, segs, "box", edgeY, edgeH, 0.014, edgeCol)
    }

    if spec.hasBarrier && lod < 2 {
      let aBar: Float = spec.branchNarrow ? 0.315 : 0.454
      emitFilletCurve(b, tf, side, aBar, 0.454, segs, "box", h + 0.112, 0.086, 0.043, kBarrier)
    }
  }
}

private func emitMediansAndSplits(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ h: Float,
  _ lod: Int
) {
  if lod == 2 { return }

  if spec.isStreet1 {
    // Subtle centerline stubs at the 3 connected arm seams only (never toward missing side).
    tf.emit(b, "box", -0.46, 0.056, 0, 0.08, 0.006, 0.021, kRoadYellow)
    tf.emit(b, "box", 0.46, 0.056, 0, 0.08, 0.006, 0.021, kRoadYellow)
    tf.emit(b, "box", 0, 0.056, 0.46, 0.021, 0.006, 0.08, kRoadYellow)
    return
  }

  // Missing-side dashed lane divider (13, 14, 15).
  if !spec.isOneWay {
    for k in -1...1 {
      tf.emit(b, "box", Float(k) * 0.333, h + 0.074, -0.213, 0.163, 0.008, 0.018, kWhiteLine)
    }
  }

  // Avenue (13) or Freeway (14/15) median transition with open center throat (no blockage).
  if spec.isAvenue || spec.isFreeway {
    let medCol = spec.isAvenue ? kAvenueMedian : kYellowDivider
    let medW: Float = spec.isAvenue ? 0.076 : 0.045
    let gap: Float = spec.branchNarrow ? 0.28 : 0.35
    let stubLen: Float = 0.5 - gap

    if stubLen > 0.02 {
      for side: Float in [-1, 1] {
        let centerA = side * (gap + stubLen * 0.5)
        tf.emit(b, "box", centerA, h + 0.082, 0, stubLen, 0.027, medW, medCol)
        // Stepped bullnose taper cap at inner median end.
        tf.emit(b, "box", side * (gap - 0.02), h + 0.075, 0, 0.04, 0.012, medW * 0.72, medCol)
      }
    }

    // Flush painted transition dashes across the open center throat (zero raised blockage).
    for aPos: Float in [-0.18, 0, 0.18] {
      tf.emit(b, "box", aPos, h + 0.073, 0, 0.09, 0.005, 0.018, kYellowDivider)
    }

    // Branch median / centerline nose at o = +0.5.
    if spec.branchNarrow {
      tf.emit(b, "box", 0, 0.056, 0.46, 0.021, 0.006, 0.08, kRoadYellow)
    } else if spec.branchType == 13 || spec.branchType >= 14 {
      let bMedCol = spec.branchType == 13 ? kAvenueMedian : kYellowDivider
      let bMedW: Float = spec.branchType == 13 ? 0.076 : 0.045
      tf.emit(b, "box", 0, h + 0.082, 0.465, bMedW, 0.027, 0.07, bMedCol)
      tf.emit(b, "box", 0, h + 0.075, 0.415, bMedW * 0.72, 0.012, 0.036, bMedCol)
    }
  }

  // Freeway split and taper lane markings (also when branch is freeway).
  if spec.isFreeway || spec.branchType == 14 {
    for side: Float in [-1, 1] {
      tf.emit(b, "box", side * 0.41, h + 0.074, 0.213, 0.15, 0.007, 0.018, kWhiteLine)
      let bDiv: Float = spec.branchNarrow ? 0.0 : 0.213
      let rx: Float = 0.44 - bDiv
      let ro: Float = 0.46 - 0.213
      let guideSegs = lod == 0 ? 4 : 2
      let fGuideSegs = Float(guideSegs)
      for k in 0..<guideSegs {
        if k % 2 == 1 && lod == 1 { continue }
        let phi0 = (Float(k) / fGuideSegs) * Float.pi * 0.5
        let phi1 = ((Float(k) + 0.65) / fGuideSegs) * Float.pi * 0.5
        let a0 = side * (0.44 - rx * sin(phi0))
        let o0 = 0.46 - ro * cos(phi0)
        let a1 = side * (0.44 - rx * sin(phi1))
        let o1 = 0.46 - ro * cos(phi1)
        let da = a1 - a0
        let dO = o1 - o0
        tf.emit(
          b,
          "box",
          (a0 + a1) * 0.5,
          h + 0.074,
          (o0 + o1) * 0.5,
          hypot(da, dO),
          0.007,
          0.016,
          kWhiteLine,
          atan2(-dO, da)
        )
      }

      // Tapered acceleration / deceleration stripes at corner merge throat.
      if lod == 0 {
        tf.emit(
          b,
          "box",
          side * 0.34,
          h + 0.074,
          0.35,
          0.14,
          0.007,
          0.014,
          kWhiteLine,
          side * -0.42
        )
      }
    }

    // Painted V-gore / splitter chevrons at branch throat.
    if !spec.branchNarrow && lod == 0 {
      for side: Float in [-1, 1] {
        tf.emit(
          b,
          "box",
          side * 0.032,
          h + 0.074,
          0.355,
          0.095,
          0.007,
          0.014,
          kWhiteLine,
          side * 1.15
        )
      }
      tf.emit(b, "box", 0, h + 0.074, 0.38, 0.06, 0.007, 0.014, kWhiteLine)
    }
  } else if spec.isAvenue {
    // Avenue branch-side lane dashes.
    for side: Float in [-1, 1] {
      tf.emit(b, "box", side * 0.39, h + 0.074, 0.213, 0.14, 0.008, 0.018, kWhiteLine)
      if !spec.branchNarrow {
        tf.emit(b, "box", side * 0.213, h + 0.074, 0.42, 0.018, 0.008, 0.11, kWhiteLine)
      }
    }
  }
}

private func emitArrow(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ a: Float,
  _ y: Float,
  _ o: Float,
  _ alpha: Float,
  _ scale: Float,
  _ color: UInt32
) {
  let c = cos(alpha)
  let s = sin(alpha)
  // Shaft.
  tf.emit(
    b,
    "box",
    a - c * 0.045 * scale,
    y,
    o + s * 0.045 * scale,
    0.11 * scale,
    0.007,
    0.022 * scale,
    color,
    alpha
  )
  // Stepped triangular chevron head.
  for k in 0..<4 {
    let fk = Float(k)
    let off = (0.015 + fk * 0.016) * scale
    tf.emit(
      b,
      "box",
      a + c * off,
      y,
      o - s * off,
      0.019 * scale,
      0.008,
      (0.068 - fk * 0.016) * scale,
      color,
      alpha
    )
  }
}

private func emitCrosswalk(
  _ b: RecipeBuilder,
  _ tf: Transform2D,
  _ a: Float,
  _ y: Float,
  _ o: Float,
  _ alongA: Bool,
  _ span: Float,
  _ col: UInt32
) {
  let count = span > 0.6 ? 5 : 3
  let step = span / (Float(count) + 0.6)
  let halfCount = Float(count - 1) * 0.5
  for k in 0..<count {
    let off = (Float(k) - halfCount) * step
    if alongA {
      tf.emit(b, "box", a, y, o + off, 0.095, 0.006, 0.046, col)
    } else {
      tf.emit(b, "box", a + off, y, o, 0.046, 0.006, 0.095, col)
    }
  }
}

private func emitCrossingsAndArrows(
  _ b: RecipeBuilder,
  _ city: City,
  _ tf: Transform2D,
  _ spec: JunctionSpec,
  _ h: Float,
  _ lod: Int
) {
  if lod == 2 { return }

  let yMark = h + (spec.isStreet1 ? 0.055 : 0.074)
  let col = spec.isStreet1 ? kRoadWhite : kWhiteLine

  // Urban crosswalks and stop bars (never on freeways, never on missing fourth side).
  if !spec.isFreeway {
    if lod == 0 {
      if spec.leftType != 14 {
        emitCrosswalk(
          b,
          tf,
          -0.39,
          yMark,
          0,
          true,
          (spec.leftNarrow || spec.isStreet1) ? 0.44 : 0.72,
          col
        )
      }
      if spec.rightType != 14 {
        emitCrosswalk(
          b,
          tf,
          0.39,
          yMark,
          0,
          true,
          (spec.rightNarrow || spec.isStreet1) ? 0.44 : 0.72,
          col
        )
      }
      if spec.branchType != 14 {
        emitCrosswalk(
          b,
          tf,
          0,
          yMark,
          0.39,
          false,
          (spec.branchNarrow || spec.isStreet1) ? 0.44 : 0.72,
          col
        )
      }
    }

    // Incoming branch stop bar (right-hand side a > 0 behind crosswalk).
    if !spec.isOneWay && spec.branchType != 14 {
      let stopW: Float = (spec.branchNarrow || spec.isStreet1) ? 0.2 : 0.34
      let stopA: Float = (spec.branchNarrow || spec.isStreet1) ? 0.13 : 0.2
      tf.emit(b, "box", stopA, yMark, 0.315, stopW, 0.006, 0.024, col)
    }
  }

  // Directional merge / flow arrows.
  if spec.isOneWay {
    let d = city.dir.safe(spec.i)
    let wx: Float = d == 0 ? 1 : (d == 2 ? -1 : 0)
    let wz: Float = d == 1 ? 1 : (d == 3 ? -1 : 0)
    let da = wx * tf.cosT - wz * tf.sinT
    let dO = wx * tf.sinT + wz * tf.cosT
    // Never point arrow directly off the missing edge.
    let safeAlpha: Float = dO < -0.5 ? 0 : atan2(-dO, da)
    emitArrow(b, tf, 0, yMark + 0.002, 0, safeAlpha, 1.5, kWhiteLine)
    if lod == 0 {
      emitArrow(b, tf, 0.16, yMark + 0.002, 0.26, Float.pi * 0.35, 0.95, kWhiteLine)
      emitArrow(b, tf, -0.16, yMark + 0.002, 0.26, -Float.pi * 0.5, 0.95, kWhiteLine)
    }
    return
  }

  if spec.isFreeway {
    // Freeway through flow and branch merge/diverge directional arrows.
    emitArrow(b, tf, 0, yMark + 0.001, -0.307, Float.pi, 1.0, kWhiteLine)
    emitArrow(b, tf, -0.25, yMark + 0.001, 0.307, 0, 1.0, kWhiteLine)
    emitArrow(b, tf, 0.25, yMark + 0.001, 0.307, 0, 1.0, kWhiteLine)
    if lod == 0 {
      let bLane: Float = spec.branchNarrow ? 0.125 : 0.21
      emitArrow(b, tf, bLane, yMark + 0.001, 0.34, Float.pi * 0.38, 0.9, kWhiteLine)
      emitArrow(b, tf, -bLane, yMark + 0.001, 0.34, -Float.pi * 0.5, 0.9, kWhiteLine)
    }
    return
  }

  // Street (1) and Avenue (13): clean merge/turn arrows at lod == 0.
  if lod == 0 {
    let tLane: Float = spec.isStreet1 ? 0.125 : 0.307
    let bLane: Float = (spec.isStreet1 || spec.branchNarrow) ? 0.125 : 0.21
    let scale: Float = spec.isStreet1 ? 0.72 : 0.9
    emitArrow(b, tf, bLane, yMark + 0.001, 0.23, Float.pi * 0.38, scale, col)
    emitArrow(b, tf, -bLane, yMark + 0.001, 0.24, -Float.pi * 0.5, scale, col)
    emitArrow(b, tf, -0.24, yMark + 0.001, tLane, 0, scale, col)
  }
}

// MARK: JunctionsRender

enum JunctionsRender {
  /// Returns T-junction metadata if tile `i` has exactly 3 connected arms on the
  /// selected layer (`high` -> `city.over == 15`, otherwise ground `1, 12, 13, 14`)
  /// without being a ground crossing; otherwise `nil`.
  static func junctionAt(
    _ city: City?,
    _ i: Int,
    _ high: Bool = false
  ) -> JunctionMeta? {
    guard let city = city, i >= 0, i < kGridLen else { return nil }
    if high {
      if city.over.safe(i) != 15 { return nil }
    } else {
      if !RoadTopology.isStreet(city.type.safe(i)) { return nil }
      if city.crossing.safe(i) != 0 { return nil }
    }

    let x = i % kGridN
    let z = i / kGridN
    let connE = x < kGridN - 1 && neighborConnects(city, i + 1, high, true)
    let connW = x > 0 && neighborConnects(city, i - 1, high, true)
    let connS = z < kGridN - 1 && neighborConnects(city, i + kGridN, high, false)
    let connN = z > 0 && neighborConnects(city, i - kGridN, high, false)

    let count = (connE ? 1 : 0) + (connW ? 1 : 0) + (connS ? 1 : 0) + (connN ? 1 : 0)
    if count != 3 { return nil }

    let missing: MissingArm
    let theta: Float
    let armL: Int
    let armR: Int
    let armB: Int
    if !connN {
      missing = .N
      theta = 0
      armL = i - 1
      armR = i + 1
      armB = i + kGridN
    } else if !connS {
      missing = .S
      theta = Float.pi
      armL = i + 1
      armR = i - 1
      armB = i - kGridN
    } else if !connW {
      missing = .W
      theta = Float.pi * 0.5
      armL = i + kGridN
      armR = i - kGridN
      armB = i + 1
    } else {
      missing = .E
      theta = -Float.pi * 0.5
      armL = i - kGridN
      armR = i + kGridN
      armB = i - 1
    }

    return JunctionMeta(
      i: i,
      x: x,
      z: z,
      high: high,
      missing: missing,
      theta: theta,
      selfType: high ? 15 : city.type.safe(i),
      leftType: high ? 15 : armRoadType(city, armL),
      rightType: high ? 15 : armRoadType(city, armR),
      branchType: high ? 15 : armRoadType(city, armB),
      armL: armL,
      armR: armR,
      armB: armB
    )
  }

  /// Emits polished 3-arm T-junction geometry for ground roads (`1, 12, 13, 14`)
  /// or elevated freeways (`high == true`, `city.over[i] == 15`).
  /// Returns `true` when emitted instead of normal road/highway geometry, `false` otherwise.
  @discardableResult
  static func drawJunction(
    _ b: RecipeBuilder?,
    _ city: City?,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ high: Bool = false,
    _ lod: Int = 0
  ) -> Bool {
    guard let b = b, let city = city else { return false }
    guard let meta = junctionAt(city, i, high) else { return false }

    let h: Float = meta.high ? FreewayRender.ELEVATED_HEIGHT : 0
    let bridge = !meta.high && terrainOf(city).water(x, z)
    let segs = lod == 0 ? 6 : (lod == 1 ? 4 : 2)
    let tf = Transform2D(x: Float(x), z: Float(z), theta: meta.theta)

    let isStreet1 = meta.selfType == 1
    let isOneWay = meta.selfType == 12
    let isAvenue = meta.selfType == 13
    let isFreeway = meta.high || meta.selfType == 14 || meta.selfType == 47
    let throughW: Float = isStreet1 ? 0.57 : (meta.selfType == 47 ? 0.99 : 0.94)
    let halfThrough = throughW * 0.5
    let branchNarrow = !meta.high && !isStreet1 && meta.branchType == 1
    let leftNarrow = !meta.high && !isStreet1 && meta.leftType == 1
    let rightNarrow = !meta.high && !isStreet1 && meta.rightType == 1
    let branchW: Float = (isStreet1 || branchNarrow) ? 0.57 : 0.94

    let spec = JunctionSpec(
      i: meta.i,
      x: meta.x,
      z: meta.z,
      high: meta.high,
      missing: meta.missing,
      theta: meta.theta,
      selfType: meta.selfType,
      leftType: meta.leftType,
      rightType: meta.rightType,
      branchType: meta.branchType,
      armL: meta.armL,
      armR: meta.armR,
      armB: meta.armB,
      isStreet1: isStreet1,
      isOneWay: isOneWay,
      isAvenue: isAvenue,
      isFreeway: isFreeway,
      throughW: throughW,
      halfThrough: halfThrough,
      branchW: branchW,
      halfBranch: branchW * 0.5,
      branchNarrow: branchNarrow,
      leftNarrow: leftNarrow,
      rightNarrow: rightNarrow,
      oEdgeL: leftNarrow ? 0.285 : halfThrough,
      oEdgeR: rightNarrow ? 0.285 : halfThrough,
      hasBarrier: meta.high || meta.selfType == 14 || meta.selfType == 47 || bridge
    )

    if meta.high {
      emitElevatedSupport(b, city, x, z, i, tf, h, lod)
    } else if bridge {
      emitBridgeSupport(b, tf, spec, segs, lod)
    } else {
      emitGroundPaving(b, tf, spec, segs)
    }

    emitAsphaltAndFillets(b, tf, spec, h, segs)
    emitMissingSideEdge(b, tf, spec, h, bridge, lod)
    emitCurvedCornerEdges(b, tf, spec, h, segs, lod)
    emitMediansAndSplits(b, tf, spec, h, lod)
    emitCrossingsAndArrows(b, city, tf, spec, h, lod)

    return true
  }
}
