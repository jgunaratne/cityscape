import Foundation
import simd

// MARK: Skyline City Protocol

protocol SkylineCity {
  var terrainId: String { get }
}

extension City: SkylineCity {}

// MARK: RegionalLandmarks Namespace

// Original miniature silhouettes attached to ordinary, editable city lots.
// Each piece of the strait bridge belongs to its own tile so removing a road
// also removes the corresponding deck, towers, hangers, and cables.
enum RegionalLandmarks {
  static func straitBridge(
    _ b: RecipeBuilder,
    _ x: Int,
    _ z: Int,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let red: UInt32 = 0xe34c2f
    let dark: UInt32 = 0x9c3426

    func cable(_ t: Float) -> Float {
      let s = abs(t - 51.0)
      if s < 3.0 {
        let u = s / 3.0
        return 0.92 + 2.45 * u * u
      }
      return 3.37 - 1.96 * (s - 3.0)
    }

    for side: Float in [-1, 1] {
      let edge = fx + side * 0.49
      b.box(edge, 0.15, fz, 0.05, 0.16, 1.0, red)
      if z == 48 || z == 54 {
        b.box(edge, 1.6, fz, 0.155, 3.9, 0.21, red)
        b.box(edge, 0.02, fz, 0.26, 0.48, 0.41, 0xbac4c5)
        b.add("lamp", edge, 3.57, fz, 0.062, 0.068, 0.062, 0xff5942)
      }
      let n = lod != 0 ? 3 : 6
      let invN = 1.0 / Float(n)
      for j in 0..<n {
        let t = fz - 0.5 + Float(j) * invN
        let y = cable(t)
        let tNext = t + invN
        b.rod(
          Vec3(edge, y, t),
          Vec3(edge, cable(tNext), tNext),
          0.055,
          red
        )
        if lod == 0 || j % 2 == 0 {
          b.box(edge, (y + 0.19) * 0.5, t, 0.023, y - 0.19, 0.023, dark)
        }
      }
    }
    if z == 48 || z == 54 {
      for h: Float in [0.92, 1.49, 2.1, 2.7, 3.36] {
        b.box(fx, h, fz, 1.1, 0.09, 0.16, red)
      }
    }
  }

  static func skylineFeature(
    _ b: RecipeBuilder,
    _ city: SkylineCity,
    _ x: Int,
    _ z: Int,
    _ t: Int,
    _ lod: Int
  ) -> Bool {
    let id = city.terrainId
    if id == "sea" && t == 43 && x == 74 && z == 74 {
      let fx = Float(x + 1)
      let fz = Float(z + 1)
      b.add("paving", fx, 0.038, fz, 2.95, 0.076, 2.95, 0xd9d7cb)
      b.add("cylinder", fx, 0.135, fz, 2.2, 0.17, 2.2, 0xecc396)
      b.add("roundGlass", fx, 0.33, fz, 1.6, 0.24, 1.6, 0x578795)
      b.add("cylinder", fx, 2.48, fz, 0.21, 4.28, 0.21, 0xcedade)
      for i in 0..<3 {
        let a = (Float(i) * 2.0 * Float.pi) / 3.0
        let sa = sin(a)
        let ca = cos(a)
        func point(_ r: Float, _ y: Float) -> Vec3 {
          Vec3(fx + sa * r, y, fz + ca * r)
        }
        b.rod(point(0.75, 0.16), point(0.17, 2.6), 0.14, 0xf2f0e5)
        b.rod(point(0.17, 2.6), point(0.6, 4.6), 0.11, 0xf2f0e5)
      }
      let rings: [(Float, Float, Float, UInt32, String)] = [
        (2.62, 0.85, 0.13, 0xf2f0e5, "cylinder"),
        (4.55, 1.06, 0.19, 0xe2e1d4, "cylinder"),
        (4.7, 1.55, 0.11, 0xffb13e, "cylinder"),
        (4.87, 1.61, 0.22, 0x30637c, "roundGlass"),
        (5.02, 1.96, 0.1, 0xfffbf0, "cylinder"),
        (5.13, 1.51, 0.14, 0xf68530, "cylinder"),
        (5.22, 1.05, 0.07, 0xffb55f, "cylinder"),
        (5.62, 0.054, 0.81, 0xdfe8ec, "cylinder"),
      ]
      for (height, d, h, col, shape) in rings {
        b.add(shape, fx, height, fz, d, h, d, col)
      }
      b.add("lamp", fx, 6.04, fz, 0.09, 0.09, 0.09, 0xff5942)
      return true
    }

    let civic = id == "la" && t == 38 && x == 81 && z == 64
    let office = id == "nyc" && t == 11 && x == 79 && z == 93
    if !civic && !office { return false }

    let fx = Float(x) + (civic ? 0.5 : 0.0)
    let fz = Float(z) + (civic ? 0.5 : 0.0)
    let stone: UInt32 = civic ? 0xffefd3 : 0xdbceaf
    let pad: Float = civic ? 1.98 : 0.98
    b.add("paving", fx, 0.04, fz, pad, 0.08, pad, 0xcfc8ba)

    let tiers: [(Float, Float)] =
      civic
      ? [
        (1.76, 0.62),
        (1.31, 0.39),
        (0.95, 2.32),
        (0.79, 0.37),
        (0.64, 0.21),
      ]
      : [
        (0.92, 0.95),
        (0.79, 1.46),
        (0.68, 3.18),
        (0.52, 0.54),
        (0.38, 0.34),
        (0.26, 0.24),
      ]

    var y: Float = 0.08
    for (w, h) in tiers {
      b.add("house", fx, y + h * 0.5, fz, w, h, w, stone)
      if lod == 0 {
        for side: Float in [-1, 1] {
          for edge: Float in [-0.41, 0, 0.41] {
            b.box(fx + w * edge, y + h * 0.5, fz + (side * w) * 0.5, 0.042, h, 0.034, 0xfff0ca)
            b.box(fx + (side * w) * 0.5, y + h * 0.5, fz + w * edge, 0.034, h, 0.042, 0xfff0ca)
          }
        }
      }
      y += h
      b.box(fx, y, fz, w + 0.025, 0.045, w + 0.025, 0x8e9e9b)
    }

    if civic {
      b.add("roof", fx, y + 0.21, fz, 0.72, 0.42, 0.72, 0x998a66)
    } else {
      b.add("cylinder", fx, y + 0.31, fz, 0.12, 0.65, 0.12, 0xe9a451)
      b.add("cylinder", fx, y + 0.86, fz, 0.032, 0.75, 0.032, 0xe2e6e8)
      b.add("lamp", fx, y + 1.26, fz, 0.065, 0.065, 0.065, 0xff8d50)
    }
    return true
  }
}
