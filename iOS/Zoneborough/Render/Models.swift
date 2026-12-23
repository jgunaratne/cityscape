import Foundation
import Metal
import simd

// MARK: Chunk Constants and Layout

/// Tile width and depth of a cached scenery chunk, matching `CHUNK` in `models.ts`.
let kChunkSize: Int = 8

struct ChunkLayout {
  var bridges: [UInt16]
  var towers: [UInt8]

  init(bridges: [UInt16], towers: [UInt8]) {
    self.bridges = bridges
    self.towers = towers
  }

  static func make(for city: City) -> ChunkLayout {
    ChunkLayout(
      bridges: BridgeRuns.bridgeRuns(city),
      towers: TowerParcels.towerParcels(city)
    )
  }
}

// MARK: Shape Library

enum ShapeMaterialSpec: Equatable, Hashable {
  case solid
  case texturedSolid
  case surface(String)
  case houseFacade
  case glassFacade
  case light
  case lamp
  case tunnelGhost
}

struct ShapeEntry {
  let name: String
  let mesh: MeshData
  let vertexBuffer: MTLBuffer
  let indexBuffer: MTLBuffer
  let indexCount: Int
  let material: ShapeMaterialSpec
  let castsShadow: Bool
  let renderOrder: Int
}

/// Builds and owns the shared GPU vertex/index buffers for every instanced
/// shape in `models.ts` plus the sculpted curtain-wall `towerShapes`.
final class ShapeLibrary {
  let device: MTLDevice
  let entries: [ShapeEntry]
  let byName: [String: ShapeEntry]

  subscript(_ name: String) -> ShapeEntry? {
    byName[name]
  }

  init(device: MTLDevice) {
    self.device = device

    let boxMesh = Primitives.box()
    let roundMesh = Primitives.cylinder(
      radiusTop: 0.5,
      radiusBottom: 0.5,
      height: 1,
      radialSegments: 36
    )
    let roundFarMesh = Primitives.cylinder(
      radiusTop: 0.5,
      radiusBottom: 0.5,
      height: 1,
      radialSegments: 14
    )
    let roundedMesh = Primitives.roundedBox(
      width: 1,
      height: 1,
      depth: 1,
      segments: 3,
      radius: 0.018
    )
    let curvedWallMesh = Primitives.roundFacade(64)
    let roofMesh = Primitives.cylinder(
      radiusTop: 0.001,
      radiusBottom: 0.71,
      height: 1,
      radialSegments: 4,
      heightSegments: 1,
      openEnded: false,
      thetaStart: .pi / 4.0
    )
    let gableMesh = Primitives.gable()
    let wedgeMesh = Primitives.wedge()
    var domeMesh = Primitives.sphere(
      radius: 0.5,
      widthSegments: 32,
      heightSegments: 16,
      phiStart: 0,
      phiLength: .pi * 2.0,
      thetaStart: 0,
      thetaLength: .pi * 0.5
    )
    domeMesh.scale(1, 2, 1)
    domeMesh.translate(0, -0.5, 0)
    let ico1Mesh = Primitives.icosahedron(radius: 0.5, detail: 1)
    let ico2Mesh = Primitives.icosahedron(radius: 0.5, detail: 2)
    let cone16Mesh = Primitives.cone(radius: 0.5, height: 1, radialSegments: 16)
    let cone18Mesh = Primitives.cone(radius: 0.5, height: 1, radialSegments: 18)

    var sharedBuffers: [String: MeshBuffers] = [:]
    func buffers(for key: String, mesh: MeshData) -> MeshBuffers? {
      if let existing = sharedBuffers[key] {
        return existing
      }
      guard let created = mesh.makeMTLBuffers(device: device, label: "shape.\(key)") else {
        return nil
      }
      sharedBuffers[key] = created
      return created
    }

    var built: [ShapeEntry] = []
    var lookup: [String: ShapeEntry] = [:]

    func register(
      _ name: String,
      meshKey: String,
      mesh: MeshData,
      material: ShapeMaterialSpec
    ) {
      guard let gpu = buffers(for: meshKey, mesh: mesh) else { return }
      let lit = (name == "light" || name == "lamp" || name == "tunnelGhost")
      let entry = ShapeEntry(
        name: name,
        mesh: mesh,
        vertexBuffer: gpu.vertexBuffer,
        indexBuffer: gpu.indexBuffer,
        indexCount: gpu.indexCount,
        material: material,
        castsShadow: !lit,
        renderOrder: name == "tunnelGhost" ? 3 : 0
      )
      built.append(entry)
      lookup[name] = entry
    }

    register("sand", meshKey: "box", mesh: boxMesh, material: .surface("sand"))
    register("asphalt", meshKey: "box", mesh: boxMesh, material: .surface("asphalt"))
    register("paving", meshKey: "box", mesh: boxMesh, material: .surface("pavers"))
    register("wood", meshKey: "box", mesh: boxMesh, material: .surface("cedar"))
    register("lawn", meshKey: "box", mesh: boxMesh, material: .surface("meadow"))
    register("siding", meshKey: "box", mesh: boxMesh, material: .surface("metal"))
    register("sawtooth", meshKey: "wedge", mesh: wedgeMesh, material: .surface("metal"))
    register("ironGable", meshKey: "gable", mesh: gableMesh, material: .surface("metal"))
    register("crown", meshKey: "ico2", mesh: ico2Mesh, material: .surface("leaves"))
    register("bush", meshKey: "ico1", mesh: ico1Mesh, material: .surface("leaves"))
    register("pine", meshKey: "cone16", mesh: cone16Mesh, material: .surface("leaves"))
    register("box", meshKey: "box", mesh: boxMesh, material: .texturedSolid)
    register("cylinder", meshKey: "round", mesh: roundMesh, material: .texturedSolid)
    register("cylinderFar", meshKey: "roundFar", mesh: roundFarMesh, material: .texturedSolid)
    register("cone", meshKey: "cone18", mesh: cone18Mesh, material: .texturedSolid)
    register("house", meshKey: "box", mesh: boxMesh, material: .houseFacade)
    register("glass", meshKey: "box", mesh: boxMesh, material: .glassFacade)

    let towers = TowerShapes.makeAll()
    var registeredTowers = Set<String>()
    for key in TowerShapes.keys {
      if let mesh = towers[key] {
        register(key, meshKey: "tower.\(key)", mesh: mesh, material: .glassFacade)
        registeredTowers.insert(key)
      }
    }
    for key in towers.keys.sorted() where !registeredTowers.contains(key) {
      if let mesh = towers[key] {
        register(key, meshKey: "tower.\(key)", mesh: mesh, material: .glassFacade)
      }
    }

    register("houseFine", meshKey: "rounded", mesh: roundedMesh, material: .houseFacade)
    register("glassFine", meshKey: "rounded", mesh: roundedMesh, material: .glassFacade)
    register("roundHouse", meshKey: "curvedWall", mesh: curvedWallMesh, material: .houseFacade)
    register("roundGlass", meshKey: "curvedWall", mesh: curvedWallMesh, material: .glassFacade)
    register("roof", meshKey: "roof", mesh: roofMesh, material: .surface("shingles"))
    register("gable", meshKey: "gable", mesh: gableMesh, material: .surface("shingles"))
    register("wedge", meshKey: "wedge", mesh: wedgeMesh, material: .texturedSolid)
    register("dome", meshKey: "dome", mesh: domeMesh, material: .texturedSolid)
    register("leaf", meshKey: "ico2", mesh: ico2Mesh, material: .surface("leaves"))
    register("shrub", meshKey: "ico1", mesh: ico1Mesh, material: .surface("leaves"))
    register("light", meshKey: "box", mesh: boxMesh, material: .light)
    register("lamp", meshKey: "ico1", mesh: ico1Mesh, material: .lamp)
    register("tunnelGhost", meshKey: "box", mesh: boxMesh, material: .tunnelGhost)

    self.entries = built
    self.byName = lookup
  }
}

