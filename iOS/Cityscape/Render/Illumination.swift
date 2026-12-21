import Foundation
import Metal
import simd

// MARK: StreetLights

private let kMaxLampInstances: Int = 3072
private let kFreewayLampHex: UInt32 = 0x9dceff
private let kStreetLampHex: UInt32 = 0xffab49
private let kBridgeLampHex: UInt32 = 0xff922d

/// Additive impostor buffers for night/dusk streetlights (pavement pools and
/// billboarded bulb glows), matching `StreetLights` in `illumination.ts`.
final class StreetLights {
  static let capacity: Int = kMaxLampInstances

  let quadMesh: MeshBuffers
  let poolBuffer: MTLBuffer
  let glowBuffer: MTLBuffer

  private(set) var poolCount: Int = 0
  private(set) var glowCount: Int = 0
  private(set) var isVisible: Bool = false

  private let poolPointer: UnsafeMutablePointer<InstanceData>
  private let glowPointer: UnsafeMutablePointer<InstanceData>

  init?(device: MTLDevice) {
    let byteLength = kMaxLampInstances * MemoryLayout<InstanceData>.stride
    guard
      let quad = Primitives.plane(width: 1, height: 1).makeMTLBuffers(
        device: device,
        label: "streetLights.quad"
      ),
      let pools = device.makeBuffer(length: byteLength, options: .storageModeShared),
      let glows = device.makeBuffer(length: byteLength, options: .storageModeShared)
    else {
      return nil
    }
    pools.label = "streetLights.pools"
    glows.label = "streetLights.glows"
    self.quadMesh = quad
    self.poolBuffer = pools
    self.glowBuffer = glows
    self.poolPointer = pools.contents().bindMemory(
      to: InstanceData.self,
      capacity: kMaxLampInstances
    )
    self.glowPointer = glows.contents().bindMemory(
      to: InstanceData.self,
      capacity: kMaxLampInstances
    )
  }

  /// Rebuilds pavement pool and bulb glow instance buffers from visible chunks.
  func refresh(
    city: City,
    chunks: [Recipe],
    night: Float,
    dusk: Float,
    chunkSize: Int = 8
  ) {
    poolCount = 0
    glowCount = 0
    isVisible = (night + dusk) > 0
    guard isVisible else { return }

    let freewayLinear = srgbHexToLinear(kFreewayLampHex)
    let streetLinear = srgbHexToLinear(kStreetLampHex)
    let bridgeLinear = srgbHexToLinear(kBridgeLampHex)
    let azure = isAzure(city)
    let terrain = terrainOf(city)

    @inline(__always)
    func makeInstance(_ x: Float, _ y: Float, _ z: Float, _ size: Float, _ rgb: Vec3)
      -> InstanceData
    {
      let m = Mat4(
        columns: (
          Vec4(size, 0, 0, 0),
          Vec4(0, size, 0, 0),
          Vec4(0, 0, size, 0),
          Vec4(x, y, z, 1)
        )
      )
      return InstanceData(modelMatrix: m, color: Vec4(rgb.x, rgb.y, rgb.z, 1))
    }

    @inline(__always)
    func putPool(_ x: Float, _ y: Float, _ z: Float, _ size: Float, _ rgb: Vec3) {
      guard poolCount < kMaxLampInstances else { return }
      poolPointer[poolCount] = makeInstance(x, y, z, size, rgb)
      poolCount += 1
    }

    @inline(__always)
    func putGlow(_ x: Float, _ y: Float, _ z: Float, _ size: Float, _ rgb: Vec3) {
      guard glowCount < kMaxLampInstances else { return }
      glowPointer[glowCount] = makeInstance(x, y, z, size, rgb)
      glowCount += 1
    }

    for chunk in chunks {
      if chunk.lod == 2 { continue }

      if let lamps = chunk.data["lamp"]?.instances {
        for inst in lamps {
          let pos = inst.modelMatrix.columns.3
          let rgb = Vec3(inst.color.x, inst.color.y, inst.color.z)
          putGlow(pos.x, pos.y, pos.z, 0.37, rgb)
        }
      }

      let zEnd = min(kGridN, chunk.z + chunkSize)
      let xEnd = min(kGridN, chunk.x + chunkSize)
      let zStart = max(0, chunk.z)
      let xStart = max(0, chunk.x)

      for z in stride(from: zStart, to: zEnd, by: 1) {
        let row = z * kGridN
        for x in stride(from: xStart, to: xEnd, by: 1) {
          let i = row + x
          let type = city.type.safe(i)
          if !RoadTopology.isStreet(type) { continue }

          let along = RoadTopology.axis(city, x, z, i, type)
          let off: Float = ((x + z) % 2 != 0) ? 0.24 : -0.24
          let fx = Float(x)
          let fz = Float(z)
          let u = fx + (along ? 0 : off)
          let v = fz + (along ? off : 0)
          let ground = max(Float(0), Float(terrain.elevation(x, z)))
          let col = (type == TILE.FREEWAY || type == TILE.MEGA_HIGHWAY)
            ? freewayLinear : streetLinear

          putPool(u, ground + 0.082, v, 1.15, col)
          if (x + z) % 3 == 0 {
            putGlow(
              fx + (along ? 0 : 0.315),
              ground + 0.407,
              fz + (along ? 0.315 : 0),
              0.37,
              col
            )
          }

          if azure
            && chunk.azureBridge
            && x == kGridMid - 2
            && z >= kGridMid + 4
            && z <= kGridMid + 10
            && type == TILE.ROAD
          {
            let midZ = Float(kGridMid + 7)
            for side: Float in [-1, 1] {
              for k in 0..<3 {
                let zPos = fz + Float(k) / 3.0 - 0.333
                let dz = zPos - midZ
                let absDz = abs(dz)
                let h: Float
                if absDz < 1.8 {
                  let r = dz / 1.8
                  h = 0.665 + 1.44 * r * r
                } else {
                  h = 2.1 - 1.21 * (absDz - 1.8)
                }
                putGlow(fx + side * 0.36, h, zPos, 0.255, bridgeLinear)
              }
            }
          }
        }
      }
    }
  }

