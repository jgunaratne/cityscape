import Foundation
import simd

// MARK: File-Local Swatches and Helpers

private let kWhite: UInt32 = 0xfbf9e6
private let kCream: UInt32 = 0xeee5cf
private let kSlate: UInt32 = 0x3b4858
private let kTerracotta: UInt32 = 0xd94b2d
private let kCivicBlue: UInt32 = 0x3b5894
private let kBlooms: [UInt32] = [0xf46d5b, 0xffcf4d, 0xf07da8, 0x63b2e8]

private func plantTree(
  _ b: RecipeBuilder,
  _ tree: TreeFn?,
  _ tx: Float,
  _ tz: Float,
  _ scale: Float,
  _ r: Float,
  _ lod: Int,
  _ xMin: Float,
  _ xMax: Float,
  _ zMin: Float,
  _ zMax: Float
) {
  guard let tree = tree else { return }
  let pad = 0.68 * scale
  let cx = min(xMax - pad, max(xMin + pad, tx))
  let cz = min(zMax - pad, max(zMin + pad, tz))
  tree(b, cx, cz, scale, r, lod)
}

private func lampPost(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ h: Float = 0.16,
  _ color: UInt32 = 0xffe9a8
) {
  b.box(x, h * 0.5 + 0.02, z, 0.018, h, 0.018, kSlate)
  b.add("lamp", x, h + 0.032, z, 0.034, 0.034, 0.034, color)
}

private func bench(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ horizontal: Bool = true
) {
  let w: Float = horizontal ? 0.12 : 0.044
  let d: Float = horizontal ? 0.044 : 0.12
  b.box(x, 0.042, z, w, 0.026, d, 0x9c653d)
}

// MARK: School Campus

