import Foundation
import Metal
import MetalKit
import UIKit
import simd

// MARK: Canonical Pixel Formats

/// Shared pixel-format contract between `CityscapeShaders.metal` and Metal passes.
/// All scene shading runs in linear-sRGB; offscreen targets use `rgba16Float` and
/// the final `MTKView` drawable uses `bgra8Unorm_srgb` for hardware sRGB encoding.
enum CityscapePixelFormats {
  static let offscreenColor: MTLPixelFormat = .rgba16Float
  static let drawableColor: MTLPixelFormat = .bgra8Unorm_srgb
  static let depth: MTLPixelFormat = .depth32Float
  static let shadowDepth: MTLPixelFormat = .depth32Float
}

// MARK: Material and Surface Enums

/// Matches `kMat*` constants in `CityscapeShaders.metal`.
enum MaterialKind: UInt32 {
  case solid = 0
  case surface = 1
  case house = 2
  case glass = 3
  case light = 4
  case lamp = 5
  case texturedSolid = 6
}

/// Matches `kProj*` constants in `CityscapeShaders.metal` and `projection` in `surfaces.ts`.
enum SurfaceProjection: UInt32 {
  case none = 0
  case sand = 1
  case shingles = 2
  case metal = 3
  case leaves = 4
  case cedar = 5
  case pavers = 6
  case asphalt = 7
  case meadow = 8
  case granite = 9
}

/// The 12 bundled WebP detail textures in `GameAssets/materials/`.
/// Each map modulates an existing palette color normalized by its swatch mean
/// so average color stays steady across mipmap levels.
enum SurfaceName: String, CaseIterable {
  case brick
  case shingles
  case glass
  case concrete
  case meadow
  case leaves
  case granite
  case cedar
  case asphalt
  case pavers
  case sand
  case metal

  /// Raw (non-sRGB) mean RGB matching `means` in `surfaces.ts`.
  var mean: Vec3 {
    switch self {
    case .brick: return Vec3(0.843, 0.743, 0.601)
    case .shingles: return Vec3(0.785, 0.542, 0.414)
    case .glass: return Vec3(0.432, 0.599, 0.614)
    case .concrete: return Vec3(0.912, 0.888, 0.817)
    case .meadow: return Vec3(0.464, 0.533, 0.205)
    case .leaves: return Vec3(0.278, 0.376, 0.147)
    case .granite: return Vec3(0.465, 0.466, 0.439)
    case .cedar: return Vec3(0.718, 0.532, 0.327)
    case .asphalt: return Vec3(0.368, 0.386, 0.403)
    case .pavers: return Vec3(0.656, 0.631, 0.581)
    case .sand: return Vec3(0.864, 0.757, 0.614)
    case .metal: return Vec3(0.605, 0.646, 0.674)
    }
  }

  /// Projection mode for single-map instanced `surface(name)` materials.
  var projection: SurfaceProjection {
    switch self {
    case .sand: return .sand
    case .shingles: return .shingles
    case .metal: return .metal
    case .leaves: return .leaves
    case .cedar: return .cedar
    case .pavers: return .pavers
    case .asphalt: return .asphalt
    case .meadow: return .meadow
    case .granite: return .granite
    case .brick, .glass, .concrete: return .none
    }
  }

  /// Modulation weight matching `strength` in `surfaces.ts` (and `materials.ts` for facades).
  var strength: Float {
    switch self {
    case .sand: return 1.65
    case .shingles: return 1.62
    case .metal: return 1.45
    case .leaves: return 0.92
    case .cedar: return 1.55
    case .pavers: return 1.78
    case .asphalt: return 0.72
    case .meadow: return 0.9
    case .granite: return 1.05
    case .brick: return 1.78
    case .concrete: return 1.92
    case .glass: return 1.26
    }
  }

