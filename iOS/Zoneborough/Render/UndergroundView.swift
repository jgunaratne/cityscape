import CoreGraphics
import Foundation
import SwiftUI
import UIKit

// MARK: Public Types

struct UndergroundTrain: Equatable {
  var x: Double
  var z: Double
  var heading: Double
  var fast: Bool
  var underground: Bool?
  var metro: Bool?

  init(
    x: Double,
    z: Double,
    heading: Double = 0,
    fast: Bool = false,
    underground: Bool? = nil,
    metro: Bool? = nil
  ) {
    self.x = x
    self.z = z
    self.heading = heading
    self.fast = fast
    self.underground = underground
    self.metro = metro
  }

  init(point: PathPoint, fast: Bool = false, metro: Bool? = nil) {
    self.x = Double(point.x)
    self.z = Double(point.z)
    self.heading = Double(point.heading)
    self.fast = fast
    self.underground = point.underground
    self.metro = metro
  }
}

struct UndergroundRoute: Equatable {
  var metro: Bool
  var ids: [Int]

  init(metro: Bool, ids: [Int]) {
    self.metro = metro
    self.ids = ids
  }

  init(line: TrainLine) {
    self.metro = line.metro
    self.ids = line.path.ids
  }
}

struct UndergroundCameraState: Equatable {
  var x: Double
  var z: Double
  var zoom: Double
  var span: Double
  var width: Double
  var height: Double
  var yaw: Double
  var paused: Bool
  var reduced: Bool
  var speed: Int
  var cameraTop: Double?
  var cameraBottom: Double?

  init(
    x: Double = Double(kGridN) * 0.5,
    z: Double = Double(kGridN) * 0.5,
    zoom: Double = 1.0,
    span: Double = 20.0,
    width: Double = 0,
    height: Double = 0,
    yaw: Double = 0,
    paused: Bool = false,
    reduced: Bool = false,
    speed: Int = 1,
    cameraTop: Double? = nil,
    cameraBottom: Double? = nil
  ) {
    self.x = x
    self.z = z
    self.zoom = zoom
    self.span = span
    self.width = width
    self.height = height
    self.yaw = yaw
    self.paused = paused
    self.reduced = reduced
    self.speed = speed
    self.cameraTop = cameraTop
    self.cameraBottom = cameraBottom
  }
}

// MARK: File-Local Types and Palette

private struct SurfaceStation {
  var cx: CGFloat
  var cz: CGFloat
  var ew: Bool
  var fast: Bool = false
  var elevated: Bool = false
}

private struct PortalMarker {
  var cx: CGFloat
  var cz: CGFloat
  var active: Bool
}

private struct SelectionPalette {
  var fill: CGColor
  var stroke: CGColor
  var line: CGColor
}

private let kSRGBSpace: CGColorSpace =
  CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

@inline(__always)
private func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
  CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

@inline(__always)
private func hexColor(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
  let r = CGFloat((hex >> 16) & 0xff) / 255.0
  let g = CGFloat((hex >> 8) & 0xff) / 255.0
  let b = CGFloat(hex & 0xff) / 255.0
  return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

private let kBgOutside = hexColor(0x050a16)
private let kBgDeep = hexColor(0x091124)
private let kBgMid = hexColor(0x0e1b38)
private let kBgGradient: CGGradient? = CGGradient(
  colorsSpace: kSRGBSpace,
  colors: [kBgMid, kBgDeep] as CFArray,
  locations: [0.0, 1.0]
)

private let kWaterFill = rgba(20, 74, 142, 0.56)
private let kShoreStroke = rgba(72, 174, 242, 0.34)
private let kMinorGridStroke = rgba(118, 166, 255, 0.085)
private let kMajorGridStroke = rgba(136, 186, 255, 0.17)
private let kMapFrameStroke = rgba(116, 168, 255, 0.34)

private let kGhostRoadStroke = rgba(92, 128, 194, 0.18)
private let kGhostHighwayStroke = rgba(116, 158, 232, 0.24)
private let kGhostParkFill = rgba(46, 134, 126, 0.13)
private let kGhostBuildingFill = rgba(116, 154, 226, 0.12)
private let kGhostBuildingStroke = rgba(150, 190, 255, 0.20)
private let kGhostLotStroke = rgba(164, 202, 255, 0.16)
private let kGhostBusFill = rgba(92, 186, 255, 0.38)

private let kElevatedCoral = hexColor(0xff9674)
private let kElevatedDash = hexColor(0xfff5d3)
private let kRailCasing = rgba(8, 18, 38, 0.72)
private let kRailCyan = hexColor(0x42c4ff)
private let kFastRailGlow = rgba(30, 236, 212, 0.24)
private let kFastRailBody = hexColor(0x1fe3cc)
private let kFastRailDash = hexColor(0xb8fff6)
private let kSurfaceStationFill = hexColor(0x0c2342)
private let kSurfaceStationCyan = hexColor(0x52d6ff)
private let kSurfaceStationFast = hexColor(0x2ff5df)
private let kSurfaceStationDot = hexColor(0xe6fbff)

private let kMetroGlowOuter = rgba(154, 72, 255, 0.22)
private let kMetroGlowInner = rgba(188, 114, 255, 0.40)
private let kMetroLine = hexColor(0xaa55ff)
private let kMetroCore = rgba(242, 224, 255, 0.72)
private let kMetroTerminus = hexColor(0xc084fc)
private let kMetroJunctionFill = hexColor(0x2d1259)
private let kMetroJunctionStroke = hexColor(0xe4c4ff)
private let kMetroStationGlow = rgba(186, 114, 255, 0.32)
private let kMetroStationFill = hexColor(0x190c36)
private let kMetroStationInner = hexColor(0xc47dff)
private let kWhiteColor = hexColor(0xffffff)

private let kPortalAura = rgba(255, 184, 38, 0.30)
private let kPortalFillActive = hexColor(0x2b1a04)
private let kPortalFillInactive = hexColor(0x1b1307)
private let kPortalStrokeActive = hexColor(0xffbd2e)
private let kPortalStrokeInactive = hexColor(0xc98824)
private let kPortalInnerActive = hexColor(0xffe17d)
private let kPortalInnerInactive = rgba(255, 196, 72, 0.45)

private let kRoutePulseStroke = rgba(228, 186, 255, 0.22)
private let kTrainBodyFast = hexColor(0x2ff5df)
private let kTrainBodyMetro = hexColor(0xf7eeff)
private let kTrainBodyRail = hexColor(0x7ae6ff)
private let kTrainStripeFast = hexColor(0xecfffd)
private let kTrainStripeMetro = hexColor(0x8b3dff)
private let kTrainStripeRail = hexColor(0x0f365e)
private let kTrainBeamFast = rgba(190, 255, 248, 0.26)
private let kTrainBeamMetro = rgba(242, 220, 255, 0.26)
private let kTrainBeamRail = rgba(195, 245, 255, 0.22)

private let kSelPortalGlyph = hexColor(0xffd15c)
private let kSelClearGlyph = rgba(255, 128, 132, 0.85)

private let kPaletteClear = SelectionPalette(
  fill: rgba(255, 92, 98, 0.24),
  stroke: hexColor(0xff646a),
  line: rgba(255, 118, 122, 0.85)
)
private let kPaletteTunnel = SelectionPalette(
  fill: rgba(186, 104, 255, 0.24),
  stroke: hexColor(0xdf9eff),
  line: hexColor(0xe8b8ff)
)
private let kPaletteSubwayStation = SelectionPalette(
  fill: rgba(218, 168, 255, 0.26),
  stroke: hexColor(0xf5e8ff),
  line: hexColor(0xd699ff)
)
private let kPalettePortal = SelectionPalette(
  fill: rgba(255, 192, 56, 0.26),
  stroke: hexColor(0xffd15c),
  line: hexColor(0xffbe38)
)
private let kPaletteRail = SelectionPalette(
  fill: rgba(56, 214, 255, 0.22),
  stroke: hexColor(0x5be6ff),
  line: hexColor(0x7ff0ff)
)
private let kPaletteHighSpeed = SelectionPalette(
  fill: rgba(34, 235, 212, 0.24),
  stroke: hexColor(0x2ff5df),
  line: hexColor(0xa6fff4)
)
private let kPaletteDefault = SelectionPalette(
  fill: rgba(110, 200, 255, 0.20),
  stroke: hexColor(0x8ad8ff),
  line: hexColor(0xa8e3ff)
)

private func selectionPalette(_ tool: Int?) -> SelectionPalette {
  guard let tool = tool else { return kPaletteDefault }
  switch tool {
  case TILE.CLEAR:
    return kPaletteClear
  case TILE.SUBWAY_TUNNEL:
    return kPaletteTunnel
  case TILE.SUBWAY_STATION:
    return kPaletteSubwayStation
  case TILE.PORTAL:
    return kPalettePortal
  case TILE.RAIL, TILE.TRAIN_STATION:
    return kPaletteRail
  case TILE.HIGH_SPEED:
    return kPaletteHighSpeed
  default:
    return kPaletteDefault
  }
}

// MARK: File-Local Tile and Geometry Helpers

@inline(__always)
private func isRoad(_ t: Int) -> Bool {
  t == TILE.ROAD || (t >= TILE.ONE_WAY && t <= TILE.FREEWAY) || t == TILE.MEGA_HIGHWAY
}

@inline(__always)
private func isPark(_ t: Int) -> Bool {
  t == TILE.PARK || t == TILE.BEACH
}

@inline(__always)
private func isDenseLot(_ t: Int, _ level: Int) -> Bool {
  level >= 2 || t == TILE.DENSE_RES || t == TILE.DENSE_COM || t == TILE.DENSE_IND
    || t == TILE.DENSE_MIXED
}

@inline(__always)
private func isAlwaysBuilt(_ t: Int) -> Bool {
  (t >= TILE.POWER && t <= TILE.TRANSIT) || (t >= TILE.COAL && t <= TILE.UNIVERSITY)
}

@inline(__always)
private func isPortalTile(_ city: City, _ i: Int) -> Bool {
  city.under.safe(i) == TILE.PORTAL
    || city.type.safe(i) == TILE.PORTAL
    || city.portals.safe(i) != 0
}

@inline(__always)
private func isActivePortal(_ city: City, _ i: Int) -> Bool {
  city.portals.safe(i) != 0
}

@inline(__always)
private func hasSurfaceRail(_ city: City, _ i: Int) -> Bool {
  let t = city.type.safe(i)
  return t == TILE.RAIL || t == TILE.TRAIN_STATION || city.crossing.safe(i) != 0
}

@inline(__always)
private func isMetroTile(_ city: City, _ i: Int) -> Bool {
  let u = city.under.safe(i)
  return u == TILE.SUBWAY_TUNNEL
    || u == TILE.SUBWAY_STATION
    || u == TILE.PORTAL
    || city.type.safe(i) == TILE.PORTAL
    || city.portals.safe(i) != 0
}

@inline(__always)
private func railConnects(_ city: City, _ i: Int, _ j: Int, _ axis: Int) -> Bool {
  let ci = city.crossing.safe(i)
  if ci != 0 && ci != axis { return false }
  let cj = city.crossing.safe(j)
  if cj != 0 && cj != axis { return false }
  return hasSurfaceRail(city, j) || isPortalTile(city, j)
}

@inline(__always)
private func addRoundRect(
  _ ctx: CGContext,
  x: CGFloat,
  y: CGFloat,
  w: CGFloat,
  h: CGFloat,
  r: CGFloat
) {
  guard w > 0, h > 0 else { return }
  let rad = max(CGFloat(0), min(r, min(w, h) * 0.5))
  let path = CGPath(
    roundedRect: CGRect(x: x, y: y, width: w, height: h),
    cornerWidth: rad,
    cornerHeight: rad,
    transform: nil
  )
  ctx.addPath(path)
}

@inline(__always)
private func addCircle(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
  ctx.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2.0, height: r * 2.0))
}

