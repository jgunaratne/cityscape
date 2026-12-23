import Foundation
import SwiftUI

// MARK: Public View and Namespace

struct CityArtView: View {
  let key: String

  init(key: String) {
    self.key = key
  }

  init(group: Int) {
    self.key = String(group)
  }

  static var logo: CityArtView {
    CityArtView(key: "logo")
  }

  static var mixedIcon: CityArtView {
    CityArtView(key: "mixed")
  }

  var body: some View {
    Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
      CityArt.draw(key: key, in: &context, size: size)
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }
}

enum CityArt {
  static func supports(_ key: String) -> Bool {
    switch key {
    case "0", "1", "2", "3", "4", "5", "6", "8", "16", "33", "mixed", "mixedIcon", "logo":
      return true
    default:
      return false
    }
  }

  static func draw(key: String, in context: inout GraphicsContext, size: CGSize) {
    let side = min(size.width, size.height)
    guard side > 0 else { return }
    let scale = side / 64.0
    let offsetX = (size.width - side) * 0.5
    let offsetY = (size.height - side) * 0.5

    var ctx = context
    ctx.translateBy(x: offsetX, y: offsetY)
    ctx.scaleBy(x: scale, y: scale)

    switch key {
    case "1": renderRoad(&ctx)
    case "2": renderResidential(&ctx)
    case "3": renderCommercial(&ctx)
    case "4": renderIndustrial(&ctx)
    case "5": renderParks(&ctx)
    case "6": renderUtilities(&ctx)
    case "8": renderServices(&ctx)
    case "0": renderBulldoze(&ctx)
    case "16": renderTransit(&ctx)
    case "33", "mixed", "mixedIcon": renderMixed(&ctx)
    case "logo": renderLogo(&ctx)
    default: break
    }
  }
}

// MARK: Vector Drawing Helpers

private enum ArtFill {
  case solid(UInt32, Double = 1.0)
  case linear(CGFloat, CGFloat, CGFloat, CGFloat, [(CGFloat, UInt32, Double)])

  var shading: GraphicsContext.Shading {
    switch self {
    case .solid(let hex, let opacity):
      return .color(Color(hex: hex, opacity: opacity))
    case .linear(let x1, let y1, let x2, let y2, let stops):
      let gradStops = stops.map { loc, hex, opacity in
        Gradient.Stop(color: Color(hex: hex, opacity: opacity), location: loc)
      }
      return .linearGradient(
        Gradient(stops: gradStops),
        startPoint: CGPoint(x: x1, y: y1),
        endPoint: CGPoint(x: x2, y: y2)
      )
    }
  }
}

private func grad(
  _ x1: CGFloat,
  _ y1: CGFloat,
  _ x2: CGFloat,
  _ y2: CGFloat,
  _ stops: [(CGFloat, UInt32)]
) -> ArtFill {
  .linear(x1, y1, x2, y2, stops.map { ($0.0, $0.1, 1.0) })
}

private func polyPath(_ pts: [(CGFloat, CGFloat)], closed: Bool = true) -> Path {
  var path = Path()
  guard let first = pts.first else { return path }
  path.move(to: CGPoint(x: first.0, y: first.1))
  for i in 1..<pts.count {
    path.addLine(to: CGPoint(x: pts[i].0, y: pts[i].1))
  }
  if closed {
    path.closeSubpath()
  }
  return path
}

private func fillPoly(
  _ ctx: inout GraphicsContext,
  _ pts: [(CGFloat, CGFloat)],
  _ fill: ArtFill,
  stroke: UInt32? = nil,
  strokeWidth: CGFloat = 1.0,
  join: CGLineJoin = .miter
) {
  let path = polyPath(pts, closed: true)
  ctx.fill(path, with: fill.shading)
  if let stroke = stroke {
    ctx.stroke(
      path,
      with: .color(Color(hex: stroke)),
      style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt, lineJoin: join)
    )
  }
}

private func strokePolyline(
  _ ctx: inout GraphicsContext,
  _ pts: [(CGFloat, CGFloat)],
  _ color: UInt32,
  width: CGFloat,
  cap: CGLineCap = .round,
  join: CGLineJoin = .miter,
  opacity: Double = 1.0
) {
  let path = polyPath(pts, closed: false)
  ctx.stroke(
    path,
    with: .color(Color(hex: color, opacity: opacity)),
    style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: join)
  )
}

private func drawLine(
  _ ctx: inout GraphicsContext,
  _ x1: CGFloat,
  _ y1: CGFloat,
  _ x2: CGFloat,
  _ y2: CGFloat,
  _ color: UInt32,
  width: CGFloat,
  cap: CGLineCap = .butt,
  opacity: Double = 1.0
) {
  var path = Path()
  path.move(to: CGPoint(x: x1, y: y1))
  path.addLine(to: CGPoint(x: x2, y: y2))
  ctx.stroke(
    path,
    with: .color(Color(hex: color, opacity: opacity)),
    style: StrokeStyle(lineWidth: width, lineCap: cap)
  )
}

private func drawEllipse(
  _ ctx: inout GraphicsContext,
  cx: CGFloat,
  cy: CGFloat,
  rx: CGFloat,
  ry: CGFloat,
  fill: UInt32,
  opacity: Double = 1.0,
  stroke: UInt32? = nil,
  strokeWidth: CGFloat = 1.0
) {
  let rect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2.0, height: ry * 2.0)
  let path = Path(ellipseIn: rect)
  ctx.fill(path, with: .color(Color(hex: fill, opacity: opacity)))
  if let stroke = stroke {
    ctx.stroke(path, with: .color(Color(hex: stroke)), lineWidth: strokeWidth)
  }
}

private func drawCircle(
  _ ctx: inout GraphicsContext,
  cx: CGFloat,
  cy: CGFloat,
  r: CGFloat,
  fill: UInt32,
  opacity: Double = 1.0,
  stroke: UInt32? = nil,
  strokeWidth: CGFloat = 1.0
) {
  drawEllipse(
    &ctx,
    cx: cx,
    cy: cy,
    rx: r,
    ry: r,
    fill: fill,
    opacity: opacity,
    stroke: stroke,
    strokeWidth: strokeWidth
  )
}

private func isoBox(
  _ ctx: inout GraphicsContext,
  _ x: CGFloat,
  _ y: CGFloat,
  _ sx: CGFloat,
  _ sy: CGFloat,
  _ h: CGFloat,
  _ topFill: ArtFill,
  _ leftFill: ArtFill,
  _ rightFill: ArtFill,
  stroke: UInt32? = nil
) {
  let fx = x
  let fy = y
  let lx = x - sx
  let ly = y - sx * 0.5
  let rx = x + sy
  let ry = y - sy * 0.5
  let bx = x - sx + sy
  let by = y - (sx + sy) * 0.5

  fillPoly(
    &ctx,
    [(bx, by - h), (rx, ry - h), (fx, fy - h), (lx, ly - h)],
    topFill,
    stroke: stroke,
    strokeWidth: 1.0,
    join: .round
  )
  fillPoly(
    &ctx,
    [(lx, ly - h), (fx, fy - h), (fx, fy), (lx, ly)],
    leftFill,
    stroke: stroke,
    strokeWidth: 1.0,
    join: .round
  )
  fillPoly(
    &ctx,
    [(fx, fy - h), (rx, ry - h), (rx, ry), (fx, fy)],
    rightFill,
    stroke: stroke,
    strokeWidth: 1.0,
    join: .round
  )
}