/// Builds a unified school campus with civic hall, clock tower, wings, courtyard, and athletics.
private func schoolCampus(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ size: Int,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let s = Float(size)
  let xMin = x - 0.5
  let xMax = x + s - 0.5
  let zMin = z - 0.5
  let zMax = z + s - 0.5
  let cx = x + (s - 1.0) * 0.5
  let cz = z + (s - 1.0) * 0.5
  let is3 = size >= 3
  let seed = cityHashF(Int(x), Int(z), 17)
  let brickMain: UInt32 = seed > 0.5 ? 0xe89968 : 0xdf895c
  let roofMain: UInt32 = seed > 0.5 ? kTerracotta : 0xc8452a

  // Campus lawn base.
  b.add("lawn", cx, 0.01, cz, s - 0.025, 0.02, s - 0.025, 0x7bc450)

  // Main Civic / Academic Building (North-Center/West).
  let mx = xMin + s * 0.42
  let mz = zMin + s * 0.22
  let mw = s * 0.52
  let md = s * 0.25
  let mh: Float = is3 ? 0.56 : 0.46

  if lod == 2 {
    b.add("house", mx, mh * 0.5 + 0.03, mz, mw, mh, md, brickMain)
    b.add("gable", mx, mh + 0.13, mz, mw + 0.06, 0.2, md + 0.06, roofMain)
    let tx = mx
    let tz = mz + md * 0.22
    b.box(tx, mh * 0.72 + 0.04, tz, 0.22, mh * 1.44, 0.22, kWhite)
    b.add("roof", tx, mh * 1.44 + 0.18, tz, 0.25, 0.28, 0.25, kCivicBlue)
    let wx = xMin + s * 0.19
    let wz = zMin + s * 0.52
    b.add("house", wx, 0.21, wz, s * 0.19, 0.36, s * 0.44, 0xf2b57e)
    b.add("gable", wx, 0.46, wz, s * 0.46, 0.14, s * 0.22, roofMain, Float.pi * 0.5)
    let gx = xMin + s * 0.81
    let gz = zMin + s * 0.22
    b.add("house", gx, 0.2, gz, s * 0.26, 0.34, s * 0.24, 0xe6c8a8)
    b.add("gable", gx, 0.44, gz, s * 0.28, 0.14, s * 0.26, 0x46658c)
    b.add(
      "paving",
      xMin + s * 0.44,
      0.025,
      zMin + s * 0.54,
      s * 0.26,
      0.012,
      s * 0.3,
      kCream
    )
    b.add(
      "paving",
      xMin + s * 0.72,
      0.025,
      zMin + s * 0.77,
      s * 0.42,
      0.012,
      s * 0.25,
      0xc86342
    )
    b.add(
      "lawn",
      xMin + s * 0.72,
      0.032,
      zMin + s * 0.77,
      s * 0.34,
      0.008,
      s * 0.18,
      0x52ad47
    )
    plantTree(b, tree, xMin + s * 0.14, zMax - 0.26, 0.48, 0.45, 2, xMin, xMax, zMin, zMax)
    plantTree(b, tree, xMax - 0.26, zMin + s * 0.46, 0.48, 0.72, 2, xMin, xMax, zMin, zMax)
    return
  }

  // Main civic hall plinth, masonry facade, cornice & steep shingled roof.
  b.box(mx, 0.036, mz, mw + 0.05, 0.036, md + 0.05, 0xe0d6c1)
  b.add("house", mx, 0.052 + mh * 0.5, mz, mw, mh, md, brickMain)
  b.box(mx, 0.052 + mh + 0.014, mz, mw + 0.045, 0.028, md + 0.045, kWhite)
  b.add("gable", mx, 0.066 + mh + 0.105, mz, mw + 0.07, 0.21, md + 0.07, roofMain)

  // Grand South Portico facing central courtyard.
  let pz = mz + md * 0.5 + 0.085
  let pCols: [Float] = is3 ? [-0.14, -0.05, 0.05, 0.14] : [-0.105, -0.035, 0.035, 0.105]
  let pw: Float = is3 ? 0.38 : 0.3
  b.box(mx, 0.038, pz, pw, 0.04, 0.17, 0xe6dcc8)
  for dx in pCols {
    b.add("cylinder", mx + dx, 0.058 + mh * 0.34, pz + 0.055, 0.024, mh * 0.68, 0.024, kWhite)
  }
  b.box(mx, 0.058 + mh * 0.69, pz + 0.01, pw + 0.02, 0.026, 0.18, kWhite)
  b.add(
    "gable",
    mx,
    0.07 + mh * 0.72 + 0.048,
    pz + 0.01,
    0.19,
    0.095,
    pw + 0.03,
    roofMain,
    Float.pi * 0.5
  )
  b.add("light", mx, 0.13, mz + md * 0.5 + 0.008, 0.13, 0.14, 0.016, 0xffebb3)

  // Iconic Clock Tower.
  let tx = mx
  let tz = mz + md * 0.18
  let tBaseH = mh * 1.32
  b.box(tx, 0.052 + tBaseH * 0.5, tz, 0.22, tBaseH, 0.22, kWhite)
  let bellBase = 0.052 + tBaseH
  b.box(tx, bellBase + 0.018, tz, 0.25, 0.036, 0.25, roofMain)
  b.box(tx, bellBase + 0.13, tz, 0.19, 0.19, 0.19, kWhite)
  b.add("roof", tx, bellBase + 0.355, tz, 0.24, 0.27, 0.24, kCivicBlue)
  b.add("lamp", tx, bellBase + 0.505, tz, 0.036, 0.036, 0.036, 0xffdb6e)
  b.add("light", tx, bellBase + 0.13, tz + 0.098, 0.095, 0.095, 0.014, 0xfff3be)
  b.add("light", tx, bellBase + 0.13, tz - 0.098, 0.095, 0.095, 0.014, 0xfff3be)
  b.add("light", tx + 0.098, bellBase + 0.13, tz, 0.014, 0.095, 0.095, 0xfff3be)
  b.add("light", tx - 0.098, bellBase + 0.13, tz, 0.014, 0.095, 0.095, 0xfff3be)
  if lod == 0 {
    b.box(tx + 0.012, bellBase + 0.135, tz + 0.107, 0.034, 0.012, 0.008, kSlate)
    b.box(tx, bellBase + 0.148, tz + 0.107, 0.012, 0.038, 0.008, kSlate)
    for sx: Float in [-1, 1] {
      b.box(tx + sx * 0.102, 0.052 + tBaseH * 0.5, tz + 0.102, 0.024, tBaseH, 0.024, 0xe8b588)
    }
  }

  // West Classroom Wing + glazed corridor link.
  let wx = xMin + s * 0.185
  let wz = zMin + s * 0.54
  let ww = s * 0.19
  let wd = s * 0.43
  let wh: Float = is3 ? 0.39 : 0.32
  let linkZ = (mz + md * 0.5 + wz - wd * 0.5) * 0.5
  let linkLen = max(Float(0.12), wz - wd * 0.5 - (mz + md * 0.5) + 0.08)
  b.add("glass", wx + 0.02, 0.05 + wh * 0.42, linkZ, ww * 0.68, wh * 0.84, linkLen, 0x3b8fb3)
  b.box(wx + 0.02, 0.05 + wh * 0.85, linkZ, ww * 0.76, 0.025, linkLen + 0.02, kWhite)

  b.box(wx, 0.034, wz, ww + 0.04, 0.032, wd + 0.04, 0xe0d6c1)
  b.add("house", wx, 0.05 + wh * 0.5, wz, ww, wh, wd, 0xf2b57e)
  b.box(wx, 0.05 + wh + 0.012, wz, ww + 0.04, 0.024, wd + 0.04, kWhite)
  b.add("gable", wx, 0.062 + wh + 0.075, wz, wd + 0.06, 0.15, ww + 0.06, roofMain, Float.pi * 0.5)
  if lod == 0 {
    b.add("wedge", wx + ww * 0.5 + 0.045, 0.17, wz, 0.09, 0.05, 0.18, kCivicBlue, Float.pi * 0.5)
    b.add("light", wx + ww * 0.5 + 0.008, 0.1, wz, 0.014, 0.1, 0.1, 0xffe9aa)
    b.add("light", wx, 0.062 + wh + 0.15, wz, 0.03, 0.018, wd * 0.55, 0xdcf7ff)
  }

  // North-East Gymnasium / Library Hall + glazed bridge to main hall.
  let gx = xMin + s * 0.81
  let gz = zMin + s * 0.22
  let gw = s * 0.26
  let gd = s * 0.25
  let gh: Float = is3 ? 0.36 : 0.29
  let gLinkX = (mx + mw * 0.5 + gx - gw * 0.5) * 0.5
  let gLinkW = max(Float(0.1), gx - gw * 0.5 - (mx + mw * 0.5) + 0.08)
  b.add("glass", gLinkX, 0.05 + gh * 0.38, mz, gLinkW, gh * 0.76, gd * 0.52, 0x3b8fb3)

  b.box(gx, 0.034, gz, gw + 0.04, 0.032, gd + 0.04, 0xdcd3be)
  b.add("house", gx, 0.05 + gh * 0.5, gz, gw, gh, gd, 0xe8caa7)
  b.add("gable", gx, 0.05 + gh + 0.075, gz, gw + 0.05, 0.15, gd + 0.05, 0x45638c)
  if lod == 0 {
    b.add("light", gx, 0.05 + gh - 0.04, gz + gd * 0.5 + 0.008, gw * 0.68, 0.042, 0.014, 0xffe8ad)
    b.add("light", gx, 0.05 + gh - 0.04, gz - gd * 0.5 - 0.008, gw * 0.68, 0.042, 0.014, 0xffe8ad)
  }

  // Academic Courtyard & Entrance Walkways.
  let qx = xMin + s * 0.43
  let qz = zMin + s * 0.56
  let qw = s * 0.28
  let qd = s * 0.34
  b.add("paving", qx, 0.024, qz, qw, 0.014, qd, 0xeddcc0)
  let walkW: Float = is3 ? 0.22 : 0.18
  let southLen = zMax - 0.02 - (qz + qd * 0.5) + 0.04
  b.add("paving", qx, 0.024, zMax - 0.02 - southLen * 0.5, walkW, 0.014, southLen, 0xf2e3c8)
  let eastWalkLen = xMin + s * 0.66 - (qx + qw * 0.5) + 0.06
  if eastWalkLen > 0.02 {
    b.add(
      "paving",
      qx + qw * 0.5 + eastWalkLen * 0.5 - 0.02,
      0.024,
      qz,
      eastWalkLen,
      0.014,
      0.13,
      0xf2e3c8
    )
  }

  // Central Courtyard Medallion & Flagpole Planter.
  let medD: Float = is3 ? 0.28 : 0.22
  b.add("cylinder", qx, 0.036, qz, medD, 0.024, medD, kWhite)
  b.add("cylinder", qx, 0.046, qz, medD - 0.05, 0.012, medD - 0.05, 0x67b84b)
  if lod == 0 {
    b.add("cylinder", qx, 0.19, qz, 0.016, 0.3, 0.016, 0xe8e2d0)
    b.box(qx + 0.042, 0.305, qz, 0.075, 0.042, 0.01, roofMain)
    b.add("lamp", qx, 0.348, qz, 0.024, 0.024, 0.024, 0xffdc70)
    bench(b, qx - qw * 0.32, qz + 0.12, false)
    bench(b, qx + qw * 0.32, qz - 0.12, false)
    lampPost(b, qx - walkW * 0.68, zMax - 0.1, 0.17)
    lampPost(b, qx + walkW * 0.68, zMax - 0.1, 0.17)
    b.add("shrub", qx - qw * 0.34, 0.052, qz - qd * 0.34, 0.085, 0.06, 0.085, kBlooms[0])
    b.add("shrub", qx + qw * 0.34, 0.052, qz + qd * 0.34, 0.085, 0.06, 0.085, kBlooms[1])
  }

  // Basketball Court (East-Center).
  let bx = xMin + s * 0.78
  let bz = zMin + s * 0.49
  let bw = s * 0.28
  let bd = s * 0.21
  b.add("paving", bx, 0.024, bz, bw, 0.014, bd, 0xcf6a46)
  b.box(bx, 0.032, bz, bw - 0.05, 0.008, bd - 0.045, 0x2e7b91)
  if lod == 0 {
    b.box(bx, 0.038, bz, 0.012, 0.004, bd - 0.05, kWhite)
    b.add("cylinder", bx, 0.038, bz, 0.09, 0.004, 0.09, kWhite)
    for sgn: Float in [-1, 1] {
      let hx = bx + sgn * (bw * 0.5 - 0.042)
      b.box(hx, 0.088, bz, 0.014, 0.11, 0.014, 0xdbe2e8)
      b.box(hx - sgn * 0.012, 0.135, bz, 0.01, 0.052, 0.075, kWhite)
      b.box(hx - sgn * 0.03, 0.122, bz, 0.026, 0.008, 0.026, 0xe85c27)
    }
  }

  // Playing Field & Running Track (South-East).
  let fx = xMin + s * 0.71
  let fz = zMin + s * 0.78
  let fw = s * 0.4
  let fd = s * 0.26
  let capOffset: Float = is3 ? fd * 0.5 : 0
  b.add("paving", fx, 0.024, fz, fw - capOffset * 2.0, 0.014, fd, 0xc86342)
  if is3 {
    b.add("cylinder", fx - fw * 0.5 + capOffset, 0.024, fz, fd, 0.014, fd, 0xc86342)
    b.add("cylinder", fx + fw * 0.5 - capOffset, 0.024, fz, fd, 0.014, fd, 0xc86342)
  }
  let turfW = fw - (is3 ? Float(0.12) : Float(0.09))
  let turfD = fd - (is3 ? Float(0.09) : Float(0.07))
  b.add("lawn", fx, 0.032, fz, turfW, 0.008, turfD, 0x4ca643)
  if lod == 0 {
    let stripes = is3 ? 5 : 3
    let sw = turfW / Float(stripes)
    for i in stride(from: 0, to: stripes, by: 2) {
      b.add(
        "lawn",
        fx - turfW * 0.5 + (Float(i) + 0.5) * sw,
        0.034,
        fz,
        sw * 0.9,
        0.006,
        turfD - 0.01,
        0x62c250
      )
    }
    b.box(fx, 0.039, fz, 0.012, 0.004, turfD - 0.01, kWhite)
    for sgn: Float in [-1, 1] {
      let gxPos = fx + sgn * (turfW * 0.5 - 0.015)
      b.box(gxPos, 0.06, fz - 0.055, 0.012, 0.05, 0.012, kWhite)
      b.box(gxPos, 0.06, fz + 0.055, 0.012, 0.05, 0.012, kWhite)
      b.box(gxPos, 0.084, fz, 0.012, 0.012, 0.12, kWhite)
    }
    for tier in 0..<3 {
      let ft = Float(tier)
      b.box(
        fx,
        0.042 + ft * 0.022,
        fz - fd * 0.5 - 0.03 - ft * 0.024,
        fw * 0.55,
        0.02,
        0.024,
        tier % 2 != 0 ? 0xc28a56 : 0xa87143
      )
    }
  }

  // School Bus Drop-Off & Entrance Gate Piers (South-West).
  if lod == 0 {
    let busX = xMin + s * 0.2
    let busZ = zMax - 0.11
    b.add("asphalt", busX, 0.024, busZ, s * 0.28, 0.014, 0.15, 0x454e59)
    b.box(busX - 0.04, 0.066, busZ, 0.22, 0.072, 0.082, 0xf2b531)
    b.box(busX + 0.072, 0.056, busZ, 0.03, 0.05, 0.078, 0xf2b531)
    b.box(busX + 0.065, 0.078, busZ, 0.018, 0.028, 0.072, 0x26323d)
    b.add("lamp", busX + 0.09, 0.052, busZ - 0.024, 0.014, 0.014, 0.014, 0xfff0b0)
    b.add("lamp", busX + 0.09, 0.052, busZ + 0.024, 0.014, 0.014, 0.014, 0xfff0b0)

    b.box(qx - walkW * 0.65, 0.062, zMax - 0.04, 0.055, 0.095, 0.055, 0xe8dec6)
    b.box(qx + walkW * 0.65, 0.062, zMax - 0.04, 0.055, 0.095, 0.055, 0xe8dec6)
    b.add("lamp", qx - walkW * 0.65, 0.122, zMax - 0.04, 0.034, 0.034, 0.034, 0xffe8a3)
    b.add("lamp", qx + walkW * 0.65, 0.122, zMax - 0.04, 0.034, 0.034, 0.034, 0xffe8a3)
  }

  // Campus shade trees.
  let treeSpots: [(Float, Float, Float, Float)] =
    is3
    ? [
      (xMin + 0.34, zMin + 0.34, 0.52, 0.42),
      (xMin + 0.36, zMax - 0.48, 0.48, 0.68),
      (xMin + 1.04, zMax - 0.42, 0.44, 0.51),
      (xMax - 0.32, zMin + 1.12, 0.46, 0.25),
      (xMax - 0.34, zMin + 0.32, 0.42, 0.77),
    ]
    : [
      (xMin + 0.26, zMax - 0.32, 0.4, 0.55),
      (xMax - 0.28, zMin + 0.72, 0.38, 0.22),
      (xMin + 1.12, zMin + 0.72, 0.36, 0.64),
    ]
  for (txp, tzp, sc, r) in treeSpots {
    let tr = (r + seed * 0.2).truncatingRemainder(dividingBy: 1.0)
    plantTree(b, tree, txp, tzp, sc, tr, lod, xMin, xMax, zMin, zMax)
  }
}