@inline(__always)
private func addDiamond(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
  ctx.move(to: CGPoint(x: cx, y: cy - r))
  ctx.addLine(to: CGPoint(x: cx + r, y: cy))
  ctx.addLine(to: CGPoint(x: cx, y: cy + r))
  ctx.addLine(to: CGPoint(x: cx - r, y: cy))
  ctx.closePath()
}

/// Appends a quarter-circle arc between the EW and NS edge midpoints of a tile.
/// In CoreGraphics, `clockwise: true` sweeps in the direction of decreasing angle,
/// matching Canvas 2D's `counterclockwise: true` in a top-left-origin context.
@inline(__always)
private func appendQuarterArc(
  _ path: CGMutablePath,
  cx: CGFloat,
  cz: CGFloat,
  scale: CGFloat,
  sx: CGFloat,
  sz: CGFloat
) {
  let arcX = cx + 0.5 * sx * scale
  let arcZ = cz + 0.5 * sz * scale
  let r = 0.5 * scale
  let ewX = cx + 0.5 * sx * scale
  let ewZ = cz
  let aEW: CGFloat = sz > 0 ? -CGFloat.pi * 0.5 : CGFloat.pi * 0.5
  let aNS: CGFloat = sx > 0 ? CGFloat.pi : 0
  path.move(to: CGPoint(x: ewX, y: ewZ))
  path.addArc(
    center: CGPoint(x: arcX, y: arcZ),
    radius: r,
    startAngle: aEW,
    endAngle: aNS,
    clockwise: sx * sz > 0
  )
}

/// Draws an upright `CGImage` into a top-left-origin (flipped) `CGContext`.
@inline(__always)
private func drawUprightImage(_ image: CGImage, in rect: CGRect, context ctx: CGContext) {
  ctx.saveGState()
  ctx.translateBy(x: rect.minX, y: rect.maxY)
  ctx.scaleBy(x: 1.0, y: -1.0)
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
  ctx.restoreGState()
}

private func makeWaterBackdropImage(mask: [UInt8]) -> CGImage? {
  let n = kGridN
  var pixels = [UInt8](repeating: 0, count: n * n * 4)
  // Premultiplied RGBA matching rgba(20, 74, 142, 0.56).
  let a: UInt8 = 143
  let r: UInt8 = 11
  let g: UInt8 = 41
  let b: UInt8 = 80
  for i in 0..<kGridLen where mask[i] != 0 {
    let o = i * 4
    pixels[o] = r
    pixels[o + 1] = g
    pixels[o + 2] = b
    pixels[o + 3] = a
  }
  let data = Data(pixels)
  guard let provider = CGDataProvider(data: data as CFData) else { return nil }
  let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
  return CGImage(
    width: n,
    height: n,
    bitsPerComponent: 8,
    bitsPerPixel: 32,
    bytesPerRow: n * 4,
    space: kSRGBSpace,
    bitmapInfo: bitmapInfo,
    provider: provider,
    decode: nil,
    shouldInterpolate: false,
    intent: .defaultIntent
  )
}

private func resolveViewport(
  size: CGSize,
  displayScale: CGFloat,
  camera: UndergroundCameraState
) -> (w: Double, h: Double, dpr: Double, pw: Int, ph: Int, span: Double, camX: Double, camZ: Double, yaw: Double)? {
  let w = (camera.width.isFinite && camera.width > 0) ? camera.width : Double(size.width)
  let h = (camera.height.isFinite && camera.height > 0) ? camera.height : Double(size.height)
  guard w.isFinite, h.isFinite, w > 0, h > 0 else { return nil }

  let span: Double
  if camera.span.isFinite && camera.span > 0 {
    span = camera.span
  } else if let top = camera.cameraTop, let bottom = camera.cameraBottom,
    top.isFinite, bottom.isFinite
  {
    span = top - bottom
  } else if camera.zoom.isFinite && camera.zoom > 0 {
    span = 20.0 / camera.zoom
  } else {
    span = 20.0
  }
  guard span.isFinite, span > 0 else { return nil }

  let rawDpr = (displayScale.isFinite && displayScale > 0) ? Double(displayScale) : 1.0
  let budgetDpr = sqrt(2_400_000.0 / max(1.0, w * h))
  let dpr = max(1.0, min(rawDpr, min(2.0, budgetDpr)))
  let pw = max(1, Int((w * dpr).rounded()))
  let ph = max(1, Int((h * dpr).rounded()))
  let camX = camera.x.isFinite ? camera.x : Double(kGridN) * 0.5
  let camZ = camera.z.isFinite ? camera.z : Double(kGridN) * 0.5
  let yaw = camera.yaw.isFinite ? camera.yaw : 0.0
  return (w, h, dpr, pw, ph, span, camX, camZ, yaw)
}

private func makeTrainKey(_ trains: [UndergroundTrain]) -> String {
  var parts: [String] = []
  parts.reserveCapacity(trains.count)
  for tr in trains {
    guard tr.x.isFinite, tr.z.isFinite else { continue }
    let hdg = tr.heading.isFinite ? tr.heading : 0.0
    parts.append(
      String(format: "%.3f,%.3f,%.3f,%d", tr.x, tr.z, hdg, tr.fast ? 1 : 0)
    )
  }
  return parts.joined(separator: ";")
}

// MARK: UndergroundRenderer

final class UndergroundRenderer {
  private(set) var visible: Bool

  private weak var lastCity: City?
  private var lastCityToken: Int = 0

  private var cacheContext: CGContext?
  private var cachedBlueprintImage: CGImage?
  private var cacheKey: String = ""
  private var lastPW: Int = 0
  private var lastPH: Int = 0
  private var forceRedraw: Bool = true
  private var lastHadTrains: Bool = false
  private var lastTrainKey: String = ""

  private var waterMask: [UInt8] = [UInt8](repeating: 0, count: kGridLen)
  private weak var waterMaskTerrain: Terrain?
  private var waterBackdropImage: CGImage?

  private var reducedMotion: Bool
  private var motionObserver: NSObjectProtocol?

  init(visible: Bool = true) {
    self.visible = visible
    self.reducedMotion = UIAccessibility.isReduceMotionEnabled
    self.motionObserver = NotificationCenter.default.addObserver(
      forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let self = self else { return }
      self.reducedMotion = UIAccessibility.isReduceMotionEnabled
      self.forceRedraw = true
    }
  }

