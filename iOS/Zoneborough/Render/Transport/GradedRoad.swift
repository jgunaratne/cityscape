import Foundation
import simd

// MARK: File-Local Palette

private let kHillTunnelElevD: Double = 1.6

private let kTarRoad: UInt32 = 0x536077
private let kTarArterial: UInt32 = 0x425270
private let kTarMega: UInt32 = 0x384660
private let kWhite: UInt32 = 0xfefef2
private let kYellow: UInt32 = 0xffc140
private let kConcrete: UInt32 = 0xa9b3bc
private let kPortalDark: UInt32 = 0x141922
private let kEmbankment: UInt32 = 0x8e99a3

// MARK: GradedRoad

enum GradedRoad {
  static let HILL_TUNNEL_ELEV: Float = 1.6

  static func isHillTunnel(_ city: City, _ x: Int, _ z: Int, _ t: Int) -> Bool {
    if !RoadTopology.isStreet(t) { return false }
    let terrain = terrainOf(city)
    return !terrain.water(x, z) && terrain.elevation(x, z) >= kHillTunnelElevD
  }

  /// Shared deck-base elevation for graded hillside roads and curved hillside
  /// roads so straight, curved, and flat tiles meet with zero vertical seam and
  /// uphill cross-slopes never poke through wide highways.
  /// Returns the base Y where a standard road deck (top at `base + 0.070`) sits.
  static func roadDeckHeight(
    _ elevFn: (Float, Float) -> Float,
    _ wx: Float,
    _ wz: Float,
    _ nx: Float,
    _ nz: Float,
    _ width: Float
  ) -> Float {
    let hw = width * 0.48
    let hCenter = max(Float(0), elevFn(wx, wz))
    let hLeft = max(Float(0), elevFn(wx - nx * hw, wz - nz * hw))
    let hRight = max(Float(0), elevFn(wx + nx * hw, wz + nz * hw))
    return max(hCenter, max(hLeft, hRight))
  }

  /// Draws a continuous multi-segment graded road following hillside elevation
  /// smoothly across the tile without stair-step seams or terrain poke-through.
  static func drawGradedRoad(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ t: Int,
    _ along: Bool,
    _ elevFn: (Float, Float) -> Float,
    _ lod: Int
  ) {
    let fx = Float(x)
    let fz = Float(z)
    let segs = lod == 2 ? 2 : 4
    let du: Float = 1.0 / Float(segs)
    let isLocal = t == 1
    let isMega = t == 47
    let isFreeway = t == 14
    let isAvenue = t == 13
    let width: Float = isLocal ? 0.58 : (isMega ? 1.0 : 0.94)
    let asphalt: UInt32 = isLocal ? kTarRoad : (isMega ? kTarMega : kTarArterial)
    let pitchAxis = along ? Vec3(0, 0, 1) : Vec3(-1, 0, 0)
    let prevLift = b.lift
    let prevPitch = b.pitch
    defer {
      b.lift = prevLift
      b.pitch = prevPitch
    }

    func sampleH(_ u: Float) -> Float {
      let wx = along ? fx + u : fx
      let wz = along ? fz : fz + u
      // Match curved and flat road deck tops (base + 0.070; here asphalt top is hm + 0.050).
      return roadDeckHeight(elevFn, wx, wz, along ? 0 : 1, along ? 1 : 0, width) + 0.02
    }

    for s in 0..<segs {
      let u0: Float = -0.5 + Float(s) * du
      let u1 = u0 + du
      let um = (u0 + u1) * 0.5
      let h0 = sampleH(u0)
      let h1 = sampleH(u1)
      let hm = (h0 + h1) * 0.5
      let dh = h1 - h0
      let segLen = hypot(du, dh) + 0.032
      let angle = atan2(dh, du)
      let cx = along ? fx + um : fx
      let cz = along ? fz : fz + um

      // Continuous pitched embankment skirt beneath the deck (never pokes through
      // the downhill half of the sloped asphalt or forms flat stair-steps).
      let hw = width * 0.5
      let gLeft = max(Float(0), elevFn(along ? cx : cx - hw, along ? cz - hw : cz))
      let gRight = max(Float(0), elevFn(along ? cx : cx + hw, along ? cz + hw : cz))
      let minSide = min(min(gLeft, gRight), min(h0, h1))
      let baseBot = max(Float(-0.2), minSide - 0.55)
      let embH = max(Float(0.08), hm - baseBot)

      // Tilted asphalt deck, pitched embankment, and lane markings.
      b.lift = hm
      b.pitch = RecipePitch(axis: pitchAxis, angle: angle, x: cx, y: hm, z: cz)

      func place(
        _ o: Float,
        _ dy: Float,
        _ w: Float,
        _ h: Float,
        _ d: Float,
        _ col: UInt32,
        _ shape: String = "box"
      ) {
        if along {
          b.add(shape, cx, dy, cz + o, w, h, d, col)
        } else {
          b.add(shape, cx + o, dy, cz, d, h, w, col)
        }
      }

      place(0, 0.002 - embH * 0.5, segLen + 0.01, embH, width + 0.02, kEmbankment, "box")
      place(0, 0.026, segLen, 0.048, width, asphalt, "asphalt")

      if lod < 2 {
        if isLocal {
          if s % 2 == 0 {
            place(0, 0.054, segLen * 0.55, 0.008, 0.032, 0xffe091)
          }
          for side: Float in [-1, 1] {
            place(side * 0.305, 0.04, segLen, 0.03, 0.06, 0xc7c9bb)
          }
        } else if isMega {
          for side: Float in [-1, 1] {
            place(side * 0.482, 0.092, segLen, 0.088, 0.036, 0xced4d5)
            place(side * 0.452, 0.053, segLen, 0.007, 0.011, kWhite)
            if s % 2 == 0 {
              for lane: Float in [0.145, 0.252, 0.359] {
                place(side * lane, 0.053, segLen * 0.55, 0.008, 0.012, kWhite)
              }
            }
            place(side * 0.034, 0.054, segLen, 0.009, 0.012, kYellow)
          }
          place(0, 0.084, segLen, 0.068, 0.04, 0xb8c2ca)
        } else {
          for side: Float in [-1, 1] {
            if isFreeway {
              place(side * 0.454, 0.09, segLen, 0.084, 0.042, 0xced4d5)
            }
            place(side * 0.407, 0.053, segLen, 0.007, 0.014, kWhite)
            if t != 12 && s % 2 == 0 {
              place(side * 0.213, 0.053, segLen * 0.55, 0.008, 0.018, kWhite)
            }
          }
          if t != 12 {
            place(
              0,
              0.06,
              segLen,
              0.026,
              isAvenue ? 0.076 : 0.045,
              isAvenue ? 0x8bb83e : kYellow
            )
          }
        }
      }
    }
  }

