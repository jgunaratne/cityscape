import CoreGraphics
import Foundation
import SwiftUI

// MARK: Tool Drag Footprint

enum MapFootprint {
  static let linearTools: Set<Int> = [1, 12, 13, 14, 15, 17, 19, 36, 46, 47, 48, 51, 62]

  // Roads are two orthogonal runs. Area tools can paint entire blocks at once.
  static func footprint(tool: Int, start: Int, end: Int) -> [Int] {
    if start < 0 || end < 0 { return [] }
    let a = start % kGridN
    let b = start / kGridN
    let c = end % kGridN
    let d = end / kGridN
    var ids: [Int] = []
    if linearTools.contains(tool) {
      let dx = c > a ? 1 : (c < a ? -1 : 0)
      let dz = d > b ? 1 : (d < b ? -1 : 0)
      if abs(c - a) >= abs(d - b) {
        if dx != 0 {
          var x = a
          while x != c {
            ids.append(b * kGridN + x)
            x += dx
          }
        }
        if dz != 0 {
          var z = b
          while z != d {
            ids.append(z * kGridN + c)
            z += dz
          }
        }
      } else {
        if dz != 0 {
          var z = b
          while z != d {
            ids.append(z * kGridN + a)
            z += dz
          }
        }
        if dx != 0 {
          var x = a
          while x != c {
            ids.append(d * kGridN + x)
            x += dx
          }
        }
      }
      ids.append(end)
    } else {
      let z0 = min(b, d)
      let z1 = max(b, d)
      let x0 = min(a, c)
      let x1 = max(a, c)
      ids.reserveCapacity((z1 - z0 + 1) * (x1 - x0 + 1))
      for z in z0...z1 {
        let row = z * kGridN
        for x in x0...x1 {
          ids.append(row + x)
        }
      }
    }
    return ids
  }

  static func footprint(_ tool: Int, _ start: Int, _ end: Int) -> [Int] {
    footprint(tool: tool, start: start, end: end)
  }
}

// MARK: Minimap Camera and Renderer

@MainActor
final class MinimapCameraModel: ObservableObject {
  @Published var state = MinimapCameraState()
}

struct MinimapCameraState: Equatable {
  var x: Double
  var z: Double
  var zoom: Double
  /// Ground-plane `(x, z)` coordinates corresponding to the visible viewport corners.
  var viewportCorners: [CGPoint]

  init(
    x: Double = Double(kGridMid),
    z: Double = Double(kGridMid),
    zoom: Double = 1.0,
    viewportCorners: [CGPoint] = []
  ) {
    self.x = x
    self.z = z
    self.zoom = zoom
    self.viewportCorners = viewportCorners
  }
}

struct MinimapRenderResult {
  let image: CGImage
  let left: Double
  let top: Double
  let step: Double
  let scale: Double

  func gridPoint(at localPoint: CGPoint) -> (x: Double, z: Double) {
    (
      x: left + (Double(localPoint.x) * scale) / step,
      z: top + (Double(localPoint.y) * scale) / step
    )
  }
}

private let kMiniColorSpace = CGColorSpaceCreateDeviceRGB()

private func makeCGColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
  let components: [CGFloat] = [
    CGFloat((hex >> 16) & 0xff) / 255.0,
    CGFloat((hex >> 8) & 0xff) / 255.0,
    CGFloat(hex & 0xff) / 255.0,
    alpha,
  ]
  return CGColor(colorSpace: kMiniColorSpace, components: components)
    ?? CGColor(gray: 1.0, alpha: alpha)
}

private enum MiniPalette {
  static let backdrop = makeCGColor(0x405b56)
  static let water = makeCGColor(0x329cc9)
  static let sand = makeCGColor(0xd9d584)
  static let snow = makeCGColor(0xece9e1)
  static let rock = makeCGColor(0x938b79)
  static let hill = makeCGColor(0x478058)
  static let grassA = makeCGColor(0x77ac58)
  static let grassB = makeCGColor(0x84b964)
  static let roadEdge = makeCGColor(0xf4eed4)
  static let roadFill = makeCGColor(0x626e76)
  static let park = makeCGColor(0x3a9247)
  static let white = makeCGColor(0xffffff)
  static let frameFill = makeCGColor(0xffffff, alpha: CGFloat(0x14) / 255.0)
  static let frameShadow = makeCGColor(0x16233d)
  static let res = makeCGColor(0xe8d2a1)
  static let com = makeCGColor(0x8ac0e8)
  static let ind = makeCGColor(0xf8bc51)
  static let mixed = makeCGColor(0xb8a3c7)

