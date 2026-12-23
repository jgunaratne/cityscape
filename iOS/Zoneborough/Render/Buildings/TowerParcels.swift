import Foundation

// MARK: Tower Parcel Types

protocol TowerParcelCity {
  var type: [UInt8] { get }
  var level: [UInt8] { get }
  var site: [UInt8] { get }
  var over: [UInt8] { get }
  var viaduct: [UInt8] { get }
  var terrainId: String { get }
}

extension City: TowerParcelCity {}

struct TowerSite: Equatable {
  var anchor: Int
  var tiles: [Int]
  var width: Int
  var depth: Int
  var level: Int
}

struct LargeTowerSite: Equatable {
  var anchor: Int
  var width: Int
  var depth: Int
  var level: Int
}

// MARK: File-Local Swatches

private let kLargeGlass: [UInt32] = [0x207e96, 0x224274, 0x417d88, 0x816279, 0x36a99b]
private let kLargeStone: [UInt32] = [0xf4daa4, 0xc06a49, 0xc1d6d9, 0xefede2]
private let kSteppedTiers: [(Float, Float)] = [
  (1.59, 0.47),
  (1.22, 0.3),
  (0.85, 0.16),
  (0.54, 0.07),
]

// MARK: TowerParcels Namespace

enum TowerParcels {
  // Lots remain individually zoned and simulated. Pack mature lots in a stable
  // order, taking full squares before pairs, including across renderer chunks.
  // The low bits give the site's extent and the member's offset from its anchor.
  static func towerParcels(_ city: TowerParcelCity) -> [UInt8] {
    var parcels = [UInt8](repeating: 0, count: kGridLen)
    var eligible: [Int] = []
    let types = city.type
    let lv = city.level
    let sites = city.site
    let over = city.over
    let viaduct = city.viaduct
    let terrainId = city.terrainId
    let nycSpire = 93 * kGridN + 79
    let azureSpire = 77 * kGridN + 79

    for i in 0..<kGridLen {
      let t = types.safe(i)
      if (t != 10 && t != 11 && t != 35) || lv.safe(i) < 3 { continue }
      if sites.safe(i) != 0 || over.safe(i) != 0 || viaduct.safe(i) != 0 { continue }
      if t == 11
        && ((terrainId == "nyc" && i == nycSpire) || (terrainId == "azure" && i == azureSpire))
      {
        continue
      }
      eligible.append(i)
      parcels[i] = 1
    }

    func available(_ i: Int, _ j: Int) -> Bool {
      guard j >= 0 && j < kGridLen else { return false }
      return parcels[j] == 1 && types.safe(i) == types.safe(j)
    }

    func group(_ i: Int, _ shape: Int, _ level: Int) {
      let code = UInt8(truncatingIfNeeded: (level << 4) | shape)
      parcels[i] = code
      if (shape & 1) != 0 { parcels[i + 1] = code | 4 }
      if (shape & 2) != 0 { parcels[i + kGridN] = code | 8 }
      if shape == 3 { parcels[i + kGridN + 1] = code | 12 }
    }

    for i in eligible {
      if parcels[i] != 1 || i % kGridN == kGridN - 1 { continue }
      if available(i, i + 1) && available(i, i + kGridN) && available(i, i + kGridN + 1) {
        let sum = lv.safe(i) + lv.safe(i + 1) + lv.safe(i + kGridN) + lv.safe(i + kGridN + 1)
        group(i, 3, Int(round(Double(sum) / 4.0)))
      }
    }

    for i in eligible {
      if parcels[i] != 1 { continue }
      if i % kGridN != kGridN - 1 && available(i, i + 1) {
        let sum = lv.safe(i) + lv.safe(i + 1)
        group(i, 1, Int(round(Double(sum) / 2.0)))
      } else if available(i, i + kGridN) {
        let sum = lv.safe(i) + lv.safe(i + kGridN)
        group(i, 2, Int(round(Double(sum) / 2.0)))
      } else {
        parcels[i] = 0
      }
    }

    return parcels
  }