// MARK: Transit Campus

/// Builds an intermodal transit hub campus with vaulted concourse, rail spur, bays, and plaza.
private func transitCampus(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ size: Int,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let s = Float(size)
  let xMin = x - 0.5
  let xMax = x + s - 0.5
  let zMin = z - 0.5
  let zMax = z + s - 0.5
  let cx = x + (s - 1.0) * 0.5
  let cz = z + (s - 1.0) * 0.5
  let is3 = size >= 3

  // Granite plaza base.
  b.add("paving", cx, 0.011, cz, s - 0.025, 0.022, s - 0.025, 0x9aa3b2)

  // Main Station Concourse (North-Center/West).
  let sx = xMin + s * 0.44
  let sz = zMin + s * 0.26
  let sw = s * 0.66
  let sd = s * 0.31
  let sh: Float = is3 ? 0.54 : 0.44

  // Transit drive apron (South-East).
  let ax = xMin + s * 0.58
  let az = zMin + s * 0.69
  let aw = s * 0.62
  let ad = s * 0.48

  if lod == 2 {
    b.add("asphalt", ax, 0.025, az, aw, 0.01, ad, 0x3d4652)
    b.add("glass", sx, 0.04 + sh * 0.5, sz, sw * 0.9, sh, sd * 0.78, 0x1c5aa3)
    b.box(sx, 0.04 + sh + 0.03, sz, sw + 0.06, 0.055, sd + 0.08, 0x3bc2cf)
    b.add("dome", sx, 0.04 + sh + 0.14, sz, sw * 0.62, 0.2, sd * 0.58, 0x8ee6f0)
    let bays = is3 ? 4 : 3
    for i in 0..<bays {
      let bx = ax - aw * 0.36 + (Float(i) / Float(bays - 1)) * aw * 0.72
      b.box(bx, 0.16, az, 0.16, 0.04, ad * 0.76, 0x3ec4d0)
    }
    plantTree(b, tree, xMin + 0.3, zMax - 0.3, 0.44, 0.6, 2, xMin, xMax, zMin, zMax)
    return
  }

  // Asphalt transit drive apron & slate forecourt inlay.
  b.add("asphalt", ax, 0.026, az, aw, 0.012, ad, 0x3d4652)
  b.box(xMin + s * 0.16, 0.024, zMin + s * 0.7, s * 0.24, 0.008, s * 0.36, 0x7e8897)

  // Elevated concourse plinth & glass curtain-wall atrium.
  b.box(sx, 0.036, sz, sw + 0.06, 0.032, sd + 0.06, 0xcfd6de)
  b.add("glass", sx, 0.05 + sh * 0.5, sz, sw * 0.9, sh, sd * 0.76, 0x1c5aa3)
  let ribs = is3 ? 6 : 4
  for i in 0..<ribs {
    let rx = sx - sw * 0.42 + (Float(i) / Float(ribs - 1)) * sw * 0.84
    b.box(rx, 0.05 + sh * 0.5, sz, 0.036, sh + 0.02, sd * 0.84, 0xe8eff4)
  }

  // Overhanging cyan-teal roof deck + vaulted glass skylight dome.
  let roofY = 0.05 + sh + 0.03
  b.box(sx, roofY, sz, sw + 0.08, 0.05, sd + 0.12, 0x3bc2cf)
  b.box(sx, roofY + 0.03, sz, sw + 0.02, 0.022, sd + 0.04, 0xdde5ec)
  b.add("dome", sx, roofY + 0.135, sz, sw * 0.6, 0.19, sd * 0.56, 0x8ee6f0)
  b.add("light", sx, roofY - 0.004, sz + sd * 0.5 + 0.062, sw * 0.74, 0.032, 0.016, 0xc7f8ff)

  // Canted south entrance canopy & lit entry doors.
  let entZ = sz + sd * 0.5 + 0.07
  b.add("wedge", sx - sw * 0.14, 0.24, entZ, sw * 0.44, 0.065, 0.16, 0xe4ecf2)
  b.add("light", sx - sw * 0.14, 0.14, sz + sd * 0.39, sw * 0.34, 0.14, 0.02, 0xdbf8ff)

  // Commuter Rail Spur & Platform along East edge.
  let railX = xMax - 0.19
  b.box(railX, 0.028, cz, 0.24, 0.014, s - 0.14, 0x626b76)
  for dx: Float in [-0.055, 0.055] {
    b.box(railX + dx, 0.04, cz, 0.016, 0.014, s - 0.18, 0x9aa4b0)
  }
  let carCount = is3 ? 3 : 2
  for c in 0..<carCount {
    let czPos = zMin + 0.42 + Float(c) * 0.66
    if czPos + 0.28 > zMax - 0.06 { break }
    b.box(railX, 0.095, czPos, 0.14, 0.095, 0.54, 0xeef3f6)
    b.box(railX, 0.095, czPos, 0.146, 0.026, 0.52, 0x2299b8)
    if lod == 0 {
      b.add("light", railX - 0.072, 0.105, czPos, 0.01, 0.032, 0.42, 0xdbf8ff)
    }
  }

  // Covered Transit Bus Bays connected to concourse via covered spine.
  let spineZ = az - ad * 0.5 + 0.06
  b.add("paving", ax, 0.038, spineZ, aw, 0.024, 0.14, 0xd7dde3)
  b.box(ax, 0.2, spineZ, aw * 0.94, 0.024, 0.15, 0x3ec4d0)

  let numBays = is3 ? 4 : 3
  for i in 0..<numBays {
    let bx = ax - aw * 0.36 + (Float(i) / Float(numBays - 1)) * aw * 0.72
    let islandW: Float = 0.13
    let islandD = ad * 0.74
    b.add("paving", bx, 0.038, az + 0.03, islandW, 0.024, islandD, 0xd7dde3)
    b.add(
      "wedge",
      bx,
      0.21,
      az + 0.03,
      islandW + 0.06,
      0.045,
      islandD + 0.04,
      0x3bc2cf,
      Float.pi * 0.5
    )
    if lod == 0 {
      b.box(bx + islandW * 0.46, 0.052, az + 0.03, 0.014, 0.006, islandD - 0.02, 0xf0b838)
      b.add("light", bx, 0.184, az + 0.03, 0.04, 0.012, islandD * 0.76, 0xcff8ff)
      for dz: Float in [-islandD * 0.32, islandD * 0.32] {
        b.rod(
          Vec3(bx, 0.05, az + 0.03 + dz),
          Vec3(bx - 0.04, 0.19, az + 0.03 + dz),
          0.016,
          0xe8eff4
        )
        b.rod(
          Vec3(bx, 0.05, az + 0.03 + dz),
          Vec3(bx + 0.04, 0.19, az + 0.03 + dz),
          0.016,
          0xe8eff4
        )
      }
    }
    if i < numBays - 1 {
      let busX = bx + aw * (0.72 / Float(numBays - 1)) * 0.5
      let busZ = az + 0.04 + (i % 2 != 0 ? Float(-0.05) : Float(0.06))
      let busCol: UInt32 = i % 2 == 0 ? 0x27a3b4 : 0xe56838
      b.box(busX, 0.072, busZ, 0.092, 0.076, 0.25, busCol)
      b.box(busX, 0.114, busZ, 0.076, 0.014, 0.19, kWhite)
      if lod == 0 {
        b.box(busX, 0.082, busZ + 0.126, 0.078, 0.032, 0.01, 0x22303c)
        b.add("lamp", busX - 0.028, 0.054, busZ + 0.128, 0.014, 0.014, 0.014, 0xfff2b2)
        b.add("lamp", busX + 0.028, 0.054, busZ + 0.128, 0.014, 0.014, 0.014, 0xfff2b2)
      }
    }
  }

  // South-West Civic Forecourt Plaza: Clock Pylon, Benches & Planters.
  let fx = xMin + s * 0.16
  let fz = zMin + s * 0.72
  b.box(fx, 0.22, fz - 0.08, 0.065, 0.4, 0.065, 0x344250)
  b.add("light", fx, 0.36, fz - 0.08, 0.09, 0.06, 0.09, 0x8ef5ff)
  b.add("lamp", fx, 0.435, fz - 0.08, 0.03, 0.03, 0.03, 0xc9faff)

  if lod == 0 {
    bench(b, fx - 0.1, fz + 0.12, true)
    bench(b, fx + 0.1, fz + 0.12, true)
    lampPost(b, fx - 0.14, fz - 0.16, 0.18, 0xb8f6ff)
    lampPost(b, fx + 0.14, zMax - 0.12, 0.18, 0xb8f6ff)
    b.box(xMin + 0.22, 0.042, zMin + s * 0.48, 0.2, 0.04, 0.2, 0xd4dbe2)
  }
  plantTree(b, tree, xMin + 0.22, zMin + s * 0.48, 0.38, 0.48, lod, xMin, xMax, zMin, zMax)
  plantTree(b, tree, xMin + 0.24, zMax - 0.24, 0.42, 0.75, lod, xMin, xMax, zMin, zMax)
  if is3 {
    plantTree(b, tree, xMin + 0.68, zMax - 0.26, 0.42, 0.31, lod, xMin, xMax, zMin, zMax)
  }
}