private func glintStar(
  _ ctx: inout GraphicsContext,
  _ cx: CGFloat,
  _ cy: CGFloat,
  _ r: CGFloat,
  _ fill: UInt32 = 0xffffff
) {
  let ir = r * 0.28
  var path = Path()
  path.move(to: CGPoint(x: cx, y: cy - r))
  path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + ir, y: cy - ir))
  path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + ir, y: cy + ir))
  path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - ir, y: cy + ir))
  path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - ir, y: cy - ir))
  path.closeSubpath()
  ctx.fill(path, with: .color(Color(hex: fill)))
}

private func isoWindows(
  _ ctx: inout GraphicsContext,
  _ x: CGFloat,
  _ y: CGFloat,
  cols: Int,
  rows: Int,
  dx: CGFloat,
  dy: CGFloat,
  w: CGFloat,
  h: CGFloat,
  gapX: CGFloat,
  gapY: CGFloat,
  fill: UInt32
) {
  let shading = GraphicsContext.Shading.color(Color(hex: fill))
  for r in 0..<rows {
    for c in 0..<cols {
      let ox = x + CGFloat(c) * (w + gapX) * dx
      let oy = y + CGFloat(c) * (w + gapX) * dy + CGFloat(r) * (h + gapY)
      let x2 = ox + w * dx
      let y2 = oy + w * dy
      let path = polyPath([(ox, oy), (x2, y2), (x2, y2 + h), (ox, oy + h)])
      ctx.fill(path, with: shading)
    }
  }
}

private func toyTree(
  _ ctx: inout GraphicsContext,
  _ cx: CGFloat,
  _ cy: CGFloat,
  scale s: CGFloat = 1.0,
  lime: Bool = false
) {
  let dark: UInt32 = lime ? 0x3ba323 : 0x1a7a29
  let mid: UInt32 = lime ? 0x78e334 : 0x32b838
  let light: UInt32 = lime ? 0xb5f74a : 0x73ed45

  drawEllipse(&ctx, cx: cx, cy: cy + 1.0 * s, rx: 6.2 * s, ry: 3.2 * s, fill: 0x175923, opacity: 0.55)
  fillPoly(
    &ctx,
    [
      (cx - 1.6 * s, cy + 0.5 * s),
      (cx - 1.2 * s, cy - 6.5 * s),
      (cx + 1.2 * s, cy - 6.5 * s),
      (cx + 1.6 * s, cy + 0.5 * s),
    ],
    .solid(0x824922)
  )
  drawCircle(&ctx, cx: cx + 1.2 * s, cy: cy - 8.2 * s, r: 5.2 * s, fill: dark)
  drawCircle(&ctx, cx: cx - 1.5 * s, cy: cy - 9.2 * s, r: 5.4 * s, fill: mid)
  drawCircle(&ctx, cx: cx, cy: cy - 12.2 * s, r: 4.6 * s, fill: mid)
  drawEllipse(&ctx, cx: cx - 1.4 * s, cy: cy - 13.6 * s, rx: 2.6 * s, ry: 1.8 * s, fill: light)
}

// MARK: Icon Renderers

private func renderRoad(_ ctx: inout GraphicsContext) {
  let grass = grad(10, 12, 54, 50, [(0, 0x62e349), (1, 0x289e35)])
  let asphalt = grad(32, 11, 32, 48, [(0, 0x49566e), (1, 0x283242)])

  // Chunky 3D diorama grass plinth.
  fillPoly(&ctx, [(6, 47), (58, 47), (58, 53), (6, 53)], .solid(0x186e28))
  fillPoly(
    &ctx,
    [(15, 11), (49, 11), (58, 47), (6, 47)],
    grass,
    stroke: 0x7af056,
    strokeWidth: 1.2,
    join: .round
  )
  drawLine(&ctx, 6.5, 47, 57.5, 47, 0x96ff6e, width: 1.6, cap: .round)

  // Grass verge tufts.
  var tuftL = Path()
  tuftL.move(to: CGPoint(x: 10, y: 36))
  tuftL.addQuadCurve(to: CGPoint(x: 14, y: 35), control: CGPoint(x: 12, y: 30))
  tuftL.addQuadCurve(to: CGPoint(x: 17, y: 36), control: CGPoint(x: 16, y: 29))
  tuftL.closeSubpath()
  ctx.fill(tuftL, with: .color(Color(hex: 0x82f250)))

  var tuftR = Path()
  tuftR.move(to: CGPoint(x: 47, y: 26))
  tuftR.addQuadCurve(to: CGPoint(x: 51, y: 25), control: CGPoint(x: 49, y: 21))
  tuftR.addQuadCurve(to: CGPoint(x: 54, y: 26), control: CGPoint(x: 53, y: 20))
  tuftR.closeSubpath()
  ctx.fill(tuftR, with: .color(Color(hex: 0x82f250)))

  // Asphalt road bed and 3D front curb cut.
  fillPoly(&ctx, [(15.5, 47), (48.5, 47), (48.5, 53), (15.5, 53)], .solid(0x1d2430))
  fillPoly(&ctx, [(27, 11), (37, 11), (48.5, 47), (15.5, 47)], asphalt)

  // Bright white perspective edging.
  fillPoly(&ctx, [(26.5, 11), (28.2, 11), (19, 47), (15.5, 47)], .solid(0xffffff))
  fillPoly(&ctx, [(35.8, 11), (37.5, 11), (48.5, 47), (45, 47)], .solid(0xffffff))
  fillPoly(&ctx, [(15.5, 47), (19, 47), (19, 53), (15.5, 53)], .solid(0xcfdceb))
  fillPoly(&ctx, [(45, 47), (48.5, 47), (48.5, 53), (45, 53)], .solid(0xcfdceb))

  // Double dashed yellow center stripe in perspective.
  let yellow = ArtFill.solid(0xffd61f)
  fillPoly(&ctx, [(31.0, 12.5), (31.7, 12.5), (31.4, 16.5), (30.5, 16.5)], yellow)
  fillPoly(&ctx, [(32.3, 12.5), (33.0, 12.5), (33.5, 16.5), (32.6, 16.5)], yellow)
  fillPoly(&ctx, [(30.2, 20), (31.2, 20), (30.7, 28), (29.3, 28)], yellow)
  fillPoly(&ctx, [(32.8, 20), (33.8, 20), (34.7, 28), (33.3, 28)], yellow)
  fillPoly(&ctx, [(28.8, 33), (30.4, 33), (29.6, 45), (27.4, 45)], yellow)
  fillPoly(&ctx, [(33.6, 33), (35.2, 33), (36.6, 45), (34.4, 45)], yellow)

  // Subtle asphalt sheen.
  fillPoly(&ctx, [(29, 11), (35, 11), (42, 47), (22, 47)], .solid(0xffffff, 0.06))
}

