import Foundation

// MARK: Types

struct TaperJoin: Equatable {
  var prev: Int
  var next: Int
  var kind: Int
}

// MARK: RoadTransitions

/// Fit the extra lane into the first arterial tile. Derived on demand from
/// neighboring streets, so undoing or upgrading a link never leaves a stub.
enum RoadTransitions {
  static func taperAt(_ city: City, _ i: Int, _ along: Bool) -> TaperJoin? {
    let kind = city.type.safe(i)
    if kind != 13 && kind != 14 && kind != 47 { return nil }
    let x = i % kGridN
    let z = i / kGridN
    if city.crossing.safe(i) != 0 || terrainOf(city).water(x, z) { return nil }
    let delta = along ? 1 : kGridN
    let prev = (along && x == 0) ? 0 : city.type.safe(i - delta)
    let next = (along && x == kGridN - 1) ? 0 : city.type.safe(i + delta)
    func joins(_ t: Int) -> Bool {
      t == 1 || ((kind == 14 || kind == 47) && t == 13) || (kind == 47 && t == 14)
    }
    if !joins(prev) && !joins(next) { return nil }
    let hasCross: Bool
    if along {
      hasCross =
        RoadTopology.isStreet(city.type.safe(i - kGridN))
        || RoadTopology.isStreet(city.type.safe(i + kGridN))
    } else {
      hasCross =
        (x > 0 && RoadTopology.isStreet(city.type.safe(i - 1)))
        || (x < kGridN - 1 && RoadTopology.isStreet(city.type.safe(i + 1)))
    }
    if hasCross { return nil }
    return TaperJoin(prev: prev, next: next, kind: kind)
  }

  private static func profile(
    _ join: TaperJoin,
    _ u: Float
  ) -> (width: Float, wide: Float, median: Float) {
    let start = min(Float(1), (u + 0.5) * 1.23)
    let end = min(Float(1), (0.5 - u) * 1.23)
    let wide = min(join.prev == 1 ? start : 1, join.next == 1 ? end : 1)
    let divider = min(join.prev == 13 ? start : 1, join.next == 13 ? end : 1)
    return (
      width: 0.57 + 0.37 * wide,
      wide: wide,
      median: wide * (join.kind == 13 ? 0.078 : 0.044 + 0.034 * (1.0 - divider))
    )
  }

  static func laneOffset(
    _ city: City,
    _ x: Float,
    _ z: Float,
    _ along: Bool,
    _ variant: Float
  ) -> Float {
    let tx = Int(floor(x + 0.5))
    let tz = Int(floor(z + 0.5))
    if tx < 0 || tx >= kGridN || tz < 0 || tz >= kGridN { return 0.125 }
    let i = tz * kGridN + tx
    let t = city.type.safe(i)
    if t != 13 && t != 14 { return 0.125 }
    let transition = taperAt(city, i, along)
    let wide: Float =
      transition.map { profile($0, along ? x - Float(tx) : z - Float(tz)).wide } ?? 1.0
    return 0.125 + (variant > 0.5 ? 0.182 : -0.01) * wide
  }

  @discardableResult
  static func drawTaper(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int
  ) -> Bool {
    let along = RoadTopology.axis(city, x, z, i, city.type.safe(i))
    guard let join = taperAt(city, i, along) else { return false }
    let fx = Float(x)
    let fz = Float(z)

    func segment(
      _ shape: String,
      _ a: Float,
      _ y: Float,
      _ offset: Float,
      _ w: Float,
      _ h: Float,
      _ d: Float,
      _ color: UInt32,
      _ angle: Float = 0
    ) {
      if along {
        b.add(shape, fx + a, y, fz + offset, w, h, d, color, -angle)
      } else {
        b.add(shape, fx + offset, y, fz + a, d, h, w, color, angle)
      }
    }

    let n = lod == 2 ? 4 : 12
    let step: Float = 1.0 / Float(n)
    for k in 0..<n {
      let u = (Float(k) + 0.5) * step - 0.5
      let p = profile(join, u)
      let width = p.width
      let wide = p.wide
      let median = p.median
      let top: Float = 0.054 + 0.016 * wide
      // The two road classes share their edge height as well as their width.
      segment("asphalt", u, top * 0.5, 0, step + 0.003, top, width, 0x475972)
      if lod == 2 { continue }
      let slope = (profile(join, u + step * 0.5).width - profile(join, u - step * 0.5).width) / step
      for side: Float in [-1, 1] {
        let rot = atan((side * slope) * 0.5)
        segment(
          "box",
          u,
          top + 0.004,
          side * (width * 0.5 - 0.031),
          step * 1.08,
          0.008,
          0.016,
          0xfffced,
          rot
        )
        segment(
          "paving",
          u,
          top - 0.01,
          side * (width * 0.5 + 0.021),
          step * 1.08,
          0.025,
          0.046,
          0xbcc9cb,
          rot
        )
        if wide > 0.27 && (k % 4) < 2 {
          segment(
            "box",
            u,
            top + 0.004,
            side * wide * 0.211,
            step * 1.06,
            0.008,
            0.018,
            0xffffff,
            rot
          )
        }
        if join.kind == 14 && wide > 0.5 {
          segment(
            "box",
            u,
            top + 0.035,
            side * (width * 0.5 - 0.01),
            step * 1.08,
            0.072,
            0.026,
            0xcbd1d6,
            rot
          )
        }
      }
      segment(
        "box",
        u,
        top + 0.007,
        0,
        step + 0.002,
        0.014,
        max(Float(0.02), median),
        join.kind == 13 ? 0x85ac48 : 0xffc645
      )
    }
    return true
  }
}
