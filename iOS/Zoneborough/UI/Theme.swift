import Foundation
import SwiftUI

// MARK: Color Hex Initializer

extension Color {
  init(hex: UInt32, opacity: Double = 1.0) {
    let r = Double((hex >> 16) & 0xff) / 255.0
    let g = Double((hex >> 8) & 0xff) / 255.0
    let b = Double(hex & 0xff) / 255.0
    self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
  }
}

// MARK: Cityscape Theme

enum CityTheme {
  // Core palette matching src/ui/style.css.
  static let navy = Color(hex: 0x19253b)
  static let navyDeep = Color(hex: 0x0f1b30)
  static let navyDark = Color(hex: 0x0d1d32)
  static let navyCard = Color(hex: 0x101e35)
  static let pale = Color(hex: 0xc4d3e9)
  static let gold = Color(hex: 0xffcf57)
  static let green = Color(hex: 0x70edb5)
  static let coral = Color(hex: 0xff705e)
  static let loss = Color(hex: 0xff8a7a)
  static let cyan = Color(hex: 0x70ebff)
  static let sky = Color(hex: 0x69d8ff)
  static let mint = Color(hex: 0xcefbf1)
  static let warning = Color(hex: 0xffccaa)

  static let surfaceTop = Color(
    .sRGB,
    red: 35.0 / 255.0,
    green: 51.0 / 255.0,
    blue: 76.0 / 255.0,
    opacity: 0.985
  )
  static let surfaceBottom = Color(
    .sRGB,
    red: 20.0 / 255.0,
    green: 32.0 / 255.0,
    blue: 52.0 / 255.0,
    opacity: 0.985
  )
  static let surfaceGradient = LinearGradient(
    colors: [surfaceTop, surfaceBottom],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )

  static let stroke = Color(
    .sRGB,
    red: 190.0 / 255.0,
    green: 217.0 / 255.0,
    blue: 255.0 / 255.0,
    opacity: 0.12
  )
  static let rowFill = Color.white.opacity(0.07)
  static let rowFillPressed = Color.white.opacity(0.14)
  static let shadow = Color(hex: 0x091728, opacity: 0.45)

  // Layout metrics.
  static let inset: CGFloat = 20
  static let radius: CGFloat = 16
  static let controlRadius: CGFloat = 12
  static let cardRadius: CGFloat = 12
  static let sectionSpacing: CGFloat = 20

  // Rounded typography helpers (approximating Nunito Sans).
  static func font(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
    Font.system(size: size, weight: weight, design: .rounded)
  }

  // Let the system scale reading text. Compact map glyphs use explicit sizes.
  // Weight marks importance: titles and values are strong, reading text is regular.
  static let title = Font.system(.title3, design: .rounded, weight: .bold)
  static let heading = Font.system(.headline, design: .rounded, weight: .semibold)
  static let body = Font.system(.callout, design: .default, weight: .regular)
  static let label = Font.system(.subheadline, design: .rounded, weight: .medium)
  static let value = Font.system(.subheadline, design: .rounded, weight: .semibold)
  static let caption = Font.system(.footnote, design: .default, weight: .regular)
  static let micro = Font.system(.caption, design: .rounded, weight: .medium)

  // Shared progression ranks and dock groups matching src/ui/hud.ts.
  static let ranks: [(limit: Int, name: String)] = [
    (0, "Settlement"),
    (1_000, "Small town"),
    (6_500, "Town"),
    (16_000, "Small city"),
    (35_000, "City"),
    (55_000, "Large city"),
    (150_000, "Metropolis"),
    (1_000_000, "Megacity"),
  ]

  static let dockGroups: [Int] = [1, 2, 3, 4, 33, 5, 6, 8, 16, 0]

  static let dockLabels: [Int: String] = [
    0: "Bulldoze",
    1: "Roads",
    2: "Homes",
    3: "Shops",
    4: "Industry",
    5: "Parks",
    6: "Utilities",
    8: "Services",
    16: "Transit",
    33: "Mixed use",
  ]
}

// MARK: Surface Modifier

struct CitySurface: ViewModifier {
  var cornerRadius: CGFloat = CityTheme.radius

  func body(content: Content) -> some View {
    content
      .background(
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .fill(CityTheme.surfaceGradient)
      )
      .overlay(
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )
      .shadow(color: CityTheme.shadow, radius: 10, x: 0, y: 4)
  }
}

extension View {
  func citySurface(cornerRadius: CGFloat = CityTheme.radius) -> some View {
    modifier(CitySurface(cornerRadius: cornerRadius))
  }
}

// MARK: Fitted Height

/// Sizes a card to its content, up to a limit. A plain `frame(maxHeight:)` grows to the
/// limit whenever there is room, which leaves empty space above and below short content.
private struct FittedHeight: Layout {
  let limit: CGFloat

