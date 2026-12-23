import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore
import UIKit
import simd

// MARK: Public View Types and Constants

enum ViewMode: String, CaseIterable, Codable, Equatable, Hashable {
  case threeD = "3D"
  case iso = "ISO"
  case twoD = "2D"
}

struct OrbitState: Equatable {
  var yaw: Float
  var pitch: Float
  var vYaw: Float
  var vPitch: Float
}

/// Per-tool / per-tile overlay colors matching `zoneColors` in `src/render/view.ts` (indices 0..62).
let kZoneColors: [UInt32] = [
  0xf25548, 0xf4f4ee, 0x44e788, 0x39aaff, 0xffc443, 0x9aeb3c, 0xffe155, 0x46ebff, 0xe98af7,
  0x896ffa, 0x30ce71, 0x3483ff, 0x62e6fc, 0xffdf62, 0x9cbbff, 0xaff2fe, 0x23dcff, 0xffb230,
  0xffffff, 0xba70ff, 0xff96fb, 0xcc7959, 0x55dbcd, 0x47cbfa, 0xa1acff, 0xe88731, 0xffe990,
  0xed91fa, 0xd27cff, 0x50ce79, 0x3c93ff, 0xf8ae34, 0xf18b32, 0xc9b4d6, 0xb39bc2, 0x9d83ad,
  0x34ecdc, 0xffbc39, 0xf3d28c, 0xff6e6a, 0xff524b, 0x5b91e8, 0x55b4da, 0xa5a4f0, 0xfebc55,
  0x6fe690, 0xff9575, 0x7aa4ff, 0xc99c68, 0x4ea84b, 0x1eb8f0, 0x0088ff, 0xf5e6c8, 0xff7a45,
  0x52e0a8, 0x66b8e8, 0xffd43b, 0x4eb8a6, 0xe8d5b0, 0xf2efe6, 0xd49a6a, 0x7ad4f5, 0x00e5ff,
]

// MARK: File-Local Constants and Helpers

private let kDeg: Float = .pi / 180.0
private let kShadowMapSize: Int = 2048
private let kBuilderStrokeDuration: Double = 1.3
private let kGridColorHex: UInt32 = 0xe8fff3
private let kGridOpacity: Float = 0.34
private let kCursorOpacity: Float = 0.58
private let kProposalOpacity: Float = 0.78
private let kBuilderOpacity: Float = 0.65
private let kDensityTintColors: [UInt32] = [0xa8ee80, 0x3da9ff, 0xc35bff]

private let kCivicLayerKeys: Set<String> = [
  "density",
  "landValue",
  "pollution",
  "education",
  "health",
  "safety",
  "parks",
  "rail",
]

private let kPickableShapeKeys: [String] =
  [
    "house",
    "glass",
    "houseFine",
    "glassFine",
    "roundHouse",
    "roundGlass",
  ] + TowerShapes.keys + [
    "gable",
  ]

private struct ChunkKey: Hashable {
  let x: Int
  let z: Int
}

private struct LocalBounds {
  let min: Vec3
  let max: Vec3
  let radius: Float
}

private struct Frustum {
  let planes: [Vec4]

  /// Extracts the 6 Gribb-Hartmann frustum planes for Metal clip space (`z in [0, w]`).
  init(viewProjection vp: Mat4) {
    let r0 = Vec4(vp.columns.0.x, vp.columns.1.x, vp.columns.2.x, vp.columns.3.x)
    let r1 = Vec4(vp.columns.0.y, vp.columns.1.y, vp.columns.2.y, vp.columns.3.y)
    let r2 = Vec4(vp.columns.0.z, vp.columns.1.z, vp.columns.2.z, vp.columns.3.z)
    let r3 = Vec4(vp.columns.0.w, vp.columns.1.w, vp.columns.2.w, vp.columns.3.w)
    self.planes = [
      r3 + r0,  // left
      r3 - r0,  // right
      r3 + r1,  // bottom
      r3 - r1,  // top
      r2,       // near (Metal NDC z >= 0)
      r3 - r2,  // far (Metal NDC z <= 1)
    ]
  }

  func intersectsBox(min bmin: Vec3, max bmax: Vec3) -> Bool {
    for p in planes {
      let px = p.x >= 0 ? bmax.x : bmin.x
      let py = p.y >= 0 ? bmax.y : bmin.y
      let pz = p.z >= 0 ? bmax.z : bmin.z
      if p.x * px + p.y * py + p.z * pz + p.w < 0 {
        return false
      }
    }
    return true
  }
}

private struct GrowableInstanceBuffer {
  var buffer: MTLBuffer
  var capacity: Int
  var count: Int = 0
  let label: String

  init?(device: MTLDevice, initialCapacity: Int, label: String) {
    let cap = max(1, initialCapacity)
    let bytes = cap * MemoryLayout<InstanceData>.stride
    guard let buf = device.makeBuffer(length: bytes, options: .storageModeShared) else {
      return nil
    }
    buf.label = label
    self.buffer = buf
    self.capacity = cap
    self.label = label
  }

  mutating func ensureCapacity(_ needed: Int, device: MTLDevice) -> Bool {
    guard needed > capacity else { return true }
    let next = max(needed, Int(ceil(Double(needed) * 1.25)))
    let bytes = next * MemoryLayout<InstanceData>.stride
    guard let buf = device.makeBuffer(length: bytes, options: .storageModeShared) else {
      return false
    }
    buf.label = label
    self.buffer = buf
    self.capacity = next
    return true
  }

  mutating func upload(_ instances: [InstanceData], device: MTLDevice) {
    guard !instances.isEmpty else {
      count = 0
      return
    }
    guard ensureCapacity(instances.count, device: device) else {
      count = 0
      return
    }
    let bytes = instances.count * MemoryLayout<InstanceData>.stride
    instances.withUnsafeBytes { raw in
      if let src = raw.baseAddress {
        memcpy(buffer.contents(), src, bytes)
      }
    }
    count = instances.count
  }
}

private struct BalloonPartGPU {
  let instanceIndex: Int
  let mesh: MeshBuffers
  let doubleSided: Bool
  let unlit: Bool
}

private struct SkyLifePartGPU {
  let instanceIndex: Int
  let mesh: MeshBuffers
  let doubleSided: Bool
  let unlit: Bool
  let maxInstances: Int
}

@inline(__always)
private func copyInstances(_ instances: [InstanceData], into buffer: MTLBuffer?, maxCount: Int) {
  guard let buffer = buffer, !instances.isEmpty else { return }
  let count = min(instances.count, maxCount)
  let bytes = count * MemoryLayout<InstanceData>.stride
  instances.withUnsafeBytes { raw in
    if let src = raw.baseAddress {
      memcpy(buffer.contents(), src, bytes)
    }
  }
}

@inline(__always)
private func safeZoneColor(_ index: Int) -> UInt32 {
  (index >= 0 && index < kZoneColors.count) ? kZoneColors[index] : 0xffffff
}

@inline(__always)
private func makeTranslationMatrix(_ x: Float, _ y: Float, _ z: Float) -> Mat4 {
  Mat4(
    columns: (
      Vec4(1, 0, 0, 0),
      Vec4(0, 1, 0, 0),
      Vec4(0, 0, 1, 0),
      Vec4(x, y, z, 1)
    )
  )
}

@inline(__always)
private func makeOverlayInstance(_ matrix: Mat4, _ hex: UInt32) -> InstanceData {
  let rgb = srgbHexToLinear(hex)
  return InstanceData(modelMatrix: matrix, color: Vec4(rgb.x, rgb.y, rgb.z, 1))
}

private func resolveMaterialSpec(_ spec: ShapeMaterialSpec) -> MaterialSpec {
  switch spec {
  case .solid:
    return .solid
  case .texturedSolid:
    return .texturedSolid
  case .surface(let name):
    if let surfaceName = SurfaceName(rawValue: name) {
      return .surface(surfaceName)
    }
    return .solid
  case .houseFacade:
    return .house
  case .glassFacade:
    return .glass
  case .light:
    return .light
  case .lamp:
    return .lamp
  case .tunnelGhost:
    return MaterialSpec(
      uniforms: .light(opacity: 0.46),
      primarySurface: nil,
      secondarySurface: nil
    )
  }
}

private func computeLocalBounds(_ mesh: MeshData) -> LocalBounds {
  guard let first = mesh.vertices.first else {
    return LocalBounds(min: Vec3(-0.5, -0.5, -0.5), max: Vec3(0.5, 0.5, 0.5), radius: 0.87)
  }
  var lo = first.position
  var hi = first.position
  var maxLenSq: Float = 0
  for v in mesh.vertices {
    lo = simd_min(lo, v.position)
    hi = simd_max(hi, v.position)
    maxLenSq = max(maxLenSq, simd_length_squared(v.position))
  }
  return LocalBounds(min: lo, max: hi, radius: sqrt(maxLenSq))
}

@inline(__always)
private func intersectRayAABB(
  origin: Vec3,
  direction: Vec3,
  min bmin: Vec3,
  max bmax: Vec3
) -> Float? {
  var tmin: Float = 0
  var tmax: Float = Float.greatestFiniteMagnitude
  for axis in 0..<3 {
    let o = origin[axis]
    let d = direction[axis]
    if abs(d) < 1e-8 {
      if o < bmin[axis] || o > bmax[axis] { return nil }
    } else {
      let invD = 1.0 / d
      var t1 = (bmin[axis] - o) * invD
      var t2 = (bmax[axis] - o) * invD
      if t1 > t2 { swap(&t1, &t2) }
      tmin = max(tmin, t1)
      tmax = min(tmax, t2)
      if tmin > tmax { return nil }
    }
  }
  return tmin
}

@inline(__always)
private func intersectRayTriangle(
  origin: Vec3,
  direction: Vec3,
  v0: Vec3,
  v1: Vec3,
  v2: Vec3
) -> Float? {
  let e1 = v1 - v0
  let e2 = v2 - v0
  let pvec = simd_cross(direction, e2)
  let det = simd_dot(e1, pvec)
  if det < 1e-7 { return nil }
  let invDet = 1.0 / det
  let tvec = origin - v0
  let u = simd_dot(tvec, pvec) * invDet
  if u < 0 || u > 1 { return nil }
  let qvec = simd_cross(tvec, e1)
  let v = simd_dot(direction, qvec) * invDet
  if v < 0 || u + v > 1 { return nil }
  let t = simd_dot(e2, qvec) * invDet
  return t >= 0 ? t : nil
}

// MARK: CityRenderer

/// Native Metal port of `View` in `src/render/view.ts`.
/// Manages GPU pipelines, cached static scenery chunks, shadows, planar river
/// reflections, animated water/motion, streetlights, overlays, and tilt-shift post.
final class CityRenderer: NSObject, MTKViewDelegate {
  // MARK: Core Metal Objects

  let device: MTLDevice
  let commandQueue: MTLCommandQueue
  let library: MTLLibrary

  // MARK: Subsystems

  let shapes: ShapeLibrary
  let batches: Batches
  let movingBatches: Batches
  let surfaces: SurfaceLibrary
  let sky: SkyState
  let environment: CityEnvironment
  let riverMirror: RiverMirror
  let scenery: SceneryCache
  let lamps: StreetLights
  let motion: MotionSystem

  // MARK: Public State

  private(set) var city: City
  private(set) var lighting: LightMode = .day
  private(set) var mode: ViewMode = .threeD
  private(set) var surfacesReady: Bool = false

  var detail: DetailLevel = .auto {
    didSet {
      guard oldValue != detail else { return }
      shadowKey = ""
      if w > 0 && h > 0 {
        resize(size: CGSize(width: CGFloat(w), height: CGFloat(h)), scale: CGFloat(lastScale))
      } else {
        dirty = true
        sceneryDirty = true
        needsFrame = true
      }
    }
  }

  var conservingPower = false {
    didSet {
      if oldValue != conservingPower, w > 0, h > 0 {
        resize(size: CGSize(width: CGFloat(w), height: CGFloat(h)), scale: CGFloat(lastScale))
      }
    }
  }

  var doBlur: Bool = true {
    didSet {
      if oldValue != doBlur { needsFrame = true }
    }
  }

  var reduced: Bool = UIAccessibility.isReduceMotionEnabled {
    didSet {
      if oldValue != reduced { needsFrame = true }
    }
  }

  var shortcuts: Bool = true

  var showGrid: Bool = false {
    didSet {
      if oldValue != showGrid { needsFrame = true }
    }
  }

  var cutaway: Bool = false {
    didSet {
      if oldValue != cutaway { needsFrame = true }
    }
  }

  var paused: Bool = false
  var speed: Int? = nil

