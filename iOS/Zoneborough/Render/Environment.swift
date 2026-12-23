import Foundation
import Metal
import simd

// MARK: Terrain and Water Vertex Types

/// Terrain vertex (48-byte stride due to 16-byte `SIMD3<Float>` alignment).
/// `color` stores linear-sRGB RGB matching `landscape()` in `materials.ts`.
struct TerrainVertex {
  var position: SIMD3<Float>
  var normal: SIMD3<Float>
  var color: SIMD3<Float>

  static func makeVertexDescriptor(bufferIndex: Int = 0) -> MTLVertexDescriptor {
    let desc = MTLVertexDescriptor()
    desc.attributes[0].format = .float3
    desc.attributes[0].offset = MemoryLayout<TerrainVertex>.offset(of: \.position) ?? 0
    desc.attributes[0].bufferIndex = bufferIndex
    desc.attributes[1].format = .float3
    desc.attributes[1].offset = MemoryLayout<TerrainVertex>.offset(of: \.normal) ?? 16
    desc.attributes[1].bufferIndex = bufferIndex
    desc.attributes[2].format = .float3
    desc.attributes[2].offset = MemoryLayout<TerrainVertex>.offset(of: \.color) ?? 32
    desc.attributes[2].bufferIndex = bufferIndex
    desc.layouts[bufferIndex].stride = MemoryLayout<TerrainVertex>.stride
    desc.layouts[bufferIndex].stepRate = 1
    desc.layouts[bufferIndex].stepFunction = .perVertex
    return desc
  }
}

/// Water vertex (48-byte stride due to 16-byte `SIMD3<Float>` alignment).
/// `shore` stores the signed bank distance from `Terrain.BANK_GRID`.
struct WaterVertex {
  var position: SIMD3<Float>
  var normal: SIMD3<Float>
  var shore: Float

  static func makeVertexDescriptor(bufferIndex: Int = 0) -> MTLVertexDescriptor {
    let desc = MTLVertexDescriptor()
    desc.attributes[0].format = .float3
    desc.attributes[0].offset = MemoryLayout<WaterVertex>.offset(of: \.position) ?? 0
    desc.attributes[0].bufferIndex = bufferIndex
    desc.attributes[1].format = .float3
    desc.attributes[1].offset = MemoryLayout<WaterVertex>.offset(of: \.normal) ?? 16
    desc.attributes[1].bufferIndex = bufferIndex
    desc.attributes[2].format = .float
    desc.attributes[2].offset = MemoryLayout<WaterVertex>.offset(of: \.shore) ?? 32
    desc.attributes[2].bufferIndex = bufferIndex
    desc.layouts[bufferIndex].stride = MemoryLayout<WaterVertex>.stride
    desc.layouts[bufferIndex].stepRate = 1
    desc.layouts[bufferIndex].stepFunction = .perVertex
    return desc
  }
}

/// Result of directional sun shadow-camera calculation.
struct ShadowCamera {
  var direction: Vec3
  var eye: Vec3
  var target: Vec3
  var viewMatrix: Mat4
  var projectionMatrix: Mat4
  var viewProjectionMatrix: Mat4
  var halfExtent: Float
}

// MARK: CityEnvironment

private let kShoreScale: Int = 4
private let kShoreSide: Int = kGridN * kShoreScale
private let kWaterY: Float = -0.22

private let kSkylineKeys: [String] =
  [
    "house",
    "glass",
    "houseFine",
    "glassFine",
    "roundGlass",
  ] + TowerShapes.keys + [
    "roundHouse",
    "siding",
    "crown",
    "pine",
  ]

/// World-space fields (`shoreMask`, `skyline`, `sunlight`), adaptive terrain and
/// water `MTLBuffer` meshes, and directional shadow-matrix calculation.
/// Named `CityEnvironment` to avoid shadowing `SwiftUI.Environment`.
final class CityEnvironment {
  let device: MTLDevice

  /// `640x640` `r8Unorm` feathered beach apron mask (linear-filtered in shaders).
  let shoreMaskTexture: MTLTexture
  /// `160x160` `rgba8Unorm` world-space color + height (`alpha * 15.94`) map for glass reflections.
  let skylineTexture: MTLTexture

  /// Normalized world-space direction pointing toward the sun/moon.
  var sunlight: Vec3 = lightPresets[.day]!.sunDirection

  private(set) var terrainMesh: MeshBuffers?
  private(set) var waterMesh: MeshBuffers?
  private(set) var terrainId: String = ""

