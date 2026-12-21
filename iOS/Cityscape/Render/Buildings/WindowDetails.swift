import Foundation
import simd

// MARK: Window Recipe Protocol

protocol WindowRecipeBuilder: RecipeBuilder {
  var data: [String: RecipeData] { get }
}

extension Recipe: WindowRecipeBuilder {}

// MARK: Private Types and Constants

private struct FacadeVolume {
  var isGlass: Bool
  var cx: Float
  var cy: Float
  var cz: Float
  var sx: Float
  var sy: Float
  var sz: Float
  var ux0: Float
  var ux1: Float
  var uz0: Float
  var uz1: Float
  var angle: Float
  var bottomY: Float
  var lum: Float
  var rows: Int
  var colsZ: Int
  var colsX: Int
  var rowH: Float
  var edgeX: Float
  var edgeY: Float
  var h0: Float
  var h1: Float
  var sillCol: UInt32
  var mullionCol: UInt32
  var finCol: UInt32
  var canopyCol: UInt32
}

private struct DetailBudget {
  var left: Int
}

private struct WallMetrics {
  var span: Float
  var cols: Int
  var cellW: Float
  var paneW: Float
}

private enum RowDetailKind {
  case sill
  case topReveal
  case mullion
  case sideReveals
}

private let kBlackReveal: UInt32 = 0x1a2028
private let kStoneSills: [UInt32] = [0xe4dcc8, 0xd8cdb8, 0xeae2d2]
private let kMetalSills: [UInt32] = [0x94a1ad, 0x5c6a78, 0xb8c3cc]
private let kMullions: [UInt32] = [0xf4f5ef, 0xd6dfe6]
private let kFinsLight: [UInt32] = [0xf0f2ec, 0xcad4dc, 0xcfb28c]
private let kFinsDark: [UInt32] = [0x3d4b59, 0x566473, 0x9c8266]
private let kCanopies: [UInt32] = [0x2f3c48, 0x3f4f5e, 0x7b8894, 0xb8764c]

private let kMaxLowDetail: Int = 18
private let kMaxHighDetail: Int = 110

// MARK: Hashing and Volume Collection

@inline(__always)
private func jsToInt32(_ v: Float) -> Int {
  guard v.isFinite else { return 0 }
  let d = Double(v).rounded(.towardZero)
  if d >= Double(Int32.min) && d <= Double(Int32.max) {
    return Int(d)
  }
  let wrapped = d.truncatingRemainder(dividingBy: 4_294_967_296.0)
  let positive = wrapped < 0 ? wrapped + 4_294_967_296.0 : wrapped
  let u = UInt32(truncatingIfNeeded: Int64(positive))
  return Int(Int32(bitPattern: u))
}

@inline(__always)
private func tileHash(_ x: Float, _ z: Float, _ seed: Int = 0) -> Float {
  cityHashF(jsToInt32(x * 100.0), jsToInt32(z * 100.0), seed)
}