// MARK: Instanced Draw Batches

struct BatchDrawEntry {
  let shape: ShapeEntry
  let instanceBuffer: MTLBuffer
  let instanceCount: Int
  let capacity: Int
}

/// Streams visible `[Recipe]` instances into per-shape growing `MTLBuffer`s of
/// `InstanceData` for Metal instanced drawing.
final class Batches {
  private struct BufferSlot {
    var buffer: MTLBuffer
    var capacity: Int
    var count: Int
  }

  let device: MTLDevice
  let shapes: ShapeLibrary
  private(set) var entries: [BatchDrawEntry] = []
  private(set) var totalInstanceCount: Int = 0
  private var slots: [String: BufferSlot] = [:]

  init(device: MTLDevice, shapes: ShapeLibrary) {
    self.device = device
    self.shapes = shapes
  }

  func entry(for name: String) -> BatchDrawEntry? {
    entries.first { $0.shape.name == name }
  }

  func upload(_ list: [Recipe]) {
    let instanceStride = MemoryLayout<InstanceData>.stride
    var nextEntries: [BatchDrawEntry] = []
    nextEntries.reserveCapacity(shapes.entries.count)
    var total = 0

    for shape in shapes.entries {
      let key = shape.name
      var count = 0
      for recipe in list {
        if let data = recipe.data[key] {
          count += data.instances.count
        }
      }

      if count == 0 {
        if var existing = slots[key] {
          existing.count = 0
          slots[key] = existing
        }
        continue
      }

      var slot = slots[key]
      if slot == nil || (slot?.capacity ?? 0) < count {
        let newCapacity = max(count, Int(ceil(Double(count) * 1.2)))
        let byteLength = newCapacity * instanceStride
        guard let buffer = device.makeBuffer(length: byteLength, options: .storageModeShared) else {
          continue
        }
        buffer.label = "batch.\(key).instances"
        slot = BufferSlot(buffer: buffer, capacity: newCapacity, count: 0)
      }

      guard var activeSlot = slot else { continue }
      let dst = activeSlot.buffer.contents()
      var start = 0
      for recipe in list {
        guard let data = recipe.data[key], !data.instances.isEmpty else { continue }
        let n = data.instances.count
        let bytes = n * instanceStride
        data.instances.withUnsafeBytes { raw in
          if let src = raw.baseAddress {
            memcpy(dst.advanced(by: start * instanceStride), src, bytes)
          }
        }
        start += n
      }

      activeSlot.count = count
      slots[key] = activeSlot
      total += count
      nextEntries.append(
        BatchDrawEntry(
          shape: shape,
          instanceBuffer: activeSlot.buffer,
          instanceCount: count,
          capacity: activeSlot.capacity
        )
      )
    }

    entries = nextEntries
    totalInstanceCount = total
  }

  func dispose() {
    slots.removeAll()
    entries.removeAll()
    totalInstanceCount = 0
  }
}