  deinit {
    if let observer = motionObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  func refreshWaterMask(_ city: City? = nil) {
    let terrain = terrainOf(city)
    for z in 0..<kGridN {
      let row = z * kGridN
      for x in 0..<kGridN {
        waterMask[row + x] = terrain.water(x, z) ? 1 : 0
      }
    }
    waterMaskTerrain = terrain
    waterBackdropImage = makeWaterBackdropImage(mask: waterMask)
    cacheKey = ""
    cachedBlueprintImage = nil
    forceRedraw = true
  }

  func show(_ visible: Bool) {
    if self.visible == visible { return }
    self.visible = visible
    if visible {
      forceRedraw = true
    } else {
      cacheKey = ""
      cachedBlueprintImage = nil
      lastTrainKey = ""
      lastHadTrains = false
    }
  }

  func invalidate() {
    cacheKey = ""
    cachedBlueprintImage = nil
    forceRedraw = true
  }

  func destroy() {
    if let observer = motionObserver {
      NotificationCenter.default.removeObserver(observer)
      motionObserver = nil
    }
    cacheContext = nil
    cachedBlueprintImage = nil
    waterBackdropImage = nil
    waterMaskTerrain = nil
    cacheKey = ""
    lastPW = 0
    lastPH = 0
    lastHadTrains = false
    lastTrainKey = ""
  }

  private func cityToken(for city: City) -> Int {
    if lastCity !== city {
      lastCity = city
      lastCityToken &+= 1
    }
    return lastCityToken
  }

  private func makeCacheKey(
    pw: Int,
    ph: Int,
    dpr: Double,
    camX: Double,
    camZ: Double,
    span: Double,
    yaw: Double,
    city: City,
    selection: [Int],
    tool: Int?
  ) -> String {
    let token = cityToken(for: city)
    let terrainId = city.terrainId.isEmpty ? "azure" : city.terrainId
    let toolLabel = tool.map { String($0) } ?? "nil"
    let selKey: String
    if selection.isEmpty {
      selKey = "\(toolLabel):"
    } else {
      selKey = "\(toolLabel):" + selection.map { String($0) }.joined(separator: ",")
    }
    let dprStr = String(format: "%.3f", dpr)
    return "\(pw)x\(ph)@\(dprStr)|\(camX)|\(camZ)|\(span)|\(yaw)|\(token):\(terrainId):\(city.revision)|\(selKey)"
  }

  /// Returns `true` when the next frame differs from the previously rendered frame.
  /// Lets hosting views skip redundant `setNeedsDisplay()` calls while idle or paused.
  func needsRedraw(
    size: CGSize,
    displayScale: CGFloat = 2.0,
    camera: UndergroundCameraState,
    city: City?,
    selection: [Int] = [],
    tool: Int? = nil,
    trains: [UndergroundTrain] = []
  ) -> Bool {
    guard visible, let city = city else { return false }
    if forceRedraw || cachedBlueprintImage == nil { return true }
    guard let vp = resolveViewport(size: size, displayScale: displayScale, camera: camera) else {
      return false
    }
    if vp.pw != lastPW || vp.ph != lastPH { return true }
    if waterMaskTerrain !== city.terrain { return true }
    let key = makeCacheKey(
      pw: vp.pw,
      ph: vp.ph,
      dpr: vp.dpr,
      camX: vp.camX,
      camZ: vp.camZ,
      span: vp.span,
      yaw: vp.yaw,
      city: city,
      selection: selection,
      tool: tool
    )
    if key != cacheKey { return true }
    if trains.isEmpty {
      return lastHadTrains
    }
    let reduced = camera.reduced || reducedMotion
    let paused = camera.paused || camera.speed == 0
    if paused || reduced {
      return !lastHadTrains || makeTrainKey(trains) != lastTrainKey
    }
    return true
  }

  /// Renders the underground blueprint and animated trains into a top-left-origin `CGContext`
  /// sized in points (`size`).
  func draw(
    in ctx: CGContext,
    size: CGSize,
    displayScale: CGFloat = 2.0,
    camera: UndergroundCameraState,
    city: City?,
    time: Double = 0,
    selection: [Int] = [],
    tool: Int? = nil,
    trains: [UndergroundTrain] = [],
    routes: [UndergroundRoute] = []
  ) {
    guard visible, let city = city else { return }
    guard let vp = resolveViewport(size: size, displayScale: displayScale, camera: camera) else {
      return
    }

    let w = CGFloat(vp.w)
    let h = CGFloat(vp.h)
    let dpr = CGFloat(vp.dpr)
    let pw = vp.pw
    let ph = vp.ph

    if pw != lastPW || ph != lastPH || cacheContext == nil {
      let bitmapInfo =
        CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      cacheContext = CGContext(
        data: nil,
        width: pw,
        height: ph,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: kSRGBSpace,
        bitmapInfo: bitmapInfo
      )
      lastPW = pw
      lastPH = ph
      cacheKey = ""
      cachedBlueprintImage = nil
      forceRedraw = true
    }

    let scaleD = vp.h / vp.span
    let halfW = (vp.w * 0.5) / scaleD
    let halfH = (vp.h * 0.5) / scaleD
    let maxCoord = Double(kGridN - 1)
    let x0 = Int(clamp(floor(vp.camX - halfW - 1.5), 0.0, Double(kGridN)))
    let x1 = Int(clamp(ceil(vp.camX + halfW + 1.5), -1.0, maxCoord))
    let z0 = Int(clamp(floor(vp.camZ - halfH - 1.5), 0.0, Double(kGridN)))
    let z1 = Int(clamp(ceil(vp.camZ + halfH + 1.5), -1.0, maxCoord))

    if waterMaskTerrain !== city.terrain {
      refreshWaterMask(city)
    }

    let nextKey = makeCacheKey(
      pw: pw,
      ph: ph,
      dpr: vp.dpr,
      camX: vp.camX,
      camZ: vp.camZ,
      span: vp.span,
      yaw: vp.yaw,
      city: city,
      selection: selection,
      tool: tool
    )

    let scale = CGFloat(scaleD)
    let originX = w * 0.5 - CGFloat(vp.camX) * scale
    let originY = h * 0.5 - CGFloat(vp.camZ) * scale

    if nextKey != cacheKey || cachedBlueprintImage == nil {
      if let cacheCtx = cacheContext {
        cacheCtx.saveGState()
        // Flip raw Quartz bottom-left bitmap coordinates to top-left logical points.
        cacheCtx.translateBy(x: 0, y: CGFloat(ph))
        cacheCtx.scaleBy(x: dpr, y: -dpr)
        renderBlueprint(
          cacheCtx,
          w: w,
          h: h,
          scale: scale,
          originX: originX,
          originY: originY,
          x0: x0,
          x1: x1,
          z0: z0,
          z1: z1,
          city: city,
          selection: selection,
          tool: tool
        )
        cacheCtx.restoreGState()
        cachedBlueprintImage = cacheCtx.makeImage()
        cacheKey = nextKey
      }
    }

    if let blueprint = cachedBlueprintImage {
      drawUprightImage(blueprint, in: CGRect(x: 0, y: 0, width: w, height: h), context: ctx)
    } else {
      ctx.saveGState()
      renderBlueprint(
        ctx,
        w: w,
        h: h,
        scale: scale,
        originX: originX,
        originY: originY,
        x0: x0,
        x1: x1,
        z0: z0,
        z1: z1,
        city: city,
        selection: selection,
        tool: tool
      )
      ctx.restoreGState()
    }

    if trains.isEmpty {
      lastHadTrains = false
      lastTrainKey = ""
      forceRedraw = false
      return
    }

    let reduced = camera.reduced || reducedMotion
    let paused = camera.paused || camera.speed == 0
    let trainKey = (paused || reduced) ? makeTrainKey(trains) : ""

    ctx.saveGState()
    drawTrains(
      ctx,
      trains: trains,
      routes: routes,
      city: city,
      scale: scale,
      originX: originX,
      originY: originY,
      minX: x0 - 1,
      maxX: x1 + 1,
      minZ: z0 - 1,
      maxZ: z1 + 1,
      time: time,
      reduced: reduced,
      paused: paused
    )
    ctx.restoreGState()

    lastHadTrains = true
    lastTrainKey = trainKey
    forceRedraw = false
  }

  // MARK: Blueprint Rendering

  private func renderBlueprint(
    _ ctx: CGContext,
    w: CGFloat,
    h: CGFloat,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    x0: Int,
    x1: Int,
    z0: Int,
    z1: Int,
    city: City,
    selection: [Int],
    tool: Int?
  ) {
    // 1. Navy / dark indigo blueprint background.
    ctx.setFillColor(kBgOutside)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

    let mapLeft = originX - 0.5 * scale
    let mapTop = originY - 0.5 * scale
    let mapSize = CGFloat(kGridN) * scale
    let mapRect = CGRect(x: mapLeft, y: mapTop, width: mapSize, height: mapSize)

    ctx.saveGState()
    ctx.clip(to: mapRect)

    if let grad = kBgGradient {
      let center = CGPoint(x: w * 0.5, y: h * 0.5)
      ctx.drawRadialGradient(
        grad,
        startCenter: center,
        startRadius: min(w, h) * 0.08,
        endCenter: center,
        endRadius: hypot(w, h) * 0.62,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      )
    } else {
      ctx.setFillColor(kBgDeep)
      ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    }

    // 2. Blue water silhouette (cached terrain CGImage) + crisp shoreline contour.
    if let backdrop = waterBackdropImage {
      ctx.saveGState()
      ctx.interpolationQuality = .none
      drawUprightImage(backdrop, in: mapRect, context: ctx)
      ctx.restoreGState()
    } else if x0 <= x1 && z0 <= z1 {
      ctx.beginPath()
      for z in z0...z1 {
        let row = z * kGridN
        let py = originY + (CGFloat(z) - 0.5) * scale
        for x in x0...x1 where waterMask[row + x] != 0 {
          ctx.addRect(
            CGRect(
              x: originX + (CGFloat(x) - 0.5) * scale,
              y: py,
              width: scale + 0.5,
              height: scale + 0.5
            )
          )
        }
      }
      ctx.setFillColor(kWaterFill)
      ctx.fillPath()
    }

    if x0 <= x1 && z0 <= z1 {
      ctx.beginPath()
      for z in z0...z1 {
        let row = z * kGridN
        let py0 = originY + (CGFloat(z) - 0.5) * scale
        let py1 = py0 + scale
        for x in x0...x1 {
          if waterMask[row + x] == 0 { continue }
          let px0 = originX + (CGFloat(x) - 0.5) * scale
          let px1 = px0 + scale
          if x > 0 && waterMask[row + x - 1] == 0 {
            ctx.move(to: CGPoint(x: px0, y: py0))
            ctx.addLine(to: CGPoint(x: px0, y: py1))
          }
          if x < kGridN - 1 && waterMask[row + x + 1] == 0 {
            ctx.move(to: CGPoint(x: px1, y: py0))
            ctx.addLine(to: CGPoint(x: px1, y: py1))
          }
          if z > 0 && waterMask[row - kGridN + x] == 0 {
            ctx.move(to: CGPoint(x: px0, y: py0))
            ctx.addLine(to: CGPoint(x: px1, y: py0))
          }
          if z < kGridN - 1 && waterMask[row + kGridN + x] == 0 {
            ctx.move(to: CGPoint(x: px0, y: py1))
            ctx.addLine(to: CGPoint(x: px1, y: py1))
          }
        }
      }
      ctx.setStrokeColor(kShoreStroke)
      ctx.setLineWidth(max(CGFloat(1), min(CGFloat(2), scale * 0.06)))
      ctx.strokePath()

      // 3. Subtle blueprint grid.
      let gx0 = originX + (CGFloat(x0) - 0.5) * scale
      let gx1 = originX + (CGFloat(x1) + 0.5) * scale
      let gz0 = originY + (CGFloat(z0) - 0.5) * scale
      let gz1 = originY + (CGFloat(z1) + 0.5) * scale

      if scale >= 9 {
        ctx.beginPath()
        for x in x0...(x1 + 1) {
          let px = originX + (CGFloat(x) - 0.5) * scale
          ctx.move(to: CGPoint(x: px, y: gz0))
          ctx.addLine(to: CGPoint(x: px, y: gz1))
        }
        for z in z0...(z1 + 1) {
          let pz = originY + (CGFloat(z) - 0.5) * scale
          ctx.move(to: CGPoint(x: gx0, y: pz))
          ctx.addLine(to: CGPoint(x: gx1, y: pz))
        }
        ctx.setStrokeColor(kMinorGridStroke)
        ctx.setLineWidth(1)
        ctx.strokePath()
      }

      if scale >= 3.2 {
        ctx.beginPath()
        let mx0 = Int(ceil(Double(x0) / 8.0)) * 8
        let mz0 = Int(ceil(Double(z0) / 8.0)) * 8
        for x in stride(from: mx0, through: x1 + 1, by: 8) {
          let px = originX + (CGFloat(x) - 0.5) * scale
          ctx.move(to: CGPoint(x: px, y: gz0))
          ctx.addLine(to: CGPoint(x: px, y: gz1))
        }
        for z in stride(from: mz0, through: z1 + 1, by: 8) {
          let pz = originY + (CGFloat(z) - 0.5) * scale
          ctx.move(to: CGPoint(x: gx0, y: pz))
          ctx.addLine(to: CGPoint(x: gx1, y: pz))
        }
        ctx.setStrokeColor(kMajorGridStroke)
        ctx.setLineWidth(1)
        ctx.strokePath()
      }

      // 4. Ghost surface roads and buildings.
      drawGhostSurface(
        ctx, city: city, scale: scale, originX: originX, originY: originY,
        x0: x0, x1: x1, z0: z0, z1: z1
      )

      // 5. Surface rail tracks, elevated rail, and high-speed route (before metro overlap).
      drawSurfaceRail(
        ctx, city: city, scale: scale, originX: originX, originY: originY,
        x0: x0, x1: x1, z0: z0, z1: z1
      )

      // 6. Underground metro network (knockout casing, glow, centerline, stations, portals).
      drawSubwayNetwork(
        ctx, city: city, scale: scale, originX: originX, originY: originY,
        x0: x0, x1: x1, z0: z0, z1: z1
      )
    }

    // 7. Active construction selection and tool preview.
    if !selection.isEmpty {
      drawSelection(
        ctx, scale: scale, originX: originX, originY: originY,
        selection: selection, tool: tool
      )
    }

    ctx.restoreGState()

    // Crisp city map perimeter frame.
    ctx.setStrokeColor(kMapFrameStroke)
    ctx.setLineWidth(1.5)
    ctx.stroke(mapRect)
  }

  // MARK: Ghost Surface

  private func drawGhostSurface(
    _ ctx: CGContext,
    city: City,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    x0: Int,
    x1: Int,
    z0: Int,
    z1: Int
  ) {
    let type = city.type
    let over = city.over
    let level = city.level
    let bus = city.bus

    let roadW = max(CGFloat(2), scale * 0.44)
    let highwayW = max(CGFloat(2.6), scale * 0.58)

    func drawRoadPass(_ highCap: Bool) {
      ctx.beginPath()
      for z in z0...z1 {
        let row = z * kGridN
        let cz = originY + CGFloat(z) * scale
        for x in x0...x1 {
          let i = row + x
          let t = Int(type[i])
          let ov = Int(over[i]) == TILE.ELEVATED_FREEWAY
          if !isRoad(t) && !ov { continue }
          let isHigh = ov || t == TILE.AVENUE || t == TILE.FREEWAY
          if isHigh != highCap { continue }

          let cx = originX + CGFloat(x) * scale
          let hasE =
            x < kGridN - 1
            && (isRoad(Int(type[i + 1])) || Int(over[i + 1]) == TILE.ELEVATED_FREEWAY)
          let hasW =
            x > 0
            && (isRoad(Int(type[i - 1])) || Int(over[i - 1]) == TILE.ELEVATED_FREEWAY)
          let hasS =
            z < kGridN - 1
            && (isRoad(Int(type[i + kGridN])) || Int(over[i + kGridN]) == TILE.ELEVATED_FREEWAY)
          let hasN =
            z > 0
            && (isRoad(Int(type[i - kGridN])) || Int(over[i - kGridN]) == TILE.ELEVATED_FREEWAY)

          if !hasE && !hasW && !hasS && !hasN {
            ctx.move(to: CGPoint(x: cx - 0.35 * scale, y: cz))
            ctx.addLine(to: CGPoint(x: cx + 0.35 * scale, y: cz))
            continue
          }
          if hasE {
            ctx.move(to: CGPoint(x: cx, y: cz))
            ctx.addLine(to: CGPoint(x: cx + 0.5 * scale, y: cz))
          }
          if hasW {
            ctx.move(to: CGPoint(x: cx, y: cz))
            ctx.addLine(to: CGPoint(x: cx - 0.5 * scale, y: cz))
          }
          if hasS {
            ctx.move(to: CGPoint(x: cx, y: cz))
            ctx.addLine(to: CGPoint(x: cx, y: cz + 0.5 * scale))
          }
          if hasN {
            ctx.move(to: CGPoint(x: cx, y: cz))
            ctx.addLine(to: CGPoint(x: cx, y: cz - 0.5 * scale))
          }
        }
      }
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      ctx.setLineWidth(highCap ? highwayW : roadW)
      ctx.setStrokeColor(highCap ? kGhostHighwayStroke : kGhostRoadStroke)
      ctx.strokePath()
    }

    drawRoadPass(false)
    drawRoadPass(true)

    let pad = scale * 0.11
    let boxSize = max(CGFloat(1), scale - pad * 2.0)
    let innerPad = scale * 0.25
    let innerSize = max(CGFloat(1), scale - innerPad * 2.0)

    // Parks and beaches.
    ctx.beginPath()
    for z in z0...z1 {
      let row = z * kGridN
      let py = originY + (CGFloat(z) - 0.5) * scale + pad
      for x in x0...x1 {
        if !isPark(Int(type[row + x])) { continue }
        ctx.addRect(
          CGRect(
            x: originX + (CGFloat(x) - 0.5) * scale + pad,
            y: py,
            width: boxSize,
            height: boxSize
          )
        )
      }
    }
    ctx.setFillColor(kGhostParkFill)
    ctx.fillPath()

    // Built structures and landmarks.
    ctx.beginPath()
    for z in z0...z1 {
      let row = z * kGridN
      let py = originY + (CGFloat(z) - 0.5) * scale + pad
      for x in x0...x1 {
        let i = row + x
        let t = Int(type[i])
        if t == 0 || isRoad(t) || isPark(t) || t == TILE.RAIL || t == TILE.TRAIN_STATION
          || t == TILE.PORTAL
        {
          continue
        }
        if !(level[i] > 0 || isAlwaysBuilt(t)) { continue }
        ctx.addRect(
          CGRect(
            x: originX + (CGFloat(x) - 0.5) * scale + pad,
            y: py,
            width: boxSize,
            height: boxSize
          )
        )
      }
    }
    ctx.setFillColor(kGhostBuildingFill)
    if scale >= 7 {
      ctx.setStrokeColor(kGhostBuildingStroke)
      ctx.setLineWidth(1)
      ctx.drawPath(using: .fillStroke)
    } else {
      ctx.fillPath()
    }

    // Empty zoned lots and tall tower inner cores.
    if scale >= 9 {
      ctx.beginPath()
      for z in z0...z1 {
        let row = z * kGridN
        let baseY = originY + (CGFloat(z) - 0.5) * scale
        for x in x0...x1 {
          let i = row + x
          let t = Int(type[i])
          if t == 0 || isRoad(t) || isPark(t) || t == TILE.RAIL || t == TILE.TRAIN_STATION
            || t == TILE.PORTAL
          {
            continue
          }
          let lv = Int(level[i])
          let baseX = originX + (CGFloat(x) - 0.5) * scale
          if lv == 0 && !isAlwaysBuilt(t) {
            ctx.addRect(CGRect(x: baseX + pad, y: baseY + pad, width: boxSize, height: boxSize))
          } else if isDenseLot(t, lv) {
            ctx.addRect(
              CGRect(x: baseX + innerPad, y: baseY + innerPad, width: innerSize, height: innerSize)
            )
          }
        }
      }
      ctx.setStrokeColor(kGhostLotStroke)
      ctx.setLineWidth(1)
      ctx.strokePath()
    }

    // Subtle bus stop dots on ghost roads when zoomed in.
    if scale >= 12 {
      ctx.beginPath()
      let r = clamp(scale * 0.09, 1.5, 3.0)
      for z in z0...z1 {
        let row = z * kGridN
        let cz = originY + CGFloat(z) * scale
        for x in x0...x1 where bus[row + x] != 0 {
          addCircle(ctx, cx: originX + CGFloat(x) * scale, cy: cz, r: r)
        }
      }
      ctx.setFillColor(kGhostBusFill)
      ctx.fillPath()
    }
  }

  // MARK: Surface, Elevated, and High-Speed Rail

  private func drawSurfaceRail(
    _ ctx: CGContext,
    city: City,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    x0: Int,
    x1: Int,
    z0: Int,
    z1: Int
  ) {
    var stations: [SurfaceStation] = []

    func traceRailSegments(_ fastOnly: Bool) -> CGMutablePath {
      let path = CGMutablePath()
      for z in z0...z1 {
        let row = z * kGridN
        let cz = originY + CGFloat(z) * scale
        for x in x0...x1 {
          let i = row + x
          let railHere = hasSurfaceRail(city, i)
          let portalHere = isPortalTile(city, i)
          if !railHere && !portalHere { continue }

          let cx = originX + CGFloat(x) * scale
          // A portal with no adjacent surface rail does not emit a surface stub.
          if !railHere && portalHere {
            let pE =
              x < kGridN - 1 && hasSurfaceRail(city, i + 1) && railConnects(city, i, i + 1, 1)
            let pW = x > 0 && hasSurfaceRail(city, i - 1) && railConnects(city, i, i - 1, 1)
            let pS =
              z < kGridN - 1 && hasSurfaceRail(city, i + kGridN)
              && railConnects(city, i, i + kGridN, 2)
            let pN =
              z > 0 && hasSurfaceRail(city, i - kGridN) && railConnects(city, i, i - kGridN, 2)
            func drawStub(_ ok: Bool, _ j: Int, _ dx: CGFloat, _ dz: CGFloat) {
              if !ok { return }
              let nbrFast = city.fast.safe(j) != 0 || city.fast.safe(i) != 0
              if nbrFast != fastOnly { return }
              path.move(to: CGPoint(x: cx, y: cz))
              path.addLine(to: CGPoint(x: cx + dx * 0.5 * scale, y: cz + dz * 0.5 * scale))
            }
            drawStub(pE, i + 1, 1, 0)
            drawStub(pW, i - 1, -1, 0)
            drawStub(pS, i + kGridN, 0, 1)
            drawStub(pN, i - kGridN, 0, -1)
            continue
          }

          let isFast = city.fast.safe(i) != 0
          if isFast != fastOnly { continue }

          let nE = x < kGridN - 1 && railConnects(city, i, i + 1, 1)
          let nW = x > 0 && railConnects(city, i, i - 1, 1)
          let nS = z < kGridN - 1 && railConnects(city, i, i + kGridN, 2)
          let nN = z > 0 && railConnects(city, i, i - kGridN, 2)

          let t = Int(city.type[i])
          if t == TILE.TRAIN_STATION {
            stations.append(
              SurfaceStation(cx: cx, cz: cz, ew: nE || nW || !(nS || nN), fast: fastOnly || isFast)
            )
          }

          let deg = (nE ? 1 : 0) + (nW ? 1 : 0) + (nS ? 1 : 0) + (nN ? 1 : 0)
          if deg == 2 && t == TILE.RAIL && city.crossing.safe(i) == 0 && nE != nW && nS != nN {
            appendQuarterArc(path, cx: cx, cz: cz, scale: scale, sx: nE ? 1 : -1, sz: nS ? 1 : -1)
          } else if deg == 2 && nE && nW {
            path.move(to: CGPoint(x: cx - 0.5 * scale, y: cz))
            path.addLine(to: CGPoint(x: cx + 0.5 * scale, y: cz))
          } else if deg == 2 && nS && nN {
            path.move(to: CGPoint(x: cx, y: cz - 0.5 * scale))
            path.addLine(to: CGPoint(x: cx, y: cz + 0.5 * scale))
          } else if deg == 0 {
            let cross = city.crossing.safe(i)
            if cross == 2 {
              path.move(to: CGPoint(x: cx, y: cz - 0.36 * scale))
              path.addLine(to: CGPoint(x: cx, y: cz + 0.36 * scale))
            } else {
              path.move(to: CGPoint(x: cx - 0.36 * scale, y: cz))
              path.addLine(to: CGPoint(x: cx + 0.36 * scale, y: cz))
            }
          } else {
            if nE {
              path.move(to: CGPoint(x: cx, y: cz))
              path.addLine(to: CGPoint(x: cx + 0.5 * scale, y: cz))
            }
            if nW {
              path.move(to: CGPoint(x: cx, y: cz))
              path.addLine(to: CGPoint(x: cx - 0.5 * scale, y: cz))
            }
            if nS {
              path.move(to: CGPoint(x: cx, y: cz))
              path.addLine(to: CGPoint(x: cx, y: cz + 0.5 * scale))
            }
            if nN {
              path.move(to: CGPoint(x: cx, y: cz))
              path.addLine(to: CGPoint(x: cx, y: cz - 0.5 * scale))
            }
          }
        }
      }
      return path
    }

    // Trace elevated track from the service graph. At a ramp, continue to
    // the center of the adjoining surface tile, never to an unrelated line below.
    let elevatedPath = CGMutablePath()
    let elevatedBase = 2 * kGridLen
    for z in z0...z1 {
      let row = z * kGridN
      let cz = originY + CGFloat(z) * scale
      for x in x0...x1 {
        let i = row + x
        let via = Int(city.viaduct[i])
        if via == 0 { continue }
        let cx = originX + CGFloat(x) * scale
        let neighbors = city.railGraph?[elevatedBase + i] ?? []
        if via == TILE.TRAIN_STATION {
          let ew = neighbors.contains { ($0 % kGridN) != x }
          stations.append(SurfaceStation(cx: cx, cz: cz, ew: ew, elevated: true))
        }
        for j in neighbors {
          let k = j % kGridLen
          if j >= elevatedBase && k < i { continue }
          elevatedPath.move(to: CGPoint(x: cx, y: cz))
          elevatedPath.addLine(
            to: CGPoint(
              x: originX + CGFloat(k % kGridN) * scale,
              y: originY + CGFloat(k / kGridN) * scale
            )
          )
        }
        if neighbors.isEmpty {
          elevatedPath.move(to: CGPoint(x: cx - scale * 0.3, y: cz))
          elevatedPath.addLine(to: CGPoint(x: cx + scale * 0.3, y: cz))
        }
      }
    }
    if !elevatedPath.isEmpty {
      ctx.saveGState()
      let baseW = clamp(scale * 0.16, 2.0, 6.0)
      ctx.setLineWidth(baseW)
      ctx.setStrokeColor(kElevatedCoral)
      ctx.addPath(elevatedPath)
      ctx.strokePath()

      let dash = max(CGFloat(0.01), scale * 0.21)
      ctx.setLineDash(phase: 0, lengths: [dash, dash])
      ctx.setLineWidth(baseW * 0.36)
      ctx.setStrokeColor(kElevatedDash)
      ctx.addPath(elevatedPath)
      ctx.strokePath()
      ctx.restoreGState()
    }

    // Standard surface rail: dashed blue/cyan.
    let standardPath = traceRailSegments(false)
    if !standardPath.isEmpty {
      ctx.saveGState()
      ctx.setLineCap(.butt)
      ctx.setLineJoin(.round)
      ctx.setStrokeColor(kRailCasing)
      ctx.setLineWidth(clamp(scale * 0.24, 3.0, 7.0))
      ctx.addPath(standardPath)
      ctx.strokePath()

      ctx.setLineDash(
        phase: -0.14 * scale,
        lengths: [max(CGFloat(0.01), 0.28 * scale), max(CGFloat(0.01), 0.22 * scale)]
      )
      ctx.setStrokeColor(kRailCyan)
      ctx.setLineWidth(clamp(scale * 0.135, 1.8, 4.2))
      ctx.addPath(standardPath)
      ctx.strokePath()
      ctx.restoreGState()
    }

    // High-speed rail: vivid turquoise route with aqua highlights.
    let fastPath = traceRailSegments(true)
    if !fastPath.isEmpty {
      ctx.saveGState()
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      ctx.setStrokeColor(kFastRailGlow)
      ctx.setLineWidth(clamp(scale * 0.36, 4.2, 11.0))
      ctx.addPath(fastPath)
      ctx.strokePath()

      ctx.setStrokeColor(kFastRailBody)
      ctx.setLineWidth(clamp(scale * 0.18, 2.4, 5.6))
      ctx.addPath(fastPath)
      ctx.strokePath()

      ctx.setLineDash(
        phase: -0.14 * scale,
        lengths: [max(CGFloat(0.01), 0.28 * scale), max(CGFloat(0.01), 0.22 * scale)]
      )
      ctx.setStrokeColor(kFastRailDash)
      ctx.setLineWidth(clamp(scale * 0.068, 1.0, 2.2))
      ctx.addPath(fastPath)
      ctx.strokePath()
      ctx.restoreGState()
    }

    // Surface and elevated train stations (rounded platform pills).
    if !stations.isEmpty {
      let len = clamp(scale * 0.72, 7.0, 24.0)
      let wid = clamp(scale * 0.38, 4.5, 13.0)
      let strokeW = clamp(scale * 0.08, 1.3, 2.6)
      let dotR = clamp(scale * 0.11, 1.5, 3.8)
      for st in stations {
        let sw = st.ew ? len : wid
        let sh = st.ew ? wid : len
        let r = min(sw, sh) * 0.35

        ctx.saveGState()
        ctx.beginPath()
        addRoundRect(ctx, x: st.cx - sw * 0.5, y: st.cz - sh * 0.5, w: sw, h: sh, r: r)
        ctx.setFillColor(kSurfaceStationFill)
        ctx.setLineWidth(strokeW)
        ctx.setStrokeColor(
          st.elevated ? kElevatedCoral : (st.fast ? kSurfaceStationFast : kSurfaceStationCyan)
        )
        ctx.drawPath(using: .fillStroke)

        ctx.beginPath()
        addCircle(ctx, cx: st.cx, cy: st.cz, r: dotR)
        ctx.setFillColor(kSurfaceStationDot)
        ctx.fillPath()
        ctx.restoreGState()
      }
    }
  }

  // MARK: Subway Network and Portals

  private func drawSubwayNetwork(
    _ ctx: CGContext,
    city: City,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    x0: Int,
    x1: Int,
    z0: Int,
    z1: Int
  ) {
    var stations: [CGPoint] = []
    var portals: [PortalMarker] = []
    var junctions: [CGPoint] = []
    var termini: [CGPoint] = []

    let metroPath = CGMutablePath()
    for z in z0...z1 {
      let row = z * kGridN
      let cz = originY + CGFloat(z) * scale
      for x in x0...x1 {
        let i = row + x
        if !isMetroTile(city, i) { continue }

        let cx = originX + CGFloat(x) * scale
        let u = Int(city.under[i])
        let portal = isPortalTile(city, i)
        let station = u == TILE.SUBWAY_STATION

        if portal {
          portals.append(PortalMarker(cx: cx, cz: cz, active: isActivePortal(city, i)))
        } else if station {
          stations.append(CGPoint(x: cx, y: cz))
        }

        let nE = x < kGridN - 1 && isMetroTile(city, i + 1)
        let nW = x > 0 && isMetroTile(city, i - 1)
        let nS = z < kGridN - 1 && isMetroTile(city, i + kGridN)
        let nN = z > 0 && isMetroTile(city, i - kGridN)
        let deg = (nE ? 1 : 0) + (nW ? 1 : 0) + (nS ? 1 : 0) + (nN ? 1 : 0)

        if !station && !portal {
          if deg >= 3 {
            junctions.append(CGPoint(x: cx, y: cz))
          } else if deg <= 1 {
            termini.append(CGPoint(x: cx, y: cz))
          }
        }

        if deg == 2 && u == TILE.SUBWAY_TUNNEL && !portal && nE != nW && nS != nN {
          appendQuarterArc(
            metroPath, cx: cx, cz: cz, scale: scale, sx: nE ? 1 : -1, sz: nS ? 1 : -1
          )
        } else if deg == 2 && nE && nW {
          metroPath.move(to: CGPoint(x: cx - 0.5 * scale, y: cz))
          metroPath.addLine(to: CGPoint(x: cx + 0.5 * scale, y: cz))
        } else if deg == 2 && nS && nN {
          metroPath.move(to: CGPoint(x: cx, y: cz - 0.5 * scale))
          metroPath.addLine(to: CGPoint(x: cx, y: cz + 0.5 * scale))
        } else if deg == 0 && !station && !portal {
          metroPath.move(to: CGPoint(x: cx - 0.24 * scale, y: cz))
          metroPath.addLine(to: CGPoint(x: cx + 0.24 * scale, y: cz))
        } else {
          if nE {
            metroPath.move(to: CGPoint(x: cx, y: cz))
            metroPath.addLine(to: CGPoint(x: cx + 0.5 * scale, y: cz))
          }
          if nW {
            metroPath.move(to: CGPoint(x: cx, y: cz))
            metroPath.addLine(to: CGPoint(x: cx - 0.5 * scale, y: cz))
          }
          if nS {
            metroPath.move(to: CGPoint(x: cx, y: cz))
            metroPath.addLine(to: CGPoint(x: cx, y: cz + 0.5 * scale))
          }
          if nN {
            metroPath.move(to: CGPoint(x: cx, y: cz))
            metroPath.addLine(to: CGPoint(x: cx, y: cz - 0.5 * scale))
          }
        }
      }
    }

    if !metroPath.isEmpty {
      ctx.saveGState()
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)

      // Knockout casing clears surface tracks and ghost roads before metro overlap.
      ctx.setStrokeColor(kBgDeep)
      ctx.setLineWidth(clamp(scale * 0.48, 5.2, 14.5))
      ctx.addPath(metroPath)
      ctx.strokePath()

      // Multi-pass vivid purple edge glow.
      ctx.setStrokeColor(kMetroGlowOuter)
      ctx.setLineWidth(clamp(scale * 0.58, 6.8, 18.0))
      ctx.addPath(metroPath)
      ctx.strokePath()

      ctx.setStrokeColor(kMetroGlowInner)
      ctx.setLineWidth(clamp(scale * 0.36, 4.4, 11.5))
      ctx.addPath(metroPath)
      ctx.strokePath()

      // Thick vivid purple subway centerline.
      ctx.setStrokeColor(kMetroLine)
      ctx.setLineWidth(clamp(scale * 0.22, 2.7, 7.2))
      ctx.addPath(metroPath)
      ctx.strokePath()

      // Crisp luminous lavender core.
      ctx.setStrokeColor(kMetroCore)
      ctx.setLineWidth(clamp(scale * 0.072, 1.0, 2.3))
      ctx.addPath(metroPath)
      ctx.strokePath()
      ctx.restoreGState()
    }

    // Terminus caps.
    if !termini.isEmpty {
      let rTerm = clamp(scale * 0.14, 2.0, 4.6)
      ctx.beginPath()
      for t in termini {
        addCircle(ctx, cx: t.x, cy: t.y, r: rTerm)
      }
      ctx.setFillColor(kMetroTerminus)
      ctx.fillPath()
    }

    // Branch and junction nodes.
    if !junctions.isEmpty {
      let rOut = clamp(scale * 0.24, 3.2, 7.5)
      let rIn = clamp(scale * 0.11, 1.5, 3.6)
      ctx.beginPath()
      for j in junctions {
        addCircle(ctx, cx: j.x, cy: j.y, r: rOut)
      }
      ctx.setFillColor(kMetroJunctionFill)
      ctx.setLineWidth(clamp(scale * 0.07, 1.2, 2.4))
      ctx.setStrokeColor(kMetroJunctionStroke)
      ctx.drawPath(using: .fillStroke)

      ctx.beginPath()
      for j in junctions {
        addCircle(ctx, cx: j.x, cy: j.y, r: rIn)
      }
      ctx.setFillColor(kWhiteColor)
      ctx.fillPath()
    }

    // Distinct bright white / violet double-ring subway stations.
    if !stations.isEmpty {
      let rOuter = clamp(scale * 0.37, 4.8, 12.2)
      let rInner = clamp(scale * 0.21, 2.7, 6.8)
      let rCore = clamp(scale * 0.085, 1.2, 2.8)

      ctx.beginPath()
      for st in stations {
        addCircle(ctx, cx: st.x, cy: st.y, r: rOuter + 3.5)
      }
      ctx.setFillColor(kMetroStationGlow)
      ctx.fillPath()

      ctx.beginPath()
      for st in stations {
        addCircle(ctx, cx: st.x, cy: st.y, r: rOuter + 1.5)
      }
      ctx.setFillColor(kBgDeep)
      ctx.fillPath()

      ctx.beginPath()
      for st in stations {
        addCircle(ctx, cx: st.x, cy: st.y, r: rOuter)
      }
      ctx.setFillColor(kMetroStationFill)
      ctx.setLineWidth(clamp(scale * 0.09, 1.4, 3.1))
      ctx.setStrokeColor(kWhiteColor)
      ctx.drawPath(using: .fillStroke)

      ctx.beginPath()
      for st in stations {
        addCircle(ctx, cx: st.x, cy: st.y, r: rInner)
      }
      ctx.setLineWidth(clamp(scale * 0.08, 1.2, 2.7))
      ctx.setStrokeColor(kMetroStationInner)
      ctx.strokePath()

      ctx.beginPath()
      for st in stations {
        addCircle(ctx, cx: st.x, cy: st.y, r: rCore)
      }
      ctx.setFillColor(kWhiteColor)
      ctx.fillPath()
    }

    // Bold amber / gold transfer portal symbols.
    if !portals.isEmpty {
      let rad = clamp(scale * 0.44, 5.8, 14.5)
      let innerRad = rad * 0.56
      let strokeW = clamp(scale * 0.095, 1.6, 3.4)
      for p in portals {
        ctx.saveGState()
        if p.active {
          ctx.beginPath()
          addCircle(ctx, cx: p.cx, cy: p.cz, r: rad + 4.0)
          ctx.setFillColor(kPortalAura)
          ctx.fillPath()
        }

        ctx.beginPath()
        addDiamond(ctx, cx: p.cx, cy: p.cz, r: rad + 2.0)
        ctx.setFillColor(kBgDeep)
        ctx.fillPath()

        ctx.beginPath()
        addDiamond(ctx, cx: p.cx, cy: p.cz, r: rad)
        ctx.setFillColor(p.active ? kPortalFillActive : kPortalFillInactive)
        ctx.setLineWidth(strokeW)
        if !p.active {
          ctx.setLineDash(
            phase: 0,
            lengths: [max(CGFloat(2), rad * 0.42), max(CGFloat(1.5), rad * 0.25)]
          )
        }
        ctx.setStrokeColor(p.active ? kPortalStrokeActive : kPortalStrokeInactive)
        ctx.drawPath(using: .fillStroke)

        ctx.setLineDash(phase: 0, lengths: [])
        ctx.beginPath()
        addDiamond(ctx, cx: p.cx, cy: p.cz, r: innerRad)
        ctx.setFillColor(p.active ? kPortalInnerActive : kPortalInnerInactive)
        ctx.fillPath()

        if p.active && scale >= 15 {
          ctx.beginPath()
          addCircle(ctx, cx: p.cx, cy: p.cz, r: max(CGFloat(1.5), rad * 0.19))
          ctx.setFillColor(kPortalFillActive)
          ctx.fillPath()
        }
        ctx.restoreGState()
      }
    }
  }