private func collectVolumes(
  _ b: WindowRecipeBuilder,
  _ first: [String: Int]?,
  _ lift: Float
) -> [FacadeVolume] {
  var vols: [FacadeVolume] = []
  let data = b.data
  let keys: [(String, Bool)] = [
    ("house", false),
    ("glass", true),
  ]

  for (key, isGlass) in keys {
    guard let set = data[key] else { continue }
    let instances = set.instances
    let total = instances.count
    let start = max(0, min(total, first?[key] ?? 0))
    let rateX: Double = isGlass ? 8.0 : 5.7
    let rateY: Double = isGlass ? 6.7 : 5.4
    let edgeX: Float = isGlass ? 0.465 : 0.285
    let edgeY: Float = isGlass ? 0.433 : 0.29

    for i in stride(from: start, to: total, by: 1) {
      let inst = instances[i]
      let m = inst.modelMatrix
      let m0 = m.columns.0.x
      let m1 = m.columns.0.y
      let m2 = m.columns.0.z
      let m4 = m.columns.1.x
      let m5 = m.columns.1.y
      let m6 = m.columns.1.z
      let m8 = m.columns.2.x
      let m9 = m.columns.2.y
      let m10 = m.columns.2.z

      let sx = simd_length(Vec3(m0, m1, m2))
      let sy = simd_length(Vec3(m4, m5, m6))
      let sz = simd_length(Vec3(m8, m9, m10))

      // Skip tiny/inconvenient shapes (dormers, thin strips, portal supports) and tilted boxes.
      if !(sx >= 0.18 && sy >= 0.16 && sz >= 0.18) { continue }
      if abs(m5 / sy) < 0.99 { continue }

      let cx = m.columns.3.x
      let cy = m.columns.3.y
      let cz = m.columns.3.z
      let bottomY = cy - sy * 0.5 - lift

      // Skip thin upper ziggurat crown bands and roof lanterns.
      if sy < 0.21 && bottomY > 0.6 { continue }

      let ux0 = m0 / sx
      let ux1 = m2 / sx
      let uz0 = m8 / sz
      let uz1 = m10 / sz
      let angle = atan2(-m2, m0)

      let col = inst.color
      let lum = 0.2126 * col.x + 0.7152 * col.y + 0.0722 * col.z
      let rows = max(1, Int(floor(Double(sy) * rateY + 0.45)))
      let colsZ = max(1, Int(floor(Double(sx) * rateX + 0.45)))
      let colsX = max(1, Int(floor(Double(sz) * rateX + 0.45)))

      let h0 = tileHash(cx, cz, i * 17 + 3)
      let h1 = tileHash(cx, cz, i * 31 + 11)

      let sillCol: UInt32
      if isGlass {
        sillCol = pickF(kMetalSills, h0)
      } else if lum > 0.42 {
        sillCol = pickF(kStoneSills, h0)
      } else {
        sillCol = pickF(h1 > 0.45 ? kStoneSills : kMetalSills, h0)
      }

      vols.append(
        FacadeVolume(
          isGlass: isGlass,
          cx: cx,
          cy: cy,
          cz: cz,
          sx: sx,
          sy: sy,
          sz: sz,
          ux0: ux0,
          ux1: ux1,
          uz0: uz0,
          uz1: uz1,
          angle: angle,
          bottomY: bottomY,
          lum: lum,
          rows: rows,
          colsZ: colsZ,
          colsX: colsX,
          rowH: sy / Float(rows),
          edgeX: edgeX,
          edgeY: edgeY,
          h0: h0,
          h1: h1,
          sillCol: sillCol,
          mullionCol: pickF(kMullions, h1),
          finCol: lum > 0.45 ? pickF(kFinsDark, h0) : pickF(kFinsLight, h0),
          canopyCol: pickF(kCanopies, h0)
        )
      )
    }
  }

  return vols
}

// MARK: Local Emission Helpers

private func emitLocal(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ lx: Float,
  _ ly: Float,
  _ lz: Float,
  _ bw: Float,
  _ bh: Float,
  _ bd: Float,
  _ color: UInt32,
  _ shape: String = "box"
) {
  let wx = v.cx + lx * v.ux0 + lz * v.uz0
  let wz = v.cz + lx * v.ux1 + lz * v.uz1
  b.add(shape, wx, v.cy + ly - lift, wz, bw, bh, bd, color, v.angle)
}

private func emitWall(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ u: Float,
  _ ly: Float,
  _ proj: Float,
  _ embed: Float,
  _ bw: Float,
  _ bh: Float,
  _ color: UInt32,
  _ shape: String = "box"
) {
  let bd = proj + embed
  let off = (proj - embed) * 0.5
  if wall == 0 {
    emitLocal(b, v, lift, u, ly, v.sz * 0.5 + off, bw, bh, bd, color, shape)
  } else if wall == 1 {
    emitLocal(b, v, lift, u, ly, -v.sz * 0.5 - off, bw, bh, bd, color, shape)
  } else if wall == 2 {
    emitLocal(b, v, lift, v.sx * 0.5 + off, ly, u, bd, bh, bw, color, shape)
  } else {
    emitLocal(b, v, lift, -v.sx * 0.5 - off, ly, u, bd, bh, bw, color, shape)
  }
}