// MARK: File-Local Palette and Helpers

private let kGrass: [UInt32] = [
  0x58a845, 0x439447, 0x86bc3e, 0x419e5a, 0x329356, 0x77b13f, 0x89c739,
]
private let kWhite: UInt32 = 0xfbf9e6
private let kRed: UInt32 = 0xe84b27
private let kTar: UInt32 = 0x536077

// Empty lots show a surveyed plot, never a finished building. During the
// last month, builders stake out the foundation inside the colored border.
private let kVacantTints: [Int: UInt32] = [
  2: 0x40dd80,
  3: 0x46baf5,
  4: 0xf4bb37,
  33: 0xbba5cb,
]

private func utility(_ b: RecipeBuilder, _ x: Float, _ z: Float, _ k: Int, _ lod: Int) {
  if k == 6 {
    b.add("cylinder", x, 1, z, 0.091, 2, 0.091, kWhite)
    b.box(x, 2, z, 0.18, 0.147, 0.36, kWhite)
    b.add("cylinder", x, 0.05, z, 0.4, 0.1, 0.4, 0xacc3cd)
    if lod == 0 {
      b.add("lamp", x, 2.09, z - 0.12, 0.045, 0.045, 0.045, kRed)
    }
  } else if k == 7 {
    for u: Float in [-0.2, 0.2] {
      for v: Float in [-0.2, 0.2] {
        b.box(x + u, 0.52, z + v, 0.05, 1, 0.05, 0x586077)
      }
    }
    b.add("cylinder", x, 1.1, z, 0.74, 0.54, 0.74, 0x8cd8e8)
    b.add("cylinder", x, 1, z, 0.75, 0.108, 0.75, kWhite)
    b.add("cone", x, 1.48, z, 0.84, 0.24, 0.84, 0xda523d)
    if lod == 0 {
      b.box(x, 0.46, z, 0.42, 0.028, 0.42, 0x6f7c8f)
      b.add("lamp", x, 1.61, z, 0.05, 0.05, 0.05, kRed)
    }
  } else if k == 8 {
    b.add("house", x, 0.31, z, 0.9, 0.62, 0.62, 0xf0ac75)
    b.add("roof", x, 0.72, z, 0.97, 0.21, 0.7, kRed)
    b.box(x, 0.44, z + 0.17, 0.27, 0.88, 0.36, kWhite)
    b.add("roof", x, 0.98, z + 0.17, 0.31, 0.24, 0.42, 0x405997)
    if lod == 0 {
      b.add("light", x, 0.74, z + 0.355, 0.09, 0.09, 0.02, 0xfff3c4)
      b.box(x - 0.3, 0.045, z + 0.38, 0.22, 0.07, 0.08, 0x4ca350)
      b.box(x + 0.3, 0.045, z + 0.38, 0.22, 0.07, 0.08, 0x4ca350)
    }
  } else {
    b.box(x, 0.045, z, 0.96, 0.09, 0.95, 0x929bab)
    b.add("glass", x, 0.22, z, 0.82, 0.38, 0.43, 0x1751a0)
    b.box(x, 0.44, z, 0.92, 0.083, 0.62, 0x40c9d2)
    if lod == 0 {
      b.add("dome", x, 0.56, z, 0.58, 0.16, 0.42, 0x8ce3ed)
      b.add("light", x, 0.44, z + 0.32, 0.42, 0.04, 0.02, 0xd9f7ff)
      var dx: Float = -0.35
      while dx <= 0.35 {
        b.box(x + dx, 0.12, z + 0.32, 0.12, 0.19, 0.21, kWhite)
        dx += 0.22
      }
    }
  }
}