  // MARK: Selection and Tool Preview

  private func drawSelection(
    _ ctx: CGContext,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    selection: [Int],
    tool: Int?
  ) {
    let pal = selectionPalette(tool)
    let pad = scale * 0.05
    let size = max(CGFloat(2), scale - pad * 2.0)
    let lineTool =
      tool == TILE.SUBWAY_TUNNEL
      || tool == TILE.RAIL
      || tool == TILE.HIGH_SPEED
      || tool == TILE.ROAD
      || tool == TILE.ONE_WAY
      || tool == TILE.AVENUE
      || tool == TILE.FREEWAY
      || tool == TILE.ELEVATED_FREEWAY

    ctx.saveGState()

    // Tinted selection fill.
    ctx.beginPath()
    for idx in selection {
      guard idx >= 0, idx < kGridLen else { continue }
      let x = idx % kGridN
      let z = idx / kGridN
      ctx.addRect(
        CGRect(
          x: originX + (CGFloat(x) - 0.5) * scale + pad,
          y: originY + (CGFloat(z) - 0.5) * scale + pad,
          width: size,
          height: size
        )
      )
    }
    ctx.setFillColor(pal.fill)
    ctx.fillPath()

    // Corner brackets (when zoomed in) or crisp box outline.
    ctx.beginPath()
    let corner = min(size * 0.34, clamp(scale * 0.28, 3.0, 9.0))
    for idx in selection {
      guard idx >= 0, idx < kGridLen else { continue }
      let x = idx % kGridN
      let z = idx / kGridN
      let px0 = originX + (CGFloat(x) - 0.5) * scale + pad
      let py0 = originY + (CGFloat(z) - 0.5) * scale + pad
      let px1 = px0 + size
      let py1 = py0 + size

      if scale >= 12 {
        ctx.move(to: CGPoint(x: px0, y: py0 + corner))
        ctx.addLine(to: CGPoint(x: px0, y: py0))
        ctx.addLine(to: CGPoint(x: px0 + corner, y: py0))

        ctx.move(to: CGPoint(x: px1 - corner, y: py0))
        ctx.addLine(to: CGPoint(x: px1, y: py0))
        ctx.addLine(to: CGPoint(x: px1, y: py0 + corner))

        ctx.move(to: CGPoint(x: px1, y: py1 - corner))
        ctx.addLine(to: CGPoint(x: px1, y: py1))
        ctx.addLine(to: CGPoint(x: px1 - corner, y: py1))

        ctx.move(to: CGPoint(x: px0 + corner, y: py1))
        ctx.addLine(to: CGPoint(x: px0, y: py1))
        ctx.addLine(to: CGPoint(x: px0, y: py1 - corner))
      } else {
        ctx.addRect(CGRect(x: px0, y: py0, width: size, height: size))
      }
    }
    ctx.setStrokeColor(pal.stroke)
    ctx.setLineWidth(clamp(scale * 0.08, 1.4, 2.6))
    ctx.setLineCap(.square)
    ctx.strokePath()

    // Path preview centerline for line tools.
    if lineTool && selection.count > 1 {
      ctx.beginPath()
      var started = false
      var prevIdx = -1
      for idx in selection {
        guard idx >= 0, idx < kGridLen else { continue }
        let cx = originX + CGFloat(idx % kGridN) * scale
        let cz = originY + CGFloat(idx / kGridN) * scale
        let adj =
          prevIdx >= 0
          && (abs(idx - prevIdx) == kGridN
            || (abs(idx - prevIdx) == 1 && (idx / kGridN) == (prevIdx / kGridN)))
        if !started || !adj {
          ctx.move(to: CGPoint(x: cx, y: cz))
          started = true
        } else {
          ctx.addLine(to: CGPoint(x: cx, y: cz))
        }
        prevIdx = idx
      }
      ctx.setLineDash(
        phase: 0,
        lengths: [clamp(scale * 0.22, 3.0, 7.0), clamp(scale * 0.16, 2.0, 5.0)]
      )
      ctx.setLineWidth(clamp(scale * 0.14, 1.8, 4.0))
      ctx.setStrokeColor(pal.line)
      ctx.setLineCap(.round)
      ctx.strokePath()
      ctx.setLineDash(phase: 0, lengths: [])
    }

    // Tool-specific preview glyphs.
    if tool == TILE.SUBWAY_STATION {
      let rOut = clamp(scale * 0.37, 4.8, 12.0)
      let rIn = clamp(scale * 0.21, 2.7, 6.8)
      ctx.beginPath()
      for idx in selection {
        guard idx >= 0, idx < kGridLen else { continue }
        let cx = originX + CGFloat(idx % kGridN) * scale
        let cz = originY + CGFloat(idx / kGridN) * scale
        addCircle(ctx, cx: cx, cy: cz, r: rOut)
        addCircle(ctx, cx: cx, cy: cz, r: rIn)
      }
      ctx.setStrokeColor(kWhiteColor)
      ctx.setLineWidth(clamp(scale * 0.075, 1.2, 2.5))
      ctx.strokePath()
    } else if tool == TILE.PORTAL {
      let rad = clamp(scale * 0.42, 5.2, 13.5)
      ctx.beginPath()
      for idx in selection {
        guard idx >= 0, idx < kGridLen else { continue }
        let cx = originX + CGFloat(idx % kGridN) * scale
        let cz = originY + CGFloat(idx / kGridN) * scale
        addDiamond(ctx, cx: cx, cy: cz, r: rad)
      }
      ctx.setStrokeColor(kSelPortalGlyph)
      ctx.setLineWidth(clamp(scale * 0.085, 1.4, 2.8))
      ctx.strokePath()
    } else if tool == TILE.CLEAR {
      let r = size * 0.28
      ctx.beginPath()
      for idx in selection {
        guard idx >= 0, idx < kGridLen else { continue }
        let cx = originX + CGFloat(idx % kGridN) * scale
        let cz = originY + CGFloat(idx / kGridN) * scale
        ctx.move(to: CGPoint(x: cx - r, y: cz - r))
        ctx.addLine(to: CGPoint(x: cx + r, y: cz + r))
        ctx.move(to: CGPoint(x: cx + r, y: cz - r))
        ctx.addLine(to: CGPoint(x: cx - r, y: cz + r))
      }
      ctx.setStrokeColor(kSelClearGlyph)
      ctx.setLineWidth(clamp(scale * 0.08, 1.4, 2.6))
      ctx.setLineCap(.round)
      ctx.strokePath()
    }

    ctx.restoreGState()
  }