private func renderResidential(_ ctx: inout GraphicsContext) {
  let roof = grad(20, 14, 42, 36, [(0, 0x6ef046), (1, 0x28a332)])
  let grass = grad(10, 32, 54, 56, [(0, 0x64e346), (1, 0x2da835)])

  // Grassy diorama pad.
  isoBox(&ctx, 32, 57, 24, 24, 4.5, grass, .solid(0x248c2d), .solid(0x176622), stroke: 0x176622)
  strokePolyline(&ctx, [(8.5, 40.5), (32, 52.5), (55.5, 40.5)], 0x92ff66, width: 1.3)

  // Cream cottage walls.
  isoBox(&ctx, 36, 49, 16, 13, 13, .solid(0xfff7e3), .solid(0xfff4db), .solid(0xe8cfa9))

  // Right-side gable triangle and eave shadows.
  fillPoly(&ctx, [(36, 36), (49, 29.5), (42.5, 21.5)], .solid(0xe8cfa9))
  fillPoly(&ctx, [(36, 36), (49, 29.5), (49, 31.5), (36, 38)], .solid(0xc9ae88))
  fillPoly(&ctx, [(20, 28), (36, 36), (36, 38), (20, 30)], .solid(0xd9be98))

  // Chimney and smoke puffs.
  isoBox(&ctx, 34, 20, 3.2, 3.2, 7.5, .solid(0xf2876b), .solid(0xe65535), .solid(0xb8351c))
  drawEllipse(&ctx, cx: 34, cy: 11.5, rx: 2.6, ry: 1.2, fill: 0xfff6e0)
  drawCircle(&ctx, cx: 35.5, cy: 8.5, r: 2.1, fill: 0xffffff, opacity: 0.9)
  drawCircle(&ctx, cx: 38.2, cy: 6.2, r: 2.6, fill: 0xeef6ff, opacity: 0.8)

  // Leaf green gable roof.
  fillPoly(
    &ctx,
    [(18.5, 28.5), (36, 37.2), (43, 21.2), (25.5, 12.5)],
    roof,
    stroke: 0x1e7d26,
    strokeWidth: 0.9,
    join: .round
  )
  fillPoly(
    &ctx,
    [(36, 37.2), (42.5, 21.5), (49.8, 30.2), (48.6, 30.8), (42.4, 23.2), (37, 36.7)],
    .solid(0x218529)
  )
  drawLine(&ctx, 25.8, 12.8, 42.8, 21.3, 0x9eff6e, width: 1.8, cap: .round)
  drawLine(&ctx, 23, 20, 39, 28, 0x8cf55b, width: 1.1, cap: .round, opacity: 0.65)

  // Front door.
  fillPoly(&ctx, [(29.5, 38.5), (33.5, 40.5), (33.5, 47.8), (29.5, 45.8)], .solid(0xb85d27))
  fillPoly(&ctx, [(30.2, 39.3), (32.8, 40.6), (32.8, 46.8), (30.2, 45.5)], .solid(0xd97836))
  drawCircle(&ctx, cx: 32.2, cy: 43.8, r: 0.65, fill: 0xffe159)

  // Windows.
  fillPoly(
    &ctx,
    [(22.5, 34.5), (27, 36.8), (27, 41.8), (22.5, 39.5)],
    .solid(0xffd954),
    stroke: 0xb57a3c,
    strokeWidth: 0.8
  )
  drawLine(&ctx, 24.75, 35.65, 24.75, 40.65, 0xfff9d6, width: 0.7)
  fillPoly(
    &ctx,
    [(40.5, 34.8), (45, 32.5), (45, 37.5), (40.5, 39.8)],
    .solid(0x78d9ff),
    stroke: 0x91a8bf,
    strokeWidth: 0.8
  )
  fillPoly(&ctx, [(41.2, 35.2), (43, 34.3), (41.2, 38.5)], .solid(0xffffff, 0.65))
  drawCircle(&ctx, cx: 42.5, cy: 27.8, r: 1.8, fill: 0xffe169, stroke: 0xb57a3c, strokeWidth: 0.7)

  // Toy tree beside cottage.
  toyTree(&ctx, 14.5, 42, scale: 0.95, lime: false)
}

private func renderCommercial(_ ctx: inout GraphicsContext) {
  let bLeft1 = grad(17, 10, 28, 46, [(0, 0x40b3ff), (1, 0x1560d4)])
  let bRight1 = grad(28, 10, 38, 46, [(0, 0x1854bd), (1, 0x0c2c73)])
  let bLeft2 = grad(31, 24, 41, 50, [(0, 0x4ec2ff), (1, 0x1a6ee0)])
  let bRight2 = grad(41, 24, 51, 50, [(0, 0x1a58c2), (1, 0x0e327a)])

  // Plaza base.
  isoBox(&ctx, 32, 57, 23, 23, 4, .solid(0x7999bd), .solid(0x4f6d8f), .solid(0x344c6b))
  strokePolyline(&ctx, [(9.5, 41.5), (32, 53), (54.5, 41.5)], 0x9ec4eb, width: 1.2)

  // Back-left tall office tower.
  isoBox(&ctx, 28, 46, 11, 10, 30, .solid(0xa6ecff), bLeft1, bRight1)
  fillPoly(&ctx, [(27, 7.5), (35.8, 11.9), (28, 15.8), (19.2, 11.4)], .solid(0x3273b8))
  isoBox(&ctx, 28, 12.5, 4.5, 4, 2.5, .solid(0xe8f8ff), .solid(0x9cd7ff), .solid(0x62a4e0))
  drawLine(&ctx, 27.5, 9, 27.5, 2.5, 0xdff7ff, width: 1.6, cap: .round)
  glintStar(&ctx, 27.5, 2.5, 2.4, 0xb8f7ff)

  isoWindows(&ctx, 18.5, 14.5, cols: 3, rows: 6, dx: 1, dy: 0.5, w: 2.3, h: 2.6, gapX: 0.9, gapY: 1.8, fill: 0x73edff)
  isoWindows(&ctx, 29.8, 17.5, cols: 2, rows: 6, dx: 1, dy: -0.5, w: 3.1, h: 2.6, gapX: 1.1, gapY: 1.8, fill: 0x2cb3eb)
  fillPoly(&ctx, [(17, 18), (28, 23.5), (28, 29), (17, 23.5)], .solid(0xc7fbff, 0.48))
  fillPoly(&ctx, [(17, 31), (28, 36.5), (28, 39.5), (17, 34)], .solid(0x8cf4ff, 0.35))

  // Front-right companion office tower.
  isoBox(&ctx, 41, 50, 10, 10, 21, .solid(0xb5f0ff), bLeft2, bRight2)
  fillPoly(&ctx, [(41, 20.5), (48.8, 24.4), (41, 28.3), (33.2, 24.4)], .solid(0x397cc4))
  drawEllipse(&ctx, cx: 41, cy: 24.4, rx: 4.2, ry: 2.1, fill: 0x7be8ff, opacity: 0.85)
  drawEllipse(&ctx, cx: 41, cy: 24.4, rx: 2.3, ry: 1.15, fill: 0xffffff, opacity: 0.7)

  isoWindows(&ctx, 32.5, 27.5, cols: 3, rows: 4, dx: 1, dy: 0.5, w: 2.1, h: 2.6, gapX: 0.8, gapY: 1.8, fill: 0x8af2ff)
  isoWindows(&ctx, 42.8, 30.2, cols: 2, rows: 4, dx: 1, dy: -0.5, w: 3.1, h: 2.6, gapX: 1.1, gapY: 1.8, fill: 0x36bdf0)
  fillPoly(&ctx, [(31, 32), (41, 37), (41, 41.5), (31, 36.5)], .solid(0xd4fcff, 0.5))
  fillPoly(&ctx, [(41, 35), (51, 30), (51, 33.5), (41, 38.5)], .solid(0x7deeff, 0.28))

  glintStar(&ctx, 41, 29, 2.6, 0xffffff)
}