// MARK: Park Campus

/// Builds a formal botanical park campus with tiered fountain, pond, footbridge, pavilion, and paths.
private func parkCampus(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ size: Int,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let s = Float(size)
  let xMin = x - 0.5
  let xMax = x + s - 0.5
  let zMin = z - 0.5
  let zMax = z + s - 0.5
  let cx = x + (s - 1.0) * 0.5
  let cz = z + (s - 1.0) * 0.5
  let is3 = size >= 3
  let seed = cityHashF(Int(x), Int(z), 31)

  // Manicured emerald lawn base.
  b.add("lawn", cx, 0.01, cz, s - 0.025, 0.02, s - 0.025, 0x76c54a)

  // Grand cross-axial sandstone promenades & circular central plaza.
  let pathW: Float = is3 ? 0.22 : 0.17
  let plazaD = s * 0.4
  b.add("paving", cx, 0.024, cz, pathW, 0.012, s - 0.04, 0xf2dfc0)
  b.add("paving", cx, 0.025, cz, s - 0.04, 0.012, pathW, 0xf2dfc0)
  b.add("cylinder", cx, 0.026, cz, plazaD, 0.014, plazaD, 0xf5e5ca)

  // Grand Central Tiered Fountain.
  let basinD = s * 0.26
  b.add("cylinder", cx, 0.06, cz, basinD, 0.065, basinD, kWhite)
  b.add("cylinder", cx, 0.095, cz, basinD - 0.06, 0.016, basinD - 0.06, 0x38c7e8)
  b.add("cylinder", cx, 0.145, cz, 0.09, 0.11, 0.09, kWhite)
  b.add("cylinder", cx, 0.195, cz, basinD * 0.42, 0.024, basinD * 0.42, kWhite)

  if lod == 2 {
    let px = cx + s * 0.24
    let pz = cz + s * 0.24
    b.box(px, 0.028, pz, s * 0.28, 0.02, s * 0.22, 0x2caad0)
    let gx = cx - s * 0.24
    let gz = cz - s * 0.24
    b.add("cylinder", gx, 0.04, gz, s * 0.2, 0.04, s * 0.2, kCream)
    b.add("dome", gx, 0.22, gz, s * 0.2, 0.14, s * 0.2, 0x3c9c89)
    for sx: Float in [-1, 1] {
      for sz: Float in [-1, 1] {
        let tr = ((sx + sz + 5.0) * 0.17 + seed).truncatingRemainder(dividingBy: 1.0)
        plantTree(
          b,
          tree,
          cx + sx * (s * 0.37),
          cz + sz * (s * 0.37),
          0.54,
          tr,
          2,
          xMin,
          xMax,
          zMin,
          zMax
        )
      }
    }
    return
  }

  // Inset perimeter promenade loop.
  let inset = s * 0.39
  let loopLen = inset * 2.0 + 0.11
  b.add("paving", cx, 0.023, cz - inset, loopLen, 0.01, 0.11, 0xedd8b7)
  b.add("paving", cx, 0.023, cz + inset, loopLen, 0.01, 0.11, 0xedd8b7)
  b.add("paving", cx - inset, 0.023, cz, 0.11, 0.01, loopLen, 0xedd8b7)
  b.add("paving", cx + inset, 0.023, cz, 0.11, 0.01, loopLen, 0xedd8b7)

  // Central fountain upper plume & plaza benches.
  b.add("cylinder", cx, 0.25, cz, 0.048, 0.11, 0.048, kWhite)
  b.add("lamp", cx, 0.32, cz, 0.065, 0.065, 0.065, 0xb5f8ff)
  if lod == 0 {
    for a: Float in [0.78, 2.35, 3.92, 5.49] {
      let rB = plazaD * 0.44
      bench(b, cx + cos(a) * rB, cz + sin(a) * rB, abs(sin(a)) > 0.7)
      let rF = basinD * 0.62
      b.add(
        "shrub",
        cx + cos(a) * rF,
        0.05,
        cz + sin(a) * rF,
        0.08,
        0.055,
        0.08,
        kBlooms[Int(floor(a)) % 4]
      )
    }
  }

  // Ornamental Reflecting Pond & Arched Cedar Footbridge (South-East Quadrant).
  let px = cx + s * 0.23
  let pz = cz + s * 0.23
  let pondW = s * 0.28
  let pondD = s * 0.22
  b.add("paving", px, 0.026, pz, pondW + 0.06, 0.016, pondD + 0.06, 0xe8dcc4)
  b.box(px, 0.032, pz, pondW, 0.014, pondD, 0x2caad0)
  b.add("wood", px, 0.06, pz, 0.11, 0.024, pondD + 0.08, 0xb67642)
  b.add("wood", px, 0.072, pz, 0.11, 0.018, pondD * 0.48, 0xc78752)
  if lod == 0 {
    for dx: Float in [-0.048, 0.048] {
      b.rod(Vec3(px + dx, 0.088, pz - pondD * 0.48), Vec3(px + dx, 0.104, pz), 0.012, 0x8d572e)
      b.rod(Vec3(px + dx, 0.104, pz), Vec3(px + dx, 0.088, pz + pondD * 0.48), 0.012, 0x8d572e)
    }
    b.add("shrub", px - pondW * 0.34, 0.045, pz + pondD * 0.28, 0.08, 0.04, 0.08, 0x4eb456)
    b.add("shrub", px + pondW * 0.32, 0.048, pz - pondD * 0.26, 0.075, 0.045, 0.075, 0xf595b4)
    lampPost(b, px - pondW * 0.56, pz + pondD * 0.52, 0.15)
  }

  // Classical Garden Pavilion / Rotunda (North-West Quadrant).
  let gx = cx - s * 0.23
  let gz = cz - s * 0.23
  let gDiam: Float = is3 ? 0.38 : 0.3
  b.add("cylinder", gx, 0.036, gz, gDiam, 0.034, gDiam, kCream)
  let cols = is3 ? 8 : 6
  for i in 0..<cols {
    let a = (Float(i) / Float(cols)) * Float.pi * 2.0
    let cr = gDiam * 0.38
    b.add(
      "cylinder",
      gx + cos(a) * cr,
      0.13,
      gz + sin(a) * cr,
      0.022,
      0.16,
      0.022,
      kWhite
    )
  }
  b.add("cylinder", gx, 0.215, gz, gDiam * 0.94, 0.026, gDiam * 0.94, kWhite)
  b.add("dome", gx, 0.295, gz, gDiam * 0.9, 0.14, gDiam * 0.9, 0x3c9c89)
  b.add("lamp", gx, 0.375, gz, 0.034, 0.034, 0.034, 0xffe599)
  if lod == 0 {
    b.add("lamp", gx, 0.17, gz, 0.04, 0.04, 0.04, 0xffe599)
  }

  // Formal Parterre Flower Gardens (North-East & South-West Quadrants).
  let parterres: [(Float, Float, Int, Int)] = [
    (cx + s * 0.23, cz - s * 0.23, 0, 1),
    (cx - s * 0.23, cz + s * 0.23, 2, 3),
  ]
  for (qx, qz, cA, cB) in parterres {
    let pSpan = s * 0.24
    b.box(qx, 0.04, qz - pSpan * 0.45, pSpan, 0.048, 0.035, 0x348244)
    b.box(qx, 0.04, qz + pSpan * 0.45, pSpan, 0.048, 0.035, 0x348244)
    b.box(qx - pSpan * 0.45, 0.04, qz, 0.035, 0.048, pSpan, 0x348244)
    b.box(qx + pSpan * 0.45, 0.04, qz, 0.035, 0.048, pSpan, 0x348244)
    for sx: Float in [-1, 1] {
      for sz: Float in [-1, 1] {
        b.add(
          "shrub",
          qx + sx * pSpan * 0.2,
          0.046,
          qz + sz * pSpan * 0.2,
          0.095,
          0.055,
          0.095,
          sx * sz > 0 ? kBlooms[cA] : kBlooms[cB]
        )
      }
    }
    b.add("cylinder", qx, 0.06, qz, 0.08, 0.08, 0.08, kWhite)
    if lod == 0 {
      b.add("cone", qx, 0.125, qz, 0.055, 0.065, 0.055, 0xd8a848)
    }
  }

  // Promenade lamp posts & outer corner specimen groves.
  if lod == 0 {
    for sgn: Float in [-1, 1] {
      lampPost(b, cx + sgn * (pathW * 0.65), cz - s * 0.34, 0.16)
      lampPost(b, cx + sgn * (pathW * 0.65), cz + s * 0.34, 0.16)
    }
  }

  let groveOffsets: [(Float, Float, Float, Float)] =
    is3
    ? [
      (-0.41, -0.41, 0.62, 0.48),
      (-0.41, -0.17, 0.5, 0.21),
      (0.41, -0.41, 0.58, 0.72),
      (0.41, -0.17, 0.46, 0.58),
      (-0.41, 0.41, 0.6, 0.81),
      (-0.17, 0.41, 0.48, 0.15),
      (0.41, 0.41, 0.56, 0.63),
      (0.17, 0.41, 0.46, 0.39),
    ]
    : [
      (-0.4, -0.4, 0.48, 0.48),
      (0.4, -0.4, 0.46, 0.72),
      (-0.4, 0.4, 0.48, 0.25),
      (0.4, 0.4, 0.44, 0.63),
    ]
  for (ux, uz, sc, r) in groveOffsets {
    let tr = (r + seed * 0.3).truncatingRemainder(dividingBy: 1.0)
    plantTree(
      b,
      tree,
      cx + ux * s,
      cz + uz * s,
      sc,
      tr,
      lod,
      xMin,
      xMax,
      zMin,
      zMax
    )
  }
}