  static func zoneColor(_ group: Int) -> CGColor? {
    switch group {
    case 2: return res
    case 3: return com
    case 4: return ind
    case 33: return mixed
    default: return nil
    }
  }
}

enum MinimapRenderer {
  static func projection(
    size: CGSize,
    camera: MinimapCameraState,
    large: Bool,
    scale: CGFloat = 2.0
  ) -> (left: Double, top: Double, step: Double, width: Double, height: Double)? {
    let s = Double(max(1.0, scale))
    let w = Double(size.width) * s
    let h = Double(size.height) * s
    guard w >= 1.0, h >= 1.0 else { return nil }
    let safeZoom = max(0.05, camera.zoom)
    let span = large ? Double(kGridN) : clamp(46.0 / safeZoom, 34.0, 120.0)
    let step = w / span
    let left = large ? -0.5 : camera.x - w / (step * 2.0)
    let top = large ? -0.5 : camera.z - h / (step * 2.0)
    return (left, top, step, w, h)
  }

  static func gridPoint(
    at localPoint: CGPoint,
    size: CGSize,
    camera: MinimapCameraState,
    large: Bool,
    scale: CGFloat = 2.0
  ) -> (x: Double, z: Double)? {
    let s = max(1.0, scale)
    guard let proj = projection(size: size, camera: camera, large: large, scale: s) else {
      return nil
    }
    let gx = proj.left + (Double(localPoint.x * s)) / proj.step
    let gz = proj.top + (Double(localPoint.y * s)) / proj.step
    return (gx, gz)
  }