  /// Screen-space derivative bump scale matching `bumpScale` in `surfaces.ts`.
  var bumpScale: Float {
    switch self {
    case .sand: return 0.012
    case .shingles: return 0.028
    case .metal: return 0.016
    case .leaves: return 0.022
    case .cedar: return 0.022
    case .pavers: return 0.026
    case .asphalt: return 0.007
    case .meadow: return 0.014
    case .granite: return 0.028
    case .brick, .glass, .concrete: return 0
    }
  }

  /// Blinn-Phong `(sRGB specular hex, shininess)` matching `specProfile` in `surfaces.ts`.
  var specProfile: (specular: UInt32, shininess: Float) {
    switch self {
    case .sand: return (0x141410, 8)
    case .shingles: return (0x1a1816, 12)
    case .metal: return (0x4c5866, 46)
    case .leaves: return (0x152014, 10)
    case .cedar: return (0x221b14, 14)
    case .pavers: return (0x222528, 16)
    case .asphalt: return (0x1f252e, 14)
    case .meadow: return (0x10180e, 6)
    case .granite: return (0x282c30, 20)
    case .brick, .glass, .concrete: return (0x000000, 0)
    }
  }
}

// MARK: Shared GPU Uniform Structs (16-byte aligned, matching CityscapeShaders.metal)

/// Per-frame GPU uniforms (432 bytes, strictly `simd_float4x4` and `SIMD4<Float>`).
struct FrameUniforms {
  var viewMatrix: simd_float4x4 = matrix_identity_float4x4
  var projectionMatrix: simd_float4x4 = matrix_identity_float4x4
  var viewProjectionMatrix: simd_float4x4 = matrix_identity_float4x4
  var shadowViewProjectionMatrix: simd_float4x4 = matrix_identity_float4x4
  /// `xyz` = camera world position, `w` = `1` if orthographic else `0`.
  var cameraPositionAndOrtho: SIMD4<Float> = SIMD4<Float>(0, 10, 10, 0)
  /// `xyz` = normalized direction toward sun, `w` = sun intensity.
  var sunDirectionAndPower: SIMD4<Float> = SIMD4<Float>(0, 1, 0, 2.74)
  /// `xyz` = linear sun color, `w` = shadow intensity.
  var sunColorAndShadowIntensity: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 0.88)
  /// `xyz` = linear hemisphere sky color, `w` = ambient intensity.
  var skyColorAndAmbient: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1.72)
  /// `xyz` = linear hemisphere ground color, `w` = fill light intensity.
  var groundColorAndFill: SIMD4<Float> = SIMD4<Float>(0.8, 0.8, 0.9, 0.47)
  /// `xyz` = normalized direction toward fill light, `w` = unused.
  var fillDirectionAndPad: SIMD4<Float> = {
    let d = vec3Normalize(Vec3(6, 4, -7))
    return SIMD4<Float>(d.x, d.y, d.z, 0)
  }()
  /// `xyz` = linear fill light color (`0xe5f5ff`), `w` = `detailStrength` (`0..1`).
  var fillColorAndSurfaceStrength: SIMD4<Float> = {
    let c = srgbHexToLinear(0xe5f5ff)
    return SIMD4<Float>(c.x, c.y, c.z, 0)
  }()
  /// `xyz` = linear fog/haze color, `w` = `fogNear`.
  var fogColorAndNear: SIMD4<Float> = SIMD4<Float>(0.7, 0.85, 0.95, 32)
  /// `x` = `fogFar`, `y` = `time` (seconds), `z` = `night` (`0..1`), `w` = `dusk` (`0..1`).
  var fogFarAndTimeAndSky: SIMD4<Float> = SIMD4<Float>(65, 0, 0, 0)
  /// `x` = `shadowBias`, `y` = `shadowNormalBias`, `z` = `1 / shadowMapSize`, `w` = `enabled` (`0/1`).
  var shadowParams: SIMD4<Float> = SIMD4<Float>(-0.00018, 0.017, 1.0 / 2048.0, 1)
  /// `xy` = render target resolution in pixels, `z` = `reflection` (`0/1`), `w` = `gridSize`.
  var resolutionAndReflection: SIMD4<Float> = SIMD4<Float>(1, 1, 0, Float(kGridN))

  init() {}
}

