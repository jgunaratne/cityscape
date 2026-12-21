import Foundation

// MARK: File-Local Palette

private let kDeck: UInt32 = 0xa88255
private let kRail: UInt32 = 0x8a643d
private let kPiling: UInt32 = 0x5c3e25
private let kBollard: UInt32 = 0x3b4856
private let kPavilionRoof: UInt32 = 0x2c6e78
private let kCream: UInt32 = 0xf6edd9

// MARK: PierRender Namespace

enum PierRender {
  static func pier(
    _ b: RecipeBuilder,
    _ city: City,
    _ x: Int,
    _ z: Int,
    _ lod: Int
  ) {
    let terrain = terrainOf(city)
    func links(_ nx: Int, _ nz: Int) -> Bool {
      if nx < 0 || nx >= kGridN || nz < 0 || nz >= kGridN { return false }
      return city.type.safe(nz * kGridN + nx) == TILE.PIER || !terrain.water(nx, nz)
    }
    let east = links(x + 1, z)
    let west = links(x - 1, z)
    let south = links(x, z + 1)
    let north = links(x, z - 1)
    let linkCount = (east ? 1 : 0) + (west ? 1 : 0) + (south ? 1 : 0) + (north ? 1 : 0)

    let fx = Float(x)
    let fz = Float(z)

    // Heavy timber boardwalk deck spanning full tile at y = 0.08.
    b.add("wood", fx, 0.08, fz, 1.0, 0.055, 1.0, kDeck)

    // Four corner timber pilings descending below the water surface.
    if lod < 2 {
      for dx: Float in [-0.4, 0.4] {
        for dz: Float in [-0.4, 0.4] {
          b.add("cylinder", fx + dx, -0.14, fz + dz, 0.065, 0.46, 0.065, kPiling)
        }
      }
      // Perimeter wooden railings on open-water sides only.
      if !north {
        b.box(fx, 0.175, fz - 0.47, 0.98, 0.03, 0.032, kRail)
        for dx: Float in [-0.44, 0, 0.44] {
          b.box(fx + dx, 0.135, fz - 0.47, 0.03, 0.09, 0.03, kPiling)
        }
      }
      if !south {
        b.box(fx, 0.175, fz + 0.47, 0.98, 0.03, 0.032, kRail)
        for dx: Float in [-0.44, 0, 0.44] {
          b.box(fx + dx, 0.135, fz + 0.47, 0.03, 0.09, 0.03, kPiling)
        }
      }
      if !west {
        b.box(fx - 0.47, 0.175, fz, 0.032, 0.03, 0.98, kRail)
        for dz: Float in [-0.44, 0, 0.44] {
          b.box(fx - 0.47, 0.135, fz + dz, 0.03, 0.09, 0.03, kPiling)
        }
      }
      if !east {
        b.box(fx + 0.47, 0.175, fz, 0.032, 0.03, 0.98, kRail)
        for dz: Float in [-0.44, 0, 0.44] {
          b.box(fx + 0.47, 0.135, fz + dz, 0.03, 0.09, 0.03, kPiling)
        }
      }

      // Harbor lamp post every other tile along the pier.
      if (x + z) % 2 == 0 {
        let lx = !west ? fx - 0.38 : (!east ? fx + 0.38 : fx - 0.34)
        let lz = !north ? fz - 0.38 : (!south ? fz + 0.38 : fz - 0.34)
        b.add("cylinder", lx, 0.25, lz, 0.028, 0.32, 0.028, kBollard)
        b.add("lamp", lx, 0.43, lz, 0.055, 0.055, 0.055, 0xffd57a)
      }
    }

    // Outer pier tip gets a charming coastal gazebo pavilion.
    if linkCount <= 1 && lod < 2 {
      for dx: Float in [-0.26, 0.26] {
        for dz: Float in [-0.26, 0.26] {
          b.box(fx + dx, 0.26, fz + dz, 0.045, 0.32, 0.045, kCream)
        }
      }
      b.add("roof", fx, 0.49, fz, 0.72, 0.18, 0.72, kPavilionRoof)
      b.add("lamp", fx, 0.39, fz, 0.05, 0.05, 0.05, 0xffe49c)
    } else if lod == 0 && (x + z) % 3 == 1 {
      // Timber bench and mooring cleat.
      b.box(fx, 0.135, fz, 0.24, 0.04, 0.1, kRail)
      b.add("cylinder", fx + 0.32, 0.13, fz + 0.32, 0.045, 0.08, 0.045, kBollard)
    }
  }
}