private func emitPerimeterBand(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ ly: Float,
  _ proj: Float,
  _ bh: Float,
  _ color: UInt32
) {
  emitLocal(b, v, lift, 0, ly, 0, v.sx + proj * 2.0, bh, v.sz + proj * 2.0, color, "box")
}

@inline(__always)
private func wallMetrics(_ v: FacadeVolume, _ wall: Int) -> WallMetrics {
  let span = wall < 2 ? v.sx : v.sz
  let cols = wall < 2 ? v.colsZ : v.colsX
  let cellW = span / Float(cols)
  let paneW = 2.0 * v.edgeX * cellW
  return WallMetrics(span: span, cols: cols, cellW: cellW, paneW: paneW)
}

@inline(__always)
private func uCell(_ c: Int, _ cols: Int, _ span: Float) -> Float {
  ((Float(c) + 0.5) / Float(cols) - 0.5) * span
}

@inline(__always)
private func uDiv(_ c: Int, _ cols: Int, _ span: Float) -> Float {
  (Float(c) / Float(cols) - 0.5) * span
}

@inline(__always)
private func yRow(_ v: FacadeVolume, _ r: Int) -> Float {
  ((Float(r) + 0.5) / Float(v.rows) - 0.5) * v.sy
}

@inline(__always)
private func yBottom(_ v: FacadeVolume, _ r: Int) -> Float {
  ((Float(r) + 0.5 - v.edgeY) / Float(v.rows) - 0.5) * v.sy
}

@inline(__always)
private func yTop(_ v: FacadeVolume, _ r: Int) -> Float {
  ((Float(r) + 0.5 + v.edgeY) / Float(v.rows) - 0.5) * v.sy
}

@inline(__always)
private func yDiv(_ v: FacadeVolume, _ r: Int) -> Float {
  (Float(r) / Float(v.rows) - 0.5) * v.sy
}

// MARK: Architectural Trim Elements

private func addEntranceCanopy(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ budget: inout DetailBudget
) {
  if budget.left < 3 { return }
  let wm = wallMetrics(v, wall)
  let midC = wm.cols / 2
  let u = uCell(midC, wm.cols, wm.span)
  let cw = min(wm.span * 0.56, max(0.14, wm.cellW * 1.35))
  let topR0 = yTop(v, 0)
  let bottom = -v.sy * 0.5
  let canopyY = min(topR0 + 0.008, bottom + 0.22)
  let proj: Float = 0.056
  let embed: Float = 0.004

  emitWall(b, v, lift, wall, u, canopyY, proj, embed, cw, 0.011, v.canopyCol, "siding")
  budget.left -= 1

  let postH = max(0.05, canopyY - bottom)
  let postY = canopyY - postH * 0.5
  let postOut = proj - 0.008
  for sgn: Float in [-1, 1] {
    let px = u + sgn * cw * 0.4
    if wall == 0 {
      emitLocal(b, v, lift, px, postY, v.sz * 0.5 + postOut, 0.009, postH, 0.009, v.mullionCol)
    } else if wall == 1 {
      emitLocal(b, v, lift, px, postY, -v.sz * 0.5 - postOut, 0.009, postH, 0.009, v.mullionCol)
    } else if wall == 2 {
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, postY, px, 0.009, postH, 0.009, v.mullionCol)
    } else {
      emitLocal(b, v, lift, -v.sx * 0.5 - postOut, postY, px, 0.009, postH, 0.009, v.mullionCol)
    }
    budget.left -= 1
  }
}