  // MARK: Animated Trains and Route Pulse

  private func drawTrains(
    _ ctx: CGContext,
    trains: [UndergroundTrain],
    routes: [UndergroundRoute],
    city: City,
    scale: CGFloat,
    originX: CGFloat,
    originY: CGFloat,
    minX: Int,
    maxX: Int,
    minZ: Int,
    maxZ: Int,
    time: Double,
    reduced: Bool,
    paused: Bool
  ) {
    let len = clamp(scale * 0.78, 7.5, 26.0)
    let fastLen = clamp(scale * 0.92, 9.0, 31.0)
    let wid = clamp(scale * 0.26, 3.2, 8.5)
    let pulse: CGFloat = (reduced || paused) ? 1.0 : CGFloat(0.88 + 0.12 * sin(time * 5.2))

    // Optional subtle route pulse along active metro corridors when routes are provided.
    if !routes.isEmpty && !reduced && !paused && scale >= 6 {
      ctx.saveGState()
      ctx.beginPath()
      for rt in routes {
        guard rt.metro, rt.ids.count >= 2 else { continue }
        let ids = rt.ids
        var inView = false
        for id in ids {
          let ix = id % kGridN
          let iz = id / kGridN
          if ix >= minX && ix <= maxX && iz >= minZ && iz <= maxZ {
            inView = true
            break
          }
        }
        if !inView { continue }
        for m in 0..<ids.count {
          let px = originX + CGFloat(ids[m] % kGridN) * scale
          let pz = originY + CGFloat(ids[m] / kGridN) * scale
          if m == 0 {
            ctx.move(to: CGPoint(x: px, y: pz))
          } else if m < ids.count - 1 {
            let nx = originX + CGFloat(ids[m + 1] % kGridN) * scale
            let nz = originY + CGFloat(ids[m + 1] / kGridN) * scale
            ctx.addQuadCurve(
              to: CGPoint(x: (px + nx) * 0.5, y: (pz + nz) * 0.5),
              control: CGPoint(x: px, y: pz)
            )
          } else {
            ctx.addLine(to: CGPoint(x: px, y: pz))
          }
        }
      }
      ctx.setStrokeColor(kRoutePulseStroke)
      ctx.setLineWidth(clamp(scale * 0.12, 1.4, 3.4))
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      let phase = -CGFloat((time * 1.4).truncatingRemainder(dividingBy: 1.0)) * scale
      ctx.setLineDash(phase: phase, lengths: [0.35 * scale, 0.65 * scale])
      ctx.strokePath()
      ctx.restoreGState()
    }

    let minXD = Double(minX)
    let maxXD = Double(maxX)
    let minZD = Double(minZ)
    let maxZD = Double(maxZ)
    let glowFast = rgba(47, 245, 223, 0.34 * pulse)
    let glowMetro = rgba(210, 150, 255, 0.38 * pulse)
    let glowRail = rgba(82, 214, 255, 0.30 * pulse)

    for tr in trains {
      guard tr.x.isFinite, tr.z.isFinite else { continue }
      if tr.x < minXD || tr.x > maxXD || tr.z < minZD || tr.z > maxZD { continue }

      let tx = Int(floor(tr.x + 0.5))
      let tz = Int(floor(tr.z + 0.5))
      let tidx = (tx >= 0 && tx < kGridN && tz >= 0 && tz < kGridN) ? tz * kGridN + tx : -1
      let isFast = tr.fast || (tidx >= 0 && city.fast.safe(tidx) != 0)
      let onMetro = tr.underground ?? tr.metro ?? (tidx >= 0 && isMetroTile(city, tidx))

      let tLen = isFast ? fastLen : len
      let halfL = tLen * 0.5
      let halfW = wid * 0.5
      let px = originX + CGFloat(tr.x) * scale
      let pz = originY + CGFloat(tr.z) * scale
      let heading = tr.heading.isFinite ? CGFloat(tr.heading) : 0

      let glowCol = isFast ? glowFast : (onMetro ? glowMetro : glowRail)
      let bodyCol = isFast ? kTrainBodyFast : (onMetro ? kTrainBodyMetro : kTrainBodyRail)
      let stripeCol = isFast ? kTrainStripeFast : (onMetro ? kTrainStripeMetro : kTrainStripeRail)
      let beamCol = isFast ? kTrainBeamFast : (onMetro ? kTrainBeamMetro : kTrainBeamRail)

      ctx.saveGState()
      ctx.translateBy(x: px, y: pz)
      ctx.rotate(by: -heading)

      // Subtle forward headlight cone when motion is active.
      if !reduced && !paused && scale >= 8 {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: halfL * 0.85, y: 0))
        ctx.addLine(to: CGPoint(x: halfL + tLen * 0.65, y: -halfW * 1.65))
        ctx.addLine(to: CGPoint(x: halfL + tLen * 0.65, y: halfW * 1.65))
        ctx.closePath()
        ctx.setFillColor(beamCol)
        ctx.fillPath()
      }