private func road(
  _ b: Recipe,
  _ city: City,
  _ x: Int,
  _ z: Int,
  _ i: Int,
  _ lod: Int,
  _ customSpan: Bool = false
) {
  let ew =
    (x < kGridN - 1 && TransportRender.isStreet(city.type.safe(i + 1)))
    || (x > 0 && TransportRender.isStreet(city.type.safe(i - 1)))
  let ns =
    TransportRender.isStreet(city.type.safe(i + kGridN))
    || TransportRender.isStreet(city.type.safe(i - kGridN))
  let bridge = terrainOf(city).water(x, z)
  let junction = ew && ns
  let across = ew || !ns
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
    let shape = c == kTar ? "asphalt" : (c == 0xc7c9bb ? "paving" : "box")
    if across {
      b.add(shape, fx + a, y, fz + o, w, h, d, c)
    } else {
      b.add(shape, fx + o, y, fz + a, d, h, w, c)
    }
  }

  part(
    0,
    bridge ? -0.032 : 0.018,
    0,
    1,
    bridge ? 0.154 : 0.043,
    bridge ? 0.72 : (junction ? 1 : 0.83),
    bridge ? 0xd8d3b9 : 0xc7c9bb
  )
  part(0, 0.046, 0, 1, 0.015, 0.57, kTar)
  if junction {
    part(0, 0.045, 0, 0.57, 0.015, 1, kTar)
  }
  if lod == 2 { return }

  if !junction {
    for j in -1...1 {
      part(Float(j) / 3.0, 0.056, 0, 0.171, 0.006, 0.021, 0xffe091)
    }
    if lod == 0 {
      for side: Float in [-1, 1] {
        part(0, 0.055, 0.257 * side, 1, 0.005, 0.014, kWhite)
      }
    }
  } else if lod == 0 {
    for side: Float in [-1, 1] {
      for k in -2...2 {
        let fk = Float(k)
        part(0.366 * side, 0.055, fk * 0.094, 0.106, 0.005, 0.05, kWhite)
        part(fk * 0.094, 0.055, 0.366 * side, 0.05, 0.005, 0.106, kWhite)
      }
    }
  }

  if bridge {
    part(0, -0.22, 0, 0.17, 0.28, 0.51, 0x9caaac)
    if !customSpan {
      for side: Float in [-1, 1] {
        part(0, 0.103, side * 0.341, 1, 0.103, 0.042, kRed)
      }
    }
    if b.azureBridge && x == kGridMid - 2 && z == kGridMid + 7 && lod < 2 {
      for dz: Float in [-1.82, 1.82] {
        for dx: Float in [-0.36, 0.36] {
          b.box(fx + dx, 0.95, fz + dz, 0.123, 2.48, 0.159, kRed)
        }
        for h: Float in [0.77, 1.39, 1.97] {
          b.box(fx, h, fz + dz, 0.79, 0.101, 0.123, kRed)
        }
      }
      for dx: Float in [-0.36, 0.36] {
        var prev: Vec3? = nil
        for j in -18...18 {
          let p = Float(j) / 10.0
          let u = p / 1.8
          let h: Float = 0.665 + 1.44 * u * u
          let pt = Vec3(fx + dx, h, fz + p)
          if let prevPt = prev {
            b.rod(prevPt, pt, 0.046, kRed)
          }
          if j % 2 == 0 {
            b.box(fx + dx, h * 0.5, fz + p, 0.023, h, 0.023, kRed)
          }
          prev = pt
        }
        for dir: Float in [-1, 1] {
          b.rod(
            Vec3(fx + dx, 2.1, fz + dir * 1.8),
            Vec3(fx + dx, 0.125, fz + dir * 3.43),
            0.048,
            kRed
          )
        }
      }
    }
  } else if lod == 0 && !junction {
    if (x + z) % 3 == 0 {
      part(0, 0.215, 0.348, 0.025, 0.36, 0.025, 0x465264)
      part(0, 0.398, 0.324, 0.026, 0.022, 0.072, 0x465264)
      let lx = across ? fx : fx + 0.292
      let lz = across ? fz + 0.292 : fz
      b.add("lamp", lx, 0.392, lz, 0.056, 0.046, 0.056, 0xfff2b8)
    } else if cityHash(x, z, 43) > 0.72 && !(isAzure(city) && z == 83 && x >= 80 && x <= 87) {
      Architecture.sidewalkAccent(b, fx, fz, across, cityHashF(x, z, 2), cityHashF(x, z, 3))
    }
  }
}

// Paired switch rails trace the available turns at three- and four-way
// junctions. Road overpasses stay straight and don't connect the networks.
private func switches(_ b: RecipeBuilder, _ city: City, _ i: Int) {
  let neighbors = TransportRoutes.railNeighbors(city, i)
  if neighbors.count < 3 { return }
  for from in neighbors {
    for to in neighbors {
      if abs(from - i) != 1 || abs(to - i) != kGridN { continue }
      for side: Float in [-0.155, 0.155] {
        var prev: (x: Float, z: Float)? = nil
        for k in 0...6 {
          let sample = RoadCurves.sampleBend(city, i, true, from, to, Float(k) / 6.0)
          let a = sample.x + side * sin(sample.heading)
          let d = sample.z + side * cos(sample.heading)
          if let p = prev {
            let dx = a - p.x
            let dz = d - p.z
            b.box(
              (a + p.x) * 0.5,
              0.108,
              (d + p.z) * 0.5,
              hypot(dx, dz) + 0.01,
              0.018,
              0.028,
              0xe7e0cc,
              atan2(-dz, dx)
            )
          }
          prev = (x: a, z: d)
        }
      }
    }
  }
}

private func wild(
  _ b: RecipeBuilder,
  _ city: City,
  _ x: Int,
  _ z: Int,
  _ r: Float,
  _ q: Float,
  _ lod: Int
) {
  let d = terrainOf(city).bank(x, z)
  let fx = Float(x)
  let fz = Float(z)
  if d < 0.5 {
    if lod == 0 && r > 0.73 && d > -0.31 {
      b.add("shrub", fx, -0.17, fz, q * 0.39 + 0.1, q * 0.41 + 0.09, q * 0.4 + 0.1, 0xaaa89a, r)
    }
    return
  }
  let dx = Double(x)
  let dz = Double(z)
  let field =
    0.46
    + 0.26 * sin(dx * 0.55 + dz * 0.32)
    + 0.18 * sin(dz * 0.68 - dx * 0.19)
    + 0.11 * cos(dx * 0.96 + dz * 0.64)
  if Double(r) < field + 0.04 {
    let count = lod != 0 ? 1 : (field > 0.62 ? 4 : 2)
    let fieldF = Float(field)
    let lodScale: Float = lod == 2 ? 1.38 : 1.0
    for n in 0..<count {
      let u = cityHashF(x, z, 5 + n)
      let v = cityHashF(x, z, 11 + n)
      let scale = (0.36 + 0.58 * u) * (0.66 + 0.52 * fieldF) * lodScale
      CityModels.tree(
        b,
        fx + v * 0.8 - 0.4,
        fz + cityHashF(z, x, n) * 0.8 - 0.4,
        scale,
        cityHashF(x, z, 41 + n),
        lod
      )
    }
  } else if lod == 0 && q > 0.53 {
    for j in 0..<3 {
      b.add(
        "shrub",
        fx + cityHashF(z, x, j) * 0.6 - 0.3,
        0.04,
        fz + Float(j) * 0.14 - 0.16,
        0.145,
        0.147,
        0.164,
        j == 0 ? 0xe6c059 : 0x8bbc42
      )
    }
  }
}

