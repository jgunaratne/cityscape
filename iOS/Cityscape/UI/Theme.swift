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
    opacity: 0.17
  )
  static let rowFill = Color.white.opacity(0.07)
  static let rowFillPressed = Color.white.opacity(0.14)
  static let shadow = Color(hex: 0x091728, opacity: 0.45)

  // Layout metrics.
  static let inset: CGFloat = 20
  static let radius: CGFloat = 18
  static let controlRadius: CGFloat = 11

  // Rounded typography helpers (approximating Nunito Sans).
  static func font(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
    Font.system(size: size, weight: weight, design: .rounded)
  }

  static let title = font(20, weight: .heavy)
  static let heading = font(15, weight: .heavy)
  static let body = font(14, weight: .semibold)
  static let label = font(13, weight: .bold)
  static let caption = font(12, weight: .semibold)
  static let micro = font(11, weight: .bold)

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
    2: "Residential",
    3: "Commercial",
    4: "Industrial",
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
      .shadow(color: CityTheme.shadow, radius: 14, x: 0, y: 8)
  }
}

extension View {
  func citySurface(cornerRadius: CGFloat = CityTheme.radius) -> some View {
    modifier(CitySurface(cornerRadius: cornerRadius))
  }
}

// MARK: Shared Button Styles

struct CityPrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(CityTheme.font(14, weight: .heavy))
      .foregroundStyle(CityTheme.navy)
      .frame(maxWidth: .infinity, minHeight: 44)
      .padding(.horizontal, 14)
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
    let border = isSelected ? CityTheme.gold.opacity(0.85) : CityTheme.stroke

    return configuration.label
      .font(CityTheme.label)
      .foregroundStyle(active ? Color.white : CityTheme.pale)
      .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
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
