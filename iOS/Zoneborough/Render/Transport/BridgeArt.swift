import Foundation
import simd

// MARK: File-Local Geometry Helpers

private let kUp = Vec3(0, 1, 0)

@inline(__always)
private func localBox(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ a: Float,
  _ y: Float,
  _ o: Float,
  _ lenA: Float,
  _ h: Float,
  _ lenO: Float,
  _ color: UInt32,
  _ shape: String = "box"
) {
  if lenA <= 1e-4 || h <= 1e-4 || lenO <= 1e-4 { return }
  if ew {
    b.add(shape, x + a, y, z + o, lenA, h, lenO, color)
  } else {
    b.add(shape, x + o, y, z + a, lenO, h, lenA, color)
  }
}

@inline(__always)
private func localRod(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ a0: Float,
  _ y0: Float,
  _ o0: Float,
  _ a1: Float,
  _ y1: Float,
  _ o1: Float,
  _ diameter: Float,
  _ color: UInt32
) {
  let v0 = Vec3(ew ? x + a0 : x + o0, y0, ew ? z + o0 : z + a0)
  let v1 = Vec3(ew ? x + a1 : x + o1, y1, ew ? z + o1 : z + a1)
  if simd_length_squared(v1 - v0) <= 1e-8 { return }
  b.rod(v0, v1, diameter, color)
}

private func localStrut(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ a0: Float,
  _ y0: Float,
  _ o0: Float,
  _ a1: Float,
  _ y1: Float,
  _ o1: Float,
  _ thickA: Float,
  _ thickO: Float,
  _ color: UInt32
) {
  let wx0 = ew ? x + a0 : x + o0
  let wz0 = ew ? z + o0 : z + a0
  let wx1 = ew ? x + a1 : x + o1
  let wz1 = ew ? z + o1 : z + a1
  let delta = Vec3(wx1 - wx0, y1 - y0, wz1 - wz0)
  let len = vec3Length(delta)
  if len <= 1e-4 { return }
  let dir = delta / len

  // Align box local Z with the transverse axis when possible to avoid twist.
  var ref = ew ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
  if abs(simd_dot(dir, ref)) > 0.92 {
    ref = kUp
  }

  let xAxis = vec3Normalize(simd_cross(dir, ref))
  let zAxis = vec3Normalize(simd_cross(xAxis, dir))
  let basis = simd_float3x3(columns: (xAxis, dir, zAxis))
  let quat = simd_quatf(basis)

  b.add(
    "box",
    (wx0 + wx1) * 0.5,
    (y0 + y1) * 0.5,
    (wz0 + wz1) * 0.5,
    thickA,
    len,
    thickO,
    color,
    0,
    quat
  )
}

/// Clips a 3D line segment in continuous span coordinates (`s` in `[0, length]`)
/// to the current tile `[start, start + 1]`, emitting local `a` in `[-0.5, 0.5]`.
private func emitClippedSegment(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ s0: Float,
  _ y0: Float,
  _ o0: Float,
  _ s1: Float,
  _ y1: Float,
  _ o1: Float,
  _ thickA: Float,
  _ thickO: Float,
  _ color: UInt32,
  _ asRod: Bool = false
) {
  let fStart = Float(start)
  let minS = min(s0, s1)
  let maxS = max(s0, s1)
  if maxS <= fStart + 1e-5 || minS >= fStart + 1.0 - 1e-5 { return }

  let ds = s1 - s0
  var t0: Float = 0
  var t1: Float = 1
  if abs(ds) > 1e-6 {
    let ta = (fStart - s0) / ds
    let tb = (fStart + 1.0 - s0) / ds
    t0 = clampF(min(ta, tb), 0, 1)
    t1 = clampF(max(ta, tb), 0, 1)
  }
  if t1 - t0 <= 1e-4 { return }

  let mid = fStart + 0.5
  let cs0 = s0 + ds * t0 - mid
  let cy0 = y0 + (y1 - y0) * t0
  let co0 = o0 + (o1 - o0) * t0
  let cs1 = s0 + ds * t1 - mid
  let cy1 = y0 + (y1 - y0) * t1
  let co1 = o0 + (o1 - o0) * t1

  if asRod {
    localRod(b, x, z, ew, cs0, cy0, co0, cs1, cy1, co1, thickA, color)
  } else {
    localStrut(b, x, z, ew, cs0, cy0, co0, cs1, cy1, co1, thickA, thickO, color)
  }
}