  var hasWater: Bool {
    (waterMesh?.indexCount ?? 0) > 0
  }

  private var terrainBaseBytes = [UInt8](repeating: 0, count: kGridLen * 4)
  private var skylineBytes = [UInt8](repeating: 0, count: kGridLen * 4)
  private var shoreBytes = [UInt8](repeating: 0, count: kShoreSide * kShoreSide)

  init?(device: MTLDevice, city: City? = nil) {
    self.device = device
    guard
      let shore = CityEnvironment.makeFieldTexture(
        device: device,
        side: kShoreSide,
        format: .r8Unorm,
        label: "env.shoreMask"
      ),
      let skyline = CityEnvironment.makeFieldTexture(
        device: device,
        side: kGridN,
        format: .rgba8Unorm,
        label: "env.skyline"
      )
    else {
      return nil
    }
    self.shoreMaskTexture = shore
    self.skylineTexture = skyline
    updateTerrain(city, rebuildMeshes: true)
  }

  // MARK: World-Space Fields

  /// Recomputes the base terrain color/height field, updates `shoreMask` when a
  /// city is provided, and optionally rebuilds the terrain and water GPU meshes.
  func updateTerrain(_ city: City? = nil, rebuildMeshes: Bool = true) {
    let t = terrainOf(city)
    for i in 0..<kGridLen {
      let x = i % kGridN
      let z = i / kGridN
      let h = t.elevation(x, z)
      let d = t.bank(x, z)
      let r: UInt8
      let g: UInt8
      let b: UInt8
      if d < 0 {
        r = 7; g = 113; b = 165
      } else if d < 0.5 {
        r = 221; g = 183; b = 105
      } else if h > 2 {
        r = 108; g = 125; b = 139
      } else {
        r = 56; g = 120; b = 53
      }
      let a = UInt8(clamp(Int(round(h * 16.0)), 0, 255))
      let p = i * 4
      terrainBaseBytes[p] = r
      terrainBaseBytes[p + 1] = g
      terrainBaseBytes[p + 2] = b
      terrainBaseBytes[p + 3] = a
    }

    if let city = city {
      updateShore(city)
    } else {
      shoreBytes.withUnsafeMutableBytes { ptr in
        if let base = ptr.baseAddress {
          memset(base, 0, ptr.count)
        }
      }
      uploadShoreMask()
    }

    // Seed skyline with base terrain so glass reflections are valid before first batch upload.
    skylineBytes = terrainBaseBytes
    uploadSkyline()

    if rebuildMeshes && (terrainMesh == nil || terrainId != t.id) {
      buildLandscape(terrain: t)
      terrainId = t.id
    }
  }

  /// Feathers public-beach (`TILE.BEACH == 26`) sand aprons into `shoreMaskTexture`,
  /// matching `updateShore` in `environment.ts`.
  func updateShore(_ city: City) {
    let t = terrainOf(city)
    let n = kShoreSide
    let scale = kShoreScale
    let invScale = 1.0 / Double(scale)

    shoreBytes.withUnsafeMutableBytes { ptr in
      if let base = ptr.baseAddress {
        memset(base, 0, ptr.count)
      }
    }

    for i in 0..<kGridLen {
      if city.type.safe(i) != TILE.BEACH { continue }
      let x = i % kGridN
      let z = i / kGridN
      let dxCenter = Double(x)
      let dzCenter = Double(z)
      let vMin = max(0, z * scale - 8)
      let vMax = min(n, z * scale + 12)
      let uMin = max(0, x * scale - 8)
      let uMax = min(n, x * scale + 12)
      for v in stride(from: vMin, to: vMax, by: 1) {
        let wz = (Double(v) + 0.5) * invScale - 0.5
        let row = v * n
        for u in stride(from: uMin, to: uMax, by: 1) {
          let wx = (Double(u) + 0.5) * invScale - 0.5
          let d = Float(
            hypot(
              max(0.0, abs(wx - dxCenter) - 0.4),
              max(0.0, abs(wz - dzCenter) - 0.4)
            )
          )
          let bankVal = Float(t.bank(wx, wz))
          let slope = 1.0 - smoothstepF(-0.8, 0.89, bankVal)
          let a = 1.0 - smoothstepF(0.11 + 0.48 * slope, 0.53 + 1.35 * slope, d)
          let byte = UInt8(clamp(Int(round(a * 255.0)), 0, 255))
          if byte > shoreBytes[row + u] {
            shoreBytes[row + u] = byte
          }
        }
      }
    }

    uploadShoreMask()
  }