  static func render(
    city: City,
    camera: MinimapCameraState,
    size: CGSize,
    large: Bool,
    scale: CGFloat = 2.0
  ) -> MinimapRenderResult? {
    let s = max(1.0, scale)
    let pixelW = Int(round(size.width * s))
    let pixelH = Int(round(size.height * s))
    guard pixelW > 0, pixelH > 0 else { return nil }

    let w = Double(pixelW)
    let h = Double(pixelH)
    let safeZoom = max(0.05, camera.zoom)
    let span = large ? Double(kGridN) : clamp(46.0 / safeZoom, 34.0, 120.0)
    let step = w / span
    let left = large ? -0.5 : camera.x - w / (step * 2.0)
    let top = large ? -0.5 : camera.z - h / (step * 2.0)

    guard
      let ctx = CGContext(
        data: nil,
        width: pixelW,
        height: pixelH,
        bitsPerComponent: 8,
        bytesPerRow: pixelW * 4,
        space: kMiniColorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else {
      return nil
    }

    // Flip to top-left origin matching the 2D canvas coordinate system.
    ctx.translateBy(x: 0, y: CGFloat(pixelH))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(false)

    ctx.setFillColor(MiniPalette.backdrop)
    ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH)))

    let terrain = terrainOf(city)
    let zStart = max(0, Int(floor(top)))
    let zEnd = min(kGridN, Int(ceil(top + h / step + 1.0)))
    let xStart = max(0, Int(floor(left)))
    let xEnd = min(kGridN, Int(ceil(left + w / step + 1.0)))

    let tileSpan = CGFloat(step + 0.8)
    let roadEdgeSpan = CGFloat(step + 0.6)
    let roadFillSpan = CGFloat(step * 0.86)
    let bldgInset = CGFloat(0.05 * step)
    let bldgSpan = CGFloat(step * 0.9)

    for z in stride(from: zStart, to: zEnd, by: 1) {
      let row = z * kGridN
      let b = CGFloat((Double(z) - 0.5 - top) * step)
      for x in stride(from: xStart, to: xEnd, by: 1) {
        let idx = row + x
        let d = terrain.bank(x, z)
        let elev = terrain.elevation(x, z)
        let k: Int
        if city.viaduct[idx] != 0 {
          k = 17
        } else if city.over[idx] != 0 {
          k = Int(city.over[idx])
        } else {
          k = Int(city.type[idx])
        }

        let ground: CGColor
        if d < 0 {
          ground = MiniPalette.water
        } else if d < 0.7 {
          ground = MiniPalette.sand
        } else if elev > 4 {
          ground = MiniPalette.snow
        } else if elev > 2 {
          ground = MiniPalette.rock
        } else if elev > 0.11 {
          ground = MiniPalette.hill
        } else if cityHash(x, z) > 0.48 {
          ground = MiniPalette.grassA
        } else {
          ground = MiniPalette.grassB
        }

        let a = CGFloat((Double(x) - 0.5 - left) * step)
        ctx.setFillColor(ground)
        ctx.fill(CGRect(x: a, y: b, width: tileSpan, height: tileSpan))

        if k == 1 || (k >= 12 && k <= 18) {
          ctx.setFillColor(MiniPalette.roadEdge)
          ctx.fill(CGRect(x: a, y: b, width: roadEdgeSpan, height: roadEdgeSpan))
          ctx.setFillColor(MiniPalette.roadFill)
          ctx.fill(CGRect(x: a, y: b, width: roadFillSpan, height: roadFillSpan))
        } else if k != 0 {
          let fill =
            MiniPalette.zoneColor(zoneGroup(k)) ?? (k == 5 ? MiniPalette.park : MiniPalette.white)
          ctx.setFillColor(fill)
          ctx.fill(CGRect(x: a + bldgInset, y: b + bldgInset, width: bldgSpan, height: bldgSpan))
        }
      }
    }

    if camera.viewportCorners.count >= 2 {
      ctx.setAllowsAntialiasing(true)
      ctx.beginPath()
      for (i, corner) in camera.viewportCorners.enumerated() {
        let px = CGFloat((Double(corner.x) - left) * step)
        let pz = CGFloat((Double(corner.y) - top) * step)
        if i == 0 {
          ctx.move(to: CGPoint(x: px, y: pz))
        } else {
          ctx.addLine(to: CGPoint(x: px, y: pz))
        }
      }
      ctx.closePath()
      ctx.saveGState()
      ctx.setStrokeColor(MiniPalette.white)
      ctx.setLineWidth(3.0)
      ctx.setShadow(offset: .zero, blur: 4.0, color: MiniPalette.frameShadow)
      ctx.strokePath()
      ctx.restoreGState()

      ctx.beginPath()
      for (i, corner) in camera.viewportCorners.enumerated() {
        let px = CGFloat((Double(corner.x) - left) * step)
        let pz = CGFloat((Double(corner.y) - top) * step)
        if i == 0 {
          ctx.move(to: CGPoint(x: px, y: pz))
        } else {
          ctx.addLine(to: CGPoint(x: px, y: pz))
        }
      }
      ctx.closePath()
      ctx.setFillColor(MiniPalette.frameFill)
      ctx.fillPath()
    }

    guard let image = ctx.makeImage() else { return nil }
    return MinimapRenderResult(
      image: image,
      left: left,
      top: top,
      step: step,
      scale: Double(s)
    )
  }
}

// MARK: Minimap View

private struct MinimapRenderKey: Equatable {
  let terrainId: String
  let revision: Int
  let camera: MinimapCameraState
  let width: Int
  let height: Int
  let large: Bool
}

private struct NorthCompassView: View {
  var body: some View {
    VStack(spacing: 1) {
      Text("N")
        .font(CityTheme.font(11, weight: .semibold))
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x172337), radius: 2, x: 0, y: 1)
      Canvas { context, size in
        let sx = size.width / 20.0
        let sy = size.height / 25.0
        var ctx = context
        ctx.scaleBy(x: sx, y: sy)

        var left = Path()
        left.move(to: CGPoint(x: 10, y: 0))
        left.addLine(to: CGPoint(x: 1, y: 24))
        left.addLine(to: CGPoint(x: 10, y: 19))
        left.closeSubpath()
        ctx.fill(left, with: .color(.white))

        var right = Path()
        right.move(to: CGPoint(x: 10, y: 0))
        right.addLine(to: CGPoint(x: 10, y: 19))
        right.addLine(to: CGPoint(x: 19, y: 24))
        right.closeSubpath()
        ctx.fill(right, with: .color(CityTheme.coral))
      }
      .frame(width: 14, height: 17.5)
      .shadow(color: Color.black.opacity(0.6), radius: 2, x: 0, y: 1)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

struct MinimapView: View {
  let city: City
  let revision: Int
  @ObservedObject private var cameraModel: MinimapCameraModel
  @Binding var isExpanded: Bool
  var showRegionsButton: Bool = true
  var onMove: (Double, Double) -> Void
  var onOpenRegions: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var cachedImage: CGImage?
  @State private var cachedKey: MinimapRenderKey?

