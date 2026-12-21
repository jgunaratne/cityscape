import Foundation
import simd

// MARK: File-Local Constants

private let kPearl: UInt32 = 0xf9f6e8
private let kSteel: UInt32 = 0x293b50
private let kBrass: UInt32 = 0xeeb05c
private let kCopper: UInt32 = 0xb56642
private let kGreen: UInt32 = 0x67b442
private let kFrost: UInt32 = 0xb6f6ff

private let kRegions: [String: Int] = [
  "azure": 0,
  "nyc": 1,
  "sf": 2,
  "sea": 3,
  "la": 4,
]

private let kDistantShapes: [String: String] = [
  "roundGlass": "roundGlassFar",
  "twistGlass": "twistGlassFar",
  "cylinder": "cylinderFar",
]

private let kGlassColors: [UInt32] = [
  0x0c5a6a, 0x222f65, 0x3c9ed9, 0x81517f, 0x149574, 0x26334b, 0x75cecc, 0xc47948,
]

private let kMasonry: [UInt32] = [
  0xc96143, 0xffdcad, 0xb0523d, 0xf0dcc4, 0xe08b57, 0x9e5647,
]

private let kMetals: [UInt32] = [kBrass, kPearl, 0x9cbfce, 0xbb7752]

// Assign adjacent lots disjoint lists, including across zone and chunk
// boundaries. Each list mixes homes, workplaces and multi-use designs.
private let kStyles: [[String]] = [
  ["cascade", "organ", "loft", "gate", "sail", "lattice"],
  ["drum", "stack", "lantern", "club", "helix", "pinnacle"],
]

private let kZAxis = Vec3(0, 0, 1)

// MARK: Skyscrapers Namespace

enum Skyscrapers {
  static func skyscraperStyle(
    _ terrain: String?,
    _ x: Int,
    _ z: Int,
    _ kind: Int,
    _ level: Int
  ) -> String? {
    if level < 1 || (kind != 10 && kind != 11 && kind != 35) { return nil }
    if terrain == "azure" && x == 79 && z == 77 && kind == 11 { return nil }
    let region = terrain.flatMap { kRegions[$0] } ?? 0
    // Keep a share of the established skyline, including neighborhood styles.
    if cityHash(x, z, 831 + region) >= 0.74 { return nil }
    let group = kStyles[(x + z + region) & 1]
    let seed = cityHash(x, z, 840 + region)
    // Give residential blocks more balconies and office blocks more curtain walls.
    let offset = kind == 10 ? 0 : (kind == 11 ? 3 : 1)
    let choice = (Int(floor(seed * 8.0)) + offset) % group.count
    // Very young buildings are still compact; reserve tall crowns for later.
    if level == 1 && choice >= 2 { return nil }
    if level == 2 && choice >= 4 { return nil }
    return group[choice]
  }

