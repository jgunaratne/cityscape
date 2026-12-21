import Foundation

// Density is the permitted land use. Level is the development stage (vacant
// through mature). Mixed buildings provide both housing and retail jobs.
enum Zoning {
  static let densities: [Int: [Int]] = [
    2: [2, 29, 10],
    3: [3, 30, 11],
    4: [4, 31, 32],
    33: [33, 34, 35],
  ]

  private static let group: [UInt8] = {
    var table = Array(repeating: UInt8(0), count: 36)
    for (key, types) in densities {
      for id in types {
        table[id] = UInt8(key)
      }
    }
    return table
  }()

  @inline(__always)
  static func zoneGroup(_ t: Int) -> Int {
    group.safe(t)
  }

  @inline(__always)
  static func isZone(_ t: Int) -> Bool {
    group.safe(t) != 0
  }

  @inline(__always)
  static func isHome(_ t: Int) -> Bool {
    let g = group.safe(t)
    return g == 2 || g == 33
  }

  @inline(__always)
  static func isShop(_ t: Int) -> Bool {
    let g = group.safe(t)
    return g == 3 || g == 33
  }

  @inline(__always)
  static func isFactory(_ t: Int) -> Bool {
    group.safe(t) == 4
  }

  @inline(__always)
  static func zoneDemand(_ t: Int, _ d: [Double]) -> Double {
    let g = group.safe(t)
    if g == 33 {
      return d.count >= 2 ? (d[0] + d[1]) / 2.0 : 0
    }
    let idx = g - 2
    return (idx >= 0 && idx < d.count) ? d[idx] : 0
  }

  static let housing: [Int: [Int]] = [
    2: [0, 2, 3, 4, 5, 6],
    29: [0, 38, 72, 112, 152, 210],
    10: [0, 140, 260, 420, 620, 880],
    33: [0, 12, 24, 40, 62, 90],
    34: [0, 45, 85, 140, 195, 270],
    35: [0, 108, 205, 310, 460, 650],
  ]

  static let employment: [Int: [Int]] = [
    3: [0, 14, 28, 46, 70, 100],
    30: [0, 50, 88, 140, 212, 315],
    11: [0, 110, 210, 340, 500, 720],
    4: [0, 22, 42, 68, 100, 140],
    31: [0, 66, 120, 195, 275, 390],
    32: [0, 142, 248, 395, 540, 800],
    33: [0, 8, 16, 24, 36, 50],
    34: [0, 26, 48, 75, 106, 145],
    35: [0, 61, 112, 180, 266, 390],
  ]

  static let zoningTools: [ToolDef] = {
    let specs: [(String, Int)] = [
      ("Medium residential", 65),
      ("Medium commercial", 75),
      ("Medium industrial", 75),
      ("High industrial", 160),
      ("Low mixed use", 35),
      ("Medium mixed use", 85),
      ("High mixed use", 185),
    ]
    return specs.enumerated().map { i, spec in
      let id = 29 + i
      var parts: [String] = []
      if let r = housing[id] {
        parts.append("\(r[1])–\(r[5]) residents")
      }
      if let j = employment[id] {
        parts.append("\(j[1])–\(j[5]) jobs")
      }
      let description = parts.joined(separator: " and ") + " per lot"
      return ToolDef(
        id: id,
        name: spec.0,
        cost: spec.1,
        unlock: 0,
        description: description
      )
    }
  }()
}

// MARK: Top-Level Exports

let densities: [Int: [Int]] = Zoning.densities
let housing: [Int: [Int]] = Zoning.housing
let employment: [Int: [Int]] = Zoning.employment
let zoningTools: [ToolDef] = Zoning.zoningTools

@inline(__always)
func zoneGroup(_ t: Int) -> Int {
  Zoning.zoneGroup(t)
}

@inline(__always)
func isZone(_ t: Int) -> Bool {
  Zoning.isZone(t)
}

@inline(__always)
func isHome(_ t: Int) -> Bool {
  Zoning.isHome(t)
}

@inline(__always)
func isShop(_ t: Int) -> Bool {
  Zoning.isShop(t)
}

@inline(__always)
func isFactory(_ t: Int) -> Bool {
  Zoning.isFactory(t)
}

@inline(__always)
func zoneDemand(_ t: Int, _ d: [Double]) -> Double {
  Zoning.zoneDemand(t, d)
}