/// Per-material GPU uniforms (96 bytes, strictly `SIMD4<UInt32>` and `SIMD4<Float>`).
struct MaterialUniforms {
  /// `x` = `MaterialKind`, `y` = `SurfaceProjection`, `z` = `receiveShadow` (`0/1`), `w` = 0.
  var kindAndFlags: SIMD4<UInt32>
  /// `xyz` = primary surface swatch mean, `w` = primary detail weight.
  var meanAndWeight: SIMD4<Float>
  /// `xyz` = secondary surface swatch mean, `w` = secondary detail weight.
  var secondaryMeanAndWeight: SIMD4<Float>
  /// `xyz` = linear tint multiplier, `w` = opacity.
  var tintAndOpacity: SIMD4<Float>
  /// `xyz` = linear specular RGB, `w` = Blinn-Phong shininess (`0` = Lambert).
  var specularAndShininess: SIMD4<Float>
  /// `x` = derivative bump scale, `yzw` = 0.
  var bumpAndPad: SIMD4<Float>

  init(
    kind: MaterialKind,
    projection: SurfaceProjection = .none,
    receiveShadow: Bool = true,
    mean: Vec3 = Vec3(1, 1, 1),
    weight: Float = 0,
    secondaryMean: Vec3 = Vec3(1, 1, 1),
    secondaryWeight: Float = 0,
    tint: Vec3 = Vec3(1, 1, 1),
    opacity: Float = 1,
    specular: Vec3 = Vec3(0, 0, 0),
    shininess: Float = 0,
    bumpScale: Float = 0
  ) {
    self.kindAndFlags = SIMD4<UInt32>(kind.rawValue, projection.rawValue, receiveShadow ? 1 : 0, 0)
    self.meanAndWeight = SIMD4<Float>(mean.x, mean.y, mean.z, weight)
    self.secondaryMeanAndWeight = SIMD4<Float>(
      secondaryMean.x,
      secondaryMean.y,
      secondaryMean.z,
      secondaryWeight
    )
    self.tintAndOpacity = SIMD4<Float>(tint.x, tint.y, tint.z, opacity)
    self.specularAndShininess = SIMD4<Float>(specular.x, specular.y, specular.z, shininess)
    self.bumpAndPad = SIMD4<Float>(bumpScale, 0, 0, 0)
  }

  static func solid(receiveShadow: Bool = true, tint: Vec3 = Vec3(1, 1, 1), opacity: Float = 1)
    -> MaterialUniforms
  {
    MaterialUniforms(kind: .solid, receiveShadow: receiveShadow, tint: tint, opacity: opacity)
  }

  /// Triplanar-textured, subtly bump-mapped Phong material matching `texturedSolid()` in `surfaces.ts`.
  static func texturedSolid(
    receiveShadow: Bool = true,
    tint: Vec3 = Vec3(1, 1, 1),
    opacity: Float = 1
  ) -> MaterialUniforms {
    MaterialUniforms(
      kind: .texturedSolid,
      receiveShadow: receiveShadow,
      mean: SurfaceName.concrete.mean,
      weight: 1.05,
      secondaryMean: SurfaceName.granite.mean,
      secondaryWeight: 0.55,
      tint: tint,
      opacity: opacity,
      specular: srgbHexToLinear(0x262d36),
      shininess: 22,
      bumpScale: 0.014
    )
  }