private func renderIndustrial(_ ctx: inout GraphicsContext) {
  let yLeft = grad(16, 27, 34, 50, [(0, 0xffd72e), (1, 0xf2a10c)])
  let yRight = grad(34, 36, 49, 43, [(0, 0xdb8809), (1, 0xb56304)])

  // Concrete factory slab.
  isoBox(&ctx, 32, 57, 23, 23, 4, .solid(0x889ab0), .solid(0x5b6c82), .solid(0x3c4b5e))
  strokePolyline(&ctx, [(9.5, 41.5), (32, 53), (54.5, 41.5)], 0xb0c2d6, width: 1.2)

  // Stack 1 (tall).
  fillPoly(&ctx, [(23.5, 24), (24.2, 8), (29.8, 8), (30.5, 24)], .solid(0xffffff))
  fillPoly(&ctx, [(24.2, 8), (29.8, 8), (30.0, 12), (24.0, 12)], .solid(0xff4724))
  fillPoly(&ctx, [(23.8, 16), (30.2, 16), (30.4, 20.5), (23.6, 20.5)], .solid(0xff4724))
  fillPoly(&ctx, [(27, 8), (29.8, 8), (30.5, 24), (27, 24)], .solid(0x000000, 0.18))
  drawEllipse(&ctx, cx: 27, cy: 8, rx: 2.9, ry: 1.1, fill: 0x3a4554)

  // Stack 2 (medium).
  fillPoly(&ctx, [(32.5, 22), (33.1, 10.5), (37.9, 10.5), (38.5, 22)], .solid(0xffffff))
  fillPoly(&ctx, [(33.1, 10.5), (37.9, 10.5), (38.1, 14), (32.9, 14)], .solid(0xff4724))
  fillPoly(&ctx, [(32.8, 17.5), (38.2, 17.5), (38.4, 21), (32.6, 21)], .solid(0xff4724))
  fillPoly(&ctx, [(35.5, 10.5), (37.9, 10.5), (38.5, 22), (35.5, 22)], .solid(0x000000, 0.18))
  drawEllipse(&ctx, cx: 35.5, cy: 10.5, rx: 2.4, ry: 0.95, fill: 0x3a4554)

  // Steam clouds.
  drawCircle(&ctx, cx: 28.5, cy: 5.2, r: 2.5, fill: 0xffffff, opacity: 0.92)
  drawCircle(&ctx, cx: 32.2, cy: 4.2, r: 2.9, fill: 0xeaf3ff, opacity: 0.88)
  drawCircle(&ctx, cx: 36.2, cy: 5.0, r: 2.2, fill: 0xdcebff, opacity: 0.8)
  drawCircle(&ctx, cx: 37.2, cy: 7.6, r: 2.0, fill: 0xffffff, opacity: 0.88)

  // Factory body.
  isoBox(&ctx, 34, 50, 18, 15, 14, .solid(0xffe552), yLeft, yRight)

  // Sawtooth roof (3 bays).
  fillPoly(&ctx, [(16, 21), (22, 30), (37, 22.5), (31, 13.5)], .solid(0xffeb59))
  fillPoly(&ctx, [(22, 30), (22, 24), (37, 16.5), (37, 22.5)], .solid(0x4ec2ff))
  fillPoly(&ctx, [(22, 24), (28, 33), (43, 25.5), (37, 16.5)], .solid(0xffe645))
  fillPoly(&ctx, [(28, 33), (28, 27), (43, 19.5), (43, 25.5)], .solid(0x4ec2ff))
  fillPoly(&ctx, [(28, 27), (34, 36), (49, 28.5), (43, 19.5)], .solid(0xffdf33))

  fillPoly(&ctx, [(31, 13.5), (37, 22.5), (37, 16.5)], .solid(0xd98908))
  fillPoly(&ctx, [(37, 16.5), (43, 25.5), (43, 19.5)], .solid(0xd98908))
  fillPoly(&ctx, [(43, 19.5), (49, 28.5), (34, 36)], .solid(0xd98908))

  drawLine(&ctx, 23.5, 26, 35.5, 20, 0xc7f5ff, width: 1.3, cap: .round)
  drawLine(&ctx, 29.5, 29, 41.5, 23, 0xc7f5ff, width: 1.3, cap: .round)
  drawLine(&ctx, 16, 21, 31, 13.5, 0xfff9a6, width: 1.2, cap: .round)
  drawLine(&ctx, 22, 24, 37, 16.5, 0xfff9a6, width: 1.2, cap: .round)
  drawLine(&ctx, 28, 27, 43, 19.5, 0xfff89e, width: 1.2, cap: .round)

  // Loading bay and window.
  fillPoly(&ctx, [(19.5, 36), (27.5, 40), (27.5, 46.8), (19.5, 42.8)], .solid(0x3a4a5e))
  drawLine(&ctx, 20.5, 38.2, 26.5, 41.2, 0x7d92ab, width: 1.1)
  drawLine(&ctx, 20.5, 40.5, 26.5, 43.5, 0x7d92ab, width: 1.1)
  fillPoly(&ctx, [(39, 38), (45, 35), (45, 38.5), (39, 41.5)], .solid(0x6be0ff))
}

private func renderParks(_ ctx: inout GraphicsContext) {
  let grass = grad(8, 30, 56, 54, [(0, 0x7bf249), (1, 0x2aa835)])

  // Organic grass island base.
  var base = Path()
  base.move(to: CGPoint(x: 9, y: 41))
  base.addCurve(to: CGPoint(x: 32, y: 28), control1: CGPoint(x: 9, y: 35), control2: CGPoint(x: 20, y: 28))
  base.addCurve(to: CGPoint(x: 55, y: 41), control1: CGPoint(x: 44, y: 28), control2: CGPoint(x: 55, y: 35))
  base.addLine(to: CGPoint(x: 55, y: 46))
  base.addCurve(to: CGPoint(x: 32, y: 56), control1: CGPoint(x: 55, y: 51), control2: CGPoint(x: 44, y: 56))
  base.addCurve(to: CGPoint(x: 9, y: 46), control1: CGPoint(x: 20, y: 56), control2: CGPoint(x: 9, y: 51))
  base.closeSubpath()
  ctx.fill(base, with: .color(Color(hex: 0x176924)))

  var top = Path()
  top.move(to: CGPoint(x: 9, y: 40))
  top.addCurve(to: CGPoint(x: 32, y: 27), control1: CGPoint(x: 9, y: 34), control2: CGPoint(x: 20, y: 27))
  top.addCurve(to: CGPoint(x: 55, y: 40), control1: CGPoint(x: 44, y: 27), control2: CGPoint(x: 55, y: 34))
  top.addCurve(to: CGPoint(x: 32, y: 52), control1: CGPoint(x: 55, y: 46), control2: CGPoint(x: 44, y: 52))
  top.addCurve(to: CGPoint(x: 9, y: 40), control1: CGPoint(x: 20, y: 52), control2: CGPoint(x: 9, y: 46))
  top.closeSubpath()
  ctx.fill(top, with: grass.shading)
  ctx.stroke(top, with: .color(Color(hex: 0x92ff66)), lineWidth: 1.2)

  // Grass tufts.
  fillPoly(&ctx, [(13, 43), (11.5, 37), (15, 41), (16.5, 36), (17.5, 42)], .solid(0x8df752))
  fillPoly(&ctx, [(47, 44), (48.5, 38), (50.5, 42), (52.5, 37), (51.5, 44)], .solid(0x6ee344))

  // Two leafy trees.
  toyTree(&ctx, 22.5, 36.5, scale: 1.15, lime: true)
  toyTree(&ctx, 40.5, 35, scale: 1.05, lime: false)

  // Park bench.
  drawEllipse(&ctx, cx: 32, cy: 46.5, rx: 7.5, ry: 2.2, fill: 0x196b26, opacity: 0.45)
  drawLine(&ctx, 27, 43, 27, 46.8, 0x2d3b4e, width: 1.8, cap: .round)
  drawLine(&ctx, 36.5, 43, 36.5, 46.8, 0x2d3b4e, width: 1.8, cap: .round)
  fillPoly(&ctx, [(25.5, 42.2), (38, 42.2), (39, 44.4), (26.5, 44.4)], .solid(0xf5a647))
  fillPoly(&ctx, [(25.5, 38.8), (37.5, 38.8), (37.8, 41.6), (25.8, 41.6)], .solid(0xd47b26))
  drawLine(&ctx, 26, 39.8, 37.2, 39.8, 0xffcf78, width: 1.1)

  // Flower accents.
  drawCircle(&ctx, cx: 19, cy: 45, r: 1.4, fill: 0xffe14d)
  drawCircle(&ctx, cx: 44, cy: 43.5, r: 1.4, fill: 0xff7aa2)
}