      // Soft outer glow pill.
      ctx.beginPath()
      addRoundRect(
        ctx,
        x: -halfL - 2.0,
        y: -halfW - 2.0,
        w: tLen + 4.0,
        h: wid + 4.0,
        r: halfW + 2.0
      )
      ctx.setFillColor(glowCol)
      ctx.fillPath()

      // Dark separation border and train body.
      ctx.beginPath()
      addRoundRect(ctx, x: -halfL, y: -halfW, w: tLen, h: wid, r: halfW)
      ctx.setFillColor(bodyCol)
      ctx.setLineWidth(1.2)
      ctx.setStrokeColor(kBgDeep)
      ctx.drawPath(using: .fillStroke)

      // Center roof/window stripe and bright directional nose indicator.
      if tLen >= 9 {
        ctx.beginPath()
        addRoundRect(
          ctx,
          x: -halfL * 0.62,
          y: -halfW * 0.34,
          w: tLen * 0.54,
          h: wid * 0.34,
          r: halfW * 0.34
        )
        ctx.setFillColor(stripeCol)
        ctx.fillPath()
      }

      ctx.beginPath()
      addCircle(ctx, cx: halfL * 0.64, cy: 0, r: max(CGFloat(1.1), halfW * 0.36))
      ctx.setFillColor(kWhiteColor)
      ctx.fillPath()