  static func towerSite(_ parcels: [UInt8]?, _ i: Int) -> TowerSite? {
    guard let parcels = parcels else { return nil }
    let code = parcels.safe(i)
    if code == 0 { return nil }
    let anchor = i - ((code & 4) != 0 ? 1 : 0) - ((code & 8) != 0 ? kGridN : 0)
    var tiles = [anchor]
    if (code & 1) != 0 { tiles.append(anchor + 1) }
    if (code & 2) != 0 { tiles.append(anchor + kGridN) }
    if (code & 3) == 3 { tiles.append(anchor + kGridN + 1) }
    return TowerSite(
      anchor: anchor,
      tiles: tiles,
      width: 1 + (code & 1),
      depth: 1 + ((code >> 1) & 1),
      level: code >> 4
    )
  }

  static func drawLargeTower(
    _ b: RecipeBuilder,
    _ site: TowerSite,
    _ kind: Int,
    _ lod: Int
  ) {
    drawLargeTower(
      b,
      LargeTowerSite(anchor: site.anchor, width: site.width, depth: site.depth, level: site.level),
      kind,
      lod
    )
  }

  // A shared multistory lobby and wings fill the parcel. Use actual windowed
  // volumes instead of stretching a one-lot building (or its window texture).
  static func drawLargeTower(
    _ b: RecipeBuilder,
    _ site: LargeTowerSite,
    _ kind: Int,
    _ lod: Int
  ) {
    let anchor = site.anchor
    let width = site.width
    let depth = site.depth
    let level = site.level
    let x = anchor % kGridN
    let z = anchor / kGridN
    let square = width == depth
    let turn = width == 1 || (square && cityHash(x, z, 863) < 0.5)
    let cx = Float(x) + Float(width - 1) * 0.5
    let cz = Float(z) + Float(depth - 1) * 0.5
    let finish = cityHash(x, z, 864)
    let style = Int(floor(cityHash(x, z, 865) * 4.0))
    let top = TowerHeight.towerHeight(x, z, level, width * depth)
    let wide: Float = square ? 1.84 : 0.91
    let plinth: Float = square ? 1.21 : 0.84
    let glass = kLargeGlass[min(kLargeGlass.count - 1, Int(floor(finish * 5.0)))]
    let stone = kLargeStone[min(kLargeStone.count - 1, Int(floor(cityHash(x, z, 866) * 4.0)))]
    let trim: UInt32 = finish < 0.5 ? 0xf9f5db : 0xe39f54
    let dark: UInt32 = 0x25394b
    let far = lod == 2
    let s: Float = cityHash(x, z, 867) < 0.5 ? 1 : -1

    func part(
      _ key: String,
      _ dx: Float,
      _ y: Float,
      _ dz: Float,
      _ w: Float,
      _ h: Float,
      _ d: Float,
      _ color: UInt32,
      _ rot: Float = 0
    ) {
      b.add(
        key,
        cx + (turn ? dz : dx) * s,
        y + h * 0.5,
        cz + (turn ? -dx : dz) * s,
        w,
        h,
        d,
        color,
        (turn ? Float.pi * 0.5 : 0) + rot
      )
    }

    func antenna(_ dx: Float, _ y: Float, _ h: Float) {
      part("box", dx, y, 0, 0.038, h, 0.038, trim)
      if !far {
        part("lamp", dx, y + h - 0.03, 0, 0.076, 0.076, 0.076, 0xff4838)
      }
    }

    part(kind == 10 ? "house" : "glass", 0, 0, 0, 1.84, plinth, wide, kind == 10 ? stone : dark)
    if !far {
      part("paving", 0, 0, 0, 1.98, 0.05, depth == width ? 1.98 : 0.985, 0xbac4bf)
      part("box", 0, plinth - 0.063, 0, 1.91, 0.064, wide + 0.04, kind == 35 ? 0x9454df : trim)
      part("lawn", 0, plinth, 0, 1.8, 0.025, wide - 0.04, 0x68b449)
      if lod == 0 {
        for side: Float in [-1, 1] {
          part("box", 0, 0.255, side * (wide * 0.5 + 0.008), 0.9, 0.045, 0.066, trim)
          part("light", 0, 0.056, (side * wide) * 0.5, 0.7, 0.19, 0.016, 0xffdf94)
          for u: Float in [-0.39, 0.39] {
            part("box", u, 0.042, side * (wide * 0.5 + 0.022), 0.038, 0.215, 0.038, dark)
          }
        }
      }
    }

    let rise = top - plinth
    let d: Float = square ? 1.23 : 0.71
    if style == 0 {
      // A stepped limestone crown, with inset glazed galleries and a beacon.
      var y = plinth
      for (w, h) in kSteppedTiers {
        let height = rise * h
        let tierDepth = d * (0.46 + w * 0.34)
        part(w < 0.6 ? "glass" : "house", 0, y, 0, w, height, tierDepth, w < 0.6 ? glass : stone)
        if !far {
          part("box", 0, y + height - 0.055, 0, w + 0.06, 0.055, tierDepth + 0.06, trim)
          for side: Float in [-1, 1] {
            part("glass", 0, y, (side * tierDepth) * 0.5, w * 0.34, height - 0.055, 0.065, glass)
          }
        }
        y += height
      }
      part("roof", 0, top, 0, 0.57, 0.51, 0.58, 0x359080)
      antenna(0, top + 0.46, 0.88)
    } else if style == 1 {
      // Divided towers with two inhabited skybridges and a cutaway crown.
      for side: Float in [-1, 1] {
        let h = rise * (side > 0 ? 1.0 : 0.81)
        part("slopeGlass", side * 0.471, plinth, 0, 0.67, h, d, glass, side > 0 ? 0 : Float.pi)
        part("box", side * 0.804, plinth, 0, 0.052, h + 0.08, d * 0.24, trim)
      }
      for t: Float in [0.29, 0.52] {
        part("glass", 0, plinth + t * rise, 0, 0.46, 0.28, d * 0.64, dark)
        if !far {
          part("light", 0, plinth + t * rise - 0.03, 0, 0.34, 0.03, d * 0.66, 0xffdb8e)
        }
      }
    } else if style == 2 {
      // Offset garden wing against a tapering, full-height central needle.
      part("taperGlass", 0.236, plinth, 0, 1.17, rise, d, glass)
      part("house", -0.51, plinth, 0, 0.63, rise * 0.49, d * 0.92, stone)
      part("glass", -0.41, plinth + rise * 0.49, 0, 0.43, rise * 0.17, d * 0.65, dark)
      part("roof", 0.236, top, 0, 0.41, 0.43, d * 0.36, trim)
      antenna(0.236, top + 0.4, 0.69)
      if !far {
        for t: Float in [0.21, 0.49, 0.76, 0.94] {
          let k = 1.0 - 0.68 * t
          part("box", 0.236, plinth + t * rise, 0, 1.17 * k + 0.06, 0.065, d * k + 0.06, trim)
        }
      }
    } else {
      // Three interlocking bays overlook a circular sky lounge.
      let ringCount = lod != 0 ? 3 : 6
      let fRingCount = Float(ringCount)
      for side in [-1, 0, 1] {
        let fSide = Float(side)
        let isOuter = side != 0
        let h = rise * (side == 0 ? 1.0 : (side < 0 ? 0.73 : 0.53))
        let w: Float = isOuter ? 0.79 : 0.98
        let bayDepth = d * (isOuter ? 0.8 : 1.0)
        part(
          far ? "roundGlassFar" : "roundGlass",
          fSide * 0.49,
          plinth,
          0,
          w,
          h,
          bayDepth,
          glass
        )
        if !far {
          part(
            "cylinder",
            fSide * 0.49,
            plinth + h,
            0,
            w + 0.05,
            0.061,
            bayDepth + 0.05,
            trim
          )
          for i in 1..<ringCount {
            part(
              "cylinder",
              fSide * 0.49,
              plinth + (Float(i) * h) / fRingCount,
              0,
              w + 0.035,
              0.037,
              bayDepth + 0.035,
              trim
            )
          }
        }
      }
      part(far ? "roundGlassFar" : "roundGlass", 0, top, 0, 0.74, 0.38, d * 0.76, dark)
      antenna(0, top + 0.38, 0.55)
    }
  }
}
