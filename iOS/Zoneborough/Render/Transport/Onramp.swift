import Foundation

// MARK: File-Local Palette and Helpers

private let kTar: UInt32 = 0x425270
private let kWhite: UInt32 = 0xfefef2
private let kConcrete: UInt32 = 0xb8c2ca
private let kGantrySteel: UInt32 = 0x5c6b7a
private let kSignGreen: UInt32 = 0x1d8a52

@inline(__always)
private func isHighway(_ t: Int) -> Bool {
  t == 14 || t == 47
}

@inline(__always)
private func isLocalRoad(_ t: Int) -> Bool {
  t == 1 || t == 12 || t == 13
}

// MARK: OnrampRender

enum OnrampRender {
  /// Adds swept acceleration/deceleration slip onramps, white chevron gore
  /// islands, and an overhead green highway directional gantry wherever a local
  /// street, one-way, or avenue connects to a Freeway (14) or Mega highway (47).
  static func drawFreewayOnramps(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ t: Int,
    _ lod: Int
  ) {
    if !isHighway(t) || city.crossing.safe(i) != 0 { return }
    let e = x < kGridN - 1 ? city.type.safe(i + 1) : 0
    let w = x > 0 ? city.type.safe(i - 1) : 0
    let s = z < kGridN - 1 ? city.type.safe(i + kGridN) : 0
    let n = z > 0 ? city.type.safe(i - kGridN) : 0

    let hwyEW = isHighway(e) || isHighway(w)
    let hwyNS = isHighway(n) || isHighway(s)
    if hwyEW && hwyNS { return }
    let along = hwyEW || !hwyNS

    // Check which perpendicular sides have a local road connecting to this highway.
    var sides: [Float] = []
    if along {
      if isLocalRoad(n) { sides.append(-1) }
      if isLocalRoad(s) { sides.append(1) }
    } else {
      if isLocalRoad(w) { sides.append(-1) }
      if isLocalRoad(e) { sides.append(1) }
    }
    if sides.isEmpty { return }

    let fx = Float(x)
    let fz = Float(z)
    func place(
      _ a: Float,
      _ y: Float,
      _ o: Float,
      _ len: Float,
      _ h: Float,
      _ wid: Float,
      _ col: UInt32,
      _ angle: Float = 0,
      _ shape: String = "box"
    ) {
      if along {
        b.add(shape, fx + a, y, fz + o, len, h, wid, col, angle)
      } else {
        b.add(shape, fx + o, y, fz + a, wid, h, len, col, angle)
      }
    }

    let alongSign: Float = along ? -1 : 1
    for side in sides {
      // Swept onramp / offramp deceleration & acceleration taper flares on both sides of the branch.
      for dir: Float in [-1, 1] {
        let flareAngle = alongSign * side * dir * 0.42
        // Asphalt slip-ramp apron flaring smoothly between the branch road and highway shoulder.
        place(dir * 0.34, 0.045, side * 0.44, 0.44, 0.048, 0.24, kTar, flareAngle, "asphalt")
        if lod < 2 {
          // Tapered concrete ramp curb & white gore chevron divider marking.
          place(dir * 0.4, 0.095, side * 0.49, 0.32, 0.068, 0.034, kConcrete, flareAngle)
          place(dir * 0.28, 0.075, side * 0.41, 0.22, 0.008, 0.016, kWhite, flareAngle)
          // Merge arrow on the acceleration lane.
          place(dir * 0.36, 0.076, side * 0.35, 0.12, 0.008, 0.036, kWhite)
        }
      }
    }

    // Overhead green highway exit/onramp gantry spanning the highway at lod 0.
    if lod == 0 && (RoadTopology.isStreet(along ? e : s) || RoadTopology.isStreet(along ? w : n)) {
      let gx: Float = along ? -0.34 : 0
      for side: Float in [-1, 1] {
        place(gx, 0.34, side * 0.47, 0.042, 0.56, 0.042, kGantrySteel)
      }
      place(gx, 0.62, 0, 0.04, 0.042, 0.98, kGantrySteel)
      place(gx + 0.022, 0.62, sides[0] * 0.2, 0.018, 0.14, 0.34, kSignGreen)
      place(gx + 0.034, 0.62, sides[0] * 0.2, 0.008, 0.026, 0.22, kWhite)
    }
  }
}