@inline(__always)
private func clippedBoxA(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ aCenter: Float,
  _ fullLenA: Float,
  _ y: Float,
  _ h: Float,
  _ o: Float,
  _ lenO: Float,
  _ color: UInt32,
  _ shape: String = "box"
) {
  let a0 = max(Float(-0.5), aCenter - fullLenA * 0.5)
  let a1 = min(Float(0.5), aCenter + fullLenA * 0.5)
  let lenA = a1 - a0
  if lenA <= 1e-4 { return }
  localBox(b, x, z, ew, (a0 + a1) * 0.5, y, o, lenA, h, lenO, color, shape)
}

// MARK: Bridge Styles

/// Style 1: Beam — low architectural neutral railings, end pilasters, sparse streetlamps.
private func drawBeam(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ length: Int,
  _ edge: Float,
  _ deck: Float,
  _ lod: Int
) {
  let stone: UInt32 = 0xdad5c6
  let stoneDark: UInt32 = 0xaab4bf
  let slate: UInt32 = 0x4b5c70
  let trim: UInt32 = 0x7b8c9d
  let lampWarm: UInt32 = 0xffe49e

  if lod == 2 {
    for side: Float in [-1, 1] {
      let o = side * edge
      localBox(b, x, z, ew, 0, deck + 0.032, o, 1, 0.064, 0.036, stone)
    }
    return
  }

  for side: Float in [-1, 1] {
    let o = side * edge
    // Low stone curb + coping + dark slate top rail.
    localBox(b, x, z, ew, 0, deck + 0.02, o, 1, 0.04, 0.042, stone)
    localBox(b, x, z, ew, 0, deck + 0.082, o, 1, 0.017, 0.022, slate)
    if lod == 0 {
      localBox(b, x, z, ew, 0, deck - 0.022, o, 1, 0.044, 0.032, stoneDark)
      localBox(b, x, z, ew, 0, deck + 0.056, o, 1, 0.01, 0.013, trim)
      for a: Float in [-0.375, -0.125, 0.125, 0.375] {
        localBox(b, x, z, ew, a, deck + 0.045, o, 0.02, 0.078, 0.022, slate)
      }
    } else {
      for a: Float in [-0.25, 0.25] {
        localBox(b, x, z, ew, a, deck + 0.045, o, 0.022, 0.078, 0.022, slate)
      }
    }

    // End entrance pilasters at start and end of span.
    if start == 0 {
      localBox(b, x, z, ew, -0.455, deck + 0.058, o, 0.065, 0.122, 0.065, stone)
      localBox(b, x, z, ew, -0.455, deck + 0.126, o, 0.075, 0.018, 0.075, slate)
    }
    if start == length - 1 {
      localBox(b, x, z, ew, 0.455, deck + 0.058, o, 0.065, 0.122, 0.065, stone)
      localBox(b, x, z, ew, 0.455, deck + 0.126, o, 0.075, 0.018, 0.075, slate)
    }
  }

  // Sparse cantilevered bridge lamps (1 per 2 tiles, alternating sides).
  if start % 2 == 0 {
    let side: Float = ((start >> 1) % 2 == 0) ? 1 : -1
    let o = side * edge
    localBox(b, x, z, ew, 0, deck + 0.19, o, 0.022, 0.32, 0.022, slate)
    localBox(b, x, z, ew, 0, deck + 0.345, o - side * 0.036, 0.02, 0.018, 0.082, slate)
    localBox(
      b,
      x,
      z,
      ew,
      0,
      deck + 0.332,
      o - side * 0.062,
      0.038,
      0.032,
      0.038,
      lampWarm,
      "lamp"
    )
  }
}