// MARK: Coal Power Plant Campus

/// Builds a coal power plant campus around `PowerPlants.powerPlant` with cooling bank,
/// stockpile yard, rail spur, and substation.
private func coalPlantCampus(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ size: Int,
  _ lod: Int
) {
  let s = Float(size)
  let xMin = x - 0.5
  let xMax = x + s - 0.5
  let zMin = z - 0.5
  let zMax = z + s - 0.5
  let cx = x + (s - 1.0) * 0.5
  let cz = z + (s - 1.0) * 0.5
  let is3 = size >= 3

  // Industrial concrete campus yard (top 0.020, cleanly below powerPlant pad 0.030).
  b.add("paving", cx, 0.01, cz, s - 0.025, 0.02, s - 0.025, 0x525961)

  // Core Coal Powerhouse placed in North-West pad.
  let px = xMin + 0.52
  let pz = zMin + 0.52
  PowerPlants.powerPlant(b, px, pz, 21, lod)

  // East: Mechanical-Draft Cooling Tower Bank & Condenser Basin.
  let coolX = xMax - (is3 ? Float(0.68) : Float(0.48))
  let coolZ = zMin + (is3 ? Float(0.58) : Float(0.48))
  let coolW: Float = is3 ? 1.06 : 0.76
  let coolD: Float = is3 ? 0.76 : 0.7

  // South-East: Large Bulk Coal Stockpile Yard & Crusher House.
  let yardX = xMax - (is3 ? Float(0.88) : Float(0.48))
  let yardZ = zMax - (is3 ? Float(0.66) : Float(0.48))
  let yardW: Float = is3 ? 1.48 : 0.78
  let yardD: Float = is3 ? 1.04 : 0.78

  // South-West: Step-Up Substation & Operations Building.
  let subX = xMin + (is3 ? Float(0.56) : Float(0.48))
  let subZ = zMax - (is3 ? Float(0.58) : Float(0.46))

  if lod == 2 {
    b.add("siding", coolX, 0.16, coolZ - coolD * 0.14, coolW * 0.86, 0.28, coolD * 0.42, 0x4b5661)
    b.box(coolX, 0.032, coolZ + coolD * 0.22, coolW * 0.82, 0.02, coolD * 0.3, 0x2b8996)
    b.add("asphalt", yardX, 0.026, yardZ, yardW, 0.012, yardD, 0x282e35)
    b.add(
      "cone",
      yardX - yardW * 0.18,
      0.16,
      yardZ + 0.06,
      yardW * 0.44,
      0.28,
      yardD * 0.56,
      0x1b2027
    )
    b.add(
      "cone",
      yardX + yardW * 0.2,
      0.13,
      yardZ - 0.06,
      yardW * 0.36,
      0.22,
      yardD * 0.46,
      0x232a32
    )
    b.add("cylinder", coolX - coolW * 0.28, 0.22, cz + 0.12, 0.24, 0.4, 0.24, 0xd4dbe0)
    b.add("house", subX, 0.12, subZ + 0.14, 0.44, 0.2, 0.28, 0x5c342e)
    return
  }

  // Cooling Tower Bank & Basin.
  b.box(coolX, 0.03, coolZ + coolD * 0.2, coolW * 0.9, 0.022, coolD * 0.38, 0x87919a)
  b.box(coolX, 0.04, coolZ + coolD * 0.2, coolW * 0.82, 0.012, coolD * 0.28, 0x2b8996)
  let bankW = coolW * 0.88
  let bankD = coolD * 0.42
  let bankZ = coolZ - coolD * 0.16
  b.add("siding", coolX, 0.16, bankZ, bankW, 0.26, bankD, 0x4b5661)
  b.box(coolX, 0.295, bankZ, bankW + 0.03, 0.02, bankD + 0.03, 0x353e47)
  let fanCells = is3 ? 4 : 3
  for i in 0..<fanCells {
    let fx = coolX - bankW * 0.36 + (Float(i) / Float(fanCells - 1)) * bankW * 0.72
    b.add("cylinder", fx, 0.33, bankZ, 0.14, 0.055, 0.14, 0x2f3842)
    if lod == 0 {
      b.add("light", fx, 0.355, bankZ, 0.08, 0.01, 0.08, 0x6ce8dc)
    }
  }
  b.rod(Vec3(coolX - bankW * 0.46, 0.16, bankZ), Vec3(px + 0.12, 0.16, pz + 0.08), 0.04, 0x7e8a96)

  // Flue-Gas Scrubber / Ash Silos.
  let siloX = is3 ? coolX - 0.16 : xMax - 0.24
  let siloZ = is3 ? cz - 0.02 : cz + 0.06
  let siloOffsets: [Float] = is3 ? [-0.18, 0.14] : [0]
  for dx in siloOffsets {
    b.add("cylinder", siloX + dx, 0.22, siloZ, 0.22, 0.4, 0.22, 0xd4dbe0)
    b.add("dome", siloX + dx, 0.45, siloZ, 0.22, 0.075, 0.22, 0x89949e)
    b.add("cylinder", siloX + dx, 0.35, siloZ, 0.23, 0.032, 0.23, 0xe84b27)
  }
  b.rod(Vec3(siloX, 0.34, siloZ), Vec3(px + 0.27, 0.34, pz - 0.01), 0.034, 0x9aa4ae)

  // Bulk Coal Stockpile Yard, Retaining Walls & Conveyor Bridge.
  b.add("asphalt", yardX, 0.026, yardZ, yardW, 0.012, yardD, 0x282e35)
  b.box(yardX, 0.056, yardZ + yardD * 0.48, yardW, 0.06, 0.03, 0x767f88)
  b.box(yardX + yardW * 0.48, 0.056, yardZ, 0.03, 0.06, yardD, 0x767f88)

  let hM1: Float = is3 ? 0.32 : 0.22
  let hM2: Float = is3 ? 0.26 : 0.18
  b.add(
    "cone",
    yardX - yardW * 0.14,
    hM1 * 0.46 + 0.03,
    yardZ + 0.06,
    yardW * 0.46,
    hM1,
    yardD * 0.56,
    0x1a2026
  )
  b.add(
    "cone",
    yardX + yardW * 0.2,
    hM2 * 0.46 + 0.03,
    yardZ - 0.06,
    yardW * 0.36,
    hM2,
    yardD * 0.48,
    0x232a32
  )
  if lod == 0 {
    b.add(
      "shrub",
      yardX - yardW * 0.24,
      0.12,
      yardZ + 0.14,
      yardW * 0.24,
      0.14,
      yardD * 0.28,
      0x14191e,
      0.5
    )
    b.add(
      "shrub",
      yardX + yardW * 0.1,
      0.11,
      yardZ + 0.16,
      yardW * 0.22,
      0.12,
      yardD * 0.26,
      0x272e36,
      1.1
    )
  }

  // Crusher / Transfer House + Inclined Coal Conveyor Bridge to powerPlant boiler.
  let crushX = yardX - yardW * 0.32
  let crushZ = yardZ - yardD * 0.28
  b.add("siding", crushX, 0.13, crushZ, 0.24, 0.2, 0.24, 0x45505c)
  b.rod(Vec3(crushX, 0.18, crushZ), Vec3(px - 0.08, 0.38, pz - 0.18), 0.065, 0x5d6874)
  if lod == 0 {
    let midX = (crushX + px - 0.08) * 0.5
    let midZ = (crushZ + pz - 0.18) * 0.5
    b.box(midX, 0.14, midZ, 0.04, 0.26, 0.04, 0x7c8691)
    b.add("lamp", crushX, 0.25, crushZ, 0.03, 0.03, 0.03, 0xffaa38)
  }

  // Coal Rail-Unloading Spur along South edge on 3x3.
  if is3 {
    let railZ = zMax - 0.13
    let railX0 = xMin + 1.25
    let railX1 = xMax - 0.15
    let rLen = railX1 - railX0
    let rMid = (railX0 + railX1) * 0.5
    b.box(rMid, 0.028, railZ, rLen, 0.012, 0.14, 0x424a54)
    for c in 0..<3 {
      let cxCar = railX0 + 0.26 + Float(c) * 0.42
      b.box(cxCar, 0.072, railZ, 0.34, 0.068, 0.1, 0x363e47)
      b.add("shrub", cxCar, 0.108, railZ, 0.28, 0.04, 0.08, 0x161b21)
    }
  }

  // South-West Step-Up Substation & Control House.
  b.add(
    "paving",
    subX,
    0.026,
    subZ - 0.12,
    is3 ? 0.84 : 0.66,
    0.012,
    is3 ? 0.46 : 0.36,
    0x6f757c
  )
  let numTx = is3 ? 3 : 2
  for i in 0..<numTx {
    let tx = subX - Float(numTx - 1) * 0.11 + Float(i) * 0.22
    let tz = subZ - 0.12
    b.box(tx, 0.088, tz, 0.13, 0.11, 0.11, 0x4a5562)
    if lod == 0 {
      b.add("cylinder", tx - 0.03, 0.165, tz, 0.018, 0.05, 0.018, 0xedf4f5)
      b.add("cylinder", tx + 0.03, 0.165, tz, 0.018, 0.05, 0.018, 0xedf4f5)
    }
  }
  let gx = subX
  let gz = subZ - 0.26
  b.box(gx - 0.22, 0.18, gz, 0.025, 0.32, 0.025, 0x9aa4ae)
  b.box(gx + 0.22, 0.18, gz, 0.025, 0.32, 0.025, 0x9aa4ae)
  b.box(gx, 0.32, gz, 0.52, 0.024, 0.024, 0x9aa4ae)

  let ox = subX
  let oz = zMax - 0.18
  b.add("house", ox, 0.105, oz, is3 ? 0.56 : 0.44, 0.17, 0.22, 0x5c342e)
  b.box(ox, 0.195, oz, is3 ? 0.59 : 0.47, 0.02, 0.25, 0x353c45)
  if lod == 0 {
    b.add("light", ox, 0.12, oz + 0.114, 0.3, 0.045, 0.012, 0x43f2e6)
    lampPost(b, xMin + 0.18, zMax - 0.14, 0.16, 0xffc864)
    lampPost(b, xMax - 0.18, zMax - 0.14, 0.16, 0xffc864)
  }
}

