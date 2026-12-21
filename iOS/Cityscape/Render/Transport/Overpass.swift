import Foundation
import simd

// MARK: File-Local Constants

private let kCenterHalf: Float = 0.22

private let kTarRoad: UInt32 = 0x536077
private let kTarArterial: UInt32 = 0x425270
private let kWhiteRoad: UInt32 = 0xfbf9e6
private let kWhiteInfra: UInt32 = 0xfefef2
private let kYellowDash: UInt32 = 0xffe091
private let kYellowDivider: UInt32 = 0xffc140
private let kGreenMedian: UInt32 = 0x8bb83e
private let kConcreteDeck: UInt32 = 0xb2bcc2
private let kConcreteAbut: UInt32 = 0xa2adb7
private let kConcreteWall: UInt32 = 0x9aa4ae
private let kConcreteRib: UInt32 = 0x85909b
private let kBarrier: UInt32 = 0xced4d5
private let kSteelGirder: UInt32 = 0x58697d
private let kSteelDark: UInt32 = 0x435163
private let kPaving: UInt32 = 0xc7c9bb

private let kAxisX = Vec3(1, 0, 0)
private let kAxisZ = Vec3(0, 0, 1)

// MARK: OverpassRender

enum OverpassRender {
  static let OVERPASS_HEIGHT: Float = 0.52

  private static func cellKind(_ city: City, _ x: Int, _ z: Int, _ along: Bool) -> Int {
    if x < 0 || x >= kGridN || z < 0 || z >= kGridN { return 0 }
    let i = z * kGridN + x
    let t = city.type.safe(i)
    if !RoadTopology.isStreet(t) { return 0 }
    let c = city.crossing.safe(i)
    if c != 0 { return c == (along ? 2 : 1) ? 2 : 0 }
    if terrainOf(city).water(x, z) { return 0 }
    if t == 12 && ((city.dir.safe(i) % 2) == 0) != along { return 0 }
    if along {
      if (z > 0 && RoadTopology.isStreet(city.type.safe(i - kGridN)))
        || (z < kGridN - 1 && RoadTopology.isStreet(city.type.safe(i + kGridN)))
      {
        return 0
      }
    } else if (x > 0 && RoadTopology.isStreet(city.type.safe(i - 1)))
      || (x < kGridN - 1 && RoadTopology.isStreet(city.type.safe(i + 1)))
    {
      return 0
    }
    return 1
  }

  private static func seamHeight(_ city: City, _ x: Int, _ z: Int, _ along: Bool) -> Float {
    let dx = along ? 1 : 0
    let dz = along ? 0 : 1
    let k0 = cellKind(city, x, z, along)
    let k1 = cellKind(city, x + dx, z + dz, along)
    if k0 == 0 || k1 == 0 { return 0 }
    if k0 == 2 || k1 == 2 { return OVERPASS_HEIGHT }
    let kPrev = cellKind(city, x - dx, z - dz, along)
    let kNext = cellKind(city, x + 2 * dx, z + 2 * dz, along)
    if kPrev == 2 && kNext == 2 { return OVERPASS_HEIGHT }
    if kPrev == 2 || kNext == 2 { return OVERPASS_HEIGHT * 0.5 }
    return 0
  }