  /// Optional external provider for thematic civic overlay tints `(city, layer, tileIndex) -> 0xRRGGBB?`.
  /// Wired by `GameController` to avoid duplicating `ReportsView` symbols; falls back to an
  /// internal port of `civicTint` when `nil`.
  var civicTintProvider: ((City, String, Int) -> UInt32?)?
  var densityTypes: [UInt8]? = nil

  /// Invoked once per `draw(in:)` with clamped elapsed wall-clock seconds (`dt`).
  var onFrameTick: ((Double) -> Void)?

  /// Current animation clock in seconds used for water waves and `MotionSystem`.
  var animationTime: Double = 0

  /// Attached `MTKView` (weak) so `detail` changes can keep `drawableSize` synced.
  weak var attachedView: MTKView?

  private(set) var layer: String = ""
  private(set) var selection: [Int] = []
  private(set) var stroke: PlanStroke? = nil
  private(set) var layout: ChunkLayout? = nil

  // Camera state (world coordinates, radians, and viewport size in points).
  var x: Float = Float(kGridMid)
  var z: Float = Float(kGridMid)
  var zoom: Float = 1
  var yaw: Float = 34.0 * kDeg
  var pitch: Float = 39.0 * kDeg
  private(set) var w: Float = 0
  private(set) var h: Float = 0
  private(set) var span: Float = 17.2
  private(set) var pixelWidth: Int = 1
  private(set) var pixelHeight: Int = 1
  private(set) var orbit: OrbitState? = nil

  var drawablePixelSize: CGSize {
    CGSize(width: pixelWidth, height: pixelHeight)
  }

  var needsFrame: Bool = true
  var sceneryDirty: Bool = true
  var dirty: Bool = true
  var cameraDirty: Bool = true

  // MARK: Pipelines and Depth States

  private let shadowInstancedPipeline: MTLRenderPipelineState
  private let instancedPipeline1x: MTLRenderPipelineState
  private let instancedPipelineMSAA: MTLRenderPipelineState?
  private let instancedAlphaPipeline1x: MTLRenderPipelineState
  private let instancedAlphaPipelineMSAA: MTLRenderPipelineState?
  private let terrainPipeline1x: MTLRenderPipelineState
  private let terrainPipelineMSAA: MTLRenderPipelineState?
  private let skyPipeline1x: MTLRenderPipelineState
  private let skyPipelineMSAA: MTLRenderPipelineState?
  private let lampPipeline1x: MTLRenderPipelineState
  private let lampPipelineMSAA: MTLRenderPipelineState?
  private let waterPipeline: MTLRenderPipelineState
  private let overlayPipeline: MTLRenderPipelineState
  private let gridPipeline: MTLRenderPipelineState
  private let contactAOPipeline: MTLRenderPipelineState
  private let sceneryCopyPipeline: MTLRenderPipelineState
  private let postPipelineSRGB: MTLRenderPipelineState
  private let postPipelineBGRA: MTLRenderPipelineState

  private let depthWriteLessEqual: MTLDepthStencilState
  private let depthReadLessEqual: MTLDepthStencilState
  private let depthWriteAlways: MTLDepthStencilState
  private let depthNone: MTLDepthStencilState

  // MARK: Render Targets and Static Buffers

  private let shadowMapTexture: MTLTexture
  private var fxColorTexture: MTLTexture
  private var fxDepthTexture: MTLTexture

  private let skyMesh: MeshBuffers
  private let cursorMesh: MeshBuffers
  private let tileOverlayMesh: MeshBuffers
  private let gridLineBuffer: MTLBuffer
  private let gridLineVertexCount: Int

  private var cursorInstances: GrowableInstanceBuffer
  private var proposalInstances: GrowableInstanceBuffer
  private var builderInstances: GrowableInstanceBuffer
  private var zoningInstances: GrowableInstanceBuffer
  private var zoningVisible: Bool = false
  private var zoningOpacity: Float = 0.49
  private var builderTotalCount: Int = 0
  private var strokeStart: Double = 0

  // Dynamic custom meshes from MotionSystem.
  private let hullMesh: MeshBuffers?
  private let sailMesh: MeshBuffers?
  private let hullInstanceBuffer: MTLBuffer?
  private let sailInstanceBuffer: MTLBuffer?
  private let balloonEnvelopeParts: [BalloonPartGPU]
  private let balloonSkirtMesh: MeshBuffers?
  private let balloonFlameMesh: MeshBuffers?
  private let skyLifeParts: [SkyLifePartGPU]
  private let orcaSphereMesh: MeshBuffers?
  private let orcaRippleMesh: MeshBuffers?
  private let orcaSpoutMesh: MeshBuffers?
  private let orcaSphereInstanceBuffer: MTLBuffer?
  private let orcaRippleInstanceBuffer: MTLBuffer?
  private let orcaSpoutInstanceBuffer: MTLBuffer?
  private let shipBowMesh: MeshBuffers?
  private let shipWakeMesh: MeshBuffers?
  private let shipBowInstanceBuffer: MTLBuffer?
  private let shipWakeInstanceBuffer: MTLBuffer?

  // Cached per-shape material specs and picking bounds.
  private let materialSpecsByShape: [String: MaterialSpec]
  private let pickBoundsByShape: [String: LocalBounds]

  // MARK: Camera & Sync Caches

  private var lastScale: Float = 2
  private var cameraPosition: Vec3 = Vec3(Float(kGridMid), 20, Float(kGridMid) + 20)
  private var cameraTarget: Vec3 = Vec3(Float(kGridMid), 0, Float(kGridMid))
  private var viewMatrix: Mat4 = matrix_identity_float4x4
  private var projectionMatrix: Mat4 = matrix_identity_float4x4
  private var viewProjectionMatrix: Mat4 = matrix_identity_float4x4
  private var inverseProjectionMatrix: Mat4 = matrix_identity_float4x4
  private var inverseViewProjectionMatrix: Mat4 = matrix_identity_float4x4
  private var fogNear: Float = 32
  private var fogFar: Float = 65
  private var shadowViewProjectionMatrix: Mat4 = matrix_identity_float4x4
  private var shadowNeedsUpdate: Bool = true
  private var shadowKey: String = ""

  private var cache: [ChunkKey: Recipe] = [:]
  private var lastTiles = [UInt64](repeating: 0, count: kGridLen)
  private var rev: Int = -1
  private var chunkKeyString: String = ""
  private var syncedLightMode: LightMode? = nil
  private var lastRenderedT: Float? = nil
  private var lastFrameWallTime: Double? = nil

  private let inFlightSemaphore = DispatchSemaphore(value: 1)

  // MARK: Initialization

