import Foundation
import Metal
import simd

// MARK: SceneryCache

/// Offscreen color + depth cache for static city scenery, plus the contact-AO
/// and mipmap light-pyramid filter target. Mirrors `Scenery` in `cache.ts`:
/// rebuilt only when the camera moves or the city changes, not every frame a
/// vehicle moves.
final class SceneryCache {
  let device: MTLDevice

  /// Resolved linear-sRGB scenery color texture (mipmapped when `sampleCount > 1`).
  private(set) var colorTexture: MTLTexture
  /// Resolved `depth32Float` scenery depth texture.
  private(set) var depthTexture: MTLTexture
  /// Filtered output of `contact_ao_fragment` (used when `sampleCount > 1`).
  private(set) var filteredTexture: MTLTexture
  /// MSAA color attachment when `sampleCount > 1`.
  private(set) var msaaColorTexture: MTLTexture?
  /// MSAA depth attachment when `sampleCount > 1`.
  private(set) var msaaDepthTexture: MTLTexture?

  /// Points to `filteredTexture` after `encodeContactAO`, or `colorTexture` when unfiltered.
  private(set) var activeColorTexture: MTLTexture

  private(set) var width: Int = 1
  private(set) var height: Int = 1
  private(set) var sampleCount: Int = 1

  /// Whether contact AO and the mipmap light pyramid are active for the current size/sampleCount.
  var usesFiltering: Bool {
    sampleCount > 1
  }

  init?(device: MTLDevice) {
    self.device = device
    guard
      let color = SceneryCache.makeColorTexture(
        device: device,
        width: 1,
        height: 1,
        mipmapped: false,
        label: "scenery.color"
      ),
      let depth = SceneryCache.makeDepthTexture(
        device: device,
        width: 1,
        height: 1,
        label: "scenery.depth"
      ),
      let filtered = SceneryCache.makeColorTexture(
        device: device,
        width: 1,
        height: 1,
        mipmapped: false,
        label: "scenery.filtered"
      )
    else {
      return nil
    }
    self.colorTexture = color
    self.depthTexture = depth
    self.filteredTexture = filtered
    self.activeColorTexture = color
  }

  /// Resizes the cached targets. Pass `samples: 4` (clamped to device support) to
  /// enable MSAA + mipmapped contact AO/bloom, or `0`/`1` for low-detail direct caching.
  func resize(width newWidth: Int, height newHeight: Int, samples requestedSamples: Int, sky: SkyState? = nil) {
    let w = max(1, newWidth)
    let h = max(1, newHeight)
    let resolvedSamples: Int
    if requestedSamples > 1 && device.supportsTextureSampleCount(requestedSamples) {
      resolvedSamples = requestedSamples
    } else if requestedSamples > 1 && device.supportsTextureSampleCount(4) {
      resolvedSamples = 4
    } else {
      resolvedSamples = 1
    }

    sky?.resolution = Vec2(Float(w), Float(h))
    guard w != width || h != height || resolvedSamples != sampleCount else { return }

    let filter = resolvedSamples > 1
    guard
      let color = SceneryCache.makeColorTexture(
        device: device,
        width: w,
        height: h,
        mipmapped: filter,
        label: "scenery.color"
      ),
      let depth = SceneryCache.makeDepthTexture(
        device: device,
        width: w,
        height: h,
        label: "scenery.depth"
      ),
      let filtered = SceneryCache.makeColorTexture(
        device: device,
        width: filter ? w : 1,
        height: filter ? h : 1,
        mipmapped: false,
        label: "scenery.filtered"
      )
    else {
      return
    }

    if filter {
      guard
        let msaaColor = SceneryCache.makeMSAAColorTexture(
          device: device,
          width: w,
          height: h,
          sampleCount: resolvedSamples
        ),
        let msaaDepth = SceneryCache.makeMSAADepthTexture(
          device: device,
          width: w,
          height: h,
          sampleCount: resolvedSamples
        )
      else {
        return
      }
      self.msaaColorTexture = msaaColor
      self.msaaDepthTexture = msaaDepth
    } else {
      self.msaaColorTexture = nil
      self.msaaDepthTexture = nil
    }

    self.colorTexture = color
    self.depthTexture = depth
    self.filteredTexture = filtered
    self.activeColorTexture = color
    self.width = w
    self.height = h
    self.sampleCount = resolvedSamples
  }