/// Style 2: Golden Gate — twin red-orange stepped towers with crossbars, swooping cables, and hangers.
private func drawGoldenGate(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ length: Int,
  _ edge: Float,
  _ deck: Float,
  _ lod: Int
) {
  let red: UInt32 = 0xe34c2f
  let redBright: UInt32 = 0xf26744
  let redDark: UInt32 = 0x9c3426
  let plinth: UInt32 = 0xbac4c5
  let plinthCap: UInt32 = 0xd8d3b9
  let beacon: UInt32 = 0xff5942
  let necklace: UInt32 = 0xff922d

  let fLen = Float(length)
  let fStart = Float(start)
  let isSingleTile = length == 1
  let sideTiles = (length - 1) / 4
  let sL: Float = isSingleTile ? 0.16 : Float(sideTiles) + 0.5
  let sR: Float = isSingleTile ? 0.84 : Float(length - 1 - sideTiles) + 0.5
  let mainSpan = sR - sL
  let towerH = min(Float(3.45), 0.82 + 0.34 * mainSpan)
  let yTop = deck + towerH
  let ySag = deck + 0.16
  let yEnd = deck + 0.08

  func cableY(_ s: Float) -> Float {
    if s <= sL {
      let v = clampF(s / sL, 0, 1)
      return yEnd + (yTop - yEnd) * (0.25 * v + 0.75 * v * v)
    }
    if s >= sR {
      let v = clampF((fLen - s) / (fLen - sR), 0, 1)
      return yEnd + (yTop - yEnd) * (0.25 * v + 0.75 * v * v)
    }
    let u = (s - (sL + sR) * 0.5) / (mainSpan * 0.5)
    return ySag + (yTop - ySag) * u * u
  }

  // Edge stiffening girder and curb.
  for side: Float in [-1, 1] {
    let o = side * edge
    localBox(b, x, z, ew, 0, deck + 0.055, o, 1, 0.1, 0.044, red)
    if lod == 0 {
      localBox(b, x, z, ew, 0, deck + 0.01, o, 1, 0.022, 0.052, redDark)
      localBox(b, x, z, ew, 0, deck + 0.112, o, 1, 0.016, 0.032, redBright)
    }
  }

  // Towers belonging to this tile.
  var towerLocalAs: [Float] = []
  if isSingleTile {
    towerLocalAs.append(contentsOf: [-0.34, 0.34])
  } else {
    if start == sideTiles { towerLocalAs.append(0) }
    if start == length - 1 - sideTiles && start != sideTiles { towerLocalAs.append(0) }
  }

  let legA: Float = isSingleTile ? 0.088 : clampF(0.11 + 0.008 * mainSpan, 0.11, 0.175)
  let legO = clampF(0.068 + 0.004 * mainSpan, 0.068, 0.1)

  for aT in towerLocalAs {
    for side: Float in [-1, 1] {
      let o = side * edge
      // Concrete tower base collar.
      localBox(b, x, z, ew, aT, deck + 0.045, o, legA * 1.4, 0.17, legO * 1.45, plinth)
      if lod == 0 {
        localBox(b, x, z, ew, aT, deck + 0.135, o, legA * 1.46, 0.022, legO * 1.5, plinthCap)
      }

      if lod == 2 {
        localBox(b, x, z, ew, aT, deck + towerH * 0.5, o, legA * 0.9, towerH, legO * 0.9, red)
      } else {
        // Three stepped Art-Deco tiers.
        let h1 = towerH * 0.44
        let h2 = towerH * 0.34
        let h3 = towerH * 0.22
        localBox(b, x, z, ew, aT, deck + h1 * 0.5, o, legA, h1, legO, red)
        localBox(b, x, z, ew, aT, deck + h1 + h2 * 0.5, o, legA * 0.82, h2, legO * 0.86, red)
        localBox(
          b, x, z, ew, aT, deck + h1 + h2 + h3 * 0.5, o, legA * 0.66, h3, legO * 0.72, red
        )
        // Saddle cap and aviation beacon.
        localBox(b, x, z, ew, aT, yTop + 0.015, o, legA * 0.78, 0.036, legO * 0.84, redBright)
        localBox(b, x, z, ew, aT, yTop + 0.056, o, 0.05, 0.052, 0.05, beacon, "lamp")

        if lod == 0 {
          // Outer fluted pilaster spine.
          localBox(
            b,
            x,
            z,
            ew,
            aT,
            deck + towerH * 0.5,
            o + side * (legO * 0.44),
            legA * 0.34,
            towerH * 0.94,
            0.022,
            redBright
          )
        }
      }
    }

    // Crossbars between tower legs (all >= deck + 0.58 to clear trains).
    let barMinY = deck + 0.6
    let barMaxY = yTop - 0.07
    let spanY = max(Float(0.05), barMaxY - barMinY)
    let barCount = lod == 2 ? 1 : clamp(Int(floor(spanY / 0.52)) + 1, 1, 4)
    let spanW = 2.0 * edge + legO * 0.35

    for k in 0..<barCount {
      let yBar = barCount == 1 ? barMaxY : barMinY + (spanY * Float(k)) / Float(barCount - 1)
      let barH: Float = isSingleTile ? 0.058 : 0.078
      localBox(b, x, z, ew, aT, yBar, 0, legA * 0.68, barH, spanW, red)
      if lod == 0 {
        localBox(b, x, z, ew, aT, yBar, 0, legA * 0.74, barH * 0.38, spanW * 0.96, redDark)
      }
    }
  }

  // Main suspension cables (even subdivisions guarantee alignment at seams and tower saddles).
  let segs = lod == 0 ? 6 : (lod == 1 ? 4 : 2)
  let cableDiam = clampF(0.036 + 0.0018 * fLen, 0.036, 0.055)
  var sampleAs: [Float] = []
  if isSingleTile {
    // Include exact tower saddle positions (-0.34, +0.34) on length 1.
    sampleAs =
      lod == 0 ? [-0.5, -0.34, -0.17, 0, 0.17, 0.34, 0.5] : [-0.5, -0.34, 0, 0.34, 0.5]
  } else {
    let fSegs = Float(segs)
    sampleAs.reserveCapacity(segs + 1)
    for j in 0...segs {
      sampleAs.append(-0.5 + Float(j) / fSegs)
    }
  }

  let hangers: [Float]
  if lod == 0 {
    hangers = isSingleTile ? [-0.17, 0, 0.17] : [-0.375, -0.125, 0.125, 0.375]
  } else {
    hangers = isSingleTile ? [0] : [-0.25, 0.25]
  }

  for side: Float in [-1, 1] {
    let o = side * edge
    for j in 0..<(sampleAs.count - 1) {
      let a0 = sampleAs[j]
      let a1 = sampleAs[j + 1]
      let y0 = cableY(fStart + 0.5 + a0)
      let y1 = cableY(fStart + 0.5 + a1)
      if lod <= 1 {
        localRod(b, x, z, ew, a0, y0, o, a1, y1, o, cableDiam, red)
      } else {
        localStrut(b, x, z, ew, a0, y0, o, a1, y1, o, cableDiam, cableDiam, red)
      }
    }

    // Vertical hangers (strictly interior to tile, never on seams).
    if lod < 2 {
      for a in hangers {
        let s = fStart + 0.5 + a
        if abs(s - sL) < 0.11 || abs(s - sR) < 0.11 { continue }
        let cy = cableY(s)
        let bot = deck + 0.095
        let hLen = cy - bot
        if hLen > 0.05 {
          localBox(b, x, z, ew, a, bot + hLen * 0.5, o, 0.017, hLen, 0.017, redDark)
        }
      }
    }
  }

  // Sparse golden-orange necklace lights on cable at close range.
  if lod == 0 {
    let sMid = fStart + 0.5
    if abs(sMid - sL) > 0.2 && abs(sMid - sR) > 0.2 {
      let cy = cableY(sMid)
      if cy > deck + 0.22 {
        for side: Float in [-1, 1] {
          localBox(b, x, z, ew, 0, cy + 0.028, side * edge, 0.04, 0.04, 0.04, necklace, "lamp")
        }
      }
    }
  }
}