  static func surface(_ name: SurfaceName, receiveShadow: Bool = true) -> MaterialUniforms {
    let spec = name.specProfile
    return MaterialUniforms(
      kind: .surface,
      projection: name.projection,
      receiveShadow: receiveShadow,
      mean: name.mean,
      weight: name.strength,
      specular: srgbHexToLinear(spec.specular),
      shininess: spec.shininess,
      bumpScale: name.bumpScale
    )
  }

  static func house(receiveShadow: Bool = true) -> MaterialUniforms {
    MaterialUniforms(
      kind: .house,
      receiveShadow: receiveShadow,
      mean: SurfaceName.brick.mean,
      weight: SurfaceName.brick.strength,
      secondaryMean: SurfaceName.concrete.mean,
      secondaryWeight: SurfaceName.concrete.strength,
      specular: srgbHexToLinear(0x24282e),
      shininess: 16
    )
  }

  static func glass(receiveShadow: Bool = true) -> MaterialUniforms {
    MaterialUniforms(
      kind: .glass,
      receiveShadow: receiveShadow,
      mean: SurfaceName.glass.mean,
      weight: SurfaceName.glass.strength,
      secondaryMean: SurfaceName.concrete.mean,
      secondaryWeight: 1.35,
      specular: srgbHexToLinear(0x6b879e),
      shininess: 68
    )
  }

  static func light(tint: Vec3 = Vec3(1, 1, 1), opacity: Float = 1) -> MaterialUniforms {
    MaterialUniforms(kind: .light, receiveShadow: false, tint: tint, opacity: opacity)
  }

  static func lamp(tint: Vec3 = Vec3(1, 1, 1), opacity: Float = 1) -> MaterialUniforms {
    MaterialUniforms(kind: .lamp, receiveShadow: false, tint: tint, opacity: opacity)
  }
}

/// Uniforms for `overlay_fragment` and `grid_fragment` (16 bytes).
struct OverlayUniforms {
  var colorAndOpacity: SIMD4<Float>

  init(color: Vec3 = Vec3(1, 1, 1), opacity: Float = 1) {
    self.colorAndOpacity = SIMD4<Float>(color.x, color.y, color.z, opacity)
  }
}

/// Uniforms for `lamp_vertex` and `lamp_fragment` (16 bytes).
struct LampUniforms {
  /// `x` = `isFloor` (`0/1`), `y` = `night`, `z` = `dusk`, `w` = 0.
  var params: SIMD4<Float>

  init(isFloor: Bool, night: Float, dusk: Float) {
    self.params = SIMD4<Float>(isFloor ? 1 : 0, night, dusk, 0)
  }
}

/// Uniforms for `contact_ao_fragment` (96 bytes).
struct ContactAOUniforms {
  var inverseProjection: simd_float4x4 = matrix_identity_float4x4
  /// `xy` = resolution in pixels, `z` = kernel radius (3..24), `w` = 0.
  var resolutionAndRadius: SIMD4<Float> = SIMD4<Float>(1, 1, 8, 0)
  /// `x` = `night`, `y` = `dusk`, `z` = `aoEnabled` (`0/1`), `w` = `bloomEnabled` (`0/1`).
  var skyParams: SIMD4<Float> = SIMD4<Float>(0, 0, 1, 1)

  init(
    inverseProjection: simd_float4x4 = matrix_identity_float4x4,
    resolution: Vec2 = Vec2(1, 1),
    radius: Float = 8,
    night: Float = 0,
    dusk: Float = 0,
    aoEnabled: Bool = true,
    bloomEnabled: Bool = true
  ) {
    self.inverseProjection = inverseProjection
    self.resolutionAndRadius = SIMD4<Float>(resolution.x, resolution.y, radius, 0)
    self.skyParams = SIMD4<Float>(night, dusk, aoEnabled ? 1 : 0, bloomEnabled ? 1 : 0)
  }
}