      ctx.restoreGState()
    }
  }
}

// MARK: UIKit Hosting View

private final class UndergroundHostingView: UIView {
  var renderer: UndergroundRenderer
  var city: City?
  var camera: UndergroundCameraState = UndergroundCameraState()
  var time: Double = 0
  var selection: [Int] = []
  var tool: Int?
  var trains: [UndergroundTrain] = []
  var routes: [UndergroundRoute] = []

  init(renderer: UndergroundRenderer) {
    self.renderer = renderer
    super.init(frame: .zero)
    isOpaque = true
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    backgroundColor = UIColor(cgColor: kBgOutside)
    contentMode = .redraw
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private var effectiveDisplayScale: CGFloat {
    let scale = traitCollection.displayScale
    return scale > 0 ? scale : (window?.screen.scale ?? 2.0)
  }

  func requestRedrawIfNeeded() {
    guard bounds.width > 0, bounds.height > 0 else { return }
    if renderer.needsRedraw(
      size: bounds.size,
      displayScale: effectiveDisplayScale,
      camera: camera,
      city: city,
      selection: selection,
      tool: tool,
      trains: trains
    ) {
      setNeedsDisplay()
    }
  }

  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    renderer.draw(
      in: ctx,
      size: bounds.size,
      displayScale: effectiveDisplayScale,
      camera: camera,
      city: city,
      time: time,
      selection: selection,
      tool: tool,
      trains: trains,
      routes: routes
    )
  }
}