/// Style 3: Cable-Stayed — sleek ivory A-frame/inverted-Y pylons with fan of diagonal stays.
private func drawCableStayed(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ length: Int,
  _ edge: Float,
  _ deck: Float,
  _ lod: Int
) {
  let ivory: UInt32 = 0xf4efe2
  let ivoryShadow: UInt32 = 0xd8d1c2
  let teal: UInt32 = 0x248ea6
  let cable: UInt32 = 0xdfe7ee
  let plinth: UInt32 = 0xbac4c5
  let lampIce: UInt32 = 0xdaf7ff

  let fLen = Float(length)
  let fStart = Float(start)
  let singlePylon = length <= 5
  let sideTiles = (length - 1) / 4
  let pylons: [Float] =
    singlePylon
    ? [fLen * 0.5]
    : [Float(sideTiles) + 0.5, Float(length - 1 - sideTiles) + 0.5]
  let maxReach: Float =
    singlePylon
    ? fLen * 0.5
    : max(Float(sideTiles) + 0.5, (pylons[1] - pylons[0]) * 0.5)
  let towerH = clampF(1.24 + 0.34 * maxReach, 1.38, 3.15)
  let yJoin = deck + max(Float(0.72), towerH * 0.52)
  let yCross = deck + max(Float(0.62), towerH * 0.36)
  let yTop = deck + towerH
  let yAnchorMin = max(deck + 0.96, deck + towerH * 0.64)
  let yAnchorMax = max(yAnchorMin + 0.18, deck + towerH * 0.94)

  // Sleek aerodynamic ivory parapet and teal accent rail.
  for side: Float in [-1, 1] {
    let o = side * edge
    localBox(b, x, z, ew, 0, deck + 0.038, o, 1, 0.074, 0.038, ivory)
    if lod < 2 {
      localBox(b, x, z, ew, 0, deck + 0.082, o, 1, 0.015, 0.022, teal)
    }
    if lod == 0 {
      localBox(b, x, z, ew, 0, deck - 0.015, o, 1, 0.034, 0.03, ivoryShadow)
    }
  }

  // Draw pylons (supporting both tile-centered pylons and even-length seam-split central pylons).
  let legO = clampF(0.064 + 0.005 * maxReach, 0.064, 0.095)
  let fullLenA = clampF(0.104 + 0.008 * maxReach, 0.104, 0.17)

  for sP in pylons {
    let rel = sP - fStart
    if rel < -0.01 || rel > 1.01 { continue }

    let aP = rel - 0.5
    let sliceStart = clampF(aP - fullLenA * 0.5, -0.5, 0.5)
    let sliceEnd = clampF(aP + fullLenA * 0.5, -0.5, 0.5)
    let sliceLen = sliceEnd - sliceStart
    if sliceLen <= 1e-4 { continue }
    let aSlice = (sliceStart + sliceEnd) * 0.5
    let isPrimaryHalf = rel > 0.05

    for side: Float in [-1, 1] {
      let oBase = side * edge
      let oKnee = side * edge * 0.88
      let oCrown = side * 0.044

      // Base pedestal collar.
      clippedBoxA(b, x, z, ew, aP, fullLenA * 1.12, deck + 0.04, 0.14, oBase, legO * 1.38, plinth)

      // Lower leg + inward-sloping A-frame leg.
      localStrut(
        b,
        x,
        z,
        ew,
        aSlice,
        deck + 0.02,
        oBase,
        aSlice,
        yCross,
        oKnee,
        sliceLen,
        legO,
        ivory
      )
      localStrut(
        b,
        x,
        z,
        ew,
        aSlice,
        yCross - 0.01,
        oKnee,
        aSlice,
        yJoin + 0.02,
        oCrown,
        sliceLen,
        legO * 0.88,
        ivory
      )
      // Upper vertical spire mast.
      let spireH = yTop - yJoin
      clippedBoxA(
        b,
        x,
        z,
        ew,
        aP,
        fullLenA * 0.88,
        yJoin + spireH * 0.5,
        spireH,
        oCrown,
        legO * 0.72,
        ivory
      )

      // Teal architectural saddle stripe on upper spire.
      clippedBoxA(
        b,
        x,
        z,
        ew,
        aP,
        fullLenA * 0.9,
        (yAnchorMin + yAnchorMax) * 0.5,
        (yAnchorMax - yAnchorMin) * 0.85,
        oCrown,
        legO * 0.78,
        teal
      )
    }

    // High crossbar under A-frame convergence (>= deck + 0.62).
    clippedBoxA(
      b,
      x,
      z,
      ew,
      aP,
      fullLenA * 0.8,
      yCross,
      0.068,
      0,
      2.0 * edge * 0.88 + legO * 0.4,
      ivory
    )
    if lod == 0 {
      clippedBoxA(b, x, z, ew, aP, fullLenA * 0.84, yCross, 0.024, 0, 2.0 * edge * 0.84, teal)
    }

    // Spire crown finial and beacon.
    clippedBoxA(b, x, z, ew, aP, fullLenA * 0.65, yTop + 0.02, 0.055, 0, 0.095, teal)
    if lod < 2 && isPrimaryHalf {
      localBox(b, x, z, ew, aSlice, yTop + 0.065, 0, 0.048, 0.05, 0.048, lampIce, "lamp")
    }
  }

  // Fan of diagonal stay cables from every pylon, clipped to current tile [-0.5, 0.5].
  let stayThick: Float = lod == 0 ? 0.017 : 0.019
  let asRod = lod == 0
  for pIdx in 0..<pylons.count {
    let sP = pylons[pIdx]
    let leftBound: Float = pIdx == 0 ? 0.08 : (pylons[pIdx - 1] + sP) * 0.5 + 0.08
    let rightBound: Float =
      pIdx == pylons.count - 1 ? fLen - 0.08 : (sP + pylons[pIdx + 1]) * 0.5 - 0.08

    for dirSign: Float in [-1, 1] {
      let bound = dirSign < 0 ? leftBound : rightBound
      let reach = abs(bound - sP)
      if reach < 0.25 { continue }
      let count = clamp(Int(floor(reach * 2.1 + 0.5)), 3, 6)
      let minOff = min(Float(0.26), reach * 0.45)

      for k in 0..<count {
        let f: Float = count == 1 ? 1 : Float(k) / Float(count - 1)
        let sDeck = sP + dirSign * (minOff + (reach - minOff) * f)
        let yPylonAnchor = yAnchorMin + (yAnchorMax - yAnchorMin) * f

        for side: Float in [-1, 1] {
          emitClippedSegment(
            b,
            x,
            z,
            ew,
            start,
            sP,
            yPylonAnchor,
            side * 0.044,
            sDeck,
            deck + 0.078,
            side * edge,
            stayThick,
            stayThick,
            cable,
            asRod
          )

          // Anchor collar on deck when anchor lies in this tile.
          if lod == 0 && sDeck >= fStart && sDeck < fStart + 1.0 {
            localBox(
              b,
              x,
              z,
              ew,
              sDeck - fStart - 0.5,
              deck + 0.088,
              side * edge,
              0.032,
              0.036,
              0.034,
              teal
            )
          }
        }
      }
    }
  }
}