private func addPorchRailing(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ budget: inout DetailBudget
) {
  if budget.left < 3 { return }
  let wm = wallMetrics(v, wall)
  let c = wm.cols >= 3 ? (v.h0 > 0.5 ? 0 : wm.cols - 1) : 0
  let r = v.rows >= 2 ? 1 : 0
  let u = uCell(c, wm.cols, wm.span)
  let rw = min(wm.cellW * 0.86, wm.paneW + 0.016)
  let base = yBottom(v, r)
  let railH = min(0.042, v.rowH * 0.28)
  let proj: Float = 0.026
  let col = v.lum > 0.5 ? kBlackReveal : v.mullionCol

  // Top horizontal rail.
  emitWall(b, v, lift, wall, u, base + railH, proj, -(proj - 0.007), rw, 0.007, col)
  budget.left -= 1

  // End vertical posts.
  let postOut = proj - 0.0035
  for sgn: Float in [-1, 1] {
    let pu = u + sgn * (rw * 0.5 - 0.0035)
    let py = base + railH * 0.5
    if wall == 0 {
      emitLocal(b, v, lift, pu, py, v.sz * 0.5 + postOut, 0.007, railH, 0.007, col)
    } else if wall == 1 {
      emitLocal(b, v, lift, pu, py, -v.sz * 0.5 - postOut, 0.007, railH, 0.007, col)
    } else if wall == 2 {
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, py, pu, 0.007, railH, 0.007, col)
    } else {
      emitLocal(b, v, lift, -v.sx * 0.5 - postOut, py, pu, 0.007, railH, 0.007, col)
    }
    budget.left -= 1
  }

  // Center baluster if budget allows.
  if budget.left > 0 {
    let py = base + railH * 0.5
    if wall == 0 {
      emitLocal(b, v, lift, u, py, v.sz * 0.5 + postOut, 0.006, railH, 0.006, col)
    } else if wall == 1 {
      emitLocal(b, v, lift, u, py, -v.sz * 0.5 - postOut, 0.006, railH, 0.006, col)
    } else if wall == 2 {
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, py, u, 0.006, railH, 0.006, col)
    } else {
      emitLocal(b, v, lift, -v.sx * 0.5 - postOut, py, u, 0.006, railH, 0.006, col)
    }
    budget.left -= 1
  }
}

private func addWindowSill(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ u: Float,
  _ r: Int,
  _ cellW: Float,
  _ paneW: Float
) {
  let sillH = min(0.013, v.rowH * 0.08)
  let sillW = min(cellW * 0.88, paneW + 0.014)
  let ly = yBottom(v, r) - sillH * 0.4
  emitWall(b, v, lift, wall, u, ly, 0.011, 0.004, sillW, sillH, v.sillCol)
}

private func addWindowTopReveal(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ u: Float,
  _ r: Int,
  _ cellW: Float,
  _ paneW: Float
) {
  let revH = min(0.009, v.rowH * 0.06)
  let revW = min(cellW * 0.84, paneW + 0.004)
  let ly = yTop(v, r) + revH * 0.35
  emitWall(b, v, lift, wall, u, ly, 0.006, 0.003, revW, revH, kBlackReveal)
}

private func addWindowSideReveals(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ u: Float,
  _ r: Int,
  _ paneW: Float
) {
  let paneH = 2.0 * v.edgeY * v.rowH
  let ly = yRow(v, r)
  let off = paneW * 0.5 + 0.0025
  emitWall(b, v, lift, wall, u - off, ly, 0.005, 0.003, 0.005, paneH, kBlackReveal)
  emitWall(b, v, lift, wall, u + off, ly, 0.005, 0.003, 0.005, paneH, kBlackReveal)
}

private func addHouseCenterMullion(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ wall: Int,
  _ u: Float,
  _ r: Int,
  _ paneW: Float
) {
  let paneH = 2.0 * v.edgeY * v.rowH
  let mulW = min(0.007, paneW * 0.09)
  emitWall(b, v, lift, wall, u, yRow(v, r), 0.005, 0.003, mulW, paneH, v.mullionCol)
}

private func dividerIndices(_ cols: Int, _ maxPerWall: Int) -> [Int] {
  if cols <= 1 || maxPerWall <= 0 { return [] }
  let count = cols - 1
  if count <= maxPerWall {
    return Array(1..<cols)
  }
  var picked = Set<Int>()
  let pairs = maxPerWall / 2
  let step = max(1, cols / (2 * max(1, pairs)))
  let half = cols / 2
  for c in stride(from: 1, through: half, by: step) {
    if picked.count >= maxPerWall { break }
    picked.insert(c)
    if picked.count < maxPerWall {
      picked.insert(cols - c)
    }
  }
  if maxPerWall % 2 == 1 && cols % 2 == 0 && picked.count < maxPerWall {
    picked.insert(half)
  }
  return picked.sorted()
}

