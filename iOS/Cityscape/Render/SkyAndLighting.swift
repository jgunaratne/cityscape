import Foundation
import Metal
import simd

// MARK: Lighting Modes and Presets

/// Independent of the simulation clock and shared saves, matching `sky.ts`.
enum LightMode: String, CaseIterable, Codable {
  case day
  case sunset
  case night
}

struct LightPreset: Equatable {
  let sun: UInt32
  let power: Float
  let alt: Float
  let az: Float
  let sky: UInt32
  let ground: UInt32
  let ambient: Float
  let haze: UInt32
  let fill: Float

  var sunLinear: Vec3 { srgbHexToLinear(sun) }
  var skyLinear: Vec3 { srgbHexToLinear(sky) }
  var groundLinear: Vec3 { srgbHexToLinear(ground) }
  var hazeLinear: Vec3 { srgbHexToLinear(haze) }

  /// Normalized world-space direction pointing toward the sun/moon, matching `view.ts`.
  var sunDirection: Vec3 {
    vec3Normalize(Vec3(az, alt, 24))
  }

  var clearColor: MTLClearColor {
    let c = hazeLinear
    return MTLClearColor(red: Double(c.x), green: Double(c.y), blue: Double(c.z), alpha: 1.0)
  }
}

let lightPresets: [LightMode: LightPreset] = [
  .day: LightPreset(
    sun: 0xffeed4,
    power: 2.74,
    alt: 51,
    az: -30,
    sky: 0xe3f3ff,
    ground: 0xd1daef,
    ambient: 1.72,
    haze: 0xc3e2f4,
    fill: 0.47
  ),
  .sunset: LightPreset(
    sun: 0xffb26b,
    power: 4.55,
    alt: 22,
    az: -52,
    sky: 0xf4cee7,
    ground: 0xb7b3da,
    ambient: 1.3,
    haze: 0xf2b19b,
    fill: 0.5
  ),
  .night: LightPreset(
    sun: 0x709fff,
    power: 0.94,
    alt: 46,
    az: -29,
    sky: 0x617ed1,
    ground: 0xa297bb,
    ambient: 0.73,
    haze: 0x263b71,
    fill: 0.15
  ),
]

// MARK: Sky State

/// Shared lighting/reflection state mirroring `sky` and `setLight` in `sky.ts`.
final class SkyState {
  private(set) var mode: LightMode = .day
  private(set) var preset: LightPreset = lightPresets[.day]!
  var night: Float = 0
  var dusk: Float = 0
  var shadowIntensity: Float = 0.88
  var reflection: Float = 0
  var resolution: Vec2 = Vec2(1, 1)

  init(mode: LightMode = .day) {
    setLight(mode)
  }

  func setLight(_ mode: LightMode) {
    self.mode = mode
    self.preset = lightPresets[mode] ?? lightPresets[.day]!
    self.night = mode == .night ? 1 : 0
    self.dusk = mode == .sunset ? 1 : 0
    self.shadowIntensity = mode == .night ? 0.64 : 0.88
  }

  /// Writes the current lighting preset, sky factors, and resolution into `uniforms`.
  func apply(to uniforms: inout FrameUniforms, sunDirection: Vec3? = nil) {
    let dir = sunDirection ?? preset.sunDirection
    let sunCol = preset.sunLinear
    let skyCol = preset.skyLinear
    let groundCol = preset.groundLinear
    let hazeCol = preset.hazeLinear
    let fillDir = vec3Normalize(Vec3(6, 4, -7))
    let fillCol = srgbHexToLinear(0xe5f5ff)

    uniforms.sunDirectionAndPower = SIMD4<Float>(dir.x, dir.y, dir.z, preset.power)
    uniforms.sunColorAndShadowIntensity = SIMD4<Float>(
      sunCol.x,
      sunCol.y,
      sunCol.z,
      shadowIntensity
    )
    uniforms.skyColorAndAmbient = SIMD4<Float>(skyCol.x, skyCol.y, skyCol.z, preset.ambient)
    uniforms.groundColorAndFill = SIMD4<Float>(groundCol.x, groundCol.y, groundCol.z, preset.fill)
    uniforms.fillDirectionAndPad = SIMD4<Float>(fillDir.x, fillDir.y, fillDir.z, 0)
    uniforms.fillColorAndSurfaceStrength = SIMD4<Float>(
      fillCol.x,
      fillCol.y,
      fillCol.z,
      uniforms.fillColorAndSurfaceStrength.w
    )
    uniforms.fogColorAndNear = SIMD4<Float>(
      hazeCol.x,
      hazeCol.y,
      hazeCol.z,
      uniforms.fogColorAndNear.w
    )
    uniforms.fogFarAndTimeAndSky.z = night
    uniforms.fogFarAndTimeAndSky.w = dusk
    uniforms.resolutionAndReflection.x = resolution.x
    uniforms.resolutionAndReflection.y = resolution.y
    uniforms.resolutionAndReflection.z = reflection
  }
}