/// Style 4: Arch — green-blue parabolic through arch with double-chord web and hangers.
private func drawArch(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ length: Int,
  _ edge: Float,
  _ deck: Float,
  _ lod: Int
) {
  let tealDark: UInt32 = 0x1a7f8a
  let tealMid: UInt32 = 0x269ea8
  let cyan: UInt32 = 0x45c3c6
  let steelSlate: UInt32 = 0x355061
  let hanger: UInt32 = 0x9cd2d6
  let stone: UInt32 = 0xc9c4b5
  let lampCyan: UInt32 = 0xcffbff

  let fLen = Float(length)
  let fStart = Float(start)
  let s0: Float = length == 1 ? 0.05 : 0.08
  let s1 = fLen - s0
  let span = s1 - s0
  let sMid = (s0 + s1) * 0.5
  let halfSpan = span * 0.5
  let rise = clampF(0.7 + 0.19 * span, 0.85, 2.95)
  let crownDepth = clampF(0.11 + 0.012 * span, 0.11, 0.22)

  func archLowY(_ s: Float) -> Float {
    let u = clampF((s - sMid) / halfSpan, -1, 1)
    return deck - 0.02 + rise * (1.0 - u * u)
  }

  func archHighY(_ s: Float) -> Float {
    let u = clampF((s - sMid) / halfSpan, -1, 1)
    return archLowY(s) + crownDepth * (0.42 + 0.58 * (1.0 - u * u))
  }

  // Edge tie girder + low handrail.
  for side: Float in [-1, 1] {
    let o = side * edge
    localBox(b, x, z, ew, 0, deck + 0.048, o, 1, 0.088, 0.044, tealDark)
    if lod < 2 {
      localBox(b, x, z, ew, 0, deck + 0.104, o, 1, 0.015, 0.026, cyan)
    }
    if lod == 0 {
      localBox(b, x, z, ew, 0, deck - 0.012, o, 1, 0.024, 0.052, steelSlate)
    }
  }

  // Concrete springing abutments at both ends of the arch.
  for side: Float in [-1, 1] {
    let o = side * edge
    if start == 0 {
      localBox(b, x, z, ew, -0.43, deck + 0.05, o, 0.11, 0.16, 0.095, stone)
    }
    if start == length - 1 {
      localBox(b, x, z, ew, 0.43, deck + 0.05, o, 0.11, 0.16, 0.095, stone)
    }
  }

  // Arch ribs (even subdivisions ensure exact seam matching across mixed LODs).
  let segs = lod == 0 ? 6 : (lod == 1 ? 4 : 2)
  let invSegs: Float = 1.0 / Float(segs)
  let ribW = clampF(0.048 + 0.002 * span, 0.048, 0.072)

  for j in 0..<segs {
    let a0 = -0.5 + Float(j) * invSegs
    let a1 = -0.5 + Float(j + 1) * invSegs
    let sa0 = fStart + 0.5 + a0
    let sa1 = fStart + 0.5 + a1
    let saMid = (sa0 + sa1) * 0.5
    let yL0 = archLowY(sa0)
    let yL1 = archLowY(sa1)
    let yH0 = archHighY(sa0)
    let yH1 = archHighY(sa1)

    for side: Float in [-1, 1] {
      let o = side * edge
      localStrut(b, x, z, ew, a0, yL0, o, a1, yL1, o, ribW * 0.9, ribW, tealDark)
      localStrut(b, x, z, ew, a0, yH0, o, a1, yH1, o, ribW * 0.9, ribW, cyan)
      if lod == 0 {
        // Alternating Warren diagonal web between lower and upper arch chords.
        if j % 2 == 0 {
          localStrut(b, x, z, ew, a0, yL0, o, a1, yH1, o, 0.019, 0.022, steelSlate)
        } else {
          localStrut(b, x, z, ew, a0, yH0, o, a1, yL1, o, 0.019, 0.022, steelSlate)
        }
      } else if lod == 1 && j % 2 == 1 {
        localBox(b, x, z, ew, a0, (yL0 + yH0) * 0.5, o, 0.024, yH0 - yL0, 0.026, steelSlate)
      }
    }

    // Overhead wind/portal bracing only where lower arch chord clears trains (>= deck + 0.58).
    let yCrossLow = min(yL0, yL1)
    if yCrossLow >= deck + 0.58 {
      let crossSpan = 2.0 * edge
      if lod == 0 {
        if j % 2 == 0 {
          let yC = archHighY(saMid) - 0.015
          let aMid = (a0 + a1) * 0.5
          localBox(b, x, z, ew, aMid, yC, 0, 0.028, 0.032, crossSpan, tealMid)
          if j + 2 < segs && min(archLowY(sa1), archLowY(sa1 + invSegs)) >= deck + 0.58 {
            let aNext = a1 + invSegs
            let yNext = archHighY(fStart + 0.5 + aNext) - 0.015
            localStrut(
              b,
              x,
              z,
              ew,
              aMid,
              yC,
              -edge,
              aNext,
              yNext,
              edge,
              0.018,
              0.018,
              cyan
            )
            localStrut(
              b,
              x,
              z,
              ew,
              aMid,
              yC,
              edge,
              aNext,
              yNext,
              -edge,
              0.018,
              0.018,
              cyan
            )
          }
        }
      } else if j == segs / 2 {
        localBox(b, x, z, ew, a0, yH0 - 0.015, 0, 0.034, 0.036, crossSpan, tealMid)
      }
    }
  }

  // Vertical hangers inside tile (kept clear of deck ends).
  if lod < 2 {
    let hangers: [Float] = lod == 0 ? [-0.375, -0.125, 0.125, 0.375] : [-0.25, 0.25]
    for a in hangers {
      let s = fStart + 0.5 + a
      let ly = archLowY(s)
      let bot = deck + 0.095
      let hLen = ly - bot
      if hLen > 0.06 {
        for side: Float in [-1, 1] {
          localBox(b, x, z, ew, a, bot + hLen * 0.5, side * edge, 0.018, hLen, 0.018, hanger)
        }
      }
    }
  }

  // Sparse crown / rib accent lamps.
  if lod == 0 && start % 2 == 0 {
    let yMid = archHighY(fStart + 0.5)
    if yMid > deck + 0.45 {
      for side: Float in [-1, 1] {
        localBox(b, x, z, ew, 0, yMid + 0.03, side * edge, 0.038, 0.038, 0.038, lampCyan, "lamp")
      }
    }
  }
}