private func emitVerticalStripsAllWalls(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ maxTotal: Int,
  _ proj: Float,
  _ width: Float,
  _ height: Float,
  _ color: UInt32,
  _ stepFin: Bool,
  _ budget: inout DetailBudget
) {
  if budget.left < 4 { return }
  let cap = min(budget.left, maxTotal)
  let perWallCap = cap / 4
  if perWallCap < 1 { return }

  for wall in 0..<4 {
    let wm = wallMetrics(v, wall)
    let wStrip = min(width, wm.cellW * (v.isGlass ? 0.075 : 0.14))
    var idxs = dividerIndices(wm.cols, perWallCap)
    if stepFin && idxs.count > 2 {
      var filtered: [Int] = []
      filtered.reserveCapacity((idxs.count + 1) / 2)
      for (k, val) in idxs.enumerated() where k % 2 == 0 {
        filtered.append(val)
      }
      idxs = filtered
    }
    if idxs.isEmpty && perWallCap >= 2 {
      // Single-column narrow wall: frame outer piers cleanly outside the window pane.
      let edgeOff = max(v.edgeX * wm.span + wStrip, wm.span * 0.5 - 0.016)
      if edgeOff < wm.span * 0.5 - wStrip * 0.5 {
        emitWall(b, v, lift, wall, -edgeOff, 0, proj, 0.004, wStrip, height, color)
        emitWall(b, v, lift, wall, edgeOff, 0, proj, 0.004, wStrip, height, color)
        budget.left -= 2
      }
      continue
    }
    for c in idxs {
      if budget.left <= 0 { return }
      emitWall(b, v, lift, wall, uDiv(c, wm.cols, wm.span), 0, proj, 0.004, wStrip, height, color)
      budget.left -= 1
    }
  }
}

// MARK: Budgeted Detail Passes

private func detailLowBudget(_ b: RecipeBuilder, _ vols: [FacadeVolume], _ lift: Float) {
  var primary = vols[0]
  var bestScore: Float = -1.0
  for v in vols {
    let groundBonus: Float = v.bottomY < 0.28 ? 1.35 : 1.0
    let score = (v.sx + v.sz) * min(v.sy, 3.0) * groundBonus
    if score > bestScore {
      bestScore = score
      primary = v
    }
  }

  var budget = DetailBudget(left: kMaxLowDetail)
  if primary.sy >= 0.85 {
    // Tall building: 4 crisp vertical facade fins (1 per wall) + optional perimeter sill band.
    for wall in 0..<4 {
      if budget.left <= 0 { break }
      let wm = wallMetrics(primary, wall)
      let u: Float
      if wm.cols >= 2 {
        u = uDiv(wm.cols / 2, wm.cols, wm.span)
      } else {
        let sgn: Float = primary.h0 > 0.5 ? 1.0 : -1.0
        u = sgn * max(primary.edgeX * wm.span + 0.012, wm.span * 0.5 - 0.018)
      }
      let fw = min(0.016, wm.cellW * 0.12)
      emitWall(b, primary, lift, wall, u, 0, 0.018, 0.004, fw, primary.sy * 0.96, primary.finCol)
      budget.left -= 1
    }
    if budget.left > 0 && primary.rows >= 3 {
      let midR = primary.rows / 2
      let ly = primary.isGlass ? yDiv(primary, midR) : yBottom(primary, midR)
      emitPerimeterBand(b, primary, lift, ly, 0.012, 0.012, primary.sillCol)
      budget.left -= 1
    }
    return
  }

  // House or small office: entrance canopy/railing + up to 2 projecting window sills.
  let wall = jsMod(Int(floor(primary.h0 * 4.0)), 4)
  if primary.bottomY < 0.28 {
    if !primary.isGlass && primary.sy < 0.45 && primary.h1 > 0.42 {
      addPorchRailing(b, primary, lift, wall, &budget)
    } else {
      addEntranceCanopy(b, primary, lift, wall, &budget)
    }
  }
  let frontWall = (wall + (primary.bottomY < 0.28 ? 2 : 0)) % 4
  let wm = wallMetrics(primary, frontWall)
  for c in stride(from: 0, to: wm.cols, by: 1) {
    if budget.left <= 0 { break }
    addWindowSill(b, primary, lift, frontWall, uCell(c, wm.cols, wm.span), 0, wm.cellW, wm.paneW)
    budget.left -= 1
  }
}