  /// Updates `skylineTexture` from CPU-side per-shape instance arrays.
  func updateSkyline(_ city: City, instancesByShape: [String: [InstanceData]]) {
    resetSkylineBase(city)
    for key in kSkylineKeys {
      guard let instances = instancesByShape[key], !instances.isEmpty else { continue }
      instances.withUnsafeBufferPointer { buf in
        stampSkyline(buf)
      }
    }
    uploadSkyline()
  }

  /// Updates `skylineTexture` directly from shared-mode `MTLBuffer` instance batches.
  func updateSkyline(_ city: City, buffers: [String: (buffer: MTLBuffer, count: Int)]) {
    resetSkylineBase(city)
    for key in kSkylineKeys {
      guard let entry = buffers[key], entry.count > 0 else { continue }
      let maxCount = entry.buffer.length / MemoryLayout<InstanceData>.stride
      let count = min(entry.count, maxCount)
      guard count > 0 else { continue }
      let ptr = entry.buffer.contents().bindMemory(to: InstanceData.self, capacity: count)
      stampSkyline(UnsafeBufferPointer(start: ptr, count: count))
    }
    uploadSkyline()
  }

  /// Updates `skylineTexture` directly from visible `Recipe` chunks.
  func updateSkyline(_ city: City, chunks: [Recipe]) {
    resetSkylineBase(city)
    for chunk in chunks {
      for key in kSkylineKeys {
        guard let instances = chunk.data[key]?.instances, !instances.isEmpty else { continue }
        instances.withUnsafeBufferPointer { buf in
          stampSkyline(buf)
        }
      }
    }
    uploadSkyline()
  }

  private func resetSkylineBase(_ city: City) {
    skylineBytes = terrainBaseBytes
    for i in 0..<kGridLen {
      let t = city.type.safe(i)
      let p = i * 4
      if t == TILE.ROAD || (t >= TILE.ONE_WAY && t <= TILE.FREEWAY) || t == TILE.MEGA_HIGHWAY {
        skylineBytes[p] = 46
        skylineBytes[p + 1] = 51
        skylineBytes[p + 2] = 63
        skylineBytes[p + 3] = 1
      } else if t == TILE.BEACH {
        skylineBytes[p] = 231
        skylineBytes[p + 1] = 191
        skylineBytes[p + 2] = 137
        skylineBytes[p + 3] = 1
      }
    }
  }

  private func stampSkyline(_ instances: UnsafeBufferPointer<InstanceData>) {
    for inst in instances {
      let m = inst.modelMatrix
      let x = Int(round(m.columns.3.x))
      let z = Int(round(m.columns.3.z))
      if x < 0 || z < 0 || x >= kGridN || z >= kGridN { continue }
      let top = m.columns.3.y + abs(m.columns.1.y) * 0.5
      let p = 4 * (z * kGridN + x)
      let scaledTop = top * 16.0
      if scaledTop <= Float(skylineBytes[p + 3]) { continue }
      skylineBytes[p] = UInt8(clamp(Int(round(255.0 * min(1.0, max(0.0, inst.color.x)))), 0, 255))
      skylineBytes[p + 1] = UInt8(
        clamp(Int(round(255.0 * min(1.0, max(0.0, inst.color.y)))), 0, 255)
      )
      skylineBytes[p + 2] = UInt8(
        clamp(Int(round(255.0 * min(1.0, max(0.0, inst.color.z)))), 0, 255)
      )
      skylineBytes[p + 3] = UInt8(clamp(Int(ceil(scaledTop)), 0, 255))
    }
  }

  private func uploadShoreMask() {
    shoreBytes.withUnsafeBytes { ptr in
      guard let base = ptr.baseAddress else { return }
      shoreMaskTexture.replace(
        region: MTLRegionMake2D(0, 0, kShoreSide, kShoreSide),
        mipmapLevel: 0,
        withBytes: base,
        bytesPerRow: kShoreSide
      )
    }
  }

  private func uploadSkyline() {
    skylineBytes.withUnsafeBytes { ptr in
      guard let base = ptr.baseAddress else { return }
      skylineTexture.replace(
        region: MTLRegionMake2D(0, 0, kGridN, kGridN),
        mipmapLevel: 0,
        withBytes: base,
        bytesPerRow: kGridN * 4
      )
    }
  }

  // MARK: Sunlight and Shadow Matrix