  static func roadHeight(_ city: City, _ x: Float, _ z: Float, _ along: Bool) -> Float {
    guard x.isFinite, z.isFinite else { return 0 }
    let rx = floor(x + 0.5)
    let rz = floor(z + 0.5)
    let nF = Float(kGridN)
    guard rx >= 0, rx < nF, rz >= 0, rz < nF else { return 0 }
    let tx = Int(rx)
    let tz = Int(rz)
    let i = tz * kGridN + tx
    if !RoadTopology.isStreet(city.type.safe(i)) { return 0 }
    let c = city.crossing.safe(i)
    if c != 0 {
      if (c == 2) != along { return 0 }
    } else if cellKind(city, tx, tz, along) == 0 {
      return 0
    }
    let dx = along ? 1 : 0
    let dz = along ? 0 : 1
    let y0 = seamHeight(city, tx - dx, tz - dz, along)
    let y1 = seamHeight(city, tx, tz, along)
    if c == 0 && y0 == 0 && y1 == 0 { return 0 }
    let s = clampF(along ? x - Float(tx) : z - Float(tz), -0.5, 0.5)
    if c == 0 { return y0 + (y1 - y0) * (s + 0.5) }
    if y0 == OVERPASS_HEIGHT && y1 == OVERPASS_HEIGHT { return OVERPASS_HEIGHT }
    if s < -kCenterHalf {
      return y0 + (OVERPASS_HEIGHT - y0) * ((s + 0.5) / (0.5 - kCenterHalf))
    }
    if s > kCenterHalf {
      return OVERPASS_HEIGHT + (y1 - OVERPASS_HEIGHT) * ((s - kCenterHalf) / (0.5 - kCenterHalf))
    }
    return OVERPASS_HEIGHT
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
    _ extend: Float = 0.012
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

  private static func emitDeckSegment(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Float,
    _ z: Float,
    _ i: Int,
    _ t: Int,
    _ along: Bool,
    _ a0: Float,
    _ a1: Float,
    _ y0: Float,
    _ y1: Float,
    _ elevated: Bool,
    _ lod: Int
  ) {
    let flatTop: Float = t == 1 ? 0.054 : 0.07
    let ySurf0 = flatTop + y0
    let ySurf1 = flatTop + y1
    let tar: UInt32 = t == 1 ? kTarRoad : kTarArterial
    let roadW: Float = t == 1 ? 0.57 : 0.94
    let deckW: Float = t == 1 ? 0.82 : 0.98
    let curbO: Float = t == 1 ? 0.34 : 0.454
    let girderO: Float = t == 1 ? 0.365 : 0.468
    let asphaltThick: Float = t == 1 ? 0.018 : 0.046
    let deckThick: Float = elevated ? (t == 1 ? 0.068 : 0.06) : 0.036

    emitSpan(
      b,
      x,
      z,
      along,
      "asphalt",
      a0,
      a1,
      ySurf0,
      ySurf1,
      -asphaltThick * 0.5,
      0,
      asphaltThick,
      roadW,
      tar
    )
    emitSpan(
      b,
      x,
      z,
      along,
      "box",
      a0,
      a1,
      ySurf0,
      ySurf1,
      -asphaltThick - deckThick * 0.5,
      0,
      deckThick,
      deckW,
      kConcreteDeck
    )

    for side: Float in [-1, 1] {
      emitSpan(
        b,
        x,
        z,
        along,
        "box",
        a0,
        a1,
        ySurf0,
        ySurf1,
        0.04,
        side * curbO,
        0.088,
        0.043,
        kBarrier
      )
      if lod < 2 {
        emitSpan(
          b,
          x,
          z,
          along,
          "box",
          a0,
          a1,
          ySurf0,
          ySurf1,
          0.088,
          side * curbO,
          0.016,
          0.032,
          kSteelGirder
        )
      }
      if elevated {
        emitSpan(
          b,
          x,
          z,
          along,
          "box",
          a0,
          a1,
          ySurf0,
          ySurf1,
          -0.046,
          side * girderO,
          0.092,
          0.052,
          kSteelGirder
        )
        if lod < 2 {
          emitSpan(
            b,
            x,
            z,
            along,
            "box",
            a0,
            a1,
            ySurf0,
            ySurf1,
            -0.094,
            side * girderO,
            0.018,
            0.066,
            kSteelDark
          )
        }
      } else {
        emitSpan(
          b,
          x,
          z,
          along,
          "box",
          a0,
          a1,
          ySurf0,
          ySurf1,
          -0.024,
          side * girderO,
          0.052,
          0.042,
          kConcreteRib
        )
      }
    }

    if lod == 2 { return }

    let edgeO: Float = t == 1 ? 0.257 : 0.407
    let edgeCol: UInt32 = t == 1 ? kWhiteRoad : kWhiteInfra
    for side: Float in [-1, 1] {
      if lod == 0 || t != 1 {
        emitSpan(
          b,
          x,
          z,
          along,
          "box",
          a0,
          a1,
          ySurf0,
          ySurf1,
          0.003,
          side * edgeO,
          0.006,
          0.014,
          edgeCol,
          0.006
        )
      }
      if t == 13 || t == 14 {
        for k in -1...1 {
          let ac = Float(k) * 0.333
          if ac >= a0 + 0.08 && ac <= a1 - 0.08 {
            emitPatch(
              b,
              x,
              z,
              along,
              "box",
              ac,
              a0,
              a1,
              ySurf0,
              ySurf1,
              0.004,
              side * 0.213,
              0.163,
              0.008,
              0.018,
              kWhiteInfra
            )
          }
        }
      }
    }

    if t == 1 {
      for j in -1...1 {
        let ac = Float(j) / 3.0
        if ac >= a0 + 0.08 && ac <= a1 - 0.08 {
          emitPatch(
            b,
            x,
            z,
            along,
            "box",
            ac,
            a0,
            a1,
            ySurf0,
            ySurf1,
            0.003,
            0,
            0.171,
            0.006,
            0.021,
            kYellowDash
          )
        }
      }
    } else if t == 12 {
      let mid = (a0 + a1) * 0.5
      if a1 - a0 >= 0.42 && abs(mid) < 0.05 {
        let sign: Float = city.dir.safe(i) >= 2 ? -1 : 1
        let sc: Float = a1 - a0 < 0.9 ? 0.68 : 1
        emitPatch(
          b,
          x,
          z,
          along,
          "box",
          -sign * 0.07 * sc,
          a0,
          a1,
          ySurf0,
          ySurf1,
          0.005,
          0,
          0.44 * sc,
          0.01,
          0.059 * sc,
          kWhiteInfra
        )
        for k in 0..<5 {
          let fk = Float(k)
          emitPatch(
            b,
            x,
            z,
            along,
            "box",
            sign * (0.087 + fk * 0.04) * sc,
            a0,
            a1,
            ySurf0,
            ySurf1,
            0.005,
            0,
            0.044 * sc,
            0.011,
            (0.272 - fk * 0.052) * sc,
            kWhiteInfra
          )
        }
      }
    } else {
      let medCol: UInt32 = t == 13 ? kGreenMedian : kYellowDivider
      let medW: Float = t == 13 ? 0.076 : 0.045
      emitSpan(b, x, z, along, "box", a0, a1, ySurf0, ySurf1, 0.012, 0, 0.027, medW, medCol, 0.006)
    }
  }

  private static func emitEmbankment(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ t: Int,
    _ a0: Float,
    _ a1: Float,
    _ y0: Float,
    _ y1: Float,
    _ lod: Int
  ) {
    let flatTop: Float = t == 1 ? 0.054 : 0.07
    let deckDrop: Float = (t == 1 ? 0.018 : 0.046) + 0.024
    let h0 = max(Float(0), flatTop + y0 - deckDrop)
    let h1 = max(Float(0), flatTop + y1 - deckDrop)
    let span = a1 - a0
    let aMid = (a0 + a1) * 0.5
    let wallW: Float = t == 1 ? 0.78 : 0.94
    let hBase = min(h0, h1)
    if hBase > 0.004 {
      addLocal(b, x, z, along, "box", aMid, hBase * 0.5, 0, span, hBase, wallW, kConcreteWall)
    }
    let dh = abs(h1 - h0)
    if dh > 0.004 {
      emitWedge(b, x, z, along, aMid, hBase, span, dh, wallW, h1 > h0, kConcreteWall)
    }
    if t == 1 && span >= 0.95 {
      addLocal(b, x, z, along, "paving", aMid, 0.018, 0, span, 0.043, 0.83, kPaving)
    }
    if lod == 0 && span >= 0.95 {
      for pa: Float in [-0.32, 0.32] {
        let hp = h0 + (h1 - h0) * (pa + 0.5)
        if hp > 0.08 {
          addLocal(b, x, z, along, "box", pa, hp * 0.5, 0, 0.055, hp, wallW + 0.026, kConcreteRib)
        }
      }
    }
  }

  private static func emitPiers(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ a: Float,
    _ deckBot: Float,
    _ baseY: Float,
    _ deckW: Float,
    _ pierO: Float,
    _ lod: Int
  ) {
    let h = deckBot - baseY
    if h <= 0.02 { return }
    for side: Float in [-1, 1] {
      addLocal(
        b,
        x,
        z,
        along,
        "box",
        a,
        baseY + h * 0.5,
        side * pierO,
        0.095,
        h,
        0.095,
        kConcreteDeck
      )
      if lod == 0 {
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          a,
          baseY + 0.025,
          side * pierO,
          0.125,
          0.05,
          0.125,
          kConcreteRib
        )
      }
    }
    addLocal(b, x, z, along, "box", a, deckBot - 0.024, 0, 0.11, 0.048, deckW + 0.02, kConcreteRib)
  }

