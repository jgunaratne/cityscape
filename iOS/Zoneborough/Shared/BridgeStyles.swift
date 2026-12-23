import Foundation

// Numeric IDs are part of city saves and player construction messages.
enum BridgeStyles {
  static let names: [String] = [
    "Auto",
    "Beam",
    "Golden Gate",
    "Cable-stayed",
    "Arch",
    "Truss",
  ]

  static func isBridgeTool(_ tool: Int) -> Bool {
    switch tool {
    case 1, 12, 13, 14, 15, 17, 36, 46, 47, 62:
      return true
    default:
      return false
    }
  }
}