  /// Computes the directional sun shadow camera matching `view.ts` and updates `self.sunlight`.
  @discardableResult
  func updateShadowCamera(
    focusX: Float,
    focusZ: Float,
    span: Float,
    viewportWidth: Float,
    viewportHeight: Float,
    mode: LightMode
  ) -> ShadowCamera {
    let cam = CityEnvironment.computeShadowCamera(
      focusX: focusX,
      focusZ: focusZ,
      span: span,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      mode: mode
    )
    self.sunlight = cam.direction
    return cam
  }

  static func computeShadowCamera(
    focusX: Float,
    focusZ: Float,
    span: Float,
    viewportWidth: Float,
    viewportHeight: Float,
    mode: LightMode
  ) -> ShadowCamera {
    let aspect = viewportHeight > 0 ? (viewportWidth / viewportHeight) : 1.0
    let s = max(1.0, min(100.0, max(span, span * aspect) * 0.72))
    let preset = lightPresets[mode] ?? lightPresets[.day]!
    let dir = preset.sunDirection
    let eye = Vec3(focusX + preset.az, preset.alt, focusZ + 24.0)
    let target = Vec3(focusX, 0, focusZ)
    let view = mat4LookAt(eye: eye, target: target, up: Vec3(0, 1, 0))
    let proj = mat4Ortho(left: -s, right: s, bottom: -s, top: s, near: 0.1, far: 180.0)
    return ShadowCamera(
      direction: dir,
      eye: eye,
      target: target,
      viewMatrix: view,
      projectionMatrix: proj,
      viewProjectionMatrix: proj * view,
      halfExtent: s
    )
  }

  // MARK: Adaptive Terrain and Water Mesh Generation