private func vacantLot(
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ type: Int,
  _ foundation: Bool,
  _ lod: Int
) {
  let tint = kVacantTints[zoneGroup(type)] ?? 0x40dd80
  b.add("lawn", x, 0.012, z, 0.965, 0.024, 0.965, tint)
  if lod == 2 { return }
  b.add("lawn", x, 0.026, z, 0.81, 0.012, 0.81, foundation ? 0xc19566 : 0xd9d4a3)
  if lod == 0 {
    for dx: Float in [-0.404, 0.404] {
      for dz: Float in [-0.404, 0.404] {
        b.box(x + dx, 0.065, z + dz, 0.04, 0.117, 0.04, 0xfff2d4)
        b.box(x + dx, 0.124, z + dz, 0.05, 0.038, 0.05, tint)
      }
    }
  }
  if !foundation { return }
  b.add("paving", x, 0.054, z, 0.62, 0.044, 0.61, 0xbec3bf)
  if lod == 0 {
    for dx: Float in [-0.25, 0.25] {
      for dz: Float in [-0.25, 0.25] {
        b.box(x + dx, 0.135, z + dz, 0.03, 0.16, 0.03, 0x84654c)
      }
    }
    for k in 0..<3 {
      b.box(x + 0.13, 0.104 + Float(k) * 0.043, z + 0.2, 0.38, 0.04, 0.095, 0xcb8550)
    }
    b.add("cone", x - 0.25, 0.105, z + 0.34, 0.095, 0.18, 0.095, 0xff7224)
  }
}

private func hillPad(
  _ b: Recipe,
  _ elevFn: (Float, Float) -> Float,
  _ cx: Float,
  _ cz: Float,
  _ w: Float,
  _ d: Float,
  _ topY: Float,
  _ color: UInt32 = 0x9aa4ae
) {
  if topY <= 0.04 { return }
  let hw = w * 0.5
  let hd = d * 0.5
  var minH = topY
  for dx: Float in [-hw, 0, hw] {
    for dz: Float in [-hd, 0, hd] {
      let h = max(Float(0), elevFn(cx + dx, cz + dz))
      if h < minH { minH = h }
    }
  }
  let bottom = max(Float(-0.15), minH - 0.25)
  let height = topY - bottom + 0.015
  if height <= 0.01 { return }
  let prev = b.lift
  b.lift = 0
  b.box(cx, bottom + height * 0.5, cz, w + 0.04, height, d + 0.04, color)
  b.lift = prev
}

// MARK: CityModels

enum CityModels {
  static func tree(
    _ b: RecipeBuilder,
    _ x: Float,
    _ z: Float,
    _ s: Float,
    _ r: Float,
    _ lod: Int
  ) {
    if lod == 0 {
      b.add("cylinderFar", x, s * 0.24, z, 0.095 * s, 0.48 * s, 0.095 * s, 0x6f4d35)
    }
    if r < 0.37 {
      let c: UInt32 = r < 0.19 ? 0x227350 : 0x268860
      b.add("pine", x, s * 0.54, z, s * 0.68, s * 0.92, s * 0.68, c)
      if lod == 0 {
        b.add("pine", x, s * 0.84, z, s * 0.54, s * 0.76, s * 0.54, 0x319052)
        b.add("pine", x, s * 1.12, z, s * 0.36, s * 0.56, s * 0.36, 0x44a85c)
      }
    } else {
      let color = pickF(kGrass, (r * 13.0).truncatingRemainder(dividingBy: 1.0))
      b.add(
        lod != 0 ? "bush" : "crown",
        x,
        s * 0.6,
        z,
        s * 0.88,
        s * 1.02,
        s * 0.83,
        color,
        r * 6.0
      )
      if lod == 0 {
        if r > 0.5 {
          b.add(
            "bush",
            x - s * 0.19,
            s * 0.73,
            z + s * 0.12,
            s * 0.67,
            s * 0.73,
            s * 0.69,
            0x85be3e
          )
        }
        b.add(
          "bush",
          x + s * 0.18,
          s * 0.56,
          z - s * 0.14,
          s * 0.56,
          s * 0.62,
          s * 0.58,
          color
        )
      }
    }
  }