  init(
    city: City,
    revision: Int? = nil,
    camera: MinimapCameraModel,
    isExpanded: Binding<Bool>,
    showRegionsButton: Bool = true,
    onMove: @escaping (Double, Double) -> Void,
    onOpenRegions: @escaping () -> Void
  ) {
    self.city = city
    self.revision = revision ?? city.revision
    self._cameraModel = ObservedObject(wrappedValue: camera)
    self._isExpanded = isExpanded
    self.showRegionsButton = showRegionsButton
    self.onMove = onMove
    self.onOpenRegions = onOpenRegions
  }

  private var camera: MinimapCameraState { cameraModel.state }

  var body: some View {
    ZStack {
      GeometryReader { proxy in
        let size = proxy.size
        let key = MinimapRenderKey(
          terrainId: city.terrainId,
          revision: revision,
          camera: camera,
          width: Int(round(size.width)),
          height: Int(round(size.height)),
          large: isExpanded
        )
        let displayed = (cachedKey == key ? cachedImage : nil) ?? cachedImage

        Group {
          if let image = displayed {
            Image(decorative: image, scale: 2.0)
              .resizable()
              .interpolation(.none)
              .frame(width: size.width, height: size.height)
          } else {
            Color(hex: 0x405b56)
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              if let pt = MinimapRenderer.gridPoint(
                at: value.location,
                size: size,
                camera: camera,
                large: isExpanded
              ) {
                onMove(pt.x, pt.z)
              }
            }
        )
        .onAppear {
          refreshImage(size: size, key: key)
        }
        .onChange(of: key) { _, nextKey in
          refreshImage(size: size, key: nextKey)
        }
        .accessibilityLabel("Mini map. Tap or drag to travel.")
      }

      VStack {
        HStack {
          NorthCompassView()
            .padding(.top, 8)
            .padding(.leading, 9)
          Spacer()
        }
        Spacer()
        HStack(spacing: 6) {
          if ZoneboroughFeatures.advanced && showRegionsButton {
            Button(action: onOpenRegions) {
              HStack(spacing: 5) {
                Image(systemName: "map")
                  .font(.system(size: 12, weight: .semibold))
                Text("Regions")
                  .font(CityTheme.font(12, weight: .semibold))
              }
              .foregroundStyle(.white)
              .padding(.horizontal, 10)
              .frame(minHeight: 44)
              .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .fill(Color(hex: 0x12233b, opacity: 0.93))
              )
              .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .strokeBorder(CityTheme.stroke, lineWidth: 1)
              )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open regions atlas")
          }

          Spacer()

          Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
              isExpanded.toggle()
            }
          } label: {
            Image(
              systemName: isExpanded
                ? "arrow.down.right.and.arrow.up.left"
                : "arrow.up.left.and.arrow.down.right"
            )
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CityTheme.navy.opacity(0.9))
            )
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
          }
          .buttonStyle(.plain)
          .accessibilityLabel(isExpanded ? "Collapse map" : "Expand map")
        }
        .padding(4)
      }
    }
    .padding(6)
    .citySurface(cornerRadius: CityTheme.radius)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Navigation map")
  }

  private func refreshImage(size: CGSize, key: MinimapRenderKey) {
    guard size.width > 1, size.height > 1 else { return }
    if let rendered = MinimapRenderer.render(
      city: city,
      camera: camera,
      size: size,
      large: isExpanded
    ) {
      cachedImage = rendered.image
      cachedKey = key
    }
  }
}
