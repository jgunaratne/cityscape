import Foundation
import simd

// MARK: File-Local Palette and Helpers

private let kAsphalt: UInt32 = 0x425270
private let kWhite: UInt32 = 0xfefef2
private let kYellow: UInt32 = 0xffc140

private let kLowerTrussDiagonals: [(Float, Float, Float, Float)] = [
  (-0.48, -0.09, -0.24, -0.185),
  (-0.24, -0.185, 0, -0.09),
  (0, -0.09, 0.24, -0.185),
  (0.24, -0.185, 0.48, -0.09),
]

private let kUpperTrussDiagonals: [(Float, Float, Float, Float)] = [
  (-0.48, 0.065, -0.16, 0.33),
  (-0.16, 0.33, 0.16, 0.065),
  (0.16, 0.065, 0.48, 0.33),
]

@inline(__always)
private func emitLocal(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ along: Bool,
  _ a: Float,
  _ y: Float,
  _ o: Float,
  _ w: Float,
  _ h: Float,
  _ d: Float,
  _ c: UInt32
) {
  if c == kAsphalt {
    if along {
      b.add("asphalt", x + a, y, z + o, w, h, d, c)
    } else {
      b.add("asphalt", x + o, y, z + a, d, h, w, c)
    }
  } else if along {
    b.box(x + a, y, z + o, w, h, d, c)
  } else {
    b.box(x + o, y, z + a, d, h, w, c)
  }
}

@inline(__always)
private func emitLocalRod(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ along: Bool,
  _ a0: Float,
  _ y0: Float,
  _ o0: Float,
  _ a1: Float,
  _ y1: Float,
  _ o1: Float,
  _ d: Float,
  _ c: UInt32
) {
  let p0 = along ? Vec3(x + a0, y0, z + o0) : Vec3(x + o0, y0, z + a0)
  let p1 = along ? Vec3(x + a1, y1, z + o1) : Vec3(x + o1, y1, z + a1)
  b.rod(p0, p1, d, c)
}

// MARK: TransportRender

enum TransportRender {
  @inline(__always)
  static func isStreet(_ t: Int) -> Bool {
    RoadTopology.isStreet(t)
  }

  @inline(__always)
  static func isRail(_ t: Int) -> Bool {
    RoadTopology.isRail(t)
  }

  @inline(__always)
  static func isTunnel(_ t: Int) -> Bool {
    RoadTopology.isTunnel(t)
  }

  @inline(__always)
  static func railAt(_ city: City, _ i: Int) -> Bool {
    RoadTopology.railAt(city, i)
  }

  @inline(__always)
  static func axis(_ city: City, _ x: Int, _ z: Int, _ i: Int, _ t: Int) -> Bool {
    RoadTopology.axis(city, x, z, i, t)
  }

  @discardableResult
  @inline(__always)
  static func overpass(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ lod: Int
  ) -> Bool {
    OverpassRender.overpass(b, city, x, z, i, lod)
  }

  @inline(__always)
  static func roadHeight(_ city: City, _ x: Float, _ z: Float, _ along: Bool) -> Float {
    OverpassRender.roadHeight(city, x, z, along)
  }

