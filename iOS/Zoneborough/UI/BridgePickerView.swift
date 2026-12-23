import Foundation
import SwiftUI

// MARK: Bridge Cross-Section Icon

// Cross-sections double as a key to the shapes at map scale.
struct BridgeIconView: View {
  let style: Int

  var body: some View {
    Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
      guard size.width > 0, size.height > 0 else { return }
      let sx = size.width / 96.0
      let sy = size.height / 44.0
      let scale = min(sx, sy)
      var ctx = context
      ctx.translateBy(
        x: (size.width - 96.0 * scale) * 0.5,
        y: (size.height - 44.0 * scale) * 0.5
      )
      ctx.scaleBy(x: scale, y: scale)

      var water = Path()
      water.move(to: CGPoint(x: 4, y: 37))
      water.addLine(to: CGPoint(x: 92, y: 37))
      ctx.stroke(
        water,
        with: .color(Color(hex: 0x69c9ff)),
        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round, dash: [7, 6])
      )

      let (colorHex, bridgePath) = Self.shape(for: style)
      ctx.stroke(
        bridgePath,
        with: .color(Color(hex: colorHex)),
        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
      )
    }
    .aspectRatio(96.0 / 44.0, contentMode: .fit)
    .accessibilityHidden(true)
  }

  private static func shape(for style: Int) -> (UInt32, Path) {
    var p = Path()
    switch style {
    case 1:
      // Beam: M8 25h80 M8 29h80 M26 29v9 M46 29v9 M66 29v9
      p.move(to: CGPoint(x: 8, y: 25))
      p.addLine(to: CGPoint(x: 88, y: 25))
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 88, y: 29))
      for x: CGFloat in [26, 46, 66] {
        p.move(to: CGPoint(x: x, y: 29))
        p.addLine(to: CGPoint(x: x, y: 38))
      }
      return (0xdce4f1, p)

    case 2:
      // Golden Gate: M8 29H88 M25 6v32 M71 6v32 M8 29 25 8 Q48 41 71 8 L88 29 M36 21v8 M47 25v4 M60 21v8
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 88, y: 29))
      p.move(to: CGPoint(x: 25, y: 6))
      p.addLine(to: CGPoint(x: 25, y: 38))
      p.move(to: CGPoint(x: 71, y: 6))
      p.addLine(to: CGPoint(x: 71, y: 38))
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 25, y: 8))
      p.addQuadCurve(to: CGPoint(x: 71, y: 8), control: CGPoint(x: 48, y: 41))
      p.addLine(to: CGPoint(x: 88, y: 29))
      p.move(to: CGPoint(x: 36, y: 21))
      p.addLine(to: CGPoint(x: 36, y: 29))
      p.move(to: CGPoint(x: 47, y: 25))
      p.addLine(to: CGPoint(x: 47, y: 29))
      p.move(to: CGPoint(x: 60, y: 21))
      p.addLine(to: CGPoint(x: 60, y: 29))
      return (0xff7553, p)

    case 3:
      // Cable-stayed: M8 29h80 M48 5v33 M10 29 48 6 86 29 M22 29 48 10 74 29 M35 29 48 14 61 29
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 88, y: 29))
      p.move(to: CGPoint(x: 48, y: 5))
      p.addLine(to: CGPoint(x: 48, y: 38))
      for (lx, ty, rx): (CGFloat, CGFloat, CGFloat) in [(10, 6, 86), (22, 10, 74), (35, 14, 61)] {
        p.move(to: CGPoint(x: lx, y: 29))
        p.addLine(to: CGPoint(x: 48, y: ty))
        p.addLine(to: CGPoint(x: rx, y: 29))
      }
      return (0xfbe1ad, p)

    case 4:
      // Arch: M8 29h80 M12 29Q48 -10 84 29 M25 18v11 M37 12v17 M48 10v19 M59 12v17 M71 18v11
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 88, y: 29))
      p.move(to: CGPoint(x: 12, y: 29))
      p.addQuadCurve(to: CGPoint(x: 84, y: 29), control: CGPoint(x: 48, y: -10))
      for (x, y): (CGFloat, CGFloat) in [(25, 18), (37, 12), (48, 10), (59, 12), (71, 18)] {
        p.move(to: CGPoint(x: x, y: y))
        p.addLine(to: CGPoint(x: x, y: 29))
      }
      return (0x63dec9, p)

    case 5:
      // Truss: M8 29h80L75 14H21L8 29 M21 14 34 29 48 14 62 29 75 14 M14 29v9 M82 29v9
      p.move(to: CGPoint(x: 8, y: 29))
      p.addLine(to: CGPoint(x: 88, y: 29))
      p.addLine(to: CGPoint(x: 75, y: 14))
      p.addLine(to: CGPoint(x: 21, y: 14))
      p.addLine(to: CGPoint(x: 8, y: 29))
      p.move(to: CGPoint(x: 21, y: 14))
      p.addLine(to: CGPoint(x: 34, y: 29))
      p.addLine(to: CGPoint(x: 48, y: 14))
      p.addLine(to: CGPoint(x: 62, y: 29))
      p.addLine(to: CGPoint(x: 75, y: 14))
      p.move(to: CGPoint(x: 14, y: 29))
      p.addLine(to: CGPoint(x: 14, y: 38))
      p.move(to: CGPoint(x: 82, y: 29))
      p.addLine(to: CGPoint(x: 82, y: 38))
      return (0x80c7f2, p)

    default:
      // Auto: M8 28h80 M16 28v10 M38 28v10 M60 28v10 M82 28v10 M37 13h22m-6-6 6 6-6 6
      p.move(to: CGPoint(x: 8, y: 28))
      p.addLine(to: CGPoint(x: 88, y: 28))
      for x: CGFloat in [16, 38, 60, 82] {
        p.move(to: CGPoint(x: x, y: 28))
        p.addLine(to: CGPoint(x: x, y: 38))
      }
      p.move(to: CGPoint(x: 37, y: 13))
      p.addLine(to: CGPoint(x: 59, y: 13))
      p.move(to: CGPoint(x: 53, y: 7))
      p.addLine(to: CGPoint(x: 59, y: 13))
      p.addLine(to: CGPoint(x: 53, y: 19))
      return (0xbdd1e5, p)
    }
  }
}