@discardableResult
private func detailRowAllWalls(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ r: Int,
  _ kind: RowDetailKind,
  _ budget: inout DetailBudget
) -> Bool {
  let rowWins = 2 * (v.colsZ + v.colsX)
  let cost = kind == .sideReveals ? rowWins * 2 : rowWins
  if budget.left < cost { return false }

  for wall in 0..<4 {
    let wm = wallMetrics(v, wall)
    for c in stride(from: 0, to: wm.cols, by: 1) {
      let u = uCell(c, wm.cols, wm.span)
      switch kind {
      case .sill:
        addWindowSill(b, v, lift, wall, u, r, wm.cellW, wm.paneW)
      case .topReveal:
        addWindowTopReveal(b, v, lift, wall, u, r, wm.cellW, wm.paneW)
      case .mullion:
        addHouseCenterMullion(b, v, lift, wall, u, r, wm.paneW)
      case .sideReveals:
        addWindowSideReveals(b, v, lift, wall, u, r, wm.paneW)
      }
    }
  }
  budget.left -= cost
  return true
}

private func detailVolumeHigh(
  _ b: RecipeBuilder,
  _ v: FacadeVolume,
  _ lift: Float,
  _ maxAlloc: Int
) -> Int {
  var budget = DetailBudget(left: maxAlloc)
  let groundWall = jsMod(Int(floor(v.h0 * 4.0)), 4)

  // 1. Ground-level entrance canopy or porch railing on houses and small offices.
  if v.bottomY < 0.28 && v.sy < 1.15 && budget.left >= 4 {
    if !v.isGlass && v.sy < 0.48 && v.h1 > 0.45 {
      addPorchRailing(b, v, lift, groundWall, &budget)
    } else {
      addEntranceCanopy(b, v, lift, groundWall, &budget)
    }
  }

  if v.isGlass {
    // 2. Slim white/silver curtain-wall mullions aligned to uDiv across all 4 walls.
    if budget.left >= 8 {
      let mullionCap = min(24, Int(floor(Double(budget.left) * 0.42)))
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        mullionCap,
        0.008,
        0.01,
        v.sy * 0.98,
        v.mullionCol,
        false,
        &budget
      )
    }

    // 3. Deeper facade fins on taller glass buildings.
    if v.sy >= 0.85 && budget.left >= 8 {
      let finCap = min(12, Int(floor(Double(budget.left) * 0.35)))
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        finCap,
        0.021,
        0.014,
        v.sy * 0.96,
        v.finCol,
        true,
        &budget
      )
    }

    // 4. Horizontal spandrel ledges + paired black shadow reveals inside the spandrel band.
    if v.rows >= 2 && budget.left >= 2 {
      let maxBands = min(7, Int(floor(Double(budget.left) * 0.25)))
      let step = max(1, Int(ceil(Double(v.rows - 1) / Double(max(1, maxBands)))))
      let sillH = min(0.009, v.rowH * 0.055)
      let revH = min(0.007, v.rowH * 0.045)
      for r in stride(from: step, to: v.rows, by: step) {
        if budget.left < 1 { break }
        let yd = yDiv(v, r)
        emitPerimeterBand(b, v, lift, yd + sillH * 0.35, 0.012, sillH, v.sillCol)
        budget.left -= 1
        if budget.left >= 1 {
          emitPerimeterBand(b, v, lift, yd - revH * 0.55, 0.007, revH, kBlackReveal)
          budget.left -= 1
        }
      }
    } else if v.rows == 1 && budget.left >= 2 {
      emitPerimeterBand(b, v, lift, yBottom(v, 0) - 0.005, 0.011, 0.01, v.sillCol)
      emitPerimeterBand(b, v, lift, yTop(v, 0) + 0.004, 0.006, 0.008, kBlackReveal)
      budget.left -= 2
    }

    // 5. Ground-row sills and black reveals with remaining budget.
    if v.bottomY < 0.28 {
      detailRowAllWalls(b, v, lift, 0, .sill, &budget)
      detailRowAllWalls(b, v, lift, 0, .topReveal, &budget)
    }
    return maxAlloc - budget.left
  }

  // Masonry / residential ("house").
  if v.sy >= 0.82 {
    // Tall masonry/apartment building: vertical facade fins + perimeter sill/reveal bands + street-level windows.
    if budget.left >= 8 {
      let finCap = min(16, Int(floor(Double(budget.left) * 0.36)))
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        finCap,
        0.018,
        0.018,
        v.sy * 0.96,
        v.finCol,
        false,
        &budget
      )
    }

    let maxBands = min(6, Int(floor(Double(budget.left) * 0.25)))
    let step = max(2, Int(ceil(Double(v.rows) / Double(max(1, maxBands)))))
    for r in stride(from: 1, to: v.rows, by: step) {
      if budget.left < 1 { break }
      emitPerimeterBand(b, v, lift, yBottom(v, r) - 0.005, 0.011, 0.011, v.sillCol)
      budget.left -= 1
      if budget.left >= 1 && r + 1 < v.rows {
        emitPerimeterBand(b, v, lift, yTop(v, r) + 0.004, 0.006, 0.008, kBlackReveal)
        budget.left -= 1
      }
    }

    for r in stride(from: 0, to: min(2, v.rows), by: 1) {
      if budget.left < 4 { break }
      if !detailRowAllWalls(b, v, lift, r, .sill, &budget) { break }
      detailRowAllWalls(b, v, lift, r, .topReveal, &budget)
      detailRowAllWalls(b, v, lift, r, .mullion, &budget)
    }
    return maxAlloc - budget.left
  }

  // Low/mid-low house or small office: per-window sills, black reveals, and slim mullions across all 4 walls.
  for r in stride(from: 0, to: v.rows, by: 1) {
    if !detailRowAllWalls(b, v, lift, r, .sill, &budget) {
      if budget.left >= 1 {
        emitPerimeterBand(b, v, lift, yBottom(v, r) - 0.005, 0.011, 0.011, v.sillCol)
        budget.left -= 1
      }
    }
  }
  for r in stride(from: 0, to: v.rows, by: 1) {
    if !detailRowAllWalls(b, v, lift, r, .topReveal, &budget) {
      if budget.left >= 1 {
        emitPerimeterBand(b, v, lift, yTop(v, r) + 0.004, 0.006, 0.008, kBlackReveal)
        budget.left -= 1
      }
    }
  }
  for r in stride(from: 0, to: v.rows, by: 1) {
    detailRowAllWalls(b, v, lift, r, .mullion, &budget)
  }
  for r in stride(from: 0, to: v.rows, by: 1) {
    if !detailRowAllWalls(b, v, lift, r, .sideReveals, &budget) { break }
  }

  return maxAlloc - budget.left
}