private func renderUtilities(_ ctx: inout GraphicsContext) {
  let bolt = grad(20, 8, 44, 54, [(0, 0xfff35c), (0.55, 0xffd014), (1, 0xffa200)])
  let bevel = grad(20, 12, 52, 58, [(0, 0xff8c1a), (1, 0xcc3f00)])

  // 3D beveled side extrusion.
  fillPoly(
    &ctx,
    [(45, 8), (50, 12), (40, 30), (35, 26)],
    .solid(0xe65600),
    stroke: 0xb33400,
    strokeWidth: 0.6,
    join: .round
  )
  fillPoly(&ctx, [(35, 26), (49, 26), (54, 30), (40, 30)], .solid(0xff7d1a))
  fillPoly(
    &ctx,
    [(49, 26), (54, 30), (25, 60), (20, 56)],
    bevel,
    stroke: 0xb33400,
    strokeWidth: 0.6,
    join: .round
  )
  fillPoly(
    &ctx,
    [(15, 34), (29, 34), (34, 38), (20, 38)],
    .solid(0xeb5d00),
    stroke: 0xb33400,
    strokeWidth: 0.6,
    join: .round
  )

  // Gold front face.
  fillPoly(
    &ctx,
    [(30, 8), (45, 8), (35, 26), (49, 26), (20, 56), (29, 34), (15, 34)],
    bolt,
    stroke: 0xfff799,
    strokeWidth: 1.2,
    join: .round
  )
  fillPoly(&ctx, [(31.5, 10), (38, 10), (27.5, 31.5), (18.5, 31.5)], .solid(0xffffff, 0.45))

  glintStar(&ctx, 49, 14, 3.4, 0xfff799)
  glintStar(&ctx, 14, 47, 2.5, 0xffe55c)
}

private func renderServices(_ ctx: inout GraphicsContext) {
  let wLeft = grad(15, 23, 33, 50, [(0, 0xffffff), (1, 0xdce8f7)])
  let wRight = grad(33, 24, 49, 50, [(0, 0xcfdef0), (1, 0xa5bddb)])

  // Civic plaza base.
  isoBox(&ctx, 32, 57, 23, 23, 4, .solid(0x79d66b), .solid(0x30a63b), .solid(0x1d782b))
  strokePolyline(&ctx, [(9.5, 41.5), (32, 53), (54.5, 41.5)], 0xa6ff8c, width: 1.2)

  // Main hospital building.
  isoBox(&ctx, 33, 50, 18, 16, 18, .solid(0xffffff), wLeft, wRight)
  fillPoly(&ctx, [(31, 16.5), (46.5, 24.2), (33, 31), (17.5, 23.2)], .solid(0xd9e7f7))

  isoWindows(&ctx, 17.5, 28, cols: 3, rows: 2, dx: 1, dy: 0.5, w: 3.4, h: 3.4, gapX: 1.3, gapY: 2.2, fill: 0x40b3ff)
  isoWindows(&ctx, 36, 33.5, cols: 3, rows: 2, dx: 1, dy: -0.5, w: 3.2, h: 3.4, gapX: 1.1, gapY: 2.2, fill: 0x2491eb)

  // Entrance awning and doors.
  fillPoly(&ctx, [(21, 41), (28, 44.5), (28, 47.5), (21, 44)], .solid(0x1b7fc2))
  fillPoly(&ctx, [(19.5, 39.8), (29, 44.5), (31.5, 43.2), (22, 38.5)], .solid(0x32c5ff))
  fillPoly(&ctx, [(19.5, 39.8), (29, 44.5), (29, 46), (19.5, 41.3)], .solid(0x128fd6))

  // Rooftop helipad and 3D red cross.
  drawEllipse(&ctx, cx: 32, cy: 24, rx: 8.5, ry: 4.4, fill: 0xffffff, stroke: 0x8cb6e8, strokeWidth: 1.0)
  fillPoly(
    &ctx,
    [
      (29.2, 20.5), (34.8, 20.5), (34.8, 23), (38.5, 23),
      (38.5, 26.2), (34.8, 26.2), (34.8, 28.8), (29.2, 28.8),
      (29.2, 26.2), (25.5, 26.2), (25.5, 23), (29.2, 23),
    ],
    .solid(0xa80d1e)
  )
  fillPoly(
    &ctx,
    [
      (29.2, 18.8), (34.8, 18.8), (34.8, 21.3), (38.5, 21.3),
      (38.5, 24.5), (34.8, 24.5), (34.8, 27.1), (29.2, 27.1),
      (29.2, 24.5), (25.5, 24.5), (25.5, 21.3), (29.2, 21.3),
    ],
    .solid(0xff3347),
    stroke: 0xff7a87,
    strokeWidth: 0.6,
    join: .round
  )

  glintStar(&ctx, 45, 19, 2.5, 0xffffff)
}