// MARK: Bridge Picker Button

struct BridgePickerButton: View {
  let style: Int
  let action: () -> Void

  private var styleName: String {
    guard style >= 0, style < BridgeStyles.names.count else {
      return BridgeStyles.names[0]
    }
    return BridgeStyles.names[style]
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        BridgeIconView(style: style)
          .frame(width: 44, height: 20)
        Text("Bridge: \(styleName)")
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
        Image(systemName: "chevron.down")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(CityTheme.pale)
      }
      .padding(.horizontal, 12)
      .frame(minHeight: 44)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.rowFill)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Bridge style: \(styleName)")
    .accessibilityHint("Opens bridge style options")
  }
}

// MARK: Bridge Picker Panel

struct BridgePickerPanelView: View {
  let selected: Int
  let onSelect: (Int) -> Void

  @Environment(\.dynamicTypeSize) private var typeSize

  private var columns: [GridItem] {
    if typeSize.isAccessibilitySize { return [GridItem(.flexible())] }
    return [GridItem(.adaptive(minimum: 128), spacing: 12)]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Pick a style, then drag straight across water.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)

      LazyVGrid(columns: columns, spacing: 12) {
        ForEach(Array(BridgeStyles.names.enumerated()), id: \.offset) { id, label in
          let isSelected = (id == selected)
          Button {
            onSelect(id)
          } label: {
            VStack(spacing: 6) {
              BridgeIconView(style: id)
                .frame(height: 40)
              Text(label)
                .font(CityTheme.label)
                .foregroundStyle(isSelected ? CityTheme.gold : .white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .background(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? CityTheme.gold.opacity(0.16) : CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                  isSelected ? CityTheme.gold : CityTheme.stroke,
                  lineWidth: isSelected ? 2 : 1
                )
            )
          }
          .buttonStyle(.plain)
          .overlay(alignment: .topTrailing) {
            if isSelected {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(CityTheme.gold)
                .padding(6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
          }
          .accessibilityLabel(label)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Bridge style")

      Text(
        "Every style costs the same. To restyle a bridge for free, draw over it."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}