  init?(city: City, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
    guard
      let dev = device,
      let queue = dev.makeCommandQueue(),
      let lib = dev.makeDefaultLibrary()
    else {
      return nil
    }
    queue.label = "cityscape.commandQueue"

    guard
      let surfaces = SurfaceLibrary(device: dev),
      let environment = CityEnvironment(device: dev, city: city),
      let riverMirror = RiverMirror(device: dev),
      let scenery = SceneryCache(device: dev),
      let lamps = StreetLights(device: dev)
    else {
      return nil
    }

    let shapes = ShapeLibrary(device: dev)
    let batches = Batches(device: dev, shapes: shapes)
    let movingBatches = Batches(device: dev, shapes: shapes)
    let sky = SkyState(mode: .day)
    let motion = MotionSystem()

    let pnuDesc = VertexPNU.makeVertexDescriptor(bufferIndex: 0)
    let terrainDesc = TerrainVertex.makeVertexDescriptor(bufferIndex: 0)
    let waterDesc = WaterVertex.makeVertexDescriptor(bufferIndex: 0)
    let supportsMSAA4 = dev.supportsTextureSampleCount(4)

    do {
      self.shadowInstancedPipeline = try CityRenderer.makeShadowPipeline(
        device: dev,
        library: lib,
        vertexFunction: "shadow_vertex",
        vertexDescriptor: pnuDesc,
        label: "pipeline.shadow.instanced"
      )
      self.instancedPipeline1x = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "instanced_vertex",
        fragmentFunction: "instanced_fragment",
        vertexDescriptor: pnuDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.instanced.1x"
      )
      self.instancedPipelineMSAA =
        supportsMSAA4
        ? try CityRenderer.makeColorPipeline(
          device: dev,
          library: lib,
          vertexFunction: "instanced_vertex",
          fragmentFunction: "instanced_fragment",
          vertexDescriptor: pnuDesc,
          colorFormat: CityscapePixelFormats.offscreenColor,
          depthFormat: CityscapePixelFormats.depth,
          sampleCount: 4,
          blendMode: .opaque,
          label: "pipeline.instanced.4x"
        )
        : nil
      self.instancedAlphaPipeline1x = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "instanced_vertex",
        fragmentFunction: "instanced_fragment",
        vertexDescriptor: pnuDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .alpha,
        label: "pipeline.instanced.alpha.1x"
      )
      self.instancedAlphaPipelineMSAA =
        supportsMSAA4
        ? try CityRenderer.makeColorPipeline(
          device: dev,
          library: lib,
          vertexFunction: "instanced_vertex",
          fragmentFunction: "instanced_fragment",
          vertexDescriptor: pnuDesc,
          colorFormat: CityscapePixelFormats.offscreenColor,
          depthFormat: CityscapePixelFormats.depth,
          sampleCount: 4,
          blendMode: .alpha,
          label: "pipeline.instanced.alpha.4x"
        )
        : nil
      self.terrainPipeline1x = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "terrain_vertex",
        fragmentFunction: "terrain_fragment",
        vertexDescriptor: terrainDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.terrain.1x"
      )
      self.terrainPipelineMSAA =
        supportsMSAA4
        ? try CityRenderer.makeColorPipeline(
          device: dev,
          library: lib,
          vertexFunction: "terrain_vertex",
          fragmentFunction: "terrain_fragment",
          vertexDescriptor: terrainDesc,
          colorFormat: CityscapePixelFormats.offscreenColor,
          depthFormat: CityscapePixelFormats.depth,
          sampleCount: 4,
          blendMode: .opaque,
          label: "pipeline.terrain.4x"
        )
        : nil
      self.skyPipeline1x = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "sky_vertex",
        fragmentFunction: "sky_fragment",
        vertexDescriptor: pnuDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.sky.1x"
      )
      self.skyPipelineMSAA =
        supportsMSAA4
        ? try CityRenderer.makeColorPipeline(
          device: dev,
          library: lib,
          vertexFunction: "sky_vertex",
          fragmentFunction: "sky_fragment",
          vertexDescriptor: pnuDesc,
          colorFormat: CityscapePixelFormats.offscreenColor,
          depthFormat: CityscapePixelFormats.depth,
          sampleCount: 4,
          blendMode: .opaque,
          label: "pipeline.sky.4x"
        )
        : nil
      self.lampPipeline1x = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "lamp_vertex",
        fragmentFunction: "lamp_fragment",
        vertexDescriptor: pnuDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .additive,
        label: "pipeline.lamp.1x"
      )
      self.lampPipelineMSAA =
        supportsMSAA4
        ? try CityRenderer.makeColorPipeline(
          device: dev,
          library: lib,
          vertexFunction: "lamp_vertex",
          fragmentFunction: "lamp_fragment",
          vertexDescriptor: pnuDesc,
          colorFormat: CityscapePixelFormats.offscreenColor,
          depthFormat: CityscapePixelFormats.depth,
          sampleCount: 4,
          blendMode: .additive,
          label: "pipeline.lamp.4x"
        )
        : nil
      self.waterPipeline = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "water_vertex",
        fragmentFunction: "water_fragment",
        vertexDescriptor: waterDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.water"
      )
      self.overlayPipeline = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "overlay_vertex",
        fragmentFunction: "overlay_fragment",
        vertexDescriptor: pnuDesc,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .alpha,
        label: "pipeline.overlay"
      )
      self.gridPipeline = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "grid_vertex",
        fragmentFunction: "grid_fragment",
        vertexDescriptor: nil,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .alpha,
        label: "pipeline.grid"
      )
      self.contactAOPipeline = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "post_vertex",
        fragmentFunction: "contact_ao_fragment",
        vertexDescriptor: nil,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: .invalid,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.contactAO"
      )
      self.sceneryCopyPipeline = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "post_vertex",
        fragmentFunction: "scenery_copy_fragment",
        vertexDescriptor: nil,
        colorFormat: CityscapePixelFormats.offscreenColor,
        depthFormat: CityscapePixelFormats.depth,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.sceneryCopy"
      )
      self.postPipelineSRGB = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "post_vertex",
        fragmentFunction: "post_fragment",
        vertexDescriptor: nil,
        colorFormat: CityscapePixelFormats.drawableColor,
        depthFormat: .invalid,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.post.srgb"
      )
      self.postPipelineBGRA = try CityRenderer.makeColorPipeline(
        device: dev,
        library: lib,
        vertexFunction: "post_vertex",
        fragmentFunction: "post_fragment",
        vertexDescriptor: nil,
        colorFormat: .bgra8Unorm,
        depthFormat: .invalid,
        sampleCount: 1,
        blendMode: .opaque,
        label: "pipeline.post.bgra"
      )
    } catch {
      return nil
    }

    guard
      let dsWriteLE = CityRenderer.makeDepthState(
        device: dev, compare: .lessEqual, write: true, label: "depth.writeLE"
      ),
      let dsReadLE = CityRenderer.makeDepthState(
        device: dev, compare: .lessEqual, write: false, label: "depth.readLE"
      ),
      let dsWriteAlways = CityRenderer.makeDepthState(
        device: dev, compare: .always, write: true, label: "depth.writeAlways"
      ),
      let dsNone = CityRenderer.makeDepthState(
        device: dev, compare: .always, write: false, label: "depth.none"
      ),
      let shadowTex = CityRenderer.makeDepthTexture(
        device: dev,
        width: kShadowMapSize,
        height: kShadowMapSize,
        format: CityscapePixelFormats.shadowDepth,
        shaderRead: true,
        label: "shadow.map"
      ),
      let fxColor = CityRenderer.makeOffscreenColorTexture(
        device: dev, width: 1, height: 1, label: "fx.color"
      ),
      let fxDepth = CityRenderer.makeDepthTexture(
        device: dev,
        width: 1,
        height: 1,
        format: CityscapePixelFormats.depth,
        shaderRead: false,
        label: "fx.depth"
      )
    else {
      return nil
    }

    var cursorPlane = Primitives.plane(width: 0.97, height: 0.97)
    cursorPlane.rotateX(-.pi * 0.5)
    var tilePlane = Primitives.plane(width: 0.94, height: 0.94)
    tilePlane.rotateX(-.pi * 0.5)
    let skySphere = Primitives.sphere(radius: 1, widthSegments: 24, heightSegments: 12)

    guard
      let skyMesh = skySphere.makeMTLBuffers(device: dev, label: "sky.dome"),
      let cursorMesh = cursorPlane.makeMTLBuffers(device: dev, label: "overlay.cursorMesh"),
      let tileOverlayMesh = tilePlane.makeMTLBuffers(device: dev, label: "overlay.tileMesh"),
      let gridLines = CityEnvironment.makeGridLineBuffer(device: dev, y: 0.075),
      let cursorBuf = GrowableInstanceBuffer(
        device: dev, initialCapacity: 256, label: "overlay.cursor.instances"
      ),
      let proposalBuf = GrowableInstanceBuffer(
        device: dev, initialCapacity: 256, label: "overlay.proposal.instances"
      ),
      let builderBuf = GrowableInstanceBuffer(
        device: dev, initialCapacity: 256, label: "overlay.builder.instances"
      ),
      let zoningBuf = GrowableInstanceBuffer(
        device: dev, initialCapacity: kGridLen, label: "overlay.zoning.instances"
      )
    else {
      return nil
    }

    let instStride = MemoryLayout<InstanceData>.stride
    let hullMesh = MotionSystem.makeHullMesh().makeMTLBuffers(device: dev, label: "motion.hull")
    let sailMesh = MotionSystem.makeSailMesh().makeMTLBuffers(device: dev, label: "motion.sail")
    let hullBuf = dev.makeBuffer(
      length: MotionSystem.maxHulls * instStride, options: .storageModeShared
    )
    hullBuf?.label = "motion.hull.instances"
    let sailBuf = dev.makeBuffer(
      length: MotionSystem.maxSails * instStride, options: .storageModeShared
    )
    sailBuf?.label = "motion.sail.instances"

    var balloonParts: [BalloonPartGPU] = []
    for (idx, part) in MotionSystem.makeBalloonEnvelopeMeshes().enumerated() {
      if let gpu = part.mesh.makeMTLBuffers(device: dev, label: "motion.\(part.name)") {
        balloonParts.append(
          BalloonPartGPU(
            instanceIndex: idx,
            mesh: gpu,
            doubleSided: part.doubleSided,
            unlit: part.unlit
          )
        )
      }
    }
    let skirtMesh = MotionSystem.makeBalloonSkirtMesh().makeMTLBuffers(
      device: dev, label: "motion.balloonSkirt"
    )
    let flameMesh = MotionSystem.makeBalloonFlameMesh().makeMTLBuffers(
      device: dev, label: "motion.balloonFlame"
    )

    var skyParts: [SkyLifePartGPU] = []
    for (idx, part) in SkyLife.makeMeshes().enumerated() {
      if let gpu = part.mesh.makeMTLBuffers(device: dev, label: "motion.\(part.name)") {
        skyParts.append(
          SkyLifePartGPU(
            instanceIndex: idx,
            mesh: gpu,
            doubleSided: part.doubleSided,
            unlit: part.unlit,
            maxInstances: part.maxInstances
          )
        )
      }
    }

    let orcaSphereMesh = OrcaPods.makeSphereMesh().makeMTLBuffers(
      device: dev, label: "motion.orcaSphere"
    )
    let orcaRippleMesh = OrcaPods.makeRippleMesh().makeMTLBuffers(
      device: dev, label: "motion.orcaRipple"
    )
    let orcaSpoutMesh = OrcaPods.makeSpoutMesh().makeMTLBuffers(
      device: dev, label: "motion.orcaSpout"
    )
    let orcaSphereBuf = dev.makeBuffer(
      length: OrcaPods.maxSpheres * instStride, options: .storageModeShared
    )
    orcaSphereBuf?.label = "motion.orcaSphere.instances"
    let orcaRippleBuf = dev.makeBuffer(
      length: OrcaPods.maxRipples * instStride, options: .storageModeShared
    )
    orcaRippleBuf?.label = "motion.orcaRipple.instances"
    let orcaSpoutBuf = dev.makeBuffer(
      length: OrcaPods.maxSpouts * instStride, options: .storageModeShared
    )
    orcaSpoutBuf?.label = "motion.orcaSpout.instances"

    let shipBowMesh = ContainerShips.makeBowMesh().makeMTLBuffers(
      device: dev, label: "motion.shipBow"
    )
    let shipWakeMesh = ContainerShips.makeWakeMesh().makeMTLBuffers(
      device: dev, label: "motion.shipWake"
    )
    let shipBowBuf = dev.makeBuffer(
      length: ContainerShips.maxShips * instStride, options: .storageModeShared
    )
    shipBowBuf?.label = "motion.shipBow.instances"
    let shipWakeBuf = dev.makeBuffer(
      length: ContainerShips.maxShips * instStride, options: .storageModeShared
    )
    shipWakeBuf?.label = "motion.shipWake.instances"

    var specs: [String: MaterialSpec] = [:]
    var bounds: [String: LocalBounds] = [:]
    let pickSet = Set(kPickableShapeKeys)
    for entry in shapes.entries {
      specs[entry.name] = resolveMaterialSpec(entry.material)
      if pickSet.contains(entry.name) {
        bounds[entry.name] = computeLocalBounds(entry.mesh)
      }
    }

    self.device = dev
    self.commandQueue = queue
    self.library = lib
    self.shapes = shapes
    self.batches = batches
    self.movingBatches = movingBatches
    self.surfaces = surfaces
    self.sky = sky
    self.environment = environment
    self.riverMirror = riverMirror
    self.scenery = scenery
    self.lamps = lamps
    self.motion = motion
    self.city = city

    self.depthWriteLessEqual = dsWriteLE
    self.depthReadLessEqual = dsReadLE
    self.depthWriteAlways = dsWriteAlways
    self.depthNone = dsNone
    self.shadowMapTexture = shadowTex
    self.fxColorTexture = fxColor
    self.fxDepthTexture = fxDepth

    self.skyMesh = skyMesh
    self.cursorMesh = cursorMesh
    self.tileOverlayMesh = tileOverlayMesh
    self.gridLineBuffer = gridLines.buffer
    self.gridLineVertexCount = gridLines.vertexCount
    self.cursorInstances = cursorBuf
    self.proposalInstances = proposalBuf
    self.builderInstances = builderBuf
    self.zoningInstances = zoningBuf

    self.hullMesh = hullMesh
    self.sailMesh = sailMesh
    self.hullInstanceBuffer = hullBuf
    self.sailInstanceBuffer = sailBuf
    self.balloonEnvelopeParts = balloonParts
    self.balloonSkirtMesh = skirtMesh
    self.balloonFlameMesh = flameMesh
    self.skyLifeParts = skyParts
    self.orcaSphereMesh = orcaSphereMesh
    self.orcaRippleMesh = orcaRippleMesh
    self.orcaSpoutMesh = orcaSpoutMesh
    self.orcaSphereInstanceBuffer = orcaSphereBuf
    self.orcaRippleInstanceBuffer = orcaRippleBuf
    self.orcaSpoutInstanceBuffer = orcaSpoutBuf
    self.shipBowMesh = shipBowMesh
    self.shipWakeMesh = shipWakeMesh
    self.shipBowInstanceBuffer = shipBowBuf
    self.shipWakeInstanceBuffer = shipWakeBuf

    self.materialSpecsByShape = specs
    self.pickBoundsByShape = bounds

    super.init()

    setLighting(.day)
    home()

    surfaces.loadAsync { [weak self] ok in
      guard let self = self else { return }
      if ok {
        self.surfacesReady = true
        self.sceneryDirty = true
        self.needsFrame = true
      }
    }
  }

  // MARK: City and Lighting

  func setCity(_ city: City) {
    inFlightSemaphore.wait()
    defer { inFlightSemaphore.signal() }

    self.city = city
    environment.updateTerrain(city, rebuildMeshes: true)
    rev = -1
    chunkKeyString = ""
    shadowKey = ""
    lastRenderedT = nil
    for i in 0..<lastTiles.count { lastTiles[i] = 0 }
    cache.removeAll()
    layout = nil
    stroke = nil
    builderTotalCount = 0
    selection = []
    cursorInstances.count = 0
    proposalInstances.count = 0
    builderInstances.count = 0
    zoningInstances.count = 0
    batches.upload([])
    movingBatches.upload([])
    lamps.refresh(city: city, chunks: [], sky: sky, chunkSize: kChunkSize)
    motion.refresh(city, [])
    home()
    shadowNeedsUpdate = true
    sceneryDirty = true
    dirty = true
    needsFrame = true
  }

  func elevationAt(_ x: Float, _ z: Float) -> Float {
    terrainOf(city).elevationF(x, z)
  }

  func setLighting(_ mode: LightMode) {
    lighting = mode
    sky.setLight(mode)
    environment.sunlight = sky.preset.sunDirection
    shadowKey = ""
    shadowNeedsUpdate = true
    dirty = true
    sceneryDirty = true
    needsFrame = true
  }

  func setLighting(_ rawMode: String) {
    if let parsed = LightMode(rawValue: rawMode) {
      setLighting(parsed)
    }
  }

  // MARK: Camera Controls

  func home() {
    if isAzure(city) {
      x = Float(kGridMid) - 0.15
      z = Float(kGridMid) - 0.75
      zoom = 1.0
    } else {
      if let center = city.center {
        x = Float(center.x)
        z = Float(center.z)
      } else {
        x = Float(kGridMid)
        z = Float(kGridMid)
      }
      zoom = mode == .threeD ? 0.68 : 0.75
    }
    setMode(mode)
  }

  func setMode(_ mode: ViewMode) {
    orbit = nil
    self.mode = mode
    switch mode {
    case .twoD:
      yaw = 0
      pitch = 89.999 * kDeg
    case .iso:
      yaw = .pi * 0.25
      pitch = asin(Float(1.0) / sqrt(Float(3.0)))
    case .threeD:
      yaw = 34.0 * kDeg
      pitch = 39.0 * kDeg
    }
    dirty = true
    cameraDirty = true
    needsFrame = true
  }

  func resize(size: CGSize, scale: CGFloat) {
    let newW = Float(max(0, size.width))
    let newH = Float(max(0, size.height))
    let newScale = Float(max(1, scale))
    guard newW > 0, newH > 0 else { return }

    w = newW
    h = newH
    lastScale = newScale

    let budget = CityRenderBudget(
      size: size, scale: scale, detail: detail, conservingPower: conservingPower
    )
    let pw = Int(budget.pixels.width)
    let ph = Int(budget.pixels.height)
    scenery.resize(width: pw, height: ph, samples: budget.samples, sky: sky)

    if pw != pixelWidth || ph != pixelHeight {
      if let color = CityRenderer.makeOffscreenColorTexture(
        device: device, width: pw, height: ph, label: "fx.color"
      ),
        let depth = CityRenderer.makeDepthTexture(
          device: device,
          width: pw,
          height: ph,
          format: CityscapePixelFormats.depth,
          shaderRead: false,
          label: "fx.depth"
        )
      {
        fxColorTexture = color
        fxDepthTexture = depth
      }
      pixelWidth = pw
      pixelHeight = ph
    }

    if let view = attachedView {
      let target = CGSize(width: pw, height: ph)
      if view.drawableSize != target {
        view.drawableSize = target
      }
    }

    cameraDirty = true
    dirty = true
    sceneryDirty = true
    needsFrame = true
  }

  func move(_ newX: Float, _ newZ: Float) {
    let hi = Float(kGridN - 1)
    x = clampF(newX, 0, hi)
    z = clampF(newZ, 0, hi)
    cameraDirty = true
    needsFrame = true
  }

  func pan(_ dx: Float, _ dy: Float) {
    let c = cos(yaw)
    let s = sin(yaw)
    move(x + dx * c + dy * s, z + dy * c - dx * s)
  }

  /// Pans the camera by a screen-space drag delta in points (positive `dx` drags the map right).
  func panScreen(deltaX: Float, deltaY: Float) {
    guard h > 0 else { return }
    updateCamera()
    let unitsPerPoint = span / h
    let pitchScale: Float = mode == .twoD ? 1.0 : 1.0 / max(sin(pitch), 0.4)
    pan(-deltaX * unitsPerPoint, -deltaY * unitsPerPoint * pitchScale)
  }

  func turn(_ deltaYaw: Float, _ deltaPitch: Float = 0, direct: Bool = false) {
    if mode == .twoD { return }
    if mode == .threeD && !direct && !reduced {
      var goal = orbit ?? OrbitState(yaw: yaw, pitch: pitch, vYaw: 0, vPitch: 0)
      goal.yaw += deltaYaw
      goal.pitch = clampF(goal.pitch + deltaPitch, 26.0 * kDeg, 80.0 * kDeg)
      orbit = goal
      needsFrame = true
      return
    }
    orbit = nil
    yaw += deltaYaw
    if mode == .threeD {
      pitch = clampF(pitch + deltaPitch, 26.0 * kDeg, 80.0 * kDeg)
    }
    cameraDirty = true
    needsFrame = true
  }

  func stepTurn(_ seconds: Float) {
    guard var goal = orbit else { return }
    let dt = min(max(seconds, 0), 0.07)
    let rate: Float = 22.0
    let decay = exp(-rate * dt)
    let dx = yaw - goal.yaw
    let dy = pitch - goal.pitch
    let vx = goal.vYaw + rate * dx
    let vy = goal.vPitch + rate * dy
    yaw = goal.yaw + (dx + vx * dt) * decay
    pitch = clampF(goal.pitch + (dy + vy * dt) * decay, 26.0 * kDeg, 80.0 * kDeg)
    goal.vYaw = (goal.vYaw - rate * vx * dt) * decay
    goal.vPitch = (goal.vPitch - rate * vy * dt) * decay
    if reduced
      || (abs(yaw - goal.yaw) + abs(pitch - goal.pitch) < 0.0004
        && abs(goal.vYaw) + abs(goal.vPitch) < 0.01)
    {
      yaw = goal.yaw
      pitch = goal.pitch
      orbit = nil
    } else {
      orbit = goal
    }
    cameraDirty = true
    needsFrame = true
  }

  func scale(_ mult: Float, screenX: Float? = nil, screenY: Float? = nil) {
    let sx = screenX ?? (w * 0.5)
    let sy = screenY ?? (h * 0.5)
    let before = pointIfHit(screenX: sx, screenY: sy)
    zoom = clampF(zoom * mult, 0.28, 4.8)
    cameraDirty = true
    let after = pointIfHit(screenX: sx, screenY: sy)
    if let b = before, let a = after {
      move(x + b.x - a.x, z + b.z - a.z)
    } else {
      needsFrame = true
    }
  }

  func updateCamera() {
    guard cameraDirty, w > 0, h > 0 else { return }
    let aspect = w / h
    let minSpan: Float = mode == .threeD ? 17.2 : 14.0
    let nextSpan = clampF(26.0 / aspect, minSpan, 29.0) / zoom
    span = nextSpan

    let dist: Float = mode == .threeD ? nextSpan / (2.0 * tan(16.0 * kDeg)) : 205.0
    if mode == .threeD {
      projectionMatrix = mat4Perspective(
        fovYRadians: 32.0 * kDeg,
        aspect: aspect,
        near: 0.2,
        far: 600.0
      )
    } else {
      let halfH = nextSpan * 0.5
      let halfW = halfH * aspect
      projectionMatrix = mat4Ortho(
        left: -halfW,
        right: halfW,
        bottom: -halfH,
        top: halfH,
        near: 0.1,
        far: 600.0
      )
    }

    let d = dist * cos(pitch)
    let focus = max(Float(0), elevationAt(x, z))
    cameraPosition = Vec3(
      x + sin(yaw) * d,
      focus + dist * sin(pitch),
      z + cos(yaw) * d
    )
    cameraTarget = Vec3(x, focus, z)
    viewMatrix = mat4LookAt(eye: cameraPosition, target: cameraTarget, up: Vec3(0, 1, 0))
    viewProjectionMatrix = projectionMatrix * viewMatrix
    inverseProjectionMatrix = simd_inverse(projectionMatrix)
    inverseViewProjectionMatrix = simd_inverse(viewProjectionMatrix)

    fogNear = dist + nextSpan * 0.21
    fogFar = dist + nextSpan * 1.7
    cameraDirty = false
    dirty = true
  }

  // MARK: Picking and Projection

  func ray(screenX: Float, screenY: Float) -> Ray? {
    guard w > 0, h > 0 else { return nil }
    updateCamera()
    let ndcX = (screenX / w) * 2.0 - 1.0
    let ndcY = 1.0 - (screenY / h) * 2.0
    let near4 = inverseViewProjectionMatrix * Vec4(ndcX, ndcY, 0, 1)
    let far4 = inverseViewProjectionMatrix * Vec4(ndcX, ndcY, 1, 1)
    guard abs(near4.w) > 1e-8, abs(far4.w) > 1e-8 else { return nil }
    let nearPt = Vec3(near4.x, near4.y, near4.z) / near4.w
    let farPt = Vec3(far4.x, far4.y, far4.z) / far4.w
    let origin = mode == .threeD ? cameraPosition : nearPt
    let dir = vec3Normalize(farPt - origin)
    guard simd_length_squared(dir) > 0 else { return nil }
    return Ray(origin: origin, direction: dir)
  }

  func pointIfHit(screenX: Float, screenY: Float) -> Vec3? {
    ray(screenX: screenX, screenY: screenY)?.intersectPlaneY(0)
  }

  /// Intersects a screen-space point (in view points) with the `y = 0` ground plane.
  func point(screenX: Float, screenY: Float) -> Vec3 {
    pointIfHit(screenX: screenX, screenY: screenY) ?? Vec3(x, 0, z)
  }

  /// Maps a screen-space point (in view points) to a tile index `0..<kGridLen`, or `-1` if outside.
  func tile(screenX: Float, screenY: Float, pickBuildings: Bool = false) -> Int {
    guard let r = ray(screenX: screenX, screenY: screenY),
      var p = r.intersectPlaneY(0)
    else {
      return -1
    }

    if cutaway {
      let a = Int(floor(p.x + 0.5))
      let b = Int(floor(p.z + 0.5))
      return (a < 0 || b < 0 || a >= kGridN || b >= kGridN) ? -1 : (b * kGridN + a)
    }

    if pickBuildings, let hitPos = pickBuildingOrigin(ray: r) {
      p = hitPos
    }

    if (elevationAt(p.x, p.z) > 0 || (pickBuildings && p.y == 0)) && abs(r.direction.y) > 1e-5 {
      let length = vec3Length(p - r.origin)
      var elev: Float = 20.0
      while elev > 0 {
        let t = length + elev / r.direction.y
        if t >= 0 {
          let test = r.origin + r.direction * t
          if elevationAt(test.x, test.z) >= test.y {
            p = test
            break
          }
        }
        elev -= 0.1
      }
    }

    let a = Int(floor(p.x + 0.5))
    let b = Int(floor(p.z + 0.5))
    return (a < 0 || a >= kGridN || b < 0 || b >= kGridN) ? -1 : (a + b * kGridN)
  }

  /// Projects a world-space point into view-space points, or `nil` when clipped outside the viewport.
  func projectToScreen(_ world: Vec3) -> CGPoint? {
    guard w > 0, h > 0 else { return nil }
    updateCamera()
    let clip = viewProjectionMatrix * Vec4(world.x, world.y, world.z, 1)
    guard clip.w > 1e-6 else { return nil }
    let ndcX = clip.x / clip.w
    let ndcY = clip.y / clip.w
    let ndcZ = clip.z / clip.w
    if abs(ndcX) > 1 || abs(ndcY) > 1 || ndcZ < 0 || ndcZ > 1 {
      return nil
    }
    return CGPoint(
      x: CGFloat((ndcX + 1.0) * w * 0.5),
      y: CGFloat((1.0 - ndcY) * h * 0.5)
    )
  }

  private func pickBuildingOrigin(ray: Ray) -> Vec3? {
    var bestDist = Float.greatestFiniteMagnitude
    var bestOrigin: Vec3? = nil

    for key in kPickableShapeKeys {
      guard let entry = batches.entry(for: key),
        entry.instanceCount > 0,
        let bounds = pickBoundsByShape[key]
      else {
        continue
      }
      let isExactBox = (key == "house" || key == "glass")
      let mesh = entry.shape.mesh
      let ptr = entry.instanceBuffer.contents().bindMemory(
        to: InstanceData.self,
        capacity: entry.instanceCount
      )

      for idx in 0..<entry.instanceCount {
        let m = ptr[idx].modelMatrix
        let center = Vec3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        let sx = vec3Length(Vec3(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        let sy = vec3Length(Vec3(m.columns.1.x, m.columns.1.y, m.columns.1.z))
        let sz = vec3Length(Vec3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
        let worldRadius = bounds.radius * max(sx, max(sy, sz))
        guard worldRadius > 1e-5 else { continue }

        // Fast bounding-sphere rejection in world space.
        let oc = center - ray.origin
        let proj = simd_dot(oc, ray.direction)
        if proj + worldRadius < 0 || proj - worldRadius > bestDist { continue }
        let perpSq = simd_length_squared(oc) - proj * proj
        if perpSq > worldRadius * worldRadius { continue }

        let invM = simd_inverse(m)
        let lo4 = invM * Vec4(ray.origin.x, ray.origin.y, ray.origin.z, 1)
        let ld4 = invM * Vec4(ray.direction.x, ray.direction.y, ray.direction.z, 0)
        let localOrigin = Vec3(lo4.x, lo4.y, lo4.z)
        let localDir = Vec3(ld4.x, ld4.y, ld4.z)

        guard let boxT = intersectRayAABB(
          origin: localOrigin,
          direction: localDir,
          min: bounds.min,
          max: bounds.max
        ) else {
          continue
        }

        // Because localDir is unnormalized, `t` matches world-space distance along unit `ray.direction`.
        if boxT >= bestDist { continue }

        if isExactBox {
          bestDist = boxT
          bestOrigin = center
        } else {
          let triCount = mesh.indices.count / 3
          for t in 0..<triCount {
            let v0 = mesh.vertices[Int(mesh.indices[t * 3])].position
            let v1 = mesh.vertices[Int(mesh.indices[t * 3 + 1])].position
            let v2 = mesh.vertices[Int(mesh.indices[t * 3 + 2])].position
            if let hitT = intersectRayTriangle(
              origin: localOrigin, direction: localDir, v0: v0, v1: v1, v2: v2
            ), hitT < bestDist {
              bestDist = hitT
              bestOrigin = center
            }
          }
        }
      }
    }

    return bestOrigin
  }

  // MARK: Overlays and Layers

  func highlight(_ ids: [Int], color: UInt32, clearing: [Int] = []) {
    selection = ids
    let removed = Set(clearing)
    var combined: [Int]
    if clearing.isEmpty {
      combined = ids
    } else {
      var seen = Set<Int>()
      combined = []
      combined.reserveCapacity(ids.count + clearing.count)
      for i in ids where seen.insert(i).inserted { combined.append(i) }
      for i in clearing where seen.insert(i).inserted { combined.append(i) }
    }

    var instances: [InstanceData] = []
    instances.reserveCapacity(combined.count)
    for i in combined {
      guard i >= 0 && i < kGridLen else { continue }
      let tx = Float(i % kGridN)
      let tz = Float(i / kGridN)
      let y: Float = 0.08 + max(0, elevationAt(tx, tz))
      let hex: UInt32 = removed.contains(i) ? 0xff4738 : color
      instances.append(makeOverlayInstance(makeTranslationMatrix(tx, y, tz), hex))
    }
    cursorInstances.upload(instances, device: device)
    needsFrame = true
  }

  func setBuilderStroke(_ nextStroke: PlanStroke?) {
    if nextStroke == nil && stroke == nil { return }
    if let a = nextStroke, let b = stroke, a.tool == b.tool && a.indices == b.indices {
      return
    }
    stroke = nextStroke
    builderInstances.count = 0
    builderTotalCount = 0
    needsFrame = true
    guard let s = nextStroke, !s.indices.isEmpty else { return }

    strokeStart = CACurrentMediaTime()
    let hex = safeZoneColor(s.tool)
    var instances: [InstanceData] = []
    instances.reserveCapacity(s.indices.count)
    for i in s.indices {
      guard i >= 0 && i < kGridLen else { continue }
      let tx = Float(i % kGridN)
      let tz = Float(i / kGridN)
      let y: Float = 0.15 + max(0, elevationAt(tx, tz))
      instances.append(makeOverlayInstance(makeTranslationMatrix(tx, y, tz), hex))
    }
    builderInstances.upload(instances, device: device)
    builderTotalCount = instances.count
    builderInstances.count = reduced ? builderTotalCount : min(1, builderTotalCount)
  }

  /// Advances the animated AI builder stroke preview and returns the projected
  /// screen-space position for Nova's cursor, or `nil` when hidden.
  @discardableResult
  func updateBuilderCursor(now: Double = CACurrentMediaTime()) -> CGPoint? {
    guard let s = stroke, !cutaway, !s.indices.isEmpty, builderTotalCount > 0 else {
      return nil
    }
    let total = min(s.indices.count, builderTotalCount)
    let n: Int
    if reduced {
      n = total
    } else {
      let elapsed = max(0, now - strokeStart)
      n = min(total, 1 + Int(floor((elapsed * Double(total)) / kBuilderStrokeDuration)))
    }
    if n != builderInstances.count {
      builderInstances.count = n
      needsFrame = true
    }
    let i = s.indices[max(0, n - 1)]
    guard i >= 0 && i < kGridLen else { return nil }
    let gx = Float(i % kGridN)
    let gz = Float(i / kGridN)
    return projectToScreen(Vec3(gx, 0.19 + max(0, elevationAt(gx, gz)), gz))
  }

  func showProposal(_ plan: DistrictPlan?) {
    proposalInstances.count = 0
    needsFrame = true
    guard let plan = plan else { return }

    var instances: [InstanceData] = []
    for action in plan.actions {
      let hex = safeZoneColor(action.tool)
      for i in action.indices {
        guard i >= 0 && i < kGridLen else { continue }
        let tx = Float(i % kGridN)
        let tz = Float(i / kGridN)
        let y: Float = 0.1 + max(0, elevationAt(tx, tz))
        instances.append(makeOverlayInstance(makeTranslationMatrix(tx, y, tz), hex))
      }
    }
    proposalInstances.upload(instances, device: device)

    zoom = plan.blocks == 1 ? 1.15 : 0.78
    if plan.center.count >= 2 {
      move(Float(plan.center[0]), Float(plan.center[1]))
    }
    if w >= 820 {
      pan(-2.9, 0)
    } else {
      pan(0, 4)
    }
  }

  func layers(_ nextLayer: String? = "") {
    let activeLayer = nextLayer ?? ""
    layer = activeLayer
    zoningVisible = !activeLayer.isEmpty
    let thematic = kCivicLayerKeys.contains(activeLayer)
    zoningOpacity = (activeLayer == "traffic" || thematic) ? 0.66 : 0.49

    guard !activeLayer.isEmpty else {
      zoningInstances.count = 0
      needsFrame = true
      return
    }

    guard zoningInstances.ensureCapacity(kGridLen, device: device) else {
      zoningInstances.count = 0
      return
    }
    let dst = zoningInstances.buffer.contents().bindMemory(
      to: InstanceData.self,
      capacity: zoningInstances.capacity
    )
    var count = 0

    for i in 0..<kGridLen {
      var t = Int(city.type[i])
      if thematic {
        if !isZone(t) { continue }
        let hex =
          civicTintProvider?(city, activeLayer, i)
          ?? defaultCivicTint(city: city, layer: activeLayer, index: i)
        guard let col = hex else { continue }
        let fx = Float(i % kGridN)
        let fz = Float(i / kGridN)
        let y: Float = 0.09 + max(0, elevationAt(fx, fz))
        dst[count] = makeOverlayInstance(makeTranslationMatrix(fx, y, fz), col)
        count += 1
        continue
      }

      if activeLayer == "traffic" {
        let hasOver = city.over[i] != 0
        if !TransportRender.isStreet(t) && !hasOver { continue }
        let fx = Float(i % kGridN)
        let fz = Float(i / kGridN)
        let value = max(Int(city.traffic[i]), Int(city.elevatedTraffic[i]))
        let col: UInt32
        if value >= 70 {
          col = 0xf0333f
        } else if value >= 45 {
          col = 0xff8e26
        } else if value >= 25 {
          col = 0xffde46
        } else {
          col = 0x39ec9a
        }
        let height =
          hasOver
          ? FreewayRender.freewayHeight(city, fx, fz)
          : max(
            OverpassRender.roadHeight(city, fx, fz, true),
            OverpassRender.roadHeight(city, fx, fz, false)
          )
        let y = height + 0.08 + max(0, elevationAt(fx, fz))
        dst[count] = makeOverlayInstance(makeTranslationMatrix(fx, y, fz), col)
        count += 1
        continue
      }

      if activeLayer == "water" {
        let fx = Float(i % kGridN)
        let fz = Float(i / kGridN)
        let isSource = t == TILE.WATER || t == TILE.WATER_PUMP
        let hasPipe = city.pipe[i] != 0
        let wet = city.watered[i] != 0
        let zoned = t == 2 || t == 3 || t == 4 || t == 10 || t == 11 || (t >= 29 && t <= 35)
        if !isSource && !hasPipe && !wet && !(zoned && city.stats.pipes > 0) {
          continue
        }
        let col: UInt32
        if isSource {
          col = 0x00f5ff
        } else if hasPipe {
          col = city.pipeWet[i] != 0 ? 0x0066ff : 0xffa62b
        } else if wet {
          col = 0x4dd6ff
        } else {
          col = 0xff5a45
        }
        let ground = max(Float(0), elevationAt(fx, fz))
        var m = makeTranslationMatrix(fx, ground + (hasPipe || isSource ? 0.11 : 0.07), fz)
        if hasPipe && !isSource {
          m.columns.0.x = 0.56
          m.columns.2.z = 0.56
        }
        dst[count] = makeOverlayInstance(m, col)
        count += 1
        continue
      }

      if activeLayer == "transit" {
        let under = Int(city.under[i])
        let bus = Int(city.bus[i])
        if under != 0 {
          t = under
        } else if bus != 0 {
          t = bus
        } else if city.crossing[i] != 0 {
          t = TILE.RAIL
        }
        let viaduct = Int(city.viaduct[i])
        if viaduct != 0 {
          t = viaduct
        } else if city.portals[i] != 0 {
          t = TILE.PORTAL
        } else if city.fast[i] == 2 {
          t = TILE.MAGLEV
        } else if city.fast[i] != 0 {
          t = TILE.HIGH_SPEED
        } else if t < 16 || t > 20 {
          continue
        }
      } else if t == 0 || TransportRender.isStreet(t) {
        continue
      }

      let col: UInt32 =
        activeLayer != "access"
        ? safeZoneColor(t)
        : (city.access[i] != 0 ? 0x5ce584 : 0xff4932)
      let fx = Float(i % kGridN)
      let fz = Float(i / kGridN)
      let ground = max(Float(0), elevationAt(fx, fz))
      var m = makeTranslationMatrix(fx, ground + 0.07, fz)
      if activeLayer == "transit" && city.viaduct[i] != 0 {
        let vy = ground + 0.11 + ViaductRender.viaductHeight(city, fx, fz, i)
        m.columns.3 = Vec4(fx, vy, fz, 1)
        let ramp = Int(city.railRamps[i])
        // Shear the horizontal plane to follow the grade without shrinking its footprint.
        if ramp != 0 {
          let sign: Float = ramp > 0 ? 1 : -1
          if abs(ramp) == 1 {
            m.columns.0.y = -sign * ViaductRender.VIADUCT_HEIGHT
          } else {
            m.columns.2.y = -sign * ViaductRender.VIADUCT_HEIGHT
          }
        }
      }
      dst[count] = makeOverlayInstance(m, col)
      count += 1
    }

    zoningInstances.count = count
    needsFrame = true
  }

  private func defaultCivicTint(city: City, layer: String, index i: Int) -> UInt32? {
    let t = densityTypes.map { $0.safe(i) } ?? Int(city.type[i])
    if layer == "density" {
      guard let tiers = densities[zoneGroup(t)],
        let tier = tiers.firstIndex(of: t),
        tier < kDensityTintColors.count
      else {
        return nil
      }
      return kDensityTintColors[tier]
    }
    guard let bands = city.civic?.bands else { return nil }
    let value: Int
    switch layer {
    case "landValue": value = bands.landValue.safe(i)
    case "pollution": value = bands.pollution.safe(i)
    case "education": value = bands.education.safe(i)
    case "health": value = bands.health.safe(i)
    case "safety": value = bands.safety.safe(i)
    case "parks": value = bands.parks.safe(i)
    case "rail": value = bands.rail.safe(i)
    default: return nil
    }
    let score = layer == "pollution" ? (100 - value) : value
    if score < 25 { return 0xf64b4a }
    if score < 45 { return 0xff9038 }
    if score < 65 { return 0xffdc50 }
    if score < 85 { return 0x58dd92 }
    return 0x11d5dc
  }

  // MARK: Chunk Synchronization

  /// Tile changes invalidate only their own chunk and neighboring road seams.
  func sync() {
    guard w > 0, h > 0, span > 0 else { return }
    let changed = rev != city.revision
    if !dirty && !changed { return }

    if changed {
      let old = layout
      let nextLayout = ChunkLayout.make(for: city)
      layout = nextLayout
      let azure = isAzure(city)

      for i in 0..<kGridLen {
        var v = UInt64(city.type[i])
        v |= UInt64(city.level[i]) << 6
        v |= UInt64(city.dir[i]) << 9
        v |= UInt64(city.over[i]) << 11
        v |= UInt64(city.bus[i]) << 15
        v |= UInt64(city.under[i]) << 20
        v |= UInt64(city.buildMonths[i] == 1 ? 1 : 0) << 25
        v |= UInt64(city.crossing[i]) << 26
        v |= UInt64(city.site[i]) << 28
        v |= UInt64(city.fast[i]) << 37
        v |= UInt64(city.portals[i]) << 39
        v |= UInt64(city.viaduct[i]) << 40
        v |= UInt64(city.bridgeStyle[i]) << 47
        v |= UInt64(city.upperBridgeStyle[i]) << 55

        let oldTower: UInt8 = old.flatMap { i < $0.towers.count ? $0.towers[i] : 0 } ?? 0
        let oldBridge: UInt16 = old.flatMap { i < $0.bridges.count ? $0.bridges[i] : 0 } ?? 0
        let newTower: UInt8 = i < nextLayout.towers.count ? nextLayout.towers[i] : 0
        let newBridge: UInt16 = i < nextLayout.bridges.count ? nextLayout.bridges[i] : 0

        if v == lastTiles[i] && newTower == oldTower && newBridge == oldBridge {
          continue
        }
        lastTiles[i] = v
        let tx = i % kGridN
        let tz = i / kGridN
        for dx in [-3, 3] {
          for dz in [-3, 3] {
            cache.removeValue(forKey: ChunkKey(x: (tx + dx) & ~7, z: (tz + dz) & ~7))
          }
        }
        if azure {
          if tx >= kGridMid - 1 && tx <= kGridMid + 8 && tz >= kGridMid + 3 && tz <= kGridMid + 8 {
            cache.removeValue(forKey: ChunkKey(x: 80, z: 80))
          }
          if tx == kGridMid - 2 && tz >= kGridMid + 4 && tz <= kGridMid + 10 {
            cache.removeValue(forKey: ChunkKey(x: 72, z: 80))
          }
        }
      }

      environment.updateShore(city)
      rev = city.revision
      layers(layer)
    }

    let frustum = Frustum(viewProjection: viewProjectionMatrix)
    var chunks: [Recipe] = []
    var active = Set<ChunkKey>()
    let spp = h / span
    let halfChunk = Float(kChunkSize) * 0.5
    let chunkF = Float(kChunkSize)

    for cz in stride(from: 0, to: kGridN, by: kChunkSize) {
      let fz = Float(cz)
      for cx in stride(from: 0, to: kGridN, by: kChunkSize) {
        let fx = Float(cx)
        // A 10x10 airport may extend nine tiles beyond its origin chunk.
        let bmin = Vec3(fx - 2.0, -0.5, fz - 2.0)
        let bmax = Vec3(fx + chunkF + 9.0, 15.0, fz + chunkF + 9.0)
        if !frustum.intersectsBox(min: bmin, max: bmax) { continue }

        let distance = hypot(fx + halfChunk - x, fz + halfChunk - z)
        let lod: Int
        if spp < 14 || distance > 52 {
          lod = 2
        } else if spp < 22 || distance > max(span, 22) || (detail == .low && distance > 10) {
          lod = 1
        } else {
          lod = 0
        }

        let key = ChunkKey(x: cx, z: cz)
        active.insert(key)
        let high =
          lod == 0
          && distance < 20
          && detail != .low
          && (detail == .high || spp >= 34)

        let chunk: Recipe
        if let existing = cache[key], existing.lod == lod && existing.high == high {
          chunk = existing
        } else {
          let built = CityModels.makeChunk(city, cx, cz, lod, high, layout)
          built.lod = lod
          built.high = high
          built.x = cx
          built.z = cz
          cache[key] = built
          chunk = built
        }
        chunks.append(chunk)
      }
    }

    if cache.count > active.count {
      for key in Array(cache.keys) where !active.contains(key) {
        cache.removeValue(forKey: key)
      }
    }

    let nextKey = chunks.map { "\($0.x),\($0.z):\($0.lod)\($0.high ? "+" : "")" }
      .joined(separator: ";")

    if nextKey != chunkKeyString || changed || syncedLightMode != lighting {
      lamps.refresh(city: city, chunks: chunks, sky: sky, chunkSize: kChunkSize)
      syncedLightMode = lighting
    }

    if nextKey != chunkKeyString || changed {
      chunkKeyString = nextKey
      batches.upload(chunks)
      environment.updateSkyline(city, chunks: chunks)
      motion.refresh(city, chunks)
      shadowNeedsUpdate = true
    }

    let s = min(Float(100), max(span, (span * w) / h) * 0.72)
    let nextShadowKey =
      "\(Int(round(x / 3.0))),\(Int(round(z / 3.0))),\(Int(round(s * 2.0))),\(detail.rawValue)"
    if shadowKey != nextShadowKey {
      shadowKey = nextShadowKey
      let shadowCam = environment.updateShadowCamera(
        focusX: x,
        focusZ: z,
        span: span,
        viewportWidth: w,
        viewportHeight: h,
        mode: lighting
      )
      shadowViewProjectionMatrix = shadowCam.viewProjectionMatrix
      shadowNeedsUpdate = true
    }

    sceneryDirty = true
    dirty = false
    needsFrame = true
  }

  // MARK: MTKViewDelegate

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    let bounds = view.bounds.size
    guard bounds.width > 0, bounds.height > 0 else { return }
    let scale = view.contentScaleFactor
    if abs(Float(bounds.width) - w) > 0.5
      || abs(Float(bounds.height) - h) > 0.5
      || abs(Float(scale) - lastScale) > 0.01
    {
      resize(size: bounds, scale: scale)
    }
  }

  func draw(in view: MTKView) {
    let now = CACurrentMediaTime()
    let dt: Double
    if let prev = lastFrameWallTime {
      dt = min(max(now - prev, 0), 0.25)
    } else {
      dt = 0
    }
    lastFrameWallTime = now

    if w <= 0 || h <= 0 {
      let bounds = view.bounds.size
      if bounds.width > 0 && bounds.height > 0 {
        resize(size: bounds, scale: view.contentScaleFactor)
      } else {
        return
      }
    }

    stepTurn(Float(dt))
    onFrameTick?(dt)

    if !paused && !reduced {
      animationTime += dt
    }
    if stroke != nil {
      _ = updateBuilderCursor(now: now)
    }

    renderFrame(in: view, time: Float(animationTime))
  }

  // MARK: Frame Rendering

  private func renderFrame(in view: MTKView, time t: Float) {
    // The clock has already advanced. Don't block touch delivery waiting for a busy GPU.
    guard inFlightSemaphore.wait(timeout: .now()) == .success else { return }
    var signaled = false
    defer {
      if !signaled {
        inFlightSemaphore.signal()
      }
    }

    updateCamera()
    sync()

    if lastRenderedT == t && !needsFrame {
      return
    }
    needsFrame = false
    lastRenderedT = t

    prepareDynamicState(time: t)
    if cutaway {
      return
    }

    guard
      let drawable = view.currentDrawable,
      let commandBuffer = commandQueue.makeCommandBuffer()
    else {
      needsFrame = true
      return
    }
    commandBuffer.label = "cityscape.frame"

    encodeScenePasses(commandBuffer: commandBuffer, time: t, includeOverlays: true)

    let targetTex = drawable.texture
    let useSRGBPipeline = targetTex.pixelFormat == CityscapePixelFormats.drawableColor
    encodePostPass(
      commandBuffer: commandBuffer,
      destination: targetTex,
      pipeline: useSRGBPipeline ? postPipelineSRGB : postPipelineBGRA,
      encodeSRGB: !useSRGBPipeline
    )

    let sem = inFlightSemaphore
    signaled = true
    commandBuffer.addCompletedHandler { _ in
      sem.signal()
    }
    commandBuffer.present(drawable)
    commandBuffer.commit()
  }

  /// Renders a clean, HUD-free and overlay-free snapshot of the current view for postcards.
  func captureSnapshot(completion: @escaping (UIImage?) -> Void) {
    guard w > 0, h > 0, pixelWidth > 0, pixelHeight > 0 else {
      DispatchQueue.main.async { completion(nil) }
      return
    }

    inFlightSemaphore.wait()
    var signaled = false
    defer {
      if !signaled {
        inFlightSemaphore.signal()
      }
    }

    updateCamera()
    sync()
    let t = Float(animationTime)
    prepareDynamicState(time: t, forceUpload: true)

    let snapW = pixelWidth
    let snapH = pixelHeight
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: snapW,
      height: snapH,
      mipmapped: false
    )
    desc.usage = .renderTarget
    desc.storageMode = .shared

    guard
      let snapTex = device.makeTexture(descriptor: desc),
      let commandBuffer = commandQueue.makeCommandBuffer()
    else {
      DispatchQueue.main.async { completion(nil) }
      return
    }
    snapTex.label = "cityscape.snapshot"
    commandBuffer.label = "cityscape.snapshotFrame"

    encodeScenePasses(commandBuffer: commandBuffer, time: t, includeOverlays: false)
    encodePostPass(
      commandBuffer: commandBuffer,
      destination: snapTex,
      pipeline: postPipelineBGRA,
      encodeSRGB: true
    )

    // Ensure the next live frame restores overlays into fxColorTexture.
    needsFrame = true

    let sem = inFlightSemaphore
    signaled = true
    commandBuffer.addCompletedHandler { _ in
      let image = CityRenderer.makeUIImage(fromBGRA: snapTex, width: snapW, height: snapH)
      sem.signal()
      DispatchQueue.main.async {
        completion(image)
      }
    }
    commandBuffer.commit()
  }

  private func prepareDynamicState(time t: Float, forceUpload: Bool = false) {
    surfaces.detailStrength = (surfacesReady && detail != .low) ? 1.0 : 0.0
    motion.update(
      t: t,
      mode: mode.rawValue,
      transit: cutaway || layer == "transit",
      night: max(sky.night, sky.dusk * 0.36),
      trainsOnly: cutaway && !forceUpload
    )
    guard !cutaway || forceUpload else { return }

    movingBatches.upload([motion.recipe])

    copyInstances(motion.hullInstances, into: hullInstanceBuffer, maxCount: MotionSystem.maxHulls)
    copyInstances(motion.sailInstances, into: sailInstanceBuffer, maxCount: MotionSystem.maxSails)
    copyInstances(
      motion.orcas.sphereInstances,
      into: orcaSphereInstanceBuffer,
      maxCount: OrcaPods.maxSpheres
    )
    copyInstances(
      motion.orcas.rippleInstances,
      into: orcaRippleInstanceBuffer,
      maxCount: OrcaPods.maxRipples
    )
    copyInstances(
      motion.orcas.spoutInstances,
      into: orcaSpoutInstanceBuffer,
      maxCount: OrcaPods.maxSpouts
    )
    copyInstances(
      motion.ships.bowInstances,
      into: shipBowInstanceBuffer,
      maxCount: ContainerShips.maxShips
    )
    copyInstances(
      motion.ships.wakeInstances,
      into: shipWakeInstanceBuffer,
      maxCount: ContainerShips.maxShips
    )
  }

  private func makeFrameUniforms(
    view: Mat4,
    projection: Mat4,
    cameraPos: Vec3,
    time: Float,
    resolution: Vec2
  ) -> FrameUniforms {
    var u = FrameUniforms()
    u.viewMatrix = view
    u.projectionMatrix = projection
    u.viewProjectionMatrix = projection * view
    u.shadowViewProjectionMatrix = shadowViewProjectionMatrix
    u.cameraPositionAndOrtho = SIMD4<Float>(
      cameraPos.x,
      cameraPos.y,
      cameraPos.z,
      mode == .threeD ? 0 : 1
    )
    u.fillColorAndSurfaceStrength.w = surfaces.detailStrength
    u.fogColorAndNear.w = fogNear
    u.fogFarAndTimeAndSky.x = fogFar
    u.fogFarAndTimeAndSky.y = time
    u.shadowParams = SIMD4<Float>(-0.00018, 0.017, 1.0 / Float(kShadowMapSize), 1.0)
    u.resolutionAndReflection.w = Float(kGridN)
    sky.apply(to: &u, sunDirection: environment.sunlight)
    u.resolutionAndReflection.x = resolution.x
    u.resolutionAndReflection.y = resolution.y
    return u
  }

  private func encodeScenePasses(
    commandBuffer: MTLCommandBuffer,
    time t: Float,
    includeOverlays: Bool
  ) {
    let mainRes = Vec2(Float(pixelWidth), Float(pixelHeight))
    var frameUniforms = makeFrameUniforms(
      view: viewMatrix,
      projection: projectionMatrix,
      cameraPos: cameraPosition,
      time: t,
      resolution: mainRes
    )

    // 1. Directional sun shadow-map pass (only when static scenery or shadow frustum changed).
    if shadowNeedsUpdate {
      encodeShadowPass(commandBuffer: commandBuffer, frameUniforms: &frameUniforms)
      shadowNeedsUpdate = false
    }

    // 2. Cached static scenery pass (+ contact AO/bloom) and optional planar river mirror pass.
    if sceneryDirty {
      encodeSceneryPass(commandBuffer: commandBuffer, frameUniforms: &frameUniforms)
      encodeRiverMirrorPass(commandBuffer: commandBuffer, time: t)
      frameUniforms.resolutionAndReflection.z = sky.reflection
      sceneryDirty = false
    }

    // 3. Dynamic pass: restore cached scenery color+depth, then draw water, moving entities, overlays.
    encodeDynamicPass(
      commandBuffer: commandBuffer,
      frameUniforms: &frameUniforms,
      includeOverlays: includeOverlays
    )
  }

  private func encodeShadowPass(
    commandBuffer: MTLCommandBuffer,
    frameUniforms: inout FrameUniforms
  ) {
    let desc = MTLRenderPassDescriptor()
    desc.depthAttachment.texture = shadowMapTexture
    desc.depthAttachment.loadAction = .clear
    desc.depthAttachment.storeAction = .store
    desc.depthAttachment.clearDepth = 1.0

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) else { return }
    encoder.label = "pass.shadow"
    encoder.setFrontFacing(.counterClockwise)
    encoder.setCullMode(.back)
    encoder.setRenderPipelineState(shadowInstancedPipeline)
    encoder.setDepthStencilState(depthWriteLessEqual)
    encoder.setVertexBytes(
      &frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
    )

    for entry in batches.entries where entry.shape.castsShadow && entry.instanceCount > 0 {
      encoder.setVertexBuffer(entry.shape.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(entry.instanceBuffer, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: entry.shape.indexCount,
        indexType: .uint32,
        indexBuffer: entry.shape.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: entry.instanceCount
      )
    }
    encoder.endEncoding()
  }

  private func encodeSceneryPass(
    commandBuffer: MTLCommandBuffer,
    frameUniforms: inout FrameUniforms
  ) {
    let useMSAA = scenery.sampleCount > 1
    let instPipeline = (useMSAA ? instancedPipelineMSAA : nil) ?? instancedPipeline1x
    let instAlphaPipeline =
      (useMSAA ? instancedAlphaPipelineMSAA : nil) ?? instancedAlphaPipeline1x
    let terrPipeline = (useMSAA ? terrainPipelineMSAA : nil) ?? terrainPipeline1x
    let skyPipe = (useMSAA ? skyPipelineMSAA : nil) ?? skyPipeline1x
    let lampPipe = (useMSAA ? lampPipelineMSAA : nil) ?? lampPipeline1x

    let desc = scenery.makeRenderPassDescriptor(clearColor: sky.preset.clearColor)
    if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) {
      encoder.label = "pass.scenery"
      encoder.setFrontFacing(.counterClockwise)
      encoder.setVertexBytes(
        &frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
      )
      encoder.setFragmentBytes(
        &frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
      )

      // Sky dome (perspective gradient + sun/moon halo; flat haze in ortho).
      if mode == .threeD {
        encoder.setRenderPipelineState(skyPipe)
        encoder.setDepthStencilState(depthNone)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(skyMesh.vertexBuffer, offset: 0, index: 0)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: skyMesh.indexCount,
          indexType: .uint32,
          indexBuffer: skyMesh.indexBuffer,
          indexBufferOffset: 0
        )
      }

      // Terrain.
      if let terrainMesh = environment.terrainMesh {
        encoder.setRenderPipelineState(terrPipeline)
        encoder.setDepthStencilState(depthWriteLessEqual)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(terrainMesh.vertexBuffer, offset: 0, index: 0)
        encoder.setFragmentTexture(surfaces.texture(for: .meadow), index: 0)
        encoder.setFragmentTexture(surfaces.texture(for: .granite), index: 1)
        encoder.setFragmentTexture(surfaces.texture(for: .sand), index: 2)
        encoder.setFragmentTexture(environment.shoreMaskTexture, index: 3)
        encoder.setFragmentTexture(shadowMapTexture, index: 4)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: terrainMesh.indexCount,
          indexType: .uint32,
          indexBuffer: terrainMesh.indexBuffer,
          indexBufferOffset: 0
        )
      }

      // Static instanced city batches.
      encodeBatches(
        batches,
        encoder: encoder,
        pipeline: instPipeline,
        alphaPipeline: instAlphaPipeline
      )

      // Additive streetlight pools and bulb glows (cached and fed into the bloom pyramid).
      lamps.encode(
        encoder: encoder,
        pipeline: lampPipe,
        depthStencilState: depthReadLessEqual,
        night: sky.night,
        dusk: sky.dusk
      )

      encoder.endEncoding()
    }

    scenery.encodeContactAO(
      commandBuffer: commandBuffer,
      pipeline: contactAOPipeline,
      inverseProjection: inverseProjectionMatrix,
      span: span,
      night: sky.night,
      dusk: sky.dusk
    )
  }

  private func encodeRiverMirrorPass(commandBuffer: MTLCommandBuffer, time t: Float) {
    guard environment.hasWater else {
      sky.reflection = 0
      return
    }
    guard
      let desc = riverMirror.beginPass(
        sky: sky,
        isLowDetail: detail == .low,
        isHighDetail: detail == .high,
        is2D: mode == .twoD,
        span: span,
        pitch: pitch
      )
    else {
      return
    }

    let forward = cameraTarget - cameraPosition
    let mirrored = RiverMirror.mirroredCamera(
      cameraPosition: cameraPosition,
      cameraForward: forward
    )
    var mirrorUniforms = makeFrameUniforms(
      view: mirrored.viewMatrix,
      projection: projectionMatrix,
      cameraPos: mirrored.position,
      time: t,
      resolution: Vec2(Float(riverMirror.width), Float(riverMirror.height))
    )

    if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) {
      encoder.label = "pass.riverMirror"
      encoder.setFrontFacing(.counterClockwise)
      encoder.setVertexBytes(
        &mirrorUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
      )
      encoder.setFragmentBytes(
        &mirrorUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
      )

      encodeBatches(batches, encoder: encoder, pipeline: instancedPipeline1x)

      lamps.encode(
        encoder: encoder,
        pipeline: lampPipeline1x,
        depthStencilState: depthReadLessEqual,
        night: sky.night,
        dusk: sky.dusk
      )

      encoder.endEncoding()
    }

    riverMirror.generateMipmaps(commandBuffer: commandBuffer)
  }

  private func encodeDynamicPass(
    commandBuffer: MTLCommandBuffer,
    frameUniforms: inout FrameUniforms,
    includeOverlays: Bool
  ) {
    let desc = MTLRenderPassDescriptor()
    desc.colorAttachments[0].texture = fxColorTexture
    desc.colorAttachments[0].loadAction = .dontCare
    desc.colorAttachments[0].storeAction = .store

    desc.depthAttachment.texture = fxDepthTexture
    desc.depthAttachment.loadAction = .dontCare
    desc.depthAttachment.storeAction = .dontCare

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) else { return }
    encoder.label = "pass.dynamic"
    encoder.setFrontFacing(.counterClockwise)

    // Restore cached static scenery color and depth.
    scenery.encodeCopy(
      encoder: encoder,
      pipeline: sceneryCopyPipeline,
      depthStencilState: depthWriteAlways
    )

    encoder.setVertexBytes(
      &frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
    )
    encoder.setFragmentBytes(
      &frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 2
    )

    // Animated water surface.
    if let waterMesh = environment.waterMesh {
      encoder.setRenderPipelineState(waterPipeline)
      encoder.setDepthStencilState(depthWriteLessEqual)
      encoder.setCullMode(.back)
      encoder.setVertexBuffer(waterMesh.vertexBuffer, offset: 0, index: 0)
      encoder.setFragmentTexture(environment.shoreMaskTexture, index: 0)
      encoder.setFragmentTexture(riverMirror.colorTexture, index: 1)
      encoder.setFragmentTexture(shadowMapTexture, index: 2)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: waterMesh.indexCount,
        indexType: .uint32,
        indexBuffer: waterMesh.indexBuffer,
        indexBufferOffset: 0
      )
    }

    // Dynamic moving entities (cars, buses, trains, rotors, birds, wheel, balloon gondola, orcas, ships).
    encodeBatches(
      movingBatches,
      encoder: encoder,
      pipeline: instancedPipeline1x,
      alphaPipeline: instancedAlphaPipeline1x
    )
    encodeMotionCustomMeshes(encoder: encoder)

    // Overlays (grid, zoning/civic layer, cursor, builder stroke, district proposal).
    if includeOverlays {
      encodeOverlays(encoder: encoder)
    }

    encoder.endEncoding()
  }

  private func encodeBatches(
    _ source: Batches,
    encoder: MTLRenderCommandEncoder,
    pipeline: MTLRenderPipelineState,
    alphaPipeline: MTLRenderPipelineState? = nil
  ) {
    guard !source.entries.isEmpty else { return }
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depthWriteLessEqual)
    encoder.setCullMode(.back)
    encoder.setFragmentTexture(environment.skylineTexture, index: 2)
    encoder.setFragmentTexture(shadowMapTexture, index: 3)

    let matStride = MemoryLayout<MaterialUniforms>.stride
    var hasTunnelGhost = false
    for entry in source.entries where entry.instanceCount > 0 {
      if entry.shape.material == .tunnelGhost {
        hasTunnelGhost = true
        continue
      }
      let spec = materialSpecsByShape[entry.shape.name] ?? .solid
      var mat = spec.uniforms
      surfaces.bind(spec: spec, to: encoder)
      encoder.setVertexBytes(&mat, length: matStride, index: 3)
      encoder.setFragmentBytes(&mat, length: matStride, index: 3)
      encoder.setVertexBuffer(entry.shape.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(entry.instanceBuffer, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: entry.shape.indexCount,
        indexType: .uint32,
        indexBuffer: entry.shape.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: entry.instanceCount
      )
    }

    // Draw transparent tunnel ghosts (renderOrder 3) after opaque geometry without depth test/write.
    if hasTunnelGhost, let alphaPipe = alphaPipeline {
      encoder.setRenderPipelineState(alphaPipe)
      encoder.setDepthStencilState(depthNone)
      encoder.setCullMode(.back)
      for entry in source.entries
      where entry.instanceCount > 0 && entry.shape.material == .tunnelGhost {
        let spec = materialSpecsByShape[entry.shape.name] ?? .light
        var mat = spec.uniforms
        surfaces.bind(spec: spec, to: encoder)
        encoder.setVertexBytes(&mat, length: matStride, index: 3)
        encoder.setFragmentBytes(&mat, length: matStride, index: 3)
        encoder.setVertexBuffer(entry.shape.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(entry.instanceBuffer, offset: 0, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: entry.shape.indexCount,
          indexType: .uint32,
          indexBuffer: entry.shape.indexBuffer,
          indexBufferOffset: 0,
          instanceCount: entry.instanceCount
        )
      }
    }
  }

  private func encodeMotionCustomMeshes(encoder: MTLRenderCommandEncoder) {
    let hasHulls = !motion.hullInstances.isEmpty && hullMesh != nil && hullInstanceBuffer != nil
    let hasSails = !motion.sailInstances.isEmpty && sailMesh != nil && sailInstanceBuffer != nil
    let hasBalloon = motion.balloon.visible && !motion.balloonEnvelopeInstances.isEmpty
    let hasSkyLife = motion.skyLife.hasVisibleInstances && !skyLifeParts.isEmpty
    let hasOrcaSpheres =
      !motion.orcas.sphereInstances.isEmpty && orcaSphereMesh != nil
      && orcaSphereInstanceBuffer != nil
    let hasOrcaRipples =
      !motion.orcas.rippleInstances.isEmpty && orcaRippleMesh != nil
      && orcaRippleInstanceBuffer != nil
    let hasOrcaSpouts =
      !motion.orcas.spoutInstances.isEmpty && orcaSpoutMesh != nil
      && orcaSpoutInstanceBuffer != nil
    let hasShipBows =
      !motion.ships.bowInstances.isEmpty && shipBowMesh != nil && shipBowInstanceBuffer != nil
    let hasShipWakes =
      !motion.ships.wakeInstances.isEmpty && shipWakeMesh != nil && shipWakeInstanceBuffer != nil

    let hasOpaque = hasHulls || hasSails || hasBalloon || hasSkyLife || hasOrcaSpheres || hasShipBows
    let hasAlpha = hasOrcaRipples || hasOrcaSpouts || hasShipWakes
    guard hasOpaque || hasAlpha else { return }

    surfaces.bind(spec: .solid, to: encoder)
    encoder.setFragmentTexture(environment.skylineTexture, index: 2)
    encoder.setFragmentTexture(shadowMapTexture, index: 3)

    let matStride = MemoryLayout<MaterialUniforms>.stride
    let instStride = MemoryLayout<InstanceData>.stride
    var solidMat = MaterialUniforms.solid()
    var lightMat = MaterialUniforms.light()

    if hasOpaque {
      encoder.setRenderPipelineState(instancedPipeline1x)
      encoder.setDepthStencilState(depthWriteLessEqual)
    }

    if hasHulls, let mesh = hullMesh, let buf = hullInstanceBuffer {
      let count = min(motion.hullInstances.count, MotionSystem.maxHulls)
      encoder.setCullMode(.back)
      encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
      encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
      encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(buf, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: mesh.indexCount,
        indexType: .uint32,
        indexBuffer: mesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: count
      )
    }

    if hasSails, let mesh = sailMesh, let buf = sailInstanceBuffer {
      let count = min(motion.sailInstances.count, MotionSystem.maxSails)
      encoder.setCullMode(.none)
      encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
      encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
      encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(buf, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: mesh.indexCount,
        indexType: .uint32,
        indexBuffer: mesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: count
      )
    }

    if hasOrcaSpheres, let mesh = orcaSphereMesh, let buf = orcaSphereInstanceBuffer {
      let count = min(motion.orcas.sphereInstances.count, OrcaPods.maxSpheres)
      encoder.setCullMode(.back)
      encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
      encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
      encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(buf, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: mesh.indexCount,
        indexType: .uint32,
        indexBuffer: mesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: count
      )
    }

    if hasShipBows, let mesh = shipBowMesh, let buf = shipBowInstanceBuffer {
      let count = min(motion.ships.bowInstances.count, ContainerShips.maxShips)
      encoder.setCullMode(.back)
      encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
      encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
      encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(buf, offset: 0, index: 1)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: mesh.indexCount,
        indexType: .uint32,
        indexBuffer: mesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: count
      )
    }

    if hasBalloon {
      let glowTint = Vec3(1, 1, 1) + motion.balloon.emissive * 1.4
      var envMat = MaterialUniforms.solid(tint: glowTint)
      for part in balloonEnvelopeParts {
        guard part.instanceIndex < motion.balloonEnvelopeInstances.count else { continue }
        var inst = motion.balloonEnvelopeInstances[part.instanceIndex]
        encoder.setCullMode(part.doubleSided ? .none : .back)
        encoder.setVertexBytes(&envMat, length: matStride, index: 3)
        encoder.setFragmentBytes(&envMat, length: matStride, index: 3)
        encoder.setVertexBuffer(part.mesh.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&inst, length: instStride, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: part.mesh.indexCount,
          indexType: .uint32,
          indexBuffer: part.mesh.indexBuffer,
          indexBufferOffset: 0
        )
      }

      if let skirt = balloonSkirtMesh, var inst = motion.balloonSkirtInstance {
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
        encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
        encoder.setVertexBuffer(skirt.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&inst, length: instStride, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: skirt.indexCount,
          indexType: .uint32,
          indexBuffer: skirt.indexBuffer,
          indexBufferOffset: 0
        )
      }

      if let flame = balloonFlameMesh, var inst = motion.balloonFlameInstance {
        encoder.setCullMode(.back)
        encoder.setVertexBytes(&lightMat, length: matStride, index: 3)
        encoder.setFragmentBytes(&lightMat, length: matStride, index: 3)
        encoder.setVertexBuffer(flame.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&inst, length: instStride, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: flame.indexCount,
          indexType: .uint32,
          indexBuffer: flame.indexBuffer,
          indexBufferOffset: 0
        )
      }
    }

    if hasSkyLife {
      let allInstances = motion.skyLife.instances
      for part in skyLifeParts {
        guard part.instanceIndex < allInstances.count else { continue }
        let list = allInstances[part.instanceIndex]
        let count = min(list.count, part.maxInstances)
        let byteCount = count * instStride
        guard count > 0, byteCount <= 4096 else { continue }
        encoder.setCullMode(part.doubleSided ? .none : .back)
        if part.unlit {
          encoder.setVertexBytes(&lightMat, length: matStride, index: 3)
          encoder.setFragmentBytes(&lightMat, length: matStride, index: 3)
        } else {
          encoder.setVertexBytes(&solidMat, length: matStride, index: 3)
          encoder.setFragmentBytes(&solidMat, length: matStride, index: 3)
        }
        encoder.setVertexBuffer(part.mesh.vertexBuffer, offset: 0, index: 0)
        list.withUnsafeBytes { raw in
          if let src = raw.baseAddress {
            encoder.setVertexBytes(src, length: byteCount, index: 1)
          }
        }
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: part.mesh.indexCount,
          indexType: .uint32,
          indexBuffer: part.mesh.indexBuffer,
          indexBufferOffset: 0,
          instanceCount: count
        )
      }
    }

    if hasAlpha {
      encoder.setRenderPipelineState(instancedAlphaPipeline1x)
      encoder.setDepthStencilState(depthReadLessEqual)
      encoder.setVertexBytes(&lightMat, length: matStride, index: 3)
      encoder.setFragmentBytes(&lightMat, length: matStride, index: 3)

      if hasOrcaRipples, let mesh = orcaRippleMesh, let buf = orcaRippleInstanceBuffer {
        let count = min(motion.orcas.rippleInstances.count, OrcaPods.maxRipples)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(buf, offset: 0, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: mesh.indexCount,
          indexType: .uint32,
          indexBuffer: mesh.indexBuffer,
          indexBufferOffset: 0,
          instanceCount: count
        )
      }

      if hasOrcaSpouts, let mesh = orcaSpoutMesh, let buf = orcaSpoutInstanceBuffer {
        let count = min(motion.orcas.spoutInstances.count, OrcaPods.maxSpouts)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(buf, offset: 0, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: mesh.indexCount,
          indexType: .uint32,
          indexBuffer: mesh.indexBuffer,
          indexBufferOffset: 0,
          instanceCount: count
        )
      }

      if hasShipWakes, let mesh = shipWakeMesh, let buf = shipWakeInstanceBuffer {
        let count = min(motion.ships.wakeInstances.count, ContainerShips.maxShips)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(buf, offset: 0, index: 1)
        encoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: mesh.indexCount,
          indexType: .uint32,
          indexBuffer: mesh.indexBuffer,
          indexBufferOffset: 0,
          instanceCount: count
        )
      }
    }
  }

  private func encodeOverlays(encoder: MTLRenderCommandEncoder) {
    let overlayStride = MemoryLayout<OverlayUniforms>.stride

    if showGrid && gridLineVertexCount > 0 {
      var u = OverlayUniforms(color: srgbHexToLinear(kGridColorHex), opacity: kGridOpacity)
      encoder.setRenderPipelineState(gridPipeline)
      encoder.setDepthStencilState(depthReadLessEqual)
      encoder.setCullMode(.none)
      encoder.setVertexBuffer(gridLineBuffer, offset: 0, index: 0)
      encoder.setFragmentBytes(&u, length: overlayStride, index: 3)
      encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridLineVertexCount)
    }

    let drawZoning = zoningVisible && zoningInstances.count > 0
    let drawCursor = cursorInstances.count > 0
    let drawBuilder = builderInstances.count > 0
    let drawProposal = proposalInstances.count > 0
    guard drawZoning || drawCursor || drawBuilder || drawProposal else { return }

    encoder.setRenderPipelineState(overlayPipeline)
    encoder.setDepthStencilState(depthNone)
    encoder.setCullMode(.none)

    func drawOverlay(mesh: MeshBuffers, instances: GrowableInstanceBuffer, opacity: Float) {
      guard instances.count > 0 else { return }
      var u = OverlayUniforms(opacity: opacity)
      encoder.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
      encoder.setVertexBuffer(instances.buffer, offset: 0, index: 1)
      encoder.setFragmentBytes(&u, length: overlayStride, index: 3)
      encoder.drawIndexedPrimitives(
        type: .triangle,
        indexCount: mesh.indexCount,
        indexType: .uint32,
        indexBuffer: mesh.indexBuffer,
        indexBufferOffset: 0,
        instanceCount: instances.count
      )
    }

    // Match renderOrder in view.ts: zoning (4), cursor (5), builder (5), proposal (6).
    if drawZoning {
      drawOverlay(mesh: tileOverlayMesh, instances: zoningInstances, opacity: zoningOpacity)
    }
    if drawCursor {
      drawOverlay(mesh: cursorMesh, instances: cursorInstances, opacity: kCursorOpacity)
    }
    if drawBuilder {
      drawOverlay(mesh: tileOverlayMesh, instances: builderInstances, opacity: kBuilderOpacity)
    }
    if drawProposal {
      drawOverlay(mesh: tileOverlayMesh, instances: proposalInstances, opacity: kProposalOpacity)
    }
  }

  private func encodePostPass(
    commandBuffer: MTLCommandBuffer,
    destination: MTLTexture,
    pipeline: MTLRenderPipelineState,
    encodeSRGB: Bool
  ) {
    let desc = MTLRenderPassDescriptor()
    desc.colorAttachments[0].texture = destination
    desc.colorAttachments[0].loadAction = .dontCare
    desc.colorAttachments[0].storeAction = .store

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) else { return }
    encoder.label = "pass.post"
    encoder.setRenderPipelineState(pipeline)
    encoder.setCullMode(.none)

    let blur: Float = (doBlur && mode != .twoD && detail != .low) ? 1.0 : 0.0
    var uniforms = PostUniforms(
      pixel: Vec2(1.0 / Float(max(pixelWidth, 1)), 1.0 / Float(max(pixelHeight, 1))),
      blur: blur,
      vignette: 1.0,
      encodeSRGB: encodeSRGB,
      toneMap: 0.0,
      exposure: 1.0
    )
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PostUniforms>.stride, index: 0)
    encoder.setFragmentTexture(fxColorTexture, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
  }

  // MARK: Cleanup

  func dispose() {
    batches.dispose()
    movingBatches.dispose()
    cache.removeAll()
  }

  // MARK: Pipeline and Texture Builders

  private enum BlendMode {
    case opaque
    case alpha
    case additive
  }

  private enum PipelineError: Error {
    case missingFunction(String)
  }

  private static func makeShadowPipeline(
    device: MTLDevice,
    library: MTLLibrary,
    vertexFunction: String,
    vertexDescriptor: MTLVertexDescriptor,
    label: String
  ) throws -> MTLRenderPipelineState {
    guard let vf = library.makeFunction(name: vertexFunction) else {
      throw PipelineError.missingFunction(vertexFunction)
    }
    let desc = MTLRenderPipelineDescriptor()
    desc.label = label
    desc.vertexFunction = vf
    desc.fragmentFunction = nil
    desc.vertexDescriptor = vertexDescriptor
    desc.depthAttachmentPixelFormat = CityscapePixelFormats.shadowDepth
    desc.rasterSampleCount = 1
    return try device.makeRenderPipelineState(descriptor: desc)
  }

  private static func makeColorPipeline(
    device: MTLDevice,
    library: MTLLibrary,
    vertexFunction: String,
    fragmentFunction: String,
    vertexDescriptor: MTLVertexDescriptor?,
    colorFormat: MTLPixelFormat,
    depthFormat: MTLPixelFormat,
    sampleCount: Int,
    blendMode: BlendMode,
    label: String
  ) throws -> MTLRenderPipelineState {
    guard let vf = library.makeFunction(name: vertexFunction) else {
      throw PipelineError.missingFunction(vertexFunction)
    }
    guard let ff = library.makeFunction(name: fragmentFunction) else {
      throw PipelineError.missingFunction(fragmentFunction)
    }
    let desc = MTLRenderPipelineDescriptor()
    desc.label = label
    desc.vertexFunction = vf
    desc.fragmentFunction = ff
    desc.vertexDescriptor = vertexDescriptor
    desc.rasterSampleCount = sampleCount
    desc.depthAttachmentPixelFormat = depthFormat

    let att = desc.colorAttachments[0]!
    att.pixelFormat = colorFormat
    switch blendMode {
    case .opaque:
      att.isBlendingEnabled = false
    case .alpha:
      att.isBlendingEnabled = true
      att.rgbBlendOperation = .add
      att.alphaBlendOperation = .add
      att.sourceRGBBlendFactor = .sourceAlpha
      att.destinationRGBBlendFactor = .oneMinusSourceAlpha
      att.sourceAlphaBlendFactor = .one
      att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    case .additive:
      att.isBlendingEnabled = true
      att.rgbBlendOperation = .add
      att.alphaBlendOperation = .add
      att.sourceRGBBlendFactor = .one
      att.destinationRGBBlendFactor = .one
      // Preserve destination alpha so additive lamp glows do not inflate RiverMirror coverage.
      att.sourceAlphaBlendFactor = .zero
      att.destinationAlphaBlendFactor = .one
    }

    return try device.makeRenderPipelineState(descriptor: desc)
  }

  private static func makeDepthState(
    device: MTLDevice,
    compare: MTLCompareFunction,
    write: Bool,
    label: String
  ) -> MTLDepthStencilState? {
    let desc = MTLDepthStencilDescriptor()
    desc.label = label
    desc.depthCompareFunction = compare
    desc.isDepthWriteEnabled = write
    return device.makeDepthStencilState(descriptor: desc)
  }

  private static func makeOffscreenColorTexture(
    device: MTLDevice,
    width: Int,
    height: Int,
    label: String
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.offscreenColor,
      width: max(1, width),
      height: max(1, height),
      mipmapped: false
    )
    desc.usage = [.renderTarget, .shaderRead]
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = label
    return tex
  }

  private static func makeDepthTexture(
    device: MTLDevice,
    width: Int,
    height: Int,
    format: MTLPixelFormat,
    shaderRead: Bool,
    label: String
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format,
      width: max(1, width),
      height: max(1, height),
      mipmapped: false
    )
    desc.usage = shaderRead ? [.renderTarget, .shaderRead] : .renderTarget
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = label
    return tex
  }

  private static func makeUIImage(fromBGRA texture: MTLTexture, width: Int, height: Int) -> UIImage?
  {
    let bytesPerRow = width * 4
    let byteCount = bytesPerRow * height
    var data = Data(count: byteCount)
    data.withUnsafeMutableBytes { raw in
      guard let base = raw.baseAddress else { return }
      texture.getBytes(
        base,
        bytesPerRow: bytesPerRow,
        from: MTLRegionMake2D(0, 0, width, height),
        mipmapLevel: 0
      )
    }
    guard
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let provider = CGDataProvider(data: data as CFData)
    else {
      return nil
    }
    let bitmapInfo = CGBitmapInfo(
      rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
    )
    guard
      let cgImage = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: bitmapInfo,
        provider: provider,
        decode: nil,
        shouldInterpolate: true,
        intent: .defaultIntent
      )
    else {
      return nil
    }
    return UIImage(cgImage: cgImage)
  }
}