// MARK: River Mirror

/// Offscreen Metal reflection target for static scenery mirrored across the water
/// plane (`y = -0.22`). Mirrors `RiverMirror` in `sky.ts`.
final class RiverMirror {
  static let waterLevel: Float = -0.22

  let device: MTLDevice
  private(set) var colorTexture: MTLTexture
  private(set) var depthTexture: MTLTexture
  private(set) var width: Int = 1
  private(set) var height: Int = 1
  private(set) var isActive: Bool = false

  init?(device: MTLDevice) {
    self.device = device
    guard
      let color = RiverMirror.makeColorTexture(device: device, width: 1, height: 1),
      let depth = RiverMirror.makeDepthTexture(device: device, width: 1, height: 1)
    else {
      return nil
    }
    self.colorTexture = color
    self.depthTexture = depth
  }

  /// Matches `show` predicate in `sky.ts`:
  /// `detail !== 'low' && mode !== '2D' && span < 48 && pitch < 1.33`.
  static func shouldRender(
    isLowDetail: Bool,
    is2D: Bool,
    span: Float,
    pitch: Float
  ) -> Bool {
    !isLowDetail && !is2D && span < 48 && pitch < 1.33
  }

  /// Computes the mirrored camera position and right-handed view matrix across
  /// `y = -0.22` (`mirror.position.y = -0.44 - camera.position.y`, `up = (0, -1, 0)`).
  static func mirroredCamera(
    cameraPosition: Vec3,
    cameraForward: Vec3
  ) -> (position: Vec3, viewMatrix: Mat4) {
    var aim = vec3Normalize(cameraForward)
    if simd_length_squared(aim) == 0 {
      aim = Vec3(0, -1, -1)
      aim = vec3Normalize(aim)
    }
    aim.y = -aim.y
    let mirrorPos = Vec3(
      cameraPosition.x,
      waterLevel * 2.0 - cameraPosition.y,
      cameraPosition.z
    )
    let view = mat4LookAt(eye: mirrorPos, target: mirrorPos + aim, up: Vec3(0, -1, 0))
    return (mirrorPos, view)
  }

  /// Evaluates visibility, resizes the offscreen target if needed, updates `sky.reflection`,
  /// and returns a render pass descriptor cleared to transparent black `(0, 0, 0, 0)` when active.
  func beginPass(
    sky: SkyState,
    isLowDetail: Bool,
    isHighDetail: Bool,
    is2D: Bool,
    span: Float,
    pitch: Float
  ) -> MTLRenderPassDescriptor? {
    let show = RiverMirror.shouldRender(
      isLowDetail: isLowDetail,
      is2D: is2D,
      span: span,
      pitch: pitch
    )
    isActive = show
    sky.reflection = show ? 1 : 0
    guard show else { return nil }

    let factor: Float = isHighDetail ? 0.56 : 0.36
    let targetW = max(1, Int(ceil(sky.resolution.x * factor)))
    let targetH = max(1, Int(ceil(sky.resolution.y * factor)))
    resizeIfNeeded(width: targetW, height: targetH)

    let desc = MTLRenderPassDescriptor()
    desc.colorAttachments[0].texture = colorTexture
    desc.colorAttachments[0].loadAction = .clear
    desc.colorAttachments[0].storeAction = .store
    desc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

    desc.depthAttachment.texture = depthTexture
    desc.depthAttachment.loadAction = .clear
    desc.depthAttachment.storeAction = .dontCare
    desc.depthAttachment.clearDepth = 1.0
    return desc
  }

  /// Generates mipmaps on `colorTexture` after rendering the mirrored static scenery
  /// so `water_fragment` can sample `level(0.46)` cleanly.
  func generateMipmaps(commandBuffer: MTLCommandBuffer) {
    guard isActive, colorTexture.mipmapLevelCount > 1 else { return }
    guard let blit = commandBuffer.makeBlitCommandEncoder() else { return }
    blit.label = "RiverMirror.mipmaps"
    blit.generateMipmaps(for: colorTexture)
    blit.endEncoding()
  }

  func resizeIfNeeded(width newWidth: Int, height newHeight: Int) {
    let w = max(1, newWidth)
    let h = max(1, newHeight)
    guard w != width || h != height else { return }
    guard
      let color = RiverMirror.makeColorTexture(device: device, width: w, height: h),
      let depth = RiverMirror.makeDepthTexture(device: device, width: w, height: h)
    else {
      return
    }
    colorTexture = color
    depthTexture = depth
    width = w
    height = h
  }

  private static func makeColorTexture(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.offscreenColor,
      width: width,
      height: height,
      mipmapped: true
    )
    desc.usage = [.renderTarget, .shaderRead]
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = "riverMirror.color"
    return tex
  }

  private static func makeDepthTexture(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.depth,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = .renderTarget
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = "riverMirror.depth"
    return tex
  }
}