private func renderBulldoze(_ ctx: inout GraphicsContext) {
  let cab = grad(24, 15, 48, 36, [(0, 0xffea54), (1, 0xf2a400)])
  let blade = grad(8, 34, 24, 52, [(0, 0xffe042), (1, 0xe89600)])

  // Far caterpillar track.
  var farTrack = Path()
  farTrack.move(to: CGPoint(x: 36, y: 29))
  farTrack.addLine(to: CGPoint(x: 52, y: 37))
  farTrack.addCurve(to: CGPoint(x: 51, y: 45), control1: CGPoint(x: 55, y: 38.5), control2: CGPoint(x: 55, y: 44))
  farTrack.addLine(to: CGPoint(x: 35, y: 37))
  farTrack.closeSubpath()
  ctx.fill(farTrack, with: .color(Color(hex: 0x2b374a)))
  ctx.stroke(farTrack, with: .color(Color(hex: 0x627694)), lineWidth: 1.0)

  // Chassis and engine hood.
  isoBox(&ctx, 32, 43, 14, 12, 8, .solid(0xffe042), .solid(0xf7b200), .solid(0xcf7f00))
  drawLine(&ctx, 20, 33.5, 20, 37.5, 0x8c5300, width: 1.3, cap: .round)
  drawLine(&ctx, 23, 35, 23, 39, 0x8c5300, width: 1.3, cap: .round)

  let exhaust = Path(roundedRect: CGRect(x: 24.5, y: 23.5, width: 2.4, height: 6), cornerRadius: 1.0)
  ctx.fill(exhaust, with: .color(Color(hex: 0x4f6078)))
  drawEllipse(&ctx, cx: 25.7, cy: 23.5, rx: 1.5, ry: 0.65, fill: 0xb4c6db)

  // Cab and windows.
  isoBox(&ctx, 40, 35, 10, 10, 12, .solid(0xfff06e), cab, .solid(0xcf7f00))
  fillPoly(&ctx, [(31.8, 21.2), (38.5, 24.5), (38.5, 31.2), (31.8, 27.8)], .solid(0x5cd6ff))
  fillPoly(&ctx, [(32.3, 21.8), (35.5, 23.4), (33, 28.4), (32.3, 28)], .solid(0xd9fbff, 0.65))
  fillPoly(&ctx, [(41.5, 24.5), (48.2, 21.2), (48.2, 27.8), (41.5, 31.2)], .solid(0x2ea8e6))
  drawEllipse(&ctx, cx: 40, cy: 18.2, rx: 2.4, ry: 1.4, fill: 0xff5917)
  drawEllipse(&ctx, cx: 39.5, cy: 17.6, rx: 1.1, ry: 0.6, fill: 0xffcf70)

  // Near caterpillar track.
  var nearOuter = Path()
  nearOuter.move(to: CGPoint(x: 23, y: 36.5))
  nearOuter.addLine(to: CGPoint(x: 42, y: 46))
  nearOuter.addCurve(to: CGPoint(x: 41, y: 54.5), control1: CGPoint(x: 45.5, y: 47.8), control2: CGPoint(x: 45.5, y: 54.5))
  nearOuter.addCurve(to: CGPoint(x: 36.5, y: 53.2), control1: CGPoint(x: 39.5, y: 54.5), control2: CGPoint(x: 38, y: 54))
  nearOuter.addLine(to: CGPoint(x: 19.5, y: 44.8))
  nearOuter.addCurve(to: CGPoint(x: 20.5, y: 36.2), control1: CGPoint(x: 16, y: 43), control2: CGPoint(x: 16.5, y: 36.5))
  nearOuter.addCurve(to: CGPoint(x: 23, y: 36.5), control1: CGPoint(x: 21.4, y: 36.1), control2: CGPoint(x: 22.2, y: 36.2))
  nearOuter.closeSubpath()
  ctx.fill(nearOuter, with: .color(Color(hex: 0x2a3647)))
  ctx.stroke(nearOuter, with: .color(Color(hex: 0x859bb8)), lineWidth: 1.4)

  var nearInner = Path()
  nearInner.move(to: CGPoint(x: 22, y: 39))
  nearInner.addLine(to: CGPoint(x: 40, y: 48))
  nearInner.addCurve(to: CGPoint(x: 39, y: 51.2), control1: CGPoint(x: 42, y: 49), control2: CGPoint(x: 41.5, y: 52))
  nearInner.addLine(to: CGPoint(x: 21, y: 42.2))
  nearInner.addCurve(to: CGPoint(x: 22, y: 39), control1: CGPoint(x: 19, y: 41.2), control2: CGPoint(x: 19.5, y: 38.2))
  nearInner.closeSubpath()
  ctx.fill(nearInner, with: .color(Color(hex: 0x18212e)))

  drawCircle(&ctx, cx: 22.5, cy: 41.5, r: 2.6, fill: 0xd6e2f0, stroke: 0x788ca6, strokeWidth: 0.9)
  drawCircle(&ctx, cx: 31, cy: 45.8, r: 2.6, fill: 0xd6e2f0, stroke: 0x788ca6, strokeWidth: 0.9)
  drawCircle(&ctx, cx: 39.5, cy: 50, r: 2.6, fill: 0xd6e2f0, stroke: 0x788ca6, strokeWidth: 0.9)

  // Hydraulic lift arm.
  fillPoly(&ctx, [(18, 41), (28, 42.5), (28, 45.5), (18, 44)], .solid(0xe69400))

  // Curved front blade.
  var bladePath = Path()
  bladePath.move(to: CGPoint(x: 7.5, y: 39.5))
  bladePath.addCurve(to: CGPoint(x: 12, y: 33.5), control1: CGPoint(x: 7.5, y: 36.5), control2: CGPoint(x: 9.5, y: 34))
  bladePath.addLine(to: CGPoint(x: 26.5, y: 40.8))
  bladePath.addCurve(to: CGPoint(x: 23, y: 49), control1: CGPoint(x: 24.2, y: 42), control2: CGPoint(x: 23, y: 45))
  bladePath.addLine(to: CGPoint(x: 23, y: 52.8))
  bladePath.addLine(to: CGPoint(x: 7.5, y: 45))
  bladePath.closeSubpath()
  ctx.fill(bladePath, with: blade.shading)
  ctx.stroke(
    bladePath,
    with: .color(Color(hex: 0xfff380)),
    style: StrokeStyle(lineWidth: 1.0, lineJoin: .round)
  )

  fillPoly(&ctx, [(7.5, 43.5), (23, 51.2), (23, 53.8), (7.5, 46)], .solid(0xeef6ff))
  fillPoly(&ctx, [(23, 51.2), (26, 49.5), (26, 52.1), (23, 53.8)], .solid(0x9eb3cc))
  drawLine(&ctx, 12, 35.5, 12, 45, 0xcc7b00, width: 1.3, cap: .round)
  drawLine(&ctx, 18.5, 38.8, 18.5, 48.5, 0xcc7b00, width: 1.3, cap: .round)

  glintStar(&ctx, 11, 35, 2.2, 0xffffff)
}

private func renderLogo(_ ctx: inout GraphicsContext) {
  let grass = grad(10, 32, 54, 54, [(0, 0x75f048), (1, 0x2aa835)])
  let turqL = grad(23, 14, 32, 42, [(0, 0x3bf5dc), (1, 0x10b0a6)])
  let turqR = grad(32, 14, 41, 42, [(0, 0x0f8c8c), (1, 0x085961)])
  let blueL = grad(14, 22, 21, 44, [(0, 0x42b8ff), (1, 0x196be0)])
  let blueR = grad(21, 22, 28, 44, [(0, 0x1854bd), (1, 0x0d3178)])
  let yelL = grad(36, 26, 43, 44, [(0, 0xffea54), (1, 0xf5a600)])
  let yelR = grad(43, 26, 50, 44, [(0, 0xd98400), (1, 0xa85900)])

  // Grassy base island.
  isoBox(&ctx, 32, 57, 24, 24, 4.5, grass, .solid(0x248c2d), .solid(0x176622), stroke: 0x176622)
  strokePolyline(&ctx, [(8.5, 40.5), (32, 52.5), (55.5, 40.5)], 0x9eff6e, width: 1.4)

  // Back-center turquoise skyscraper.
  isoBox(&ctx, 32, 42, 9, 9, 23, .solid(0x9effef), turqL, turqR)
  isoBox(&ctx, 32, 17, 5, 5, 3.5, .solid(0xc7fff7), .solid(0x3bf5dc), .solid(0x0e8b8c))
  drawLine(&ctx, 32, 11, 32, 4.5, 0xdcfff9, width: 1.6, cap: .round)
  glintStar(&ctx, 32, 4.5, 2.7, 0xffffff)
  isoWindows(&ctx, 24.3, 18, cols: 2, rows: 5, dx: 1, dy: 0.5, w: 2.6, h: 2.4, gapX: 1, gapY: 1.8, fill: 0xb8fff3)
  isoWindows(&ctx, 33.5, 20.5, cols: 2, rows: 5, dx: 1, dy: -0.5, w: 2.6, h: 2.4, gapX: 1, gapY: 1.8, fill: 0x54d9cf)
  fillPoly(&ctx, [(23, 20), (32, 24.5), (32, 28), (23, 23.5)], .solid(0xffffff, 0.32))

  // Left blue skyscraper.
  isoBox(&ctx, 21, 44, 7.5, 7.5, 18, .solid(0x96deff), blueL, blueR)
  strokePolyline(&ctx, [(13.8, 22.2), (21, 25.8), (28.2, 22.2)], 0xd4f3ff, width: 1.0)
  isoWindows(&ctx, 14.8, 25.2, cols: 2, rows: 4, dx: 1, dy: 0.5, w: 2.2, h: 2.3, gapX: 0.9, gapY: 1.7, fill: 0x99ecff)
  isoWindows(&ctx, 22.2, 27.6, cols: 2, rows: 4, dx: 1, dy: -0.5, w: 2.2, h: 2.3, gapX: 0.9, gapY: 1.7, fill: 0x3ab7eb)
  fillPoly(&ctx, [(13.5, 27), (21, 30.8), (21, 34), (13.5, 30.2)], .solid(0xd6fbff, 0.38))

  // Right yellow skyscraper.
  isoBox(&ctx, 43, 44, 7.5, 7.5, 15, .solid(0xfff696), yelL, yelR)
  strokePolyline(&ctx, [(35.8, 25.2), (43, 28.8), (50.2, 25.2)], 0xfffbd1, width: 1.0)
  isoWindows(&ctx, 36.8, 28.2, cols: 2, rows: 3, dx: 1, dy: 0.5, w: 2.2, h: 2.3, gapX: 0.9, gapY: 1.7, fill: 0xfff7b8)
  isoWindows(&ctx, 44.2, 30.6, cols: 2, rows: 3, dx: 1, dy: -0.5, w: 2.2, h: 2.3, gapX: 0.9, gapY: 1.7, fill: 0xffd24d)
  fillPoly(&ctx, [(35.5, 30), (43, 33.8), (43, 36.8), (35.5, 33)], .solid(0xffffff, 0.3))

  // Small tree on grassy base.
  toyTree(&ctx, 32, 48.2, scale: 0.92, lime: true)
}