// MARK: Nuclear Power Plant Campus

/// Builds a companion hyperboloid cooling tower matching the `PowerPlants` aesthetic.
private func companionCoolingTower(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ topY: Float,
  _ neckR: Float,
  _ lod: Int
) {
  let basinD = neckR * 3.1
  b.add("cylinder", x, 0.042, z, basinD, 0.045, basinD, 0x899aa2)
  b.add(
    lod == 0 ? "light" : "cylinder",
    x,
    0.056,
    z,
    basinD - 0.07,
    0.022,
    basinD - 0.07,
    0x27d6c0
  )

  let yStart: Float = 0.135
  let tNeck: Float = 0.64
  let k: Float = 3.2
  let diamAt: (Float) -> Float = { t in
    let dt = t - tNeck
    return 2.0 * neckR * sqrt(1.0 + k * dt * dt)
  }

  if lod < 2 {
    let pairs = lod == 0 ? 12 : 6
    let rFoot = basinD * 0.47
    let rCollar = diamAt(0) * 0.48
    let fPairs = Float(pairs)
    for i in 0..<pairs {
      let fi = Float(i)
      let a0 = (fi / fPairs) * Float.pi * 2.0
      let a1 = ((fi + 0.5) / fPairs) * Float.pi * 2.0
      let a2 = ((fi + 1.0) / fPairs) * Float.pi * 2.0
      let pTop = Vec3(x + cos(a1) * rCollar, yStart + 0.005, z + sin(a1) * rCollar)
      b.rod(Vec3(x + cos(a0) * rFoot, 0.052, z + sin(a0) * rFoot), pTop, 0.016, 0xd4dfe3)
      b.rod(Vec3(x + cos(a2) * rFoot, 0.052, z + sin(a2) * rFoot), pTop, 0.016, 0xd4dfe3)
    }
  }

  let rings = lod == 0 ? 14 : (lod == 1 ? 8 : 4)
  let fRings = Float(rings)
  let stepH = (topY - yStart) / fRings
  for i in 0..<rings {
    let t = (Float(i) + 0.5) / fRings
    let d = diamAt(t)
    let y = yStart + (Float(i) + 0.5) * stepH
    let col: UInt32 =
      (i == 0 || i == rings - 1) ? 0xeef3f4 : (i % 2 == 0 ? 0xe5eced : 0xdbe3e6)
    b.add("cylinder", x, y, z, d, stepH * 1.09, d, col)
  }
  b.add(
    "cylinder",
    x,
    yStart + 0.045,
    z,
    diamAt(0.04) + 0.015,
    0.032,
    diamAt(0.04) + 0.015,
    0x20a89c
  )
  b.add(
    "cylinder",
    x,
    topY - 0.055,
    z,
    diamAt(0.95) + 0.015,
    0.045,
    diamAt(0.95) + 0.015,
    0x25bfa9
  )
  if lod == 0 {
    let dTop = diamAt(1.0)
    b.add("light", x, topY - 0.022, z, dTop * 0.72, 0.016, dTop * 0.72, 0x4ee8d8)
    b.add("lamp", x + dTop * 0.48, topY + 0.02, z, 0.028, 0.028, 0.028, 0x3ef0d8)
    b.add("lamp", x - dTop * 0.48, topY + 0.02, z, 0.028, 0.028, 0.028, 0x3ef0d8)
  }
}