// MARK: WindowDetails Namespace

enum WindowDetails {
  static func windowDetails(
    _ b: RecipeBuilder?,
    _ first: [String: Int]?,
    _ lod: Int,
    _ high: Bool
  ) {
    guard lod <= 0, let wb = b as? WindowRecipeBuilder else { return }
    let lift = wb.lift
    let vols = collectVolumes(wb, first, lift)
    if vols.isEmpty { return }

    if !high {
      detailLowBudget(wb, vols, lift)
      return
    }

    // Distribute ~70-instance per-tile budget proportionally across all valid volumes.
    let weights = vols.map { v in max(Float(0.2), (v.sx + v.sz) * min(v.sy, 2.5)) }
    var remWeight: Float = weights.reduce(0, +)
    var remBudget = kMaxHighDetail

    for i in vols.indices {
      if remBudget <= 0 { break }
      let leftCount = vols.count - i
      let minShare = remBudget >= leftCount * 6 ? 6 : 1
      let share: Int
      if i == vols.count - 1 {
        share = remBudget
      } else {
        let denom = max(remWeight, 1e-6)
        let raw = floor(Double(remBudget) * Double(weights[i]) / Double(denom) + 0.5)
        share = min(remBudget, max(minShare, Int(raw)))
      }
      let used = detailVolumeHigh(wb, vols[i], lift, share)
      remBudget -= used
      remWeight -= weights[i]
    }
  }
}