  private func offered(_ proposal: ProposedViewSize) -> ProposedViewSize {
    let height = min(proposal.height ?? .infinity, limit)
    return ProposedViewSize(width: proposal.width, height: height.isFinite ? height : nil)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.first?.sizeThatFits(offered(proposal)) ?? .zero
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: offered(proposal))
  }
}

extension View {
  func fittedHeight(upTo limit: CGFloat) -> some View {
    FittedHeight(limit: limit) { self }
  }
}

// MARK: Shared Button Styles

struct CityPrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(CityTheme.heading)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .foregroundStyle(CityTheme.navy)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.gold.opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.45))
      )
      .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1.0)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

struct CityRowButtonStyle: ButtonStyle {
  var isSelected: Bool = false
  var isMuted: Bool = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let active = isEnabled && !isMuted
    let fill: Color
    if isSelected {
      fill = CityTheme.gold.opacity(0.2)
    } else if !active {
      fill = CityTheme.navyCard
    } else if configuration.isPressed {
      fill = CityTheme.rowFillPressed
    } else {
      fill = CityTheme.rowFill
    }
    let border = isSelected ? CityTheme.gold.opacity(0.85) : Color.clear

    return configuration.label
      .font(CityTheme.label)
      .foregroundStyle(active ? Color.white : CityTheme.pale)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(fill)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(border, lineWidth: 1)
      )
      .opacity(isEnabled ? 1.0 : 0.65)
      .scaleEffect(configuration.isPressed && active ? 0.98 : 1.0)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// A quiet companion to the gold button, for "Cancel" and other ways back.
struct CitySecondaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(CityTheme.heading)
      .multilineTextAlignment(.center)
      .foregroundStyle(.white)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(configuration.isPressed ? CityTheme.rowFillPressed : CityTheme.rowFill)
      )
  }
}

/// A row inside a `CityMenuCard`. The card supplies the background.
struct CityListRowStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
      .background(configuration.isPressed ? CityTheme.rowFillPressed : Color.clear)
      .contentShape(Rectangle())
  }
}

// MARK: Cards

/// One titled group of related facts or controls. Every panel uses the same inset and radius.
struct CityCard<Content: View>: View {
  var title: String? = nil
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      CityCardTitle(title: title)
      VStack(alignment: .leading, spacing: 12) {
        content()
      }
      .padding(14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: CityTheme.cardRadius, style: .continuous)
          .fill(CityTheme.navyCard)
      )
    }
  }
}

/// A list of actions that share one background, separated by `CityDivider`.
struct CityMenuCard<Content: View>: View {
  var title: String? = nil
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      CityCardTitle(title: title)
      VStack(alignment: .leading, spacing: 0) {
        content()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(CityTheme.navyCard)
      .clipShape(RoundedRectangle(cornerRadius: CityTheme.cardRadius, style: .continuous))
    }
  }
}

private struct CityCardTitle: View {
  let title: String?

  var body: some View {
    if let title = title {
      Text(title)
        .font(CityTheme.value)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 4)
        .accessibilityAddTraits(.isHeader)
    }
  }
}

struct CityDivider: View {
  var inset: CGFloat = 0

  var body: some View {
    Rectangle()
      .fill(CityTheme.stroke)
      .frame(height: 1)
      .padding(.leading, inset)
      .accessibilityHidden(true)
  }
}

/// Shows each map color beside its meaning.
struct CityLegend: View {
  struct Entry: Identifiable {
    let color: UInt32
    let label: String

    var id: String { label }
  }

  let entries: [Entry]

  var body: some View {
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 128), spacing: 12, alignment: .leading)],
      alignment: .leading,
      spacing: 8
    ) {
      ForEach(entries) { entry in
        HStack(spacing: 8) {
          RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color(hex: entry.color))
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
          Text(entry.label)
            .font(CityTheme.caption)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }
}

// MARK: Formatting Helpers

private func formatMagnitude(_ magnitude: UInt) -> String {
  let digits = String(magnitude)
  let count = digits.count
  guard count > 3 else { return digits }
  var out = String()
  out.reserveCapacity(count + (count - 1) / 3)
  for (i, ch) in digits.enumerated() {
    if i > 0 && (count - i) % 3 == 0 {
      out.append(",")
    }
    out.append(ch)
  }
  return out
}

func fmt(_ n: Int) -> String {
  let body = formatMagnitude(n.magnitude)
  return n < 0 ? "-\(body)" : body
}

func cash(_ n: Int) -> String {
  (n < 0 ? "−" : "") + "$" + formatMagnitude(n.magnitude)
}

func netCash(_ n: Int) -> String {
  (n > 0 ? "+" : "") + cash(n)
}

func cityRank(_ peak: Int) -> String {
  var result = "Settlement"
  for entry in CityTheme.ranks where peak >= entry.limit {
    result = entry.name
  }
  return result
}
