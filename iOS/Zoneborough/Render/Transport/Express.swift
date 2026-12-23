import Foundation

// MARK: ExpressRail

/// Portal mouth and overhead catenary. The underlying track remains continuous
/// so trains can travel into the same physical entrance in either direction.
enum ExpressRail {
  static func railDetail(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int
  ) {
    if lod > 1 { return }
    let along = RoadTopology.axis(city, x, z, i, 17)
    let fx = Float(x)
    let fz = Float(z)

    func part(
      _ a: Float,
      _ y: Float,
      _ s: Float,
      _ len: Float,
      _ h: Float,
      _ w: Float,
      _ color: UInt32,
      _ k: String = "box"
    ) {
      if along {
        b.add(k, fx + a, y, fz + s, len, h, w, color)
      } else {
        b.add(k, fx + s, y, fz + a, w, h, len, color)
      }
    }

    if city.portals.safe(i) != 0 {
      let step = along ? 1 : kGridN
      let positive = along ? x < kGridN - 1 : z < kGridN - 1
      let negative = along ? x > 0 : z > 0
      let through =
        positive && negative
        && RoadTopology.railAt(city, i + step)
        && RoadTopology.railAt(city, i - step)
      let end: Float = (positive && RoadTopology.railAt(city, i + step)) ? -1 : 1
      for side: Float in [-1, 1] {
        part(0.15 * end, 0.245, side * 0.319, 0.69, 0.5, 0.092, 0x6f7e91)
        part(-0.17 * end, 0.26, side * 0.31, 0.08, 0.48, 0.1, 0xd9dbce)
        part(-0.223 * end, 0.424, side * 0.31, 0.021, 0.083, 0.054, 0xffc158, "light")
      }
      part(0.15 * end, 0.54, 0, 0.7, 0.095, 0.79, 0xc4d3cf)
      if !through {
        part(0.445 * end, 0.25, 0, 0.083, 0.53, 0.61, 0x13233c)
      }
      part(-0.215 * end, 0.52, 0, 0.04, 0.075, 0.79, 0xf5b636)
      part(0.17 * end, 0.6, 0, 0.59, 0.043, 0.71, 0x48967b)
      return
    }

    if city.fast.safe(i) == 0
      || city.crossing.safe(i) != 0
      || city.over.safe(i) != 0
      || city.type.safe(i) == 18
    {
      return
    }
    if city.fast.safe(i) == 2 {
      // Sleek raised Maglev concrete guideway with glowing superconducting induction strips.
      part(0, 0.095, 0, 1.0, 0.085, 0.62, 0xe4ebf0)
      part(0, 0.145, 0, 1.0, 0.032, 0.18, 0x3b4d61)
      part(0, 0.164, 0, 0.98, 0.014, 0.075, 0x00e5ff, "light")
      for side: Float in [-1, 1] {
        part(0, 0.155, side * 0.285, 1.0, 0.075, 0.055, 0xc9d5df)
        if lod == 0 {
          part(0, 0.172, side * 0.252, 0.96, 0.018, 0.022, 0x38d9ff, "light")
        }
      }
      return
    }
    for side: Float in [-1, 1] {
      part(0, 0.106, side * 0.295, 0.975, 0.03, 0.042, 0x14bdca)
    }
    if (x + z) % 2 != 0 || lod != 0 { return }
    part(0, 0.32, -0.323, 0.03, 0.58, 0.03, 0x485c70)
    part(0, 0.61, -0.109, 0.029, 0.028, 0.46, 0xc6e5ed)
    part(0, 0.581, 0.013, 0.045, 0.057, 0.045, 0x29ded8, "light")
  }
}