/// Style 5: Truss — steel polygonal Warren through-truss with amber portal accents.
private func drawTruss(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ ew: Bool,
  _ start: Int,
  _ length: Int,
  _ edge: Float,
  _ deck: Float,
  _ lod: Int
) {
  let steelDark: UInt32 = 0x3b4e63
  let steelMid: UInt32 = 0x5d748c
  let steelLight: UInt32 = 0x9ab0c4
  let amber: UInt32 = 0xe5a438
  let lampAmber: UInt32 = 0xffcf70

  let fLen = Float(length)
  // Height defined at integer seams and interpolated linearly per tile so all LODs share exact chords.
  let maxBump = clampF(0.045 * Float(min(length, 10)), 0.02, 0.44)
  func seamTopY(_ k: Int) -> Float {
    if length <= 2 { return deck + 0.64 }
    let u = (Float(k) / fLen) * 2.0 - 1.0
    return deck + 0.63 + maxBump * (1.0 - u * u)
  }

  let yBot = deck + 0.045
  let yLeftTop = seamTopY(start)
  let yRightTop = seamTopY(start + 1)
  func topYAt(_ a: Float) -> Float {
    yLeftTop + (yRightTop - yLeftTop) * (a + 0.5)
  }

  let isFirst = start == 0
  let isLast = start == length - 1
  let aTopStart: Float = isFirst ? -0.25 : -0.5
  let aTopEnd: Float = isLast ? 0.25 : 0.5
  let yTopStart = topYAt(aTopStart)
  let yTopEnd = topYAt(aTopEnd)

  let chordW: Float = 0.046
  let diagW: Float = 0.028

  for side: Float in [-1, 1] {
    let o = side * edge
    // Bottom chord and lower safety curb.
    localBox(b, x, z, ew, 0, yBot, o, 1, 0.068, chordW, steelDark)
    if lod < 2 {
      localBox(b, x, z, ew, 0, yBot + 0.048, o, 1, 0.02, 0.024, steelLight)
    }

    // Top chord (piecewise linear across tile, inclined end-posts at portals).
    localStrut(
      b,
      x,
      z,
      ew,
      aTopStart,
      yTopStart,
      o,
      aTopEnd,
      yTopEnd,
      o,
      chordW * 0.9,
      chordW,
      steelDark
    )
    if isFirst {
      localStrut(
        b,
        x,
        z,
        ew,
        -0.47,
        yBot + 0.02,
        o,
        -0.25,
        yTopStart,
        o,
        chordW * 0.95,
        chordW,
        steelMid
      )
      if lod == 0 {
        localBox(b, x, z, ew, -0.45, deck + 0.025, o, 0.085, 0.08, 0.075, steelLight)
      }
    }
    if isLast {
      localStrut(
        b,
        x,
        z,
        ew,
        0.25,
        yTopEnd,
        o,
        0.47,
        yBot + 0.02,
        o,
        chordW * 0.95,
        chordW,
        steelMid
      )
      if lod == 0 {
        localBox(b, x, z, ew, 0.45, deck + 0.025, o, 0.085, 0.08, 0.075, steelLight)
      }
    }

    // Warren triangular truss web diagonals.
    if lod == 2 {
      let aL: Float = isFirst ? -0.25 : -0.5
      let aR: Float = isLast ? 0.25 : 0.5
      localStrut(b, x, z, ew, aL, yBot, o, 0, topYAt(0), o, diagW, diagW, steelMid)
      localStrut(b, x, z, ew, 0, topYAt(0), o, aR, yBot, o, diagW, diagW, steelMid)
    } else {
      let yQ1 = topYAt(-0.25)
      let yQ3 = topYAt(0.25)
      if !isFirst {
        localStrut(b, x, z, ew, -0.5, yBot, o, -0.25, yQ1, o, diagW, diagW, steelMid)
      }
      localStrut(b, x, z, ew, -0.25, yQ1, o, 0, yBot, o, diagW, diagW, steelLight)
      localStrut(b, x, z, ew, 0, yBot, o, 0.25, yQ3, o, diagW, diagW, steelLight)
      if !isLast {
        localStrut(b, x, z, ew, 0.25, yQ3, o, 0.5, yBot, o, diagW, diagW, steelMid)
      }

      if lod == 0 {
        // Vertical tension hangers and gusset accent plates at top joints.
        for aJ: Float in [-0.25, 0.25] {
          let yJ = topYAt(aJ)
          let hJ = yJ - yBot
          localBox(b, x, z, ew, aJ, yBot + hJ * 0.5, o, 0.018, hJ, 0.02, steelMid)
          localBox(b, x, z, ew, aJ, yJ - 0.01, o, 0.056, 0.048, chordW * 1.12, amber)
        }
      }
    }
  }

  // Overhead portal frames and lateral roof bracing (all at >= deck + 0.63 > 0.55).
  let crossSpan = 2.0 * edge + chordW * 0.4
  if lod == 2 {
    localBox(b, x, z, ew, 0, topYAt(0), 0, 0.04, 0.04, crossSpan, steelDark)
  } else {
    for aJ: Float in [-0.25, 0.25] {
      let yJ = topYAt(aJ)
      localBox(b, x, z, ew, aJ, yJ, 0, 0.036, 0.042, crossSpan, steelDark)
      if lod == 0 {
        localBox(b, x, z, ew, aJ, yJ - 0.026, 0, 0.024, 0.018, crossSpan * 0.9, amber)
      }
    }
    if lod == 0 {
      // Overhead X-bracing in the top chord plane.
      let yQ1 = topYAt(-0.25)
      let yQ3 = topYAt(0.25)
      localStrut(b, x, z, ew, -0.25, yQ1, -edge, 0.25, yQ3, edge, 0.018, 0.018, steelLight)
      localStrut(b, x, z, ew, -0.25, yQ1, edge, 0.25, yQ3, -edge, 0.018, 0.018, steelLight)
    }
  }

  // Sparse warm amber portal beacon lamps.
  if lod < 2 && start % 2 == 0 {
    let aLamp: Float = isFirst ? -0.25 : 0
    let yLamp = topYAt(aLamp) - 0.032
    localBox(b, x, z, ew, aLamp, yLamp, 0, 0.042, 0.036, 0.042, lampAmber, "lamp")
  }
}

// MARK: BridgeArt

enum BridgeArt {
  static func drawBridgeArt(
    _ b: RecipeBuilder?,
    _ style: Int,
    _ x: Int,
    _ z: Int,
    _ ew: Bool,
    _ start: Int,
    _ length: Int,
    _ edge: Float,
    _ deck: Float,
    _ lod: Int
  ) {
    guard let b = b, start >= 0, start < length else { return }
    let safeEdge = clampF(edge, 0.3, 0.49)
    let safeLen = max(1, length)
    let fx = Float(x)
    let fz = Float(z)

    switch style {
    case 1:
      drawBeam(b, fx, fz, ew, start, safeLen, safeEdge, deck, lod)
    case 2:
      drawGoldenGate(b, fx, fz, ew, start, safeLen, safeEdge, deck, lod)
    case 3:
      drawCableStayed(b, fx, fz, ew, start, safeLen, safeEdge, deck, lod)
    case 4:
      drawArch(b, fx, fz, ew, start, safeLen, safeEdge, deck, lod)
    case 5:
      drawTruss(b, fx, fz, ew, start, safeLen, safeEdge, deck, lod)
    default:
      break
    }
  }
}
