import Foundation

// Most of the skyline is a mix of shorter towers. Only mature sites in the
// top tail can become landmarks, and only the highest draw in a 5x5 area wins.
enum TowerHeight {
  private static let baseHeights: [Double] = [0, 1.28, 1.93, 2.59, 3.26, 3.92]

  static func towerHeight(_ x: Int, _ z: Int, _ level: Int, _ area: Int = 1) -> Float {
    let rank = cityHash(x, z, 879)
    if level == 5 && rank > 0.972 && localPeak(x, z, rank) {
      let bonus = cityHash(x, z, 880)
      if area == 4 { return Float(10.4 + bonus * 1.3) }
      if area == 2 { return Float(8.4 + bonus * 1.2) }
      return Float(6.62 + bonus * 0.56)
    }
    let base = (level >= 0 && level < baseHeights.count) ? baseHeights[level] : 0.0
    let size: Double = area == 4 ? 1.26 : (area == 2 ? 1.16 : 1.0)
    return Float(base * size * (0.74 + 0.31 * rank + 0.28 * pow(rank, 5.0)))
  }

  private static func localPeak(_ x: Int, _ z: Int, _ rank: Double) -> Bool {
    for dz in -2...2 {
      for dx in -2...2 {
        if cityHash(x + dx, z + dz, 879) > rank {
          return false
        }
      }
    }
    return true
  }
}