/// Uniforms for `post_fragment` (32 bytes).
struct PostUniforms {
  /// `xy` = `(1/width, 1/height)`, `z` = `blur` (`0..1`), `w` = `vignette` (`0..1`).
  var pixelAndBlur: SIMD4<Float>
  /// `x` = `encodeSRGB` (`0` for `bgra8Unorm_srgb`, `1` for `bgra8Unorm`),
  /// `y` = `toneMap` (`0` = linear, `1` = ACES Filmic), `z` = `exposure`, `w` = 0.
  var outputParams: SIMD4<Float>

  init(
    pixel: Vec2 = Vec2(0, 0),
    blur: Float = 1,
    vignette: Float = 1,
    encodeSRGB: Bool = false,
    toneMap: Float = 0,
    exposure: Float = 1
  ) {
    self.pixelAndBlur = SIMD4<Float>(pixel.x, pixel.y, blur, vignette)
    self.outputParams = SIMD4<Float>(encodeSRGB ? 1 : 0, toneMap, exposure, 0)
  }
}

// MARK: Material Descriptor

/// Lightweight description pairing a `MaterialUniforms` payload with the
/// optional `SurfaceName` texture slots used by `instanced_fragment`.
struct MaterialSpec {
  var uniforms: MaterialUniforms
  var primarySurface: SurfaceName?
  var secondarySurface: SurfaceName?

  var kind: MaterialKind {
    MaterialKind(rawValue: uniforms.kindAndFlags.x) ?? .solid
  }

  static let solid = MaterialSpec(uniforms: .solid(), primarySurface: nil, secondarySurface: nil)
  static let texturedSolid = MaterialSpec(
    uniforms: .texturedSolid(),
    primarySurface: .concrete,
    secondarySurface: .granite
  )
  static let house = MaterialSpec(
    uniforms: .house(),
    primarySurface: .brick,
    secondarySurface: .concrete
  )
  static let glass = MaterialSpec(
    uniforms: .glass(),
    primarySurface: .glass,
    secondarySurface: .concrete
  )
  static let light = MaterialSpec(uniforms: .light(), primarySurface: nil, secondarySurface: nil)
  static let lamp = MaterialSpec(uniforms: .lamp(), primarySurface: nil, secondarySurface: nil)

  static func surface(_ name: SurfaceName, receiveShadow: Bool = true) -> MaterialSpec {
    MaterialSpec(
      uniforms: .surface(name, receiveShadow: receiveShadow),
      primarySurface: name,
      secondarySurface: nil
    )
  }
}

// MARK: Surface Texture Library

/// Loads and stores the 12 `.webp` surface detail maps from `GameAssets/materials/`.
/// Mirrors `surfaces.ts` including `detailStrength`.
final class SurfaceLibrary {
  let device: MTLDevice
  /// 1x1 white `rgba8Unorm` texture bound to unused texture slots so Metal validation stays clean.
  let fallbackTexture: MTLTexture
  /// 1x1 `depth32Float` fallback texture for passes without an active shadow map.
  let fallbackDepthTexture: MTLTexture

  /// Global modulation strength (`0` disables detail textures, `1` enables full detail).
  var detailStrength: Float = 0

  private(set) var textures: [SurfaceName: MTLTexture] = [:]
  private(set) var isReady: Bool = false
  private var isLoading: Bool = false
  private let lock = NSLock()

  init?(device: MTLDevice) {
    self.device = device
    guard
      let white = SurfaceLibrary.makeFallbackColorTexture(device: device),
      let depth = SurfaceLibrary.makeFallbackDepthTexture(device: device)
    else {
      return nil
    }
    self.fallbackTexture = white
    self.fallbackDepthTexture = depth
  }

  /// Returns the loaded texture for `name`, or `fallbackTexture` if not yet loaded.
  func texture(for name: SurfaceName?) -> MTLTexture {
    guard let name = name else { return fallbackTexture }
    lock.lock()
    let tex = textures[name]
    lock.unlock()
    return tex ?? fallbackTexture
  }