  /// Builds the continuous terrain mesh (with adaptive flat-plain quad merging)
  /// and compact water mesh at `y = -0.22` (with deep-water quad merging),
  /// matching `landscape()` in `materials.ts`.
  func buildLandscape(terrain: Terrain) {
    let s = GRID_SIDE
    let vCount = s * s
    let elevGrid = terrain.ELEV_GRID
    let bankGrid = terrain.BANK_GRID

    let sand = srgbHexToLinear(0xffdf97)
    let wetBed = srgbHexToLinear(0xb8a369)
    let dark = srgbHexToLinear(0x5cab54)
    let pale = srgbHexToLinear(0xbad958)
    let forest = srgbHexToLinear(0x3f8f46)
    let moss = srgbHexToLinear(0x63a84a)
    let slate = srgbHexToLinear(0x687584)
    let granite = srgbHexToLinear(0x949087)
    let snow = srgbHexToLinear(0xf4f9fd)
    let snowShade = srgbHexToLinear(0xdbe8f5)

    var vertices = [TerrainVertex](
      repeating: TerrainVertex(position: .zero, normal: .zero, color: .zero),
      count: vCount
    )

    for iz in 0..<s {
      let z = Float(iz) * 0.5 - 0.5
      let izU = iz > 0 ? iz - 1 : 0
      let izD = iz + 1 < s ? iz + 1 : s - 1
      let row = iz * s
      for ix in 0..<s {
        let x = Float(ix) * 0.5 - 0.5
        let idx = row + ix
        let y = elevGrid[idx]
        let d = bankGrid[idx]

        let v: Float =
          0.48
          + 0.13 * sin(x * 0.69 + z * 0.29)
          + 0.135 * cos(z * 0.92 - x * 0.33)
          + 0.21 * sin(z * 0.27 + x * 0.2)
          + 0.08 * cityHashF(idx, 4)
        var c = vec3Lerp(dark, pale, v)

        if y > 0.01 {
          let ixL = ix > 0 ? ix - 1 : 0
          let ixR = ix + 1 < s ? ix + 1 : s - 1
          let sx = elevGrid[row + ixR] - elevGrid[row + ixL]
          let sz = elevGrid[izD * s + ix] - elevGrid[izU * s + ix]
          let slope = hypot(sx, sz)

          let hillMix = smoothstepF(0.08, 2.0, y)
          let hillColor = vec3Lerp(forest, moss, clampF(v, 0, 1))
          c = vec3Lerp(c, hillColor, hillMix * 0.88)

          let strata = 0.5 + 0.5 * sin(y * 2.8 + x * 0.22 - z * 0.19)
          let rockElev = smoothstepF(3.4, 6.2, y + (v - 0.5) * 1.1)
          let rockSlope = smoothstepF(0.42, 0.92, slope) * smoothstepF(0.5, 2.2, y)
          let rockMix = max(rockElev, rockSlope)
          if rockMix > 0 {
            let rockColor = vec3Lerp(slate, granite, clampF(0.25 + 0.5 * strata + 0.2 * v, 0, 1))
            c = vec3Lerp(c, rockColor, rockMix)
          }

          let snowLine = 6.9 + (v - 0.5) * 1.1 + 1.5 * smoothstepF(0.72, 1.35, slope)
          let snowMix = smoothstepF(snowLine - 0.7, snowLine + 1.1, y)
          if snowMix > 0 {
            let snowColor = vec3Lerp(snow, snowShade, smoothstepF(0.25, 0.9, slope) * 0.45)
            c = vec3Lerp(c, snowColor, snowMix)
          }
        }

        let sandMask = smoothstepF(0, 0.42, 0.52 - d) * (1.0 - smoothstepF(0.3, 1.2, y))
        if sandMask > 0 {
          c = vec3Lerp(c, sand, sandMask)
        }
        if d < 0.05 {
          c = vec3Lerp(c, wetBed, smoothstepF(0, 0.65, -d) * 0.45)
        }

        vertices[idx] = TerrainVertex(position: Vec3(x, y, z), normal: .zero, color: c)
      }
    }

    var landIndices: [UInt32] = []
    landIndices.reserveCapacity(kGridLen * 6)
    for tz in 0..<kGridN {
      let z0 = tz * 2
      let zMin = z0 > 0 ? z0 - 1 : 0
      let zMax = z0 + 3 < s ? z0 + 3 : s - 1
      for tx in 0..<kGridN {
        let x0 = tx * 2
        let xMin = x0 > 0 ? x0 - 1 : 0
        let xMax = x0 + 3 < s ? x0 + 3 : s - 1
        var flat = true
        var iz = zMin
        while iz <= zMax && flat {
          let r = iz * s
          for ix in xMin...xMax {
            if elevGrid[r + ix] != 0 {
              flat = false
              break
            }
          }
          iz += 1
        }
        if flat {
          let a = UInt32(z0 * s + x0)
          let b = a + 2
          let d = a + UInt32(2 * s)
          let e = d + 2
          landIndices.append(a)
          landIndices.append(d)
          landIndices.append(b)
          landIndices.append(b)
          landIndices.append(d)
          landIndices.append(e)
        } else {
          for dz in 0..<2 {
            let r0 = (z0 + dz) * s
            let r1 = r0 + s
            for dx in 0..<2 {
              let a = UInt32(r0 + x0 + dx)
              let b = a + 1
              let d = UInt32(r1 + x0 + dx)
              let e = d + 1
              landIndices.append(a)
              landIndices.append(d)
              landIndices.append(b)
              landIndices.append(b)
              landIndices.append(d)
              landIndices.append(e)
            }
          }
        }
      }
    }

    // Area-weighted smooth normals matching Three.js computeVertexNormals().
    let triCount = landIndices.count / 3
    for t in 0..<triCount {
      let ia = Int(landIndices[t * 3])
      let ib = Int(landIndices[t * 3 + 1])
      let ic = Int(landIndices[t * 3 + 2])
      let pa = vertices[ia].position
      let pb = vertices[ib].position
      let pc = vertices[ic].position
      let n = simd_cross(pc - pb, pa - pb)
      vertices[ia].normal += n
      vertices[ib].normal += n
      vertices[ic].normal += n
    }
    for i in 0..<vCount {
      let n = vertices[i].normal
      vertices[i].normal = simd_length_squared(n) > 0 ? vec3Normalize(n) : Vec3(0, 1, 0)
    }

    terrainMesh = CityEnvironment.makeBuffers(
      device: device,
      vertices: vertices,
      indices: landIndices,
      label: "env.terrain"
    )

    // Compact water mesh at y = -0.22 (merging open deep-water quads).
    var remap = [Int32](repeating: -1, count: vCount)
    var waterVerts: [WaterVertex] = []
    var waterIndices: [UInt32] = []

    func wVert(_ idx: Int) -> UInt32 {
      let existing = remap[idx]
      if existing >= 0 { return UInt32(existing) }
      let v = waterVerts.count
      remap[idx] = Int32(v)
      let p = vertices[idx].position
      waterVerts.append(
        WaterVertex(
          position: Vec3(p.x, kWaterY, p.z),
          normal: Vec3(0, 1, 0),
          shore: bankGrid[idx]
        )
      )
      return UInt32(v)
    }

    func pushWaterQuad(_ a: Int, _ b: Int, _ d: Int, _ e: Int) {
      let va = wVert(a)
      let vb = wVert(b)
      let vd = wVert(d)
      let ve = wVert(e)
      waterIndices.append(va)
      waterIndices.append(vd)
      waterIndices.append(vb)
      waterIndices.append(vb)
      waterIndices.append(vd)
      waterIndices.append(ve)
    }

    for tz in 0..<kGridN {
      let z0 = tz * 2
      for tx in 0..<kGridN {
        let x0 = tx * 2
        var minB = Float.greatestFiniteMagnitude
        var maxB = -Float.greatestFiniteMagnitude
        for dz in 0...2 {
          let r = (z0 + dz) * s + x0
          for dx in 0...2 {
            let b = bankGrid[r + dx]
            if b < minB { minB = b }
            if b > maxB { maxB = b }
          }
        }
        if minB >= 0.7 { continue }
        if maxB < -1.5 {
          let a = z0 * s + x0
          pushWaterQuad(a, a + 2, a + 2 * s, a + 2 * s + 2)
        } else {
          for dz in 0..<2 {
            let r0 = (z0 + dz) * s + x0
            let r1 = r0 + s
            for dx in 0..<2 {
              let a = r0 + dx
              let b = a + 1
              let d = r1 + dx
              let e = d + 1
              let lo = min(min(bankGrid[a], bankGrid[b]), min(bankGrid[d], bankGrid[e]))
              if lo < 0.7 {
                pushWaterQuad(a, b, d, e)
              }
            }
          }
        }
      }
    }

    waterMesh = CityEnvironment.makeBuffers(
      device: device,
      vertices: waterVerts,
      indices: waterIndices,
      label: "env.water"
    )
  }