  // Local coordinates start at the bottom of each piece. Turn the entire
  // building, including entrances, roof gardens and tilted steelwork, as a unit.
  static func skyscraper(
    _ b: RecipeBuilder,
    _ style: String,
    _ x: Int,
    _ z: Int,
    _ kind: Int,
    _ level: Int,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let seed = cityHashF(x, z, 852)
    let yaw = Float(floor(cityHash(x, z, 853) * 4.0)) * (Float.pi * 0.5)
    let sinY = round(sin(yaw))
    let cosY = round(cos(yaw))
    let glassIdx = min(
      kGlassColors.count - 1,
      Int(floor(cityHash(x, z, 854) * Double(kGlassColors.count)))
    )
    let brickIdx = min(
      kMasonry.count - 1,
      Int(floor(cityHash(x, z, 855) * Double(kMasonry.count)))
    )
    let metalIdx = min(3, Int(floor(cityHash(x, z, 856) * 4.0)))
    let glass = kGlassColors[glassIdx]
    let brick = kMasonry[brickIdx]
    let metal = kMetals[metalIdx]
    let finish = cityHash(x, z, 857)
    let mixed = kind == 35
    let far = lod == 2
    let close = lod == 0
    let topScale: Float = mixed ? 0.92 : (kind == 11 ? 1.05 : 1.0)
    let top = TowerHeight.towerHeight(x, z, level) * topScale
    let base: Float = far ? 0 : (mixed ? 0.35 : 0.24)
    let rise = top - base

    func part(
      _ shape: String,
      _ dx: Float,
      _ bottom: Float,
      _ dz: Float,
      _ w: Float,
      _ h: Float,
      _ d: Float,
      _ color: UInt32,
      _ turn: Float = 0
    ) {
      let resolved = far ? (kDistantShapes[shape] ?? shape) : shape
      b.add(
        resolved,
        fx + dx * cosY + dz * sinY,
        bottom + h * 0.5,
        fz + dz * cosY - dx * sinY,
        w,
        h,
        d,
        color,
        yaw + turn
      )
    }

    // Slender rectangular beams with a pitch in the local facade plane.
    // Matches Three.js Quaternion.setFromEuler(Euler(0, angle, atan2(climb, span), 'YXZ')).
    func beam(
      _ dx: Float,
      _ y: Float,
      _ dz: Float,
      _ span: Float,
      _ climb: Float,
      _ thickness: Float,
      _ depth: Float,
      _ color: UInt32,
      _ side: Bool = false
    ) {
      let angle = yaw + (side ? Float.pi * 0.5 : 0)
      let rotation = quatMultiply(
        quatFromYaw(angle),
        quatFromAxisAngle(kZAxis, atan2(climb, span))
      )
      b.add(
        "box",
        fx + dx * cosY + dz * sinY,
        y,
        fz + dz * cosY - dx * sinY,
        hypot(span, climb),
        thickness,
        depth,
        color,
        0,
        rotation
      )
    }

    func mast(_ dx: Float, _ bottom: Float, _ dz: Float, _ h: Float) {
      part("box", dx, bottom, dz, 0.024, h, 0.024, kPearl)
      if !far {
        part("lamp", dx, bottom + h - 0.02, dz, 0.05, 0.05, 0.05, 0xff5541)
      }
    }

    func garden(_ dx: Float, _ y: Float, _ dz: Float, _ w: Float, _ d: Float) {
      part("lawn", dx, y, dz, w, 0.022, d, kGreen)
      if close {
        for s: Float in [-1, 1] {
          part(
            "shrub",
            dx + s * w * 0.29,
            y + 0.015,
            dz,
            0.11,
            0.11 + (s + 1) * 0.032,
            0.11,
            s < 0 ? 0x298855 : 0x89c749
          )
        }
      }
    }

    if !far {
      part("paving", 0, 0, 0, 0.96, 0.04, 0.96, 0xd5cfc0)
      part(mixed ? "glass" : "box", 0, 0.04, 0, 0.8, base - 0.07, 0.77, kSteel)
      part("box", 0, base - 0.03, 0, 0.85, 0.03, 0.82, mixed ? 0x9454df : metal)
      if close {
        part(
          "light",
          0,
          0.05,
          0.385,
          mixed ? 0.65 : 0.31,
          0.11,
          0.014,
          mixed ? 0xffda87 : kFrost
        )
        part("box", 0, 0.16, 0.42, mixed ? 0.7 : 0.39, 0.022, 0.13, mixed ? 0x7947bb : kPearl)
        for s: Float in [-1, 1] {
          part("box", s * 0.14, 0.04, 0.397, 0.021, 0.12, 0.022, kSteel)
        }
      }
    }

    switch style {
    case "helix":
      // The maintenance decks follow the rotating floor plates.
      let w: Float = 0.54 + 0.07 * seed
      let twist = TowerShapes.TWIST
      part("twistGlass", 0, base, 0, w, rise, w, glass)
      if !far {
        for i in 1..<6 {
          let t = Float(i) / 6.0
          part("box", 0, base + t * rise - 0.02, 0, w + 0.05, 0.04, w + 0.05, metal, t * twist)
        }
      }
      part("box", 0, top, 0, w + 0.055, 0.055, w + 0.055, metal, twist)
      part("glass", 0, top + 0.055, 0, 0.36, 0.19, 0.36, glass, twist)
      if !far {
        part(
          "light",
          0,
          top + 0.245,
          0,
          0.38,
          0.025,
          0.38,
          finish < 0.5 ? kFrost : 0xffd68a,
          twist
        )
      }
      if finish > 0.6 {
        part("roof", 0, top + (far ? 0.245 : 0.27), 0, 0.39, 0.29, 0.39, kSteel, twist)
      }

    case "sail":
      let drop = TowerShapes.CUT * rise
      part("slopeGlass", 0, base, 0, 0.67, rise, 0.52, glass)
      beam(0, top - drop * 0.5, 0, 0.71, (drop * 0.71) / 0.67, 0.052, 0.57, kPearl)
      part("box", 0.337, base, 0, 0.05, rise + 0.14, 0.09, metal)
      if !far {
        part("house", -0.254, base, 0.03, 0.272, rise * 0.56, 0.58, 0xe3e1cb)
        for side: Float in [-1, 1] {
          beam(0, top - drop * 0.5 - 0.13, side * 0.264, 0.67, drop, 0.026, 0.026, kFrost)
        }
        part("lamp", 0.337, top + 0.13, 0, 0.044, 0.044, 0.044, kFrost)
      }

    case "pinnacle":
      let w: Float = 0.78
      let taper = TowerShapes.TAPER
      part("taperGlass", 0, base, 0, w, rise, w, glass)
      part("roof", 0, top, 0, w * taper + 0.018, 0.35, w * taper + 0.018, metal)
      mast(0, top + 0.3, 0, 0.34 + seed * 0.44)
      if !far {
        for side: Float in [-1, 1] {
          let center = (side * w * (1.0 + taper)) * 0.25
          let shift = (side * w * (1.0 - taper)) * 0.5
          beam(center, base + rise * 0.5, 0, shift, -rise, 0.04, 0.08, kPearl)
          beam(0, base + rise * 0.5, center, shift, rise, 0.04, 0.08, kPearl, true)
        }
        for t: Float in [0.32, 0.68, 1.0] {
          let size = w * (1.0 - (1.0 - taper) * t) + 0.04
          part("box", 0, base + rise * t - 0.04, 0, size, 0.04, size, metal)
        }
      }

    case "lattice":
      let w: Float = 0.606
      part("glass", 0, base, 0, w, rise, w, 0x254867)
      let bays = max(2, Int(round(rise / 1.35)))
      let fBays = Float(bays)
      if !far {
        for i in 0..<bays {
          let y = base + (rise * (Float(i) + 0.5)) / fBays
          for s: Float in [-1, 1] {
            for dir: Float in [-1, 1] {
              beam(0, y, s * 0.311, w, (dir * rise) / fBays, 0.035, 0.04, metal)
              beam(s * 0.311, y, 0, w, (dir * rise) / fBays, 0.035, 0.04, metal, true)
            }
          }
        }
      }
      part("box", 0, top, 0, 0.67, 0.08, 0.67, metal)
      part("glass", 0, top + 0.08, 0, 0.41, 0.16, 0.41, glass)
      for s: Float in [-1, 1] {
        mast(s * 0.16, top + 0.24, 0, 0.48 + 0.19 * seed)
      }

    case "gate":
      // Leave a real opening between the wings, even in the distant model.
      for s: Float in [-1, 1] {
        part("glass", s * 0.274, base, 0, 0.229, rise, 0.46, glass)
        if !far {
          for edge: Float in [-1, 1] {
            part("box", s * 0.39, base, edge * 0.22, 0.049, rise, 0.07, metal)
          }
        }
      }
      part("glass", 0, top - 0.36, 0, 0.78, 0.36, 0.51, kSteel)
      part("box", 0, top, 0, 0.84, 0.07, 0.55, metal)
      if !far {
        part("light", 0, top - 0.4, 0, 0.78, 0.04, 0.52, 0xffcd69)
        part("house", 0, base, 0, 0.51, rise * 0.29, 0.42, brick)
        if finish < 0.55 {
          garden(0, top + 0.07, 0, 0.65, 0.36)
        } else {
          part("glass", -0.165, top + 0.07, 0, 0.36, 0.16, 0.37, glass)
          part("wedge", -0.165, top + 0.23, 0, 0.38, 0.14, 0.39, kSteel)
          garden(0.18, top + 0.07, 0, 0.32, 0.36)
        }
      }

    case "cascade":
      // Each setback leaves a continuous planted terrace facing the street.
      let tiers = 3 + (level >= 4 ? 1 : 0)
      let fTiers = Float(tiers)
      let step = rise / fTiers
      for i in 0..<tiers {
        let fi = Float(i)
        let d: Float = 0.78 - fi * 0.151
        let dz: Float = -0.075 * fi
        let y = base + (rise * fi) / fTiers
        let odd = (i % 2) != 0
        part(odd ? "glass" : "house", 0, y, dz, 0.694, step, d, odd ? glass : brick)
        if far { continue }
        part("box", 0, y + step - 0.039, dz, 0.75, 0.046, d + 0.06, kPearl)
        garden(0, y + step + 0.007, dz + d * 0.5 - 0.06, 0.67, 0.13)
      }

    case "drum":
      // Sweeping balconies and a rooftop pool, garden or penthouse.
      let rim = finish < 0.5 ? kPearl : metal
      part("roundGlass", 0, base, 0, 0.64, rise, 0.54, glass)
      if !far {
        let floors = min(11, Int(ceil(rise / 0.44)))
        let fFloors = Float(floors)
        for i in stride(from: 1, to: floors, by: 1) {
          let fi = Float(i)
          part(
            "cylinder",
            sin(fi * 1.6) * 0.055,
            base + (rise * fi) / fFloors,
            0,
            0.777,
            0.044,
            0.68,
            rim
          )
        }
      }
      part("cylinder", 0, top, 0, 0.76, 0.07, 0.68, rim)
      if far { break }
      if finish < 0.4 {
        part("cylinder", 0.036, top + 0.07, 0, 0.51, 0.012, 0.42, 0x19c5d6)
        part("wood", -0.234, top + 0.07, 0, 0.11, 0.085, 0.32, 0xc47441)
      } else if finish < 0.72 {
        garden(0, top + 0.07, 0, 0.53, 0.41)
        part("box", 0, top + 0.092, 0, 0.02, 0.16, 0.02, kSteel)
        part("cone", 0, top + 0.25, 0, 0.235, 0.075, 0.235, 0xf4603c)
      } else {
        part("roundGlass", 0, top + 0.07, 0, 0.46, 0.21, 0.41, glass)
        part("cylinder", 0, top + 0.28, 0, 0.49, 0.032, 0.44, rim)
      }

    case "stack":
      let n = level >= 4 ? 4 : 3
      let h = rise / Float(n)
      part("house", 0, base, 0, 0.33, rise, 0.32, kSteel)
      for i in 0..<n {
        let px: Float = (i % 2) != 0 ? -0.096 : 0.096
        let y = base + Float(i) * h
        part("glass", px, y, 0, 0.61, 0.84 * h, 0.56, glass)
        if !far {
          part("box", px, y + 0.84 * h, 0, 0.65, 0.033, 0.59, metal)
          if h > 0.5 || i == n - 1 {
            garden(px, y + 0.84 * h + 0.033, 0.222, 0.59, 0.11)
          }
        }
      }

    case "organ":
      // Three fluted bays step down from a central glass shaft.
      let offsets: [Float] = [0, -0.19, 0.19]
      for i in 0..<3 {
        let dx = offsets[i]
        let dz: Float = i != 0 ? 0.137 : -0.12
        let h = rise * (1.0 - 0.168 * Float(i))
        let d: Float = i != 0 ? 0.414 : 0.52
        part("roundGlass", dx, base, dz, d, h, d, i == 1 ? 0x286985 : glass)
        if !far {
          part("cylinder", dx, base + h, dz, d + 0.04, 0.047, d + 0.04, metal)
          part(
            "cylinder",
            dx,
            base + h + 0.047,
            dz,
            d * 0.77,
            0.053,
            d * 0.77,
            finish < 0.45 ? kSteel : 0x468d79
          )
          let zSign: Float = i != 0 ? 1 : -1
          part("box", dx, base, dz + (zSign * d) * 0.5, 0.049, h, 0.043, metal)
        }
        if i == 0 && finish > 0.64 {
          mast(dx, top, dz, 0.46)
        }
      }

    case "lantern":
      let step = rise * 0.72
      part("house", 0, base, 0, 0.71, step, 0.65, brick)
      part("house", 0, base + step, 0, 0.5, rise - step, 0.46, 0xffe4bc)
      part("roof", 0, top, 0, 0.555, 0.38, 0.515, finish < 0.6 ? 0x318378 : kCopper)
      part("box", 0, top + 0.31, 0, 0.1, 0.185, 0.1, kBrass)
      if !far {
        part("box", 0, base + step - 0.048, 0, 0.78, 0.07, 0.71, kPearl)
        part("light", 0, top - 0.067, 0, 0.526, 0.05, 0.49, 0xffce72)
        for s: Float in [-1, 1] {
          for t: Float in [-1, 1] {
            part("box", s * 0.33, base, t * 0.305, 0.085, step + 0.11, 0.082, 0xffd8ae)
          }
        }
        part("lamp", 0, top + 0.48, 0, 0.085, 0.09, 0.085, 0xffc04c)
      }

    case "loft":
      part("house", 0, base, 0, 0.745, rise, 0.622, finish < 0.5 ? brick : 0x964439)
      part("box", 0, top, 0, 0.807, 0.071, 0.68, kSteel)
      part("cylinder", -0.144, top + 0.071, 0, 0.25, 0.24, 0.25, kCopper)
      part("cone", -0.144, top + 0.311, 0, 0.278, 0.108, 0.278, kSteel)
      if !far {
        part("house", 0.16, top + 0.071, -0.06, 0.225, 0.15, 0.33, brick)
        for s: Float in [-1, 1] {
          part("cylinder", -0.144, top + 0.193 + s * 0.071, 0, 0.26, 0.018, 0.26, kSteel)
          for dx: Float in [-0.344, 0, 0.344] {
            part("box", dx, base, s * 0.319, 0.048, rise, 0.054, 0xec9d63)
          }
          part("box", s * 0.369, base, 0, 0.041, rise, 0.145, kSteel)
        }
        if close {
          for i in stride(from: Float(0.26), to: rise, by: 0.37) {
            part("box", 0.157, base + i, 0.35, 0.24, 0.023, 0.094, kSteel)
          }
        }
      }

    case "club":
      // A cantilevered rooftop restaurant, on a narrower glazed neck.
      part("house", 0, base, 0, 0.475, rise * 0.85, 0.47, brick)
      part("glass", 0, base + rise * 0.85, 0, 0.374, rise * 0.15, 0.374, glass)
      part("roundGlass", 0, top, 0, 0.814, 0.265, 0.814, glass)
      part("cylinder", 0, top + 0.265, 0, 0.86, 0.048, 0.86, metal)
      if !far {
        part("cylinder", 0, top - 0.067, 0, 0.86, 0.067, 0.86, metal)
        part("cylinder", 0, top + 0.313, 0, 0.517, 0.112, 0.517, kSteel)
        part("glass", -0.22, base, 0.09, 0.206, rise * 0.6, 0.54, glass)
        for s: Float in [-1, 1] {
          for edge: Float in [-1, 1] {
            part("box", s * 0.227, base, edge * 0.23, 0.053, rise * 0.85, 0.056, kPearl)
          }
        }
      }
      mast(0, top + 0.313, 0, 0.462)

    default:
      break
    }
  }
}