  /// Draws concrete arched tunnel portals where a road enters/exits high hill
  /// terrain (`elev >= HILL_TUNNEL_ELEV`), while hiding the interior road under
  /// the hillcrest.
  static func drawHillTunnel(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ t: Int,
    _ along: Bool,
    _ elevFn: (Float, Float) -> Float,
    _ lod: Int
  ) {
    let prevLift = b.lift
    let prevPitch = b.pitch
    b.lift = 0
    b.pitch = nil
    defer {
      b.lift = prevLift
      b.pitch = prevPitch
    }

    let fx = Float(x)
    let fz = Float(z)
    let isLocal = t == 1
    let isMega = t == 47
    let isFreeway = t == 14
    let isAvenue = t == 13
    let width: Float = isLocal ? 0.58 : (isMega ? 1.0 : 0.94)
    let asphalt: UInt32 = isLocal ? kTarRoad : (isMega ? kTarMega : kTarArterial)

    // Semi-transparent x-ray overlay preserving the original road's exact style
    // (asphalt color, width, curbs/barriers, lane dashes, and median) through the hill.
    let ghostY = max(Float(0.25), HILL_TUNNEL_ELEV - 0.14)
    func placeGhost(
      _ o: Float,
      _ dy: Float,
      _ len: Float,
      _ h: Float,
      _ w: Float,
      _ col: UInt32,
      _ a: Float = 0
    ) {
      if along {
        b.add("tunnelGhost", fx + a, ghostY + dy, fz + o, len, h, w, col)
      } else {
        b.add("tunnelGhost", fx + o, ghostY + dy, fz + a, w, h, len, col)
      }
    }

    placeGhost(0, 0, 1.0, 0.045, width, asphalt)
    if lod < 2 {
      if isLocal {
        for side: Float in [-1, 1] {
          placeGhost(side * 0.305, 0.018, 1.0, 0.025, 0.06, 0xc7c9bb)
        }
        for a: Float in [-0.25, 0.25] {
          placeGhost(0, 0.028, 0.26, 0.01, 0.032, 0xffe091, a)
        }
      } else if isMega {
        for side: Float in [-1, 1] {
          placeGhost(side * 0.482, 0.055, 1.0, 0.075, 0.036, 0xced4d5)
          placeGhost(side * 0.452, 0.028, 1.0, 0.01, 0.012, kWhite)
          for lane: Float in [0.145, 0.252, 0.359] {
            for a: Float in [-0.25, 0.25] {
              placeGhost(side * lane, 0.028, 0.24, 0.01, 0.014, kWhite, a)
            }
          }
          placeGhost(side * 0.034, 0.029, 1.0, 0.01, 0.014, kYellow)
        }
        placeGhost(0, 0.048, 1.0, 0.06, 0.04, 0xb8c2ca)
      } else {
        for side: Float in [-1, 1] {
          if isFreeway {
            placeGhost(side * 0.454, 0.052, 1.0, 0.072, 0.042, 0xced4d5)
          }
          placeGhost(side * 0.407, 0.028, 1.0, 0.01, 0.016, kWhite)
          if t != 12 {
            for a: Float in [-0.25, 0.25] {
              placeGhost(side * 0.213, 0.028, 0.26, 0.01, 0.018, kWhite, a)
            }
          }
        }
        if t == 12 {
          placeGhost(0, 0.029, 0.38, 0.01, 0.055, kWhite)
        } else {
          placeGhost(
            0,
            0.032,
            1.0,
            0.024,
            isAvenue ? 0.076 : 0.045,
            isAvenue ? 0x8bb83e : kYellow
          )
        }
      }
    }

    // Also show perpendicular underground branches if a tunnel turns or intersects inside the hill.
    let perpDirs: [(Int, Int, Int)] =
      along ? [(0, -1, -kGridN), (0, 1, kGridN)] : [(-1, 0, -1), (1, 0, 1)]
    for (pdx, pdz, pstep) in perpDirs {
      let pnx = x + pdx
      let pnz = z + pdz
      if pnx < 0 || pnx >= kGridN || pnz < 0 || pnz >= kGridN { continue }
      let pt = city.type.safe(i + pstep)
      if !RoadTopology.isStreet(pt) { continue }
      let pw: Float = pt == 1 ? 0.58 : (pt == 47 ? 1.0 : 0.94)
      let pCol: UInt32 = pt == 1 ? kTarRoad : (pt == 47 ? kTarMega : kTarArterial)
      if along {
        b.add("tunnelGhost", fx, ghostY, fz + Float(pdz) * 0.25, pw, 0.045, 0.5, pCol)
      } else {
        b.add("tunnelGhost", fx + Float(pdx) * 0.25, ghostY, fz, 0.5, 0.045, pw, pCol)
      }
    }

    let dirs: [(Int, Int, Int)] =
      along ? [(-1, 0, -1), (1, 0, 1)] : [(0, -1, -kGridN), (0, 1, kGridN)]

    for (dx, dz, step) in dirs {
      let nx = x + dx
      let nz = z + dz
      if nx < 0 || nx >= kGridN || nz < 0 || nz >= kGridN { continue }
      let ni = i + step
      let nt = city.type.safe(ni)
      // Portal faces any open-air connecting road (or empty lower edge).
      let openNeighbor = RoadTopology.isStreet(nt) && !isHillTunnel(city, nx, nz, nt)
      if !openNeighbor { continue }

      // Position the portal right at the transition edge between open road and hillside.
      let fdx = Float(dx)
      let fdz = Float(dz)
      let edgeX = fx + fdx * 0.42
      let edgeZ = fz + fdz * 0.42
      let roadY = max(Float(0), elevFn(fx + fdx * 0.5, fz + fdz * 0.5)) + 0.03

      func place(
        _ a: Float,
        _ y: Float,
        _ o: Float,
        _ len: Float,
        _ h: Float,
        _ w: Float,
        _ col: UInt32,
        _ shape: String = "box"
      ) {
        let px = along ? edgeX + a * fdx : edgeX + o
        let pz = along ? edgeZ + o : edgeZ + a * fdz
        if along {
          b.add(shape, px, y, pz, len, h, w, col)
        } else {
          b.add(shape, px, y, pz, w, h, len, col)
        }
      }

      // Short flat approach apron entering the portal.
      place(0.06, roadY + 0.025, 0, 0.28, 0.048, width, asphalt, "asphalt")
      // Dark recessed tunnel opening.
      place(-0.04, roadY + 0.24, 0, 0.16, 0.42, width * 0.84, kPortalDark)
      // Concrete portal headwall and lintel arch.
      place(0.0, roadY + 0.5, 0, 0.14, 0.16, width + 0.24, kConcrete)
      for side: Float in [-1, 1] {
        place(0.0, roadY + 0.24, side * (width * 0.48), 0.16, 0.48, 0.14, kConcrete)
        // Angled wing retaining walls hugging the hillside.
        if lod < 2 {
          place(0.14, roadY + 0.16, side * (width * 0.54), 0.22, 0.3, 0.08, kEmbankment)
        }
      }
      // Portal beacon lights above the entrance.
      if lod < 2 {
        place(0.08, roadY + 0.48, -width * 0.2, 0.04, 0.04, 0.05, 0x39ec9a, "lamp")
        place(0.08, roadY + 0.48, width * 0.2, 0.04, 0.04, 0.05, 0xffc140, "lamp")
      }
    }
  }
}