/// Builds a nuclear power plant campus around `PowerPlants.powerPlant` with dual cooling towers,
/// reservoir, switchyard, and helipad.
private func nuclearPlantCampus(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ size: Int,
  _ lod: Int,
  _ tree: TreeFn?
) {
  let s = Float(size)
  let xMin = x - 0.5
  let xMax = x + s - 0.5
  let zMin = z - 0.5
  let zMax = z + s - 0.5
  let cx = x + (s - 1.0) * 0.5
  let cz = z + (s - 1.0) * 0.5
  let is3 = size >= 3

  // Landscaped security buffer lawn + crisp concrete inner campus apron (top 0.024 < 0.030).
  b.add("lawn", cx, 0.009, cz, s - 0.025, 0.018, s - 0.025, 0x68b673)
  b.add("paving", cx, 0.017, cz, s - 0.22, 0.014, s - 0.22, 0xc2ccd0)

  // Core Nuclear Powerhouse Pad.
  let px = is3 ? xMin + 1.12 : xMin + 0.54
  let pz = is3 ? zMin + 0.58 : zMin + 0.54
  PowerPlants.powerPlant(b, px, pz, 22, lod)

  // Companion Giant Hyperboloid Cooling Tower (East).
  let ctX = xMax - (is3 ? Float(0.56) : Float(0.48))
  let ctZ = zMin + (is3 ? Float(0.62) : Float(0.48))
  companionCoolingTower(b, ctX, ctZ, is3 ? 1.42 : 1.26, is3 ? 0.165 : 0.145, lod)

  // Cooling Water Retention Reservoir (South-East).
  let resX = xMax - (is3 ? Float(0.68) : Float(0.48))
  let resZ = zMax - (is3 ? Float(0.62) : Float(0.46))
  let resW: Float = is3 ? 0.96 : 0.68
  let resD: Float = is3 ? 0.72 : 0.56

  // South-West EHV Switchyard + Operations Center + Helipad.
  let swX = xMin + (is3 ? Float(0.54) : Float(0.48))
  let swZ = zMax - (is3 ? Float(0.56) : Float(0.46))

  if lod == 2 {
    b.add("paving", resX, 0.032, resZ, resW, 0.02, resD, 0xd6e0e3)
    b.box(resX, 0.044, resZ, resW - 0.08, 0.012, resD - 0.08, 0x22baa8)
    if is3 {
      b.add("siding", xMin + 0.4, 0.17, zMin + 0.62, 0.44, 0.28, 0.62, 0xdbe3e7)
    }
    b.add(
      "glass",
      swX + (is3 ? Float(0.65) : Float(0.04)),
      0.12,
      zMax - 0.34,
      0.42,
      0.18,
      0.24,
      0x1e6f7c
    )
    plantTree(b, tree, xMin + 0.22, zMax - 0.22, 0.42, 0.55, 2, xMin, xMax, zMin, zMax)
    plantTree(b, tree, xMax - 0.22, zMax - 0.22, 0.42, 0.72, 2, xMin, xMax, zMin, zMax)
    return
  }

  // Cooling Water Reservoir + elevated coolant pipe bridge.
  b.add("paving", resX, 0.032, resZ, resW, 0.022, resD, 0xd6e0e3)
  b.box(resX, 0.045, resZ, resW - 0.08, 0.012, resD - 0.08, 0x22baa8)
  b.rod(Vec3(ctX, 0.14, ctZ + 0.22), Vec3(resX, 0.14, resZ - resD * 0.36), 0.04, 0x23b5a6)
  if lod == 0 {
    for dx: Float in [-resW * 0.22, 0, resW * 0.22] {
      b.add("lamp", resX + dx, 0.064, resZ, 0.028, 0.028, 0.028, 0x9cf7ee)
    }
  }

  // Auxiliary Reactor / Fuel-Handling Annex on 3x3.
  if is3 {
    let auxX = xMin + 0.39
    let auxZ = zMin + 0.64
    b.add("siding", auxX, 0.18, auxZ, 0.44, 0.3, 0.66, 0xdbe3e7)
    b.box(auxX, 0.34, auxZ, 0.47, 0.026, 0.69, 0x21a89c)
    b.add("glass", auxX, 0.18, auxZ + 0.332, 0.28, 0.14, 0.014, 0x1e6f7c)
    b.rod(Vec3(auxX + 0.2, 0.22, auxZ), Vec3(px - 0.24, 0.22, pz), 0.045, 0x9cb0ba)
  }

  // EHV Switchyard with transformers & steel portal gantries.
  let syX = swX
  let syZ = swZ - (is3 ? Float(0.16) : Float(0.1))
  b.add("paving", syX, 0.028, syZ, is3 ? 0.78 : 0.64, 0.014, is3 ? 0.44 : 0.34, 0xa8b5bc)
  let txCount = is3 ? 3 : 2
  for i in 0..<txCount {
    let tx = syX - Float(txCount - 1) * 0.11 + Float(i) * 0.22
    b.box(tx, 0.09, syZ, 0.12, 0.11, 0.1, 0x5b6e7a)
    b.box(tx, 0.15, syZ, 0.1, 0.014, 0.08, 0x24b5a6)
    if lod == 0 {
      b.add("cylinder", tx - 0.026, 0.178, syZ, 0.016, 0.046, 0.016, 0xedf4f5)
      b.add("cylinder", tx + 0.026, 0.178, syZ, 0.016, 0.046, 0.016, 0xedf4f5)
    }
  }
  b.box(syX - 0.2, 0.18, syZ + 0.14, 0.024, 0.32, 0.024, 0xb8c7ce)
  b.box(syX + 0.2, 0.18, syZ + 0.14, 0.024, 0.32, 0.024, 0xb8c7ce)
  b.box(syX, 0.32, syZ + 0.14, 0.48, 0.024, 0.024, 0xb8c7ce)

  // Operations / Visitor Center & Emergency Helipad.
  let visX = is3 ? cx : swX + 0.08
  let visZ = zMax - 0.22
  b.add("glass", visX, 0.115, visZ, is3 ? 0.52 : 0.42, 0.17, 0.2, 0x1e6f7c)
  b.box(visX, 0.21, visZ, is3 ? 0.58 : 0.46, 0.026, 0.25, 0xedf4f5)
  b.box(visX, 0.225, visZ, is3 ? 0.56 : 0.44, 0.012, 0.23, 0x21a89c)
  if lod == 0 {
    b.add("light", visX, 0.19, visZ + 0.102, 0.34, 0.018, 0.012, 0x3ef0d8)
  }

  if is3 {
    let hx = cx + 0.48
    let hz = zMax - 0.34
    b.add("cylinder", hx, 0.03, hz, 0.36, 0.016, 0.36, 0x596670)
    b.add("cylinder", hx, 0.039, hz, 0.3, 0.006, 0.3, 0xedf4f5)
    b.add("cylinder", hx, 0.041, hz, 0.25, 0.006, 0.25, 0x596670)
    if lod == 0 {
      b.box(hx - 0.045, 0.045, hz, 0.02, 0.005, 0.13, 0x24b5a6)
      b.box(hx + 0.045, 0.045, hz, 0.02, 0.005, 0.13, 0x24b5a6)
      b.box(hx, 0.045, hz, 0.09, 0.005, 0.02, 0x24b5a6)
      for a: Float in [0, 1.57, 3.14, 4.71] {
        b.add(
          "lamp",
          hx + cos(a) * 0.17,
          0.046,
          hz + sin(a) * 0.17,
          0.02,
          0.02,
          0.02,
          0x3ef0d8
        )
      }
    }
  }

  // Green buffer trees on outer corners.
  let treeCoords: [(Float, Float, Float, Float)] =
    is3
    ? [
      (xMin + 0.2, zMin + 0.2, 0.38, 0.45),
      (xMin + 0.22, zMax - 0.2, 0.4, 0.62),
      (xMax - 0.2, zMax - 0.2, 0.38, 0.78),
      (xMax - 0.2, zMin + 0.2, 0.36, 0.22),
    ]
    : [
      (xMin + 0.22, zMax - 0.2, 0.34, 0.55),
      (xMax - 0.22, zMax - 0.2, 0.34, 0.72),
    ]
  for (txp, tzp, sc, r) in treeCoords {
    plantTree(b, tree, txp, tzp, sc, r, lod, xMin, xMax, zMin, zMax)
  }
}

// MARK: CampusBuildings Namespace

enum CampusBuildings {
  /// Builds a unified 2x2 or 3x3 civic, transit, park, or power-plant campus.
  static func campus(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ size: Int,
    _ kind: Int,
    _ lod: Int = 0,
    _ tree: TreeFn? = nil
  ) {
    if kind == 8 {
      schoolCampus(b, x, z, size, lod, tree)
    } else if kind == 9 {
      transitCampus(b, x, z, size, lod, tree)
    } else if kind == 5 {
      parkCampus(b, x, z, size, lod, tree)
    } else if kind == 21 {
      coalPlantCampus(b, x, z, size, lod)
    } else if kind == 22 {
      nuclearPlantCampus(b, x, z, size, lod, tree)
    }
  }
}