  private static func emitAbutment(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ dir: Float,
    _ deckBot: Float,
    _ baseY: Float,
    _ deckW: Float,
    _ lod: Int
  ) {
    let a = dir * 0.435
    let h = deckBot - baseY
    if h <= 0.02 { return }
    addLocal(b, x, z, along, "box", a, baseY + h * 0.5, 0, 0.13, h, deckW + 0.02, kConcreteAbut)
    addLocal(
      b,
      x,
      z,
      along,
      "box",
      dir * 0.425,
      deckBot - 0.018,
      0,
      0.15,
      0.036,
      deckW + 0.04,
      kSteelGirder
    )
    if lod == 0 {
      for side: Float in [-1, 1] {
        addLocal(
          b,
          x,
          z,
          along,
          "box",
          dir * 0.44,
          baseY + h * 0.42,
          side * (deckW * 0.5 + 0.022),
          0.11,
          h * 0.84,
          0.04,
          kConcreteRib
        )
      }
    }
  }

  @discardableResult
  static func overpass(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int
  ) -> Bool {
    let t = city.type.safe(i)
    if !RoadTopology.isStreet(t) { return false }

    let c = city.crossing.safe(i)
    var along = false
    var y0: Float = 0
    var y1: Float = 0

    if c != 0 {
      along = c == 2
      let dx = along ? 1 : 0
      let dz = along ? 0 : 1
      y0 = seamHeight(city, x - dx, z - dz, along)
      y1 = seamHeight(city, x, z, along)
    } else {
      var found = false
      for candidate in [true, false] {
        if cellKind(city, x, z, candidate) != 1 { continue }
        let dx = candidate ? 1 : 0
        let dz = candidate ? 0 : 1
        let s0 = seamHeight(city, x - dx, z - dz, candidate)
        let s1 = seamHeight(city, x, z, candidate)
        if s0 > 0 || s1 > 0 {
          along = candidate
          y0 = s0
          y1 = s1
          found = true
          break
        }
      }
      if !found { return false }
    }

    let fx = Float(x)
    let fz = Float(z)
    let flatTop: Float = t == 1 ? 0.054 : 0.07
    let deckW: Float = t == 1 ? 0.82 : 0.98
    let pierO: Float = t == 1 ? 0.33 : 0.42
    let curbO: Float = t == 1 ? 0.34 : 0.454
    let baseY: Float = terrainOf(city).water(x, z) ? -0.28 : -0.01
    let deckBot: Float = flatTop + OVERPASS_HEIGHT - (t == 1 ? 0.086 : 0.106)

    if c == 0 {
      let isViaduct = y0 == OVERPASS_HEIGHT && y1 == OVERPASS_HEIGHT
      emitDeckSegment(b, city, fx, fz, i, t, along, -0.5, 0.5, y0, y1, isViaduct, lod)
      if isViaduct {
        emitPiers(b, fx, fz, along, 0, deckBot, baseY, deckW, pierO, lod)
      } else {
        emitEmbankment(b, fx, fz, along, t, -0.5, 0.5, y0, y1, lod)
      }
      return true
    }

    let flatStart: Float = y0 == OVERPASS_HEIGHT ? -0.5 : -kCenterHalf
    let flatEnd: Float = y1 == OVERPASS_HEIGHT ? 0.5 : kCenterHalf

    if y0 < OVERPASS_HEIGHT {
      emitDeckSegment(
        b,
        city,
        fx,
        fz,
        i,
        t,
        along,
        -0.5,
        -kCenterHalf,
        y0,
        OVERPASS_HEIGHT,
        false,
        lod
      )
      emitEmbankment(b, fx, fz, along, t, -0.5, -0.34, y0, OVERPASS_HEIGHT * 0.57, lod)
    }
    emitDeckSegment(
      b,
      city,
      fx,
      fz,
      i,
      t,
      along,
      flatStart,
      flatEnd,
      OVERPASS_HEIGHT,
      OVERPASS_HEIGHT,
      true,
      lod
    )
    if y1 < OVERPASS_HEIGHT {
      emitDeckSegment(
        b,
        city,
        fx,
        fz,
        i,
        t,
        along,
        kCenterHalf,
        0.5,
        OVERPASS_HEIGHT,
        y1,
        false,
        lod
      )
      emitEmbankment(b, fx, fz, along, t, 0.34, 0.5, OVERPASS_HEIGHT * 0.57, y1, lod)
    }

    let dx = along ? 1 : 0
    let dz = along ? 0 : 1
    for dir in [-1, 1] {
      let fdir = Float(dir)
      let edgeY = dir == -1 ? y0 : y1
      let nx = x + dir * dx
      let nz = z + dir * dz
      let nk = cellKind(city, nx, nz, along)
      if edgeY < OVERPASS_HEIGHT {
        let colTop = flatTop + OVERPASS_HEIGHT * 0.5 - 0.05
        for side: Float in [-1, 1] {
          addLocal(
            b,
            fx,
            fz,
            along,
            "box",
            fdir * 0.36,
            (baseY + colTop) * 0.5,
            side * pierO,
            0.07,
            colTop - baseY,
            0.07,
            kConcreteDeck
          )
        }
        continue
      }
      let farSeam: Float =
        nk == 1
        ? seamHeight(city, nx + (dir == 1 ? 0 : -dx), nz + (dir == 1 ? 0 : -dz), along)
        : 0
      if nk == 2 || farSeam == OVERPASS_HEIGHT {
        emitPiers(b, fx, fz, along, fdir * 0.44, deckBot, baseY, deckW, pierO, lod)
      } else {
        emitAbutment(b, fx, fz, along, fdir, deckBot, baseY, deckW, lod)
      }
    }

    if lod == 0 {
      let lampY = flatTop + OVERPASS_HEIGHT
      for side: Float in [-1, 1] {
        addLocal(
          b, fx, fz, along, "box", 0, lampY + 0.19, side * curbO, 0.024, 0.32, 0.024, 0x465264
        )
        addLocal(
          b,
          fx,
          fz,
          along,
          "box",
          0,
          lampY + 0.355,
          side * (curbO - 0.022),
          0.024,
          0.02,
          0.064,
          0x465264
        )
        addLocal(
          b,
          fx,
          fz,
          along,
          "lamp",
          0,
          lampY + 0.348,
          side * (curbO - 0.052),
          0.05,
          0.042,
          0.05,
          0xfff2b8
        )
      }
    }

    return true
  }
}