  static func infrastructure(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ i: Int,
    _ t: Int,
    _ lod: Int,
    _ customSpan: Bool = false
  ) {
    let along = RoadTopology.axis(city, x, z, i, t)
    let fx = Float(x)
    let fz = Float(z)

    func part(
      _ a: Float,
      _ y: Float,
      _ o: Float,
      _ w: Float,
      _ h: Float,
      _ d: Float,
      _ c: UInt32
    ) {
      emitLocal(b, fx, fz, along, a, y, o, w, h, d, c)
    }

    let high = t == 15
    let h: Float = high ? 0.86 : 0
    let bridge = terrainOf(city).water(x, z)
    let train = RoadTopology.isRail(t)
    let data = high ? city.over : city.type
    let linked: (Int) -> Bool = high ? { $0 == 15 } : RoadTopology.isStreet

    let cross: Bool
    if train {
      if city.crossing.safe(i) != 0 {
        cross = false
      } else if along {
        cross =
          (z > 0 && RoadTopology.railAt(city, i - kGridN) && city.crossing.safe(i - kGridN) != 1)
          || (z < kGridN - 1
            && RoadTopology.railAt(city, i + kGridN)
            && city.crossing.safe(i + kGridN) != 1)
      } else {
        cross =
          (x > 0 && RoadTopology.railAt(city, i - 1) && city.crossing.safe(i - 1) != 2)
          || (x < kGridN - 1
            && RoadTopology.railAt(city, i + 1)
            && city.crossing.safe(i + 1) != 2)
      }
    } else {
      cross =
        (along
          && ((z > 0 && linked(data.safe(i - kGridN)))
            || (z < kGridN - 1 && linked(data.safe(i + kGridN)))))
        || (!along
          && ((x > 0 && linked(data.safe(i - 1)))
            || (x < kGridN - 1 && linked(data.safe(i + 1)))))
    }

    if high || bridge {
      for edge: Float in [-0.395, 0.395] {
        part(0, h * 0.5 - 0.115, edge, 0.117, h + 0.33, 0.088, 0xaab5bb)
      }
      part(0, h - 0.017, 0, 1, 0.116, 0.96, 0xb2bcc2)
    }

    if train {
      if bridge {
        part(0, -0.105, 0, 0.14, 0.064, 0.88, 0x4c5b70)
        for edge: Float in [-0.395, 0.395] {
          part(0, -0.29, edge, 0.132, 0.32, 0.106, 0x4c5b70)
        }
        for side: Float in [-1, 1] {
          part(0, -0.102, side * 0.31, 1, 0.06, 0.062, 0x4c5b70)
          if cross {
            part(side * 0.31, -0.102, 0, 0.062, 0.06, 1, 0x4c5b70)
          }
          if lod < 2 {
            part(0, -0.185, side * 0.31, 1, 0.032, 0.048, 0x1b7f8c)
            for (a0, y0, a1, y1) in kLowerTrussDiagonals {
              emitLocalRod(
                b, fx, fz, along, a0, y0, side * 0.31, a1, y1, side * 0.31, 0.024, 0x4c5b70
              )
            }
            if customSpan { continue }
            if !cross {
              part(0, 0.06, side * 0.448, 1, 0.042, 0.052, 0x4c5b70)
              part(0, 0.335, side * 0.448, 1, 0.04, 0.048, 0x15a6ae)
              for p: Float in [-0.48, -0.16, 0.16, 0.48] {
                part(p, 0.197, side * 0.448, 0.038, 0.26, 0.042, 0x4c5b70)
              }
              for (a0, y0, a1, y1) in kUpperTrussDiagonals {
                emitLocalRod(
                  b, fx, fz, along, a0, y0, side * 0.448, a1, y1, side * 0.448, 0.028, 0x1b7f8c
                )
              }
            } else {
              for end: Float in [-1, 1] {
                part(end * 0.448, 0.197, side * 0.448, 0.056, 0.27, 0.056, 0x4c5b70)
                part(end * 0.448, 0.335, side * 0.448, 0.07, 0.04, 0.07, 0x15a6ae)
              }
            }
          } else if !cross {
            part(0, 0.064, side * 0.448, 1, 0.05, 0.05, 0x1b7f8c)
          }
        }
      }
      part(0, 0.033, 0, 1, 0.07, 0.64, 0x978d7b)
      if lod < 2 {
        for j in -2...2 {
          part(Float(j) * 0.2, 0.072, 0, 0.09, 0.021, 0.53, 0x584331)
        }
      }
      for side: Float in [-1, 1] {
        part(0, 0.089, 0.155 * side, 1, 0.04, 0.039, 0xdfdacc)
        if cross {
          part(0.155 * side, 0.092, 0, 0.039, 0.042, 1, 0xdfdacc)
        }
      }
      if t == 18 {
        for side: Float in [-1, 1] {
          part(0, 0.09, side * 0.4, 0.98, 0.18, 0.2, 0xeedabb)
          for j: Float in [-0.37, 0.37] {
            part(j, 0.34, side * 0.45, 0.054, 0.62, 0.059, 0x4c5b70)
          }
        }
        part(0, 0.673, 0, 0.93, 0.071, 1, 0x15a6ae)
        part(0, 0.73, 0, 0.78, 0.091, 0.56, 0x8ce3ed)
      }
      if lod == 0, let recipe = b as? Recipe {
        recipe.trains.append((x: x, z: z, kind: t))
      }
      return
    }

    let mega = t == 47
    part(0, h + 0.046, 0, 1, 0.048, mega ? 1 : 0.94, mega ? 0x384660 : kAsphalt)
    if cross {
      part(0, h + 0.045, 0, mega ? 0.99 : 0.93, 0.048, 1, mega ? 0x384660 : kAsphalt)
    }
    if lod < 2 {
      if mega {
        for side: Float in [-1, 1] {
          if !customSpan && !cross {
            part(0, h + 0.114, side * 0.482, 1, 0.09, 0.036, 0xced4d5)
          }
          part(0, h + 0.074, side * 0.452, 1, 0.007, 0.011, kWhite)
          // 3 dashed dividers per direction -> 4 lanes each way (8 lanes total).
          for lane: Float in [0.145, 0.252, 0.359] {
            for k in -1...1 {
              part(Float(k) * 0.333, h + 0.074, side * lane, 0.145, 0.008, 0.012, kWhite)
            }
          }
          if !cross {
            part(0, h + 0.075, side * 0.034, 1, 0.009, 0.012, kYellow)
          }
        }
        if !cross {
          part(0, h + 0.104, 0, 1, 0.068, 0.04, 0xb8c2ca)
          if lod == 0 && (x + z) % 2 == 0 {
            part(0, h + 0.34, 0, 0.032, 0.44, 0.032, 0x6f7c8a)
            part(0, h + 0.55, 0, 0.026, 0.024, 0.26, 0x6f7c8a)
            for side: Float in [-1, 1] {
              part(0, h + 0.535, side * 0.12, 0.045, 0.02, 0.045, 0xe8f4ff)
            }
          }
        }
        return
      }
      for side: Float in [-1, 1] {
        if !customSpan && !cross && (high || bridge || t == 14) {
          part(0, h + 0.112, side * 0.454, 1, 0.086, 0.043, 0xced4d5)
        }
        part(0, h + 0.074, side * 0.407, 1, 0.007, 0.014, kWhite)
        if t != 12 {
          for k in -1...1 {
            part(Float(k) * 0.333, h + 0.074, side * 0.213, 0.163, 0.008, 0.018, kWhite)
          }
        }
      }
      if t == 12 {
        let sign: Float = city.dir.safe(i) >= 2 ? -1 : 1
        part(-sign * 0.07, 0.077, 0, 0.44, 0.01, 0.059, kWhite)
        for k in 0..<5 {
          let fk = Float(k)
          part(sign * (0.087 + fk * 0.04), 0.077, 0, 0.044, 0.011, 0.272 - fk * 0.052, kWhite)
        }
      } else if !cross {
        part(0, h + 0.082, 0, 1, 0.027, t == 13 ? 0.076 : 0.045, t == 13 ? 0x8bb83e : kYellow)
      }
    }
  }