  /// Creates the render pass descriptor for drawing static scenery into the cache.
  func makeRenderPassDescriptor(clearColor: MTLClearColor) -> MTLRenderPassDescriptor {
    let desc = MTLRenderPassDescriptor()
    if sampleCount > 1, let msaaColor = msaaColorTexture, let msaaDepth = msaaDepthTexture {
      desc.colorAttachments[0].texture = msaaColor
      desc.colorAttachments[0].resolveTexture = colorTexture
      desc.colorAttachments[0].loadAction = .clear
      desc.colorAttachments[0].storeAction = .multisampleResolve
      desc.colorAttachments[0].clearColor = clearColor

      desc.depthAttachment.texture = msaaDepth
      desc.depthAttachment.resolveTexture = depthTexture
      desc.depthAttachment.loadAction = .clear
      desc.depthAttachment.storeAction = .multisampleResolve
      desc.depthAttachment.depthResolveFilter = .sample0
      desc.depthAttachment.clearDepth = 1.0
    } else {
      desc.colorAttachments[0].texture = colorTexture
      desc.colorAttachments[0].loadAction = .clear
      desc.colorAttachments[0].storeAction = .store
      desc.colorAttachments[0].clearColor = clearColor

      desc.depthAttachment.texture = depthTexture
      desc.depthAttachment.loadAction = .clear
      desc.depthAttachment.storeAction = .store
      desc.depthAttachment.clearDepth = 1.0
    }
    return desc
  }

  /// Generates the mipmap light pyramid and runs `contact_ao_fragment` into
  /// `filteredTexture` when `usesFiltering` is true; otherwise leaves
  /// `activeColorTexture` pointing at `colorTexture`.
  func encodeContactAO(
    commandBuffer: MTLCommandBuffer,
    pipeline: MTLRenderPipelineState,
    inverseProjection: Mat4,
    span: Float,
    night: Float,
    dusk: Float,
    aoEnabled: Bool = true,
    bloomEnabled: Bool = true
  ) {
    guard usesFiltering else {
      activeColorTexture = colorTexture
      return
    }

    if colorTexture.mipmapLevelCount > 1, let blit = commandBuffer.makeBlitCommandEncoder() {
      blit.label = "SceneryCache.mipmaps"
      blit.generateMipmaps(for: colorTexture)
      blit.endEncoding()
    }

    let desc = MTLRenderPassDescriptor()
    desc.colorAttachments[0].texture = filteredTexture
    desc.colorAttachments[0].loadAction = .dontCare
    desc.colorAttachments[0].storeAction = .store

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: desc) else {
      activeColorTexture = colorTexture
      return
    }
    encoder.label = "SceneryCache.contactAO"
    encoder.setRenderPipelineState(pipeline)
    encoder.setCullMode(.none)

    let radius = clampF((Float(height) / max(span, 0.001)) * 0.22, 3.0, 24.0)
    var uniforms = ContactAOUniforms(
      inverseProjection: inverseProjection,
      resolution: Vec2(Float(width), Float(height)),
      radius: radius,
      night: night,
      dusk: dusk,
      aoEnabled: aoEnabled,
      bloomEnabled: bloomEnabled
    )
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ContactAOUniforms>.stride, index: 0)
    encoder.setFragmentTexture(colorTexture, index: 0)
    encoder.setFragmentTexture(depthTexture, index: 1)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()

    activeColorTexture = filteredTexture
  }

  /// Restores `activeColorTexture` and `depthTexture` into the active dynamic-pass
  /// encoder using `post_vertex` + `scenery_copy_fragment`.
  /// `depthStencilState` should use `.always` compare with `isDepthWriteEnabled = true`.
  func encodeCopy(
    encoder: MTLRenderCommandEncoder,
    pipeline: MTLRenderPipelineState,
    depthStencilState: MTLDepthStencilState
  ) {
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depthStencilState)
    encoder.setCullMode(.none)
    encoder.setFragmentTexture(activeColorTexture, index: 0)
    encoder.setFragmentTexture(depthTexture, index: 1)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  }

  // MARK: Private Texture Builders

  private static func makeColorTexture(
    device: MTLDevice,
    width: Int,
    height: Int,
    mipmapped: Bool,
    label: String
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.offscreenColor,
      width: width,
      height: height,
      mipmapped: mipmapped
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
    label: String
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: CityscapePixelFormats.depth,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = [.renderTarget, .shaderRead]
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = label
    return tex
  }

  private static func makeMSAAColorTexture(
    device: MTLDevice,
    width: Int,
    height: Int,
    sampleCount: Int
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor()
    desc.textureType = .type2DMultisample
    desc.pixelFormat = CityscapePixelFormats.offscreenColor
    desc.width = width
    desc.height = height
    desc.sampleCount = sampleCount
    desc.usage = .renderTarget
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = "scenery.msaaColor"
    return tex
  }

  private static func makeMSAADepthTexture(
    device: MTLDevice,
    width: Int,
    height: Int,
    sampleCount: Int
  ) -> MTLTexture? {
    let desc = MTLTextureDescriptor()
    desc.textureType = .type2DMultisample
    desc.pixelFormat = CityscapePixelFormats.depth
    desc.width = width
    desc.height = height
    desc.sampleCount = sampleCount
    desc.usage = .renderTarget
    desc.storageMode = .private
    let tex = device.makeTexture(descriptor: desc)
    tex?.label = "scenery.msaaDepth"
    return tex
  }
}