private struct UndergroundRepresentable: UIViewRepresentable {
  let renderer: UndergroundRenderer?
  let city: City?
  let camera: UndergroundCameraState
  let time: Double
  let selection: [Int]
  let tool: Int?
  let trains: [UndergroundTrain]
  let routes: [UndergroundRoute]
  let visible: Bool

  final class Coordinator {
    let ownedRenderer = UndergroundRenderer()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  func makeUIView(context: Context) -> UndergroundHostingView {
    let activeRenderer = renderer ?? context.coordinator.ownedRenderer
    activeRenderer.show(visible)
    let view = UndergroundHostingView(renderer: activeRenderer)
    view.isHidden = !visible
    return view
  }

  func updateUIView(_ uiView: UndergroundHostingView, context: Context) {
    let activeRenderer = renderer ?? context.coordinator.ownedRenderer
    let rendererChanged = uiView.renderer !== activeRenderer
    uiView.renderer = activeRenderer
    activeRenderer.show(visible)
    uiView.isHidden = !visible
    uiView.city = city
    uiView.camera = camera
    uiView.time = time
    uiView.selection = selection
    uiView.tool = tool
    uiView.trains = trains
    uiView.routes = routes
    if visible {
      if rendererChanged {
        uiView.setNeedsDisplay()
      } else {
        uiView.requestRedrawIfNeeded()
      }
    }
  }
}

// MARK: SwiftUI View

struct UndergroundCanvasView: View {
  var city: City?
  var camera: UndergroundCameraState
  var time: Double
  var selection: [Int]
  var tool: Int?
  var trains: [UndergroundTrain]
  var routes: [UndergroundRoute]
  var visible: Bool
  var renderer: UndergroundRenderer?

  @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

  init(
    city: City?,
    camera: UndergroundCameraState,
    time: Double = 0,
    selection: [Int] = [],
    tool: Int? = nil,
    trains: [UndergroundTrain] = [],
    routes: [UndergroundRoute] = [],
    visible: Bool = true,
    renderer: UndergroundRenderer? = nil
  ) {
    self.city = city
    self.camera = camera
    self.time = time
    self.selection = selection
    self.tool = tool
    self.trains = trains
    self.routes = routes
    self.visible = visible
    self.renderer = renderer
  }

  private var effectiveCamera: UndergroundCameraState {
    var result = camera
    if accessibilityReduceMotion {
      result.reduced = true
    }
    return result
  }

  var body: some View {
    UndergroundRepresentable(
      renderer: renderer,
      city: city,
      camera: effectiveCamera,
      time: time,
      selection: selection,
      tool: tool,
      trains: trains,
      routes: routes,
      visible: visible
    )
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