private func renderTransit(_ ctx: inout GraphicsContext) {
  let roof = grad(16, 17, 48, 32, [(0, 0xffffff), (1, 0xd7e7f7)])
  let tealSide = grad(23, 30, 49, 44, [(0, 0x15cfc2), (1, 0x098787)])
  let tealNose = grad(13, 30, 23, 46, [(0, 0x24ebd8), (1, 0x0ca39c)])
  let glass = grad(15, 31, 23, 39, [(0, 0x233857), (1, 0x0e1726)])

  // Ballasted rail bed.
  isoBox(&ctx, 20, 54, 11, 35, 3, .solid(0x7e91ab), .solid(0x52637a), .solid(0x354357))
  strokePolyline(&ctx, [(9.5, 45.5), (20, 51), (54.5, 33.5)], 0xa6bad1, width: 1.1)

  // Wooden crossties.
  for i in 0..<7 {
    let bx = 13.0 + CGFloat(i) * 5.2
    let by = 48.5 - CGFloat(i) * 2.6
    fillPoly(
      &ctx,
      [(bx, by), (bx + 2.2, by - 1.1), (bx + 9.2, by + 2.4), (bx + 7.0, by + 3.5)],
      .solid(0x7d5333)
    )
  }

  // Steel rails.
  drawLine(&ctx, 12, 47.2, 46.5, 30, 0xe4effa, width: 1.7, cap: .round)
  drawLine(&ctx, 16.5, 49.5, 51, 32.2, 0xdce9f7, width: 1.7, cap: .round)

  // Undercarriage and wheels.
  fillPoly(&ctx, [(21, 44.2), (48, 30.7), (48, 33.2), (21, 46.7)], .solid(0x1d2738))
  drawCircle(&ctx, cx: 25, cy: 43.8, r: 2.1, fill: 0x9fb4cc, stroke: 0x2c3a4f, strokeWidth: 0.8)
  drawCircle(&ctx, cx: 30, cy: 41.3, r: 2.1, fill: 0x9fb4cc, stroke: 0x2c3a4f, strokeWidth: 0.8)
  drawCircle(&ctx, cx: 42, cy: 35.3, r: 2.1, fill: 0x9fb4cc, stroke: 0x2c3a4f, strokeWidth: 0.8)
  drawCircle(&ctx, cx: 46.5, cy: 33, r: 2.1, fill: 0x9fb4cc, stroke: 0x2c3a4f, strokeWidth: 0.8)

  // Passenger side wall and pinstripe.
  fillPoly(&ctx, [(23, 33.5), (49.5, 20.2), (49.5, 27.5), (23, 40.8)], .solid(0xeaf3fc))
  fillPoly(&ctx, [(23, 38.8), (49.5, 25.5), (49.5, 31.2), (23, 44.5)], tealSide)
  drawLine(&ctx, 23, 38.8, 49.5, 25.5, 0xff9924, width: 1.2)

  // Windows and commuter door.
  fillPoly(&ctx, [(24.8, 33.2), (29.8, 30.7), (29.8, 34.4), (24.8, 36.9)], .solid(0x172438))
  fillPoly(&ctx, [(31.2, 30), (36.2, 27.5), (36.2, 31.2), (31.2, 33.7)], .solid(0x172438))
  fillPoly(
    &ctx,
    [(37.6, 26.8), (41.2, 25), (41.2, 33.2), (37.6, 35)],
    .solid(0x128c88),
    stroke: 0xc7f5f2,
    strokeWidth: 0.6
  )
  fillPoly(&ctx, [(38.2, 27.3), (40.6, 26.1), (40.6, 29.5), (38.2, 30.7)], .solid(0x1b2c45))
  fillPoly(&ctx, [(42.6, 24.3), (47.6, 21.8), (47.6, 25.5), (42.6, 28)], .solid(0x172438))

  fillPoly(&ctx, [(25.3, 33.3), (28.5, 31.7), (26.5, 35.7), (25.3, 36.3)], .solid(0x7ae8ff, 0.5))
  fillPoly(&ctx, [(31.7, 30.1), (34.9, 28.5), (32.9, 32.5), (31.7, 33.1)], .solid(0x7ae8ff, 0.5))
  fillPoly(&ctx, [(43.1, 24.4), (46.3, 22.8), (44.3, 26.8), (43.1, 27.4)], .solid(0x7ae8ff, 0.5))

  // Roof and AC pod.
  fillPoly(
    &ctx,
    [(16.5, 29.8), (42.5, 16.8), (49.5, 20.2), (23, 33.5)],
    roof,
    stroke: 0xffffff,
    strokeWidth: 0.7,
    join: .round
  )
  isoBox(&ctx, 37, 23, 4.5, 9, 2, .solid(0x57f2e5), .solid(0x17c7b9), .solid(0x0b8f8c))

  // Front cab nose.
  fillPoly(&ctx, [(16.5, 29.8), (23, 33.5), (22, 44.8), (13.5, 40.5)], .solid(0xffffff))
  fillPoly(&ctx, [(14.2, 37.2), (22.4, 41.3), (22, 45.2), (13.5, 40.9)], tealNose)
  drawLine(&ctx, 14.2, 37.2, 22.4, 41.3, 0xff9924, width: 1.2)

  // Wraparound windshield.
  fillPoly(
    &ctx,
    [(16.2, 31), (22.4, 34.1), (21.8, 39.2), (14.8, 35.7)],
    glass,
    stroke: 0x70ede3,
    strokeWidth: 0.6,
    join: .round
  )
  fillPoly(&ctx, [(16.6, 31.6), (19.6, 33.1), (17.4, 36.6), (15.4, 35.6)], .solid(0x7ceeff, 0.55))

  // Headlights and glint.
  drawEllipse(&ctx, cx: 15.8, cy: 39.8, rx: 1.4, ry: 1.05, fill: 0xfff480, stroke: 0xffffff, strokeWidth: 0.4)
  drawEllipse(&ctx, cx: 20.4, cy: 42.1, rx: 1.4, ry: 1.05, fill: 0xfff480, stroke: 0xffffff, strokeWidth: 0.4)
  glintStar(&ctx, 23, 30.5, 2.4, 0xffffff)
}