  static func stop(_ b: RecipeBuilder, _ city: City, _ x: Int, _ z: Int, _ i: Int) {
    let along = RoadTopology.axis(city, x, z, i, city.type.safe(i))
    let fx = Float(x)
    let fz = Float(z)
    emitLocal(b, fx, fz, along, 0, 0.2, 0.36, 0.42, 0.34, 0.067, 0x317fb8)
    emitLocal(b, fx, fz, along, 0, 0.39, 0.36, 0.49, 0.065, 0.213, 0x42e2fe)
    emitLocal(b, fx, fz, along, 0.26, 0.31, 0.35, 0.035, 0.52, 0.034, kWhite)
    emitLocal(b, fx, fz, along, 0.26, 0.56, 0.35, 0.138, 0.137, 0.077, 0x1874de)
  }

  static func subway(_ b: RecipeBuilder, _ city: City, _ x: Int, _ z: Int, _ i: Int) {
    let along = RoadTopology.axis(city, x, z, i, 20)
    let fx = Float(x)
    let fz = Float(z)
    emitLocal(b, fx, fz, along, 0, 0.095, 0.32, 0.63, 0.18, 0.32, 0x636779)
    for side: Float in [-1, 1] {
      emitLocal(b, fx, fz, along, 0.24 * side, 0.247, 0.32, 0.053, 0.42, 0.05, kWhite)
    }
    emitLocal(b, fx, fz, along, 0, 0.478, 0.32, 0.65, 0.095, 0.33, 0x8149dd)
    emitLocal(b, fx, fz, along, 0, 0.592, 0.32, 0.22, 0.201, 0.11, 0xba9bff)
  }
}