  /// Convenience overload reading `night` and `dusk` from `SkyState`.
  func refresh(city: City, chunks: [Recipe], sky: SkyState, chunkSize: Int = 8) {
    refresh(city: city, chunks: chunks, night: sky.night, dusk: sky.dusk, chunkSize: chunkSize)
  }

  /// Encodes both the pavement-pool and billboard-glow additive passes.
  /// Assumes `frameUniforms` is already bound at vertex buffer index 2 and
  /// `pipeline` uses `lamp_vertex` / `lamp_fragment` with additive blending.
  func encode(
    encoder: MTLRenderCommandEncoder,
    pipeline: MTLRenderPipelineState,
    depthStencilState: MTLDepthStencilState,
    night: Float,
    dusk: Float
  ) {
    guard isVisible, poolCount > 0 || glowCount > 0 else { return }
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depthStencilState)
    encoder.setCullMode(.none)
    encoder.setVertexBuffer(quadMesh.vertexBuffer, offset: 0, index: 0)

    if poolCount > 0 {
      var u = LampUniforms(isFloor: true, night: night, dusk: dusk)
      encoder.setVertexBuffer(poolBuffer, offset: 0, index: 1)
      encoder.setVertexBytes(&u, length: MemoryLayout<LampUniforms>.stride, index: 3)
      encoder.setFragmentBytes(&u, length: MemoryLayout<LampUniforms>.stride, index: 3)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: quadMesh.indexCount,
        indexType: .uint32,
        indexBuffer: quadMesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: poolCount
      )
    }

    if glowCount > 0 {
      var u = LampUniforms(isFloor: false, night: night, dusk: dusk)
      encoder.setVertexBuffer(glowBuffer, offset: 0, index: 1)
      encoder.setVertexBytes(&u, length: MemoryLayout<LampUniforms>.stride, index: 3)
      encoder.setFragmentBytes(&u, length: MemoryLayout<LampUniforms>.stride, index: 3)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: quadMesh.indexCount,
        indexType: .uint32,
        indexBuffer: quadMesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: glowCount
      )
    }
  }
}