  /// Synchronously loads all 12 `.webp` textures from `bundle` (`GameAssets/materials/<name>.webp`).
  /// Returns `true` when every texture loaded successfully.
  @discardableResult
  func loadSync(bundle: Bundle = .main) -> Bool {
    let loader = MTKTextureLoader(device: device)
    let options: [MTKTextureLoader.Option: Any] = [
      .SRGB: false,
      .generateMipmaps: true,
      .origin: MTKTextureLoader.Origin.bottomLeft,
      .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
      .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
    ]
    let baseURL = bundle.url(forResource: "GameAssets", withExtension: nil)?
      .appendingPathComponent("materials", isDirectory: true)

    var loaded: [SurfaceName: MTLTexture] = [:]
    var allSucceeded = true

    for name in SurfaceName.allCases {
      guard let url = SurfaceLibrary.resolveURL(for: name, baseURL: baseURL, bundle: bundle),
        let image = UIImage(contentsOfFile: url.path),
        let cgImage = image.cgImage
      else {
        allSucceeded = false
        continue
      }
      do {
        let tex = try loader.newTexture(cgImage: cgImage, options: options)
        tex.label = "surface.\(name.rawValue)"
        loaded[name] = tex
      } catch {
        allSucceeded = false
      }
    }

    lock.lock()
    self.textures = loaded
    self.isReady = allSucceeded && loaded.count == SurfaceName.allCases.count
    self.isLoading = false
    lock.unlock()
    return isReady
  }

  /// Asynchronously loads all 12 `.webp` textures on a background queue and invokes
  /// `completion` on the main queue with `true` if all 12 loaded.
  func loadAsync(bundle: Bundle = .main, completion: ((Bool) -> Void)? = nil) {
    lock.lock()
    if isReady {
      lock.unlock()
      if let completion = completion {
        DispatchQueue.main.async { completion(true) }
      }
      return
    }
    if isLoading {
      lock.unlock()
      return
    }
    isLoading = true
    lock.unlock()

    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self = self else { return }
      let ok = self.loadSync(bundle: bundle)
      if let completion = completion {
        DispatchQueue.main.async { completion(ok) }
      }
    }
  }

  /// Binds `primaryTex` (slot 0) and `secondaryTex` (slot 1) for `instanced_fragment`.
  func bind(spec: MaterialSpec, to encoder: MTLRenderCommandEncoder) {
    encoder.setFragmentTexture(texture(for: spec.primarySurface), index: 0)
    encoder.setFragmentTexture(texture(for: spec.secondarySurface), index: 1)
  }

  private static func resolveURL(for name: SurfaceName, baseURL: URL?, bundle: Bundle) -> URL? {
    if let baseURL = baseURL {
      let candidate = baseURL.appendingPathComponent("\(name.rawValue).webp")
      if FileManager.default.fileExists(atPath: candidate.path) {
        return candidate
      }
    }
    return bundle.url(forResource: name.rawValue, withExtension: "webp", subdirectory: "GameAssets/materials")
      ?? bundle.url(forResource: name.rawValue, withExtension: "webp")
  }

  private static func makeFallbackColorTexture(device: MTLDevice) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm,
      width: 1,
      height: 1,
      mipmapped: false
    )
    desc.usage = .shaderRead
    guard let tex = device.makeTexture(descriptor: desc) else { return nil }
    tex.label = "surface.fallbackWhite"
    var pixel: [UInt8] = [255, 255, 255, 255]
    tex.replace(
      region: MTLRegionMake2D(0, 0, 1, 1),
      mipmapLevel: 0,
      withBytes: &pixel,
      bytesPerRow: 4
    )
    return tex
  }

  private static func makeFallbackDepthTexture(device: MTLDevice) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.shadowDepth,
      width: 1,
      height: 1,
      mipmapped: false
    )
    desc.usage = [.shaderRead, .renderTarget]
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = "surface.fallbackDepth"
    return tex
  }
}