private func renderMixed(_ ctx: inout GraphicsContext) {
  let shopL = grad(15, 34, 33, 50, [(0, 0xfff3d6), (1, 0xefd09b)])
  let shopR = grad(33, 34, 50, 50, [(0, 0xe0be86), (1, 0xb58d54)])
  let terrace = grad(16, 23, 48, 36, [(0, 0x78f04a), (1, 0x2aa334)])
  let twrL = grad(20, 12, 31, 32, [(0, 0xb87cff), (1, 0x7a36e0)])
  let twrR = grad(31, 12, 41, 32, [(0, 0x7834d4), (1, 0x42168a)])

  // Sidewalk plaza base.
  isoBox(&ctx, 32, 57, 23, 23, 3.8, .solid(0xcfdbe8), .solid(0x7d92ad), .solid(0x4f637d))
  strokePolyline(&ctx, [(9.5, 41.7), (32, 53.2), (54.5, 41.7)], 0xeef6ff, width: 1.2)

  // Storefront podium.
  isoBox(&ctx, 33, 50.5, 18, 17, 12.5, .solid(0xf2e3c6), shopL, shopR)

  // Shopfront display windows and door.
  fillPoly(
    &ctx,
    [(17, 37.8), (25.8, 42.2), (25.8, 46.8), (17, 42.4)],
    .solid(0xffe169),
    stroke: 0x304154,
    strokeWidth: 0.9
  )
  fillPoly(&ctx, [(17.6, 38.4), (21.5, 40.3), (19.2, 43.2), (17.6, 42.4)], .solid(0xfffbe0, 0.75))
  fillPoly(
    &ctx,
    [(27.2, 42.9), (31.2, 44.9), (31.2, 49.6), (27.2, 47.6)],
    .solid(0x2cc2d4),
    stroke: 0x26384a,
    strokeWidth: 0.8
  )
  fillPoly(
    &ctx,
    [(35.2, 43.6), (44.5, 39), (44.5, 43.4), (35.2, 48)],
    .solid(0xffd257),
    stroke: 0x304154,
    strokeWidth: 0.8
  )
  fillPoly(
    &ctx,
    [(45.8, 38.4), (48.6, 37), (48.6, 41.4), (45.8, 42.8)],
    .solid(0x6be2ff),
    stroke: 0x304154,
    strokeWidth: 0.7
  )

  // Striped awning along front-left storefront (6 stripes).
  for i in 0..<6 {
    let t0 = CGFloat(i) / 6.0
    let t1 = CGFloat(i + 1) / 6.0
    let ax0 = 16.5 + t0 * 15.0
    let ay0 = 33.8 + t0 * 7.5
    let ax1 = 16.5 + t1 * 15.0
    let ay1 = 33.8 + t1 * 7.5
    let dx: CGFloat = -3.1
    let dy: CGFloat = 2.4
    let topCol: UInt32 = (i % 2 == 0) ? 0xff5430 : 0xfff9ea
    let dropCol: UInt32 = (i % 2 == 0) ? 0xcc3416 : 0xe0d3b6
    fillPoly(&ctx, [(ax0, ay0), (ax1, ay1), (ax1 + dx, ay1 + dy), (ax0 + dx, ay0 + dy)], .solid(topCol))
    fillPoly(
      &ctx,
      [(ax0 + dx, ay0 + dy), (ax1 + dx, ay1 + dy), (ax1 + dx, ay1 + dy + 1.5), (ax0 + dx, ay0 + dy + 1.5)],
      .solid(dropCol)
    )
  }

  // Secondary striped awning along front-right shop side (4 stripes).
  for i in 0..<4 {
    let t0 = CGFloat(i) / 4.0
    let t1 = CGFloat(i + 1) / 4.0
    let bx0 = 34.5 + t0 * 10.0
    let by0 = 41.2 - t0 * 5.0
    let bx1 = 34.5 + t1 * 10.0
    let by1 = 41.2 - t1 * 5.0
    let dx: CGFloat = 2.5
    let dy: CGFloat = 2.1
    let topCol: UInt32 = (i % 2 == 0) ? 0xff5430 : 0xfff9ea
    let dropCol: UInt32 = (i % 2 == 0) ? 0xb82b12 : 0xd1c2a3
    fillPoly(&ctx, [(bx0, by0), (bx1, by1), (bx1 + dx, by1 + dy), (bx0 + dx, by0 + dy)], .solid(topCol))
    fillPoly(
      &ctx,
      [(bx0 + dx, by0 + dy), (bx1 + dx, by1 + dy), (bx1 + dx, by1 + dy + 1.4), (bx0 + dx, by0 + dy + 1.4)],
      .solid(dropCol)
    )
  }

  // Green terrace deck and hedge.
  fillPoly(
    &ctx,
    [(32, 21.5), (48.2, 29.6), (33, 37.2), (16.8, 29.1)],
    terrace,
    stroke: 0x9aff70,
    strokeWidth: 0.9,
    join: .round
  )
  drawCircle(&ctx, cx: 42.5, cy: 31.8, r: 2.6, fill: 0x1d852b)
  drawCircle(&ctx, cx: 41.8, cy: 30.2, r: 2.4, fill: 0x4cd943)
  drawEllipse(&ctx, cx: 41.2, cy: 29.4, rx: 1.3, ry: 0.9, fill: 0x9eff6b)
  drawCircle(&ctx, cx: 35.2, cy: 34.2, r: 1.9, fill: 0x32b838)
  drawCircle(&ctx, cx: 33.2, cy: 34.8, r: 1.5, fill: 0x6ef046)

  // Purple apartment tower and penthouse crown.
  isoBox(&ctx, 31, 32, 10.5, 10, 17, .solid(0xe8c7ff), twrL, twrR)
  isoBox(&ctx, 31, 15, 11.2, 10.7, 2.2, .solid(0xf2d9ff), .solid(0xb26bff), .solid(0x7a34d6))
  isoBox(&ctx, 31, 12.6, 5.5, 5, 2.2, .solid(0xfae8ff), .solid(0xc285ff), .solid(0x8d4be8))

  // Apartment windows and reflection.
  isoWindows(&ctx, 22, 14.8, cols: 3, rows: 3, dx: 1, dy: 0.5, w: 2.0, h: 2.4, gapX: 0.9, gapY: 1.8, fill: 0xffe678)
  isoWindows(&ctx, 32.5, 16.8, cols: 2, rows: 3, dx: 1, dy: -0.5, w: 2.8, h: 2.4, gapX: 1.1, gapY: 1.8, fill: 0xffd257)
  fillPoly(&ctx, [(20.5, 16), (31, 21.2), (31, 24.2), (20.5, 19)], .solid(0xffffff, 0.22))

  // Rooftop planter and glint.
  drawCircle(&ctx, cx: 34.5, cy: 11.2, r: 1.4, fill: 0x4cd943)
  glintStar(&ctx, 38.5, 8.2, 2.3, 0xffffff)
}