  /// Builds the `kGridN x kGridN` build-grid line segment buffer (`SIMD4<Float>` positions)
  /// at `y = 0.075` spanning `[-0.5, kGridN - 0.5]`, matching `GridHelper` in `view.ts`.
  static func makeGridLineBuffer(device: MTLDevice, y: Float = 0.075)
    -> (buffer: MTLBuffer, vertexCount: Int)?
  {
    let lo: Float = -0.5
    let hi: Float = Float(kGridN) - 0.5
    var pts: [SIMD4<Float>] = []
    pts.reserveCapacity((kGridN + 1) * 4)
    for i in 0...kGridN {
      let c = lo + Float(i)
      pts.append(SIMD4<Float>(lo, y, c, 1))
      pts.append(SIMD4<Float>(hi, y, c, 1))
      pts.append(SIMD4<Float>(c, y, lo, 1))
      pts.append(SIMD4<Float>(c, y, hi, 1))
    }
    let bytes = pts.count * MemoryLayout<SIMD4<Float>>.stride
    guard let buf = pts.withUnsafeBytes({ ptr in
      ptr.baseAddress.flatMap {
        device.makeBuffer(bytes: $0, length: bytes, options: .storageModeShared)
      }
    }) else {
      return nil
    }
    buf.label = "env.gridLines"
    return (buf, pts.count)
  }

  // MARK: Private Helpers

  private static func makeFieldTexture(
    device: MTLDevice,
    side: Int,
    format: MTLPixelFormat,
    label: String
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format,
      width: side,
      height: side,
      mipmapped: false
    )
    desc.usage = .shaderRead
    desc.storageMode = .shared
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = label
    return tex
  }

  private static func makeBuffers<V>(
    device: MTLDevice,
    vertices: [V],
    indices: [UInt32],
    label: String
  ) -> MeshBuffers? {
    guard !vertices.isEmpty, !indices.isEmpty else { return nil }
    let vBytes = vertices.count * MemoryLayout<V>.stride
    let iBytes = indices.count * MemoryLayout<UInt32>.stride
    guard
      let vb = vertices.withUnsafeBytes({ ptr in
        ptr.baseAddress.flatMap {
          device.makeBuffer(bytes: $0, length: vBytes, options: .storageModeShared)
        }
      }),
      let ib = indices.withUnsafeBytes({ ptr in
        ptr.baseAddress.flatMap {
          device.makeBuffer(bytes: $0, length: iBytes, options: .storageModeShared)
        }
      })
    else {
      return nil
    }
    vb.label = "\(label).vertices"
    ib.label = "\(label).indices"
    return MeshBuffers(
      vertexBuffer: vb,
      indexBuffer: ib,
      indexCount: indices.count,
      vertexCount: vertices.count
    )
  }
}