  static func makeChunk(
    _ city: City,
    _ x0: Int,
    _ z0: Int,
    _ lod: Int,
    _ high: Bool = false,
    _ layout: ChunkLayout? = nil
  ) -> Recipe {
    let resolvedLayout = layout ?? ChunkLayout.make(for: city)
    let terrain = terrainOf(city)
    let elevFn: (Float, Float) -> Float = { ex, ez in terrain.elevationF(ex, ez) }
    let treeFn: TreeFn = CityModels.tree
    let b = Recipe()
    b.roads = []
    b.rotors = []
    b.trains = []
    b.metro = []

    let zStart = max(0, z0)
    let zEnd = min(kGridN, z0 + kChunkSize)
    let xStart = max(0, x0)
    let xEnd = min(kGridN, x0 + kChunkSize)

    for z in stride(from: zStart, to: zEnd, by: 1) {
      let fz = Float(z)
      for x in stride(from: xStart, to: xEnd, by: 1) {
        let fx = Float(x)
        let i = z * kGridN + x
        let k = Int(city.type[i])
        let lv = Int(city.level[i])
        let r = cityHashF(x, z, 2)
        let q = cityHashF(x, z, 3)
        let ground = max(Float(0), elevFn(fx, fz))

        let bridge: UInt16 = i < resolvedLayout.bridges.count ? resolvedLayout.bridges[i] : 0
        if bridge == BridgeRuns.AZURE_SPAN {
          b.azureBridge = true
        }
        let span = BridgeRuns.spanInfo(bridge)
        if let span = span {
          BridgeArt.drawBridgeArt(
            b,
            span.style,
            x,
            z,
            span.ew,
            span.start,
            span.length,
            span.edge,
            span.deck,
            lod
          )
        }

        let hasOver = city.over[i] != 0
        let hasViaduct = city.viaduct[i] != 0
        let customSurface = span != nil && !hasOver && !hasViaduct
        b.lift = ground

        if hasViaduct {
          ViaductRender.drawViaduct(b, city, x, z, i, lod)
          if lod == 0 {
            b.trains.append((x: x, z: z, kind: city.viaduct[i] == 62 ? 62 : 46))
          }
        }
        if hasOver {
          if !JunctionsRender.drawJunction(b, city, x, z, i, true, lod)
            && !FreewayRender.freewayRamp(b, city, x, z, i, lod)
          {
            TransportRender.infrastructure(b, city, x, z, i, 15, lod, span != nil)
          }
          if lod == 0 {
            b.roads.append((x: x, z: z, r: q, kind: 15))
          }
          if k == 14 && FreewayRender.freewayLink(city, i) != nil {
            b.lift = 0
            continue
          }
        }

        let under = Int(city.under[i])
        if under != 0 {
          b.metro.append((x: x, z: z, kind: under))
        }
        if under == 20 {
          if k == 0 && ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground)
          }
          TransportRender.subway(b, city, x, z, i)
        }
        if city.fast[i] != 0 || city.portals[i] != 0 {
          ExpressRail.railDetail(b, city, x, z, i, lod)
        }
        if city.bus[i] != 0 {
          TransportRender.stop(b, city, x, z, i)
        }
        if city.crossing[i] != 0 {
          TransportRender.infrastructure(b, city, x, z, i, 17, lod)
        }
        if bridge == BridgeRuns.STRAIT_SPAN {
          b.lift = 0
          RegionalLandmarks.straitBridge(b, x, z, lod)
          b.lift = ground
        }

        let siteCode = Int(city.site[i])
        if ((k == 11 && lv >= 3) || (siteCode != 0 && Sites.isAnchor(siteCode)))
          && RegionalLandmarks.skylineFeature(b, city, x, z, k, lod)
        {
          b.lift = 0
          continue
        }

        if siteCode != 0 || (k >= 23 && k <= 28) {
          if !Sites.isAnchor(siteCode) {
            b.lift = 0
            continue
          }
          let size = Sites.siteSize(siteCode)
          let sizeF = Float(size)
          let half = (sizeF - 1.0) * 0.5
          let siteGround = max(ground, max(Float(0), elevFn(fx + half, fz + half)))
          if siteGround > 0.04 {
            hillPad(b, elevFn, fx + half, fz + half, sizeF, sizeF, siteGround)
          }
          b.lift = siteGround
          if k >= 38 {
            CivicBuildings.civic(b, fx, fz, size, k, lod, treeFn)
          } else if k >= 23 {
            let shore = Sites.shoreDirection(i, size, { wx, wz in terrain.water(wx, wz) })
            Landmarks.landmark(b, x, z, size, k, lod, treeFn, shore, terrain)
          } else {
            CampusBuildings.campus(b, fx, fz, size, k, lod, treeFn)
          }
          b.lift = 0
          continue
        }

        if k == 0 {
          if !hasViaduct
            && !hasOver
            && under != 20
            && !WaterfrontRender.reservesShore(city, x, z)
          {
            if b.lift < 3.4 {
              wild(b, city, x, z, r, q, lod)
            }
          }
        } else if TransportRender.isStreet(k) {
          let isHill =
            !terrain.water(x, z)
            && (ground > 0.02
              || elevFn(fx + 0.5, fz) > 0.02
              || elevFn(fx - 0.5, fz) > 0.02
              || elevFn(fx, fz + 0.5) > 0.02
              || elevFn(fx, fz - 0.5) > 0.02)
          let along = TransportRender.axis(city, x, z, i, k)
          if GradedRoad.isHillTunnel(city, x, z, k) {
            GradedRoad.drawHillTunnel(b, city, x, z, i, k, along, elevFn, lod)
          } else if isHill && city.crossing[i] == 0 {
            if JunctionsRender.drawJunction(b, city, x, z, i, false, lod)
              || TransportRender.overpass(b, city, x, z, i, lod)
              || RoadTransitions.drawTaper(b, city, x, z, i, lod)
            {
              hillPad(b, elevFn, fx, fz, 1, 1, ground)
            } else if !RoadCurves.drawBend(b, city, x, z, i, false, lod, elevFn) {
              GradedRoad.drawGradedRoad(b, city, x, z, i, k, along, elevFn, lod)
            }
            OnrampRender.drawFreewayOnramps(b, city, x, z, i, k, lod)
          } else {
            if !JunctionsRender.drawJunction(b, city, x, z, i, false, lod)
              && !TransportRender.overpass(b, city, x, z, i, lod)
              && !RoadTransitions.drawTaper(b, city, x, z, i, lod)
              && !RoadCurves.drawBend(b, city, x, z, i, false, lod)
            {
              if k == 1 {
                road(b, city, x, z, i, lod, customSurface)
              } else {
                TransportRender.infrastructure(b, city, x, z, i, k, lod, customSurface)
              }
            }
            OnrampRender.drawFreewayOnramps(b, city, x, z, i, k, lod)
          }
          if x == 0 || x == kGridN - 1 || z == 0 || z == kGridN - 1 {
            // Inter-city neighbor road connection gateway at the map border.
            let dx: Float = x == 0 ? -1 : (x == kGridN - 1 ? 1 : 0)
            let dz: Float = z == 0 ? -1 : (z == kGridN - 1 ? 1 : 0)
            let ew = dx != 0
            let w: Float = k == 1 ? 0.58 : (k == 47 ? 1.0 : 0.94)
            let prevL = b.lift
            b.lift = ground
            // Short road stub extending past the border toward the neighboring city.
            b.add(
              "asphalt",
              fx + dx * 0.72,
              0.045,
              fz + dz * 0.72,
              ew ? 0.52 : w,
              0.05,
              ew ? w : 0.52,
              0x3e4d66
            )
            // Bright directional border-connection arrow & green highway welcome gantry.
            b.add(
              "light",
              fx + dx * 0.68,
              0.078,
              fz + dz * 0.68,
              ew ? 0.34 : 0.14,
              0.015,
              ew ? 0.14 : 0.34,
              0xffe156
            )
            if lod < 2 {
              for s: Float in [-1, 1] {
                let px = fx + dx * 0.38 + (ew ? 0 : s * (w * 0.52))
                let pz = fz + dz * 0.38 + (ew ? s * (w * 0.52) : 0)
                b.add("cylinderFar", px, 0.34, pz, 0.04, 0.64, 0.04, 0xb8c2cc)
              }
              b.box(
                fx + dx * 0.38,
                0.64,
                fz + dz * 0.38,
                ew ? 0.06 : w + 0.16,
                0.2,
                ew ? w + 0.16 : 0.06,
                0x1b7a4a
              )
              b.box(
                fx + dx * 0.38,
                0.64,
                fz + dz * 0.38,
                ew ? 0.072 : w * 0.62,
                0.08,
                ew ? w * 0.62 : 0.072,
                0xf7faf8
              )
            }
            b.lift = prevL
          }
          if lod == 0 {
            b.roads.append((x: x, z: z, r: q, kind: k))
          }
        } else if TransportRender.isRail(k) {
          let isHill = ground > 0.04 && !terrain.water(x, z)
          let along = TransportRender.axis(city, x, z, i, k)
          let h0: Float =
            isHill ? max(Float(0), elevFn(along ? fx - 0.5 : fx, along ? fz : fz - 0.5)) : 0
          let h1: Float =
            isHill ? max(Float(0), elevFn(along ? fx + 0.5 : fx, along ? fz : fz + 0.5)) : 0
          let slope = h1 - h0
          let midH = isHill ? (h0 + h1) * 0.5 : ground
          let useGrade = isHill && k == 17 && abs(slope) > 0.02
          if isHill {
            hillPad(b, elevFn, fx, fz, 1, 1, min(h0, min(h1, midH)))
          }
          b.lift = midH
          if useGrade {
            b.pitch = RecipePitch(
              axis: along ? Vec3(0, 0, 1) : Vec3(-1, 0, 0),
              angle: atan(slope),
              x: fx,
              y: midH,
              z: fz
            )
          }
          if !RoadCurves.drawBend(b, city, x, z, i, true, lod) {
            TransportRender.infrastructure(b, city, x, z, i, k, lod, customSurface)
            if lod == 0 && k == 17 {
              switches(b, city, i)
            }
          }
          b.pitch = nil
        } else if k == 48 {
          b.lift = 0
          PierRender.pier(b, city, x, z, lod)
        } else if k == 49 {
          // Natural planted tree grove conforming directly to terrain elevation.
          let count = lod == 2 ? 2 : (3 + (r > 0.45 ? 1 : 0))
          let offsets: [(Float, Float)] = [
            (-0.24 + (r - 0.5) * 0.14, -0.2 + (q - 0.5) * 0.14),
            (0.22 + (q - 0.5) * 0.14, -0.14 + (r - 0.5) * 0.12),
            (-0.08 + (q - 0.5) * 0.16, 0.24 + (r - 0.5) * 0.12),
            (0.24, 0.22),
          ]
          for n in 0..<count {
            let tx = fx + offsets[n].0
            let tz = fz + offsets[n].1
            let tr = cityHashF(x + n * 7, z + n * 13, 29)
            let ts: Float = 0.42 + tr * 0.34
            b.lift = max(Float(0), elevFn(tx, tz))
            CityModels.tree(b, tx, tz, ts, tr, lod)
          }
          if lod == 0 && q > 0.35 {
            let sx = fx + (r - 0.5) * 0.22
            let sz = fz + (q - 0.5) * 0.22
            b.lift = max(Float(0), elevFn(sx, sz))
            b.add("shrub", sx, 0.06, sz, 0.22, 0.14, 0.2, pickF(kGrass, q))
          }
        } else if k == 50 {
          // Shoreline water pumping station with twin pressure tanks & intake pipe.
          if ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground)
          }
          let dir = Sites.shoreDirection(i, 1, { wx, wz in terrain.water(wx, wz) })
          let dx: Float = dir == 0 ? 1 : (dir == 2 ? -1 : 0)
          let dz: Float = dir == 1 ? 1 : (dir == 3 ? -1 : 0)
          b.add("paving", fx, 0.04, fz, 0.94, 0.08, 0.94, 0x9aa6b2)
          b.add("siding", fx - dx * 0.12, 0.24, fz - dz * 0.12, 0.58, 0.34, 0.48, 0xe8f1f6)
          b.add("ironGable", fx - dx * 0.12, 0.46, fz - dz * 0.12, 0.64, 0.12, 0.54, 0x1e88b8)
          for s: Float in [-1, 1] {
            let tx = fx + (dx != 0 ? dx * 0.22 : s * 0.24)
            let tz = fz + (dz != 0 ? dz * 0.22 : s * 0.24)
            b.add("cylinder", tx, 0.26, tz, 0.22, 0.38, 0.22, 0x3bbce0)
            if lod == 0 {
              b.add("dome", tx, 0.45, tz, 0.22, 0.08, 0.22, 0xd8eef5)
            }
          }
          // Heavy intake pipe extending toward the water edge.
          if dir >= 0 {
            b.box(
              fx + dx * 0.38,
              0.11,
              fz + dz * 0.38,
              dx != 0 ? 0.38 : 0.14,
              0.12,
              dz != 0 ? 0.38 : 0.14,
              0x2c6e91
            )
          }
          if lod == 0 {
            b.add("lamp", fx - dx * 0.12, 0.54, fz - dz * 0.12, 0.045, 0.045, 0.045, 0x4df0ff)
          }
        } else if k == 60 {
          if ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground)
          }
          CivicBuildings.civic(b, fx, fz, 1, k, lod, treeFn)
        } else if k == 5 {
          if ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground, 0x769a55)
          }
          Architecture.park(b, fx, fz, r, q, lod, treeFn)
        } else if k >= 6 && k <= 9 {
          if ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground)
          }
          utility(b, fx, fz, k, lod)
          if k == 6 {
            b.rotors.append((x: x, z: z))
          }
        } else if k == 21 || k == 22 {
          if ground > 0.04 {
            hillPad(b, elevFn, fx, fz, 1, 1, ground)
          }
          PowerPlants.powerPlant(b, fx, fz, k, lod)
        } else if lv == 0 {
          if k == 2 && terrain.water(x, z) {
            b.lift = -0.22
            Houseboat.vacantMooring(b, city, x, z, lod)
          } else {
            if ground > 0.04 {
              hillPad(b, elevFn, fx, fz, 1, 1, ground, 0x8fa17b)
            }
            vacantLot(b, fx, fz, k, Int(city.buildMonths[i]) == 1, lod)
          }
        } else if k == 2 && terrain.water(x, z) {
          b.lift = -0.22
          Houseboat.houseboat(b, city, x, z, lv, r, q, lod)
        } else {
          let first: [String: Int]? =
            lod != 0
            ? nil
            : [
              "house": b.data["house"]?.instances.count ?? 0,
              "glass": b.data["glass"]?.instances.count ?? 0,
            ]
          let site = TowerParcels.towerSite(resolvedLayout.towers, i)
          if let site = site, site.anchor != i {
            b.lift = 0
            continue
          }
          let towerStyle = Skyscrapers.skyscraperStyle(city.terrainId, x, z, k, lv)
          if let site = site {
            let sw = Float(site.width)
            let sd = Float(site.depth)
            let cx = fx + (sw - 1.0) * 0.5
            let cz = fz + (sd - 1.0) * 0.5
            let towerGround = max(ground, max(Float(0), elevFn(cx, cz)))
            if towerGround > 0.04 {
              hillPad(b, elevFn, cx, cz, sw, sd, towerGround)
            }
            b.lift = towerGround
            TowerParcels.drawLargeTower(b, site, k, lod)
          } else {
            if ground > 0.04 {
              hillPad(b, elevFn, fx, fz, 1, 1, ground)
            }
            if let towerStyle = towerStyle, !towerStyle.isEmpty {
              Skyscrapers.skyscraper(b, towerStyle, x, z, k, lv, lod)
            } else if !DistrictStyles.alternateLot(b, x, z, k, lv, r, q, lod, treeFn) {
              if k >= 29 {
                DensityBuildings.developedLot(b, fx, fz, k, lv, r, q, lod, treeFn)
              } else if k == 4 {
                Architecture.factory(b, fx, fz, lv, r, q, lod)
              } else if k == 2 {
                Architecture.cottage(b, fx, fz, r, q, lod, treeFn, lv)
              } else {
                Architecture.tower(b, fx, fz, k, lv, r, q, lod, treeFn)
              }
            }
          }
          if let first = first {
            WindowDetails.windowDetails(b, first, lod, high)
          }
        }
        b.lift = 0
      }
    }

    WaterfrontRender.waterfront(b, city, x0, z0, lod)

    if high && lod == 0 {
      for key in ["house", "glass"] {
        if let entry = b.data.removeValue(forKey: key) {
          b.data[key + "Fine"] = entry
        }
      }
    }

    return b.pack()
  }
}
