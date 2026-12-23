import Foundation
import simd

// MARK: Recipe Types

struct RecipePitch {
  var axis: Vec3
  var angle: Float
  var x: Float
  var y: Float
  var z: Float
}

/// Per-instance GPU payload (80 bytes, 16-byte aligned for Metal).
/// `color` stores linear-sRGB RGB with alpha = 1.
struct InstanceData {
  var modelMatrix: simd_float4x4
  var color: SIMD4<Float>
}

struct RecipeData {
  var instances: [InstanceData] = []
}

/// Structural interface implemented by `Recipe` and lightweight recorders.
protocol RecipeBuilder: AnyObject {
  var lift: Float { get set }
  var pitch: RecipePitch? { get set }

  func add(
    _ shape: String,
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float,
    _ rotation: Quat?
  )

  func box(
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float,
    _ rotation: Quat?
  )

  func rod(_ a: Vec3, _ b: Vec3, _ diameter: Float, _ color: UInt32)
}

extension RecipeBuilder {
  @inline(__always)
  func add(
    _ shape: String,
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32
  ) {
    add(shape, x, y, z, w, h, d, color, 0, nil)
  }

  @inline(__always)
  func add(
    _ shape: String,
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float
  ) {
    add(shape, x, y, z, w, h, d, color, angle, nil)
  }

  @inline(__always)
  func box(
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32
  ) {
    box(x, y, z, w, h, d, color, 0, nil)
  }

  @inline(__always)
  func box(
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float
  ) {
    box(x, y, z, w, h, d, color, angle, nil)
  }
}

typealias TreeFn = (
  _ b: RecipeBuilder,
  _ x: Float,
  _ z: Float,
  _ s: Float,
  _ r: Float,
  _ lod: Int
) -> Void

// MARK: Recipe

private let kUpAxis = Vec3(0, 1, 0)

/// CPU recipes are cached by chunk. All visible recipes of the same shape
/// stream into one instanced draw, including their per-instance colors.
final class Recipe: RecipeBuilder {
  var data: [String: RecipeData] = [:]
  var lift: Float = 0
  var pitch: RecipePitch? = nil
  var roads: [(x: Int, z: Int, r: Float, kind: Int)] = []
  var rotors: [(x: Int, z: Int)] = []
  var trains: [(x: Int, z: Int, kind: Int)] = []
  var metro: [(x: Int, z: Int, kind: Int)] = []
  var azureBridge: Bool = false
  var wheel: Int? = nil
  var lod: Int = 0
  var high: Bool = false
  var x: Int = 0
  var z: Int = 0

  init() {}

  func add(
    _ shape: String,
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float,
    _ rotation: Quat?
  ) {
    var pos = Vec3(x, y + lift, z)
    let scale = Vec3(w, h, d)
    var quat = rotation ?? quatFromYaw(angle)
    if let p = pitch {
      let turn = quatFromAxisAngle(p.axis, p.angle)
      let pivot = Vec3(p.x, p.y, p.z)
      pos = turn.act(pos - pivot) + pivot
      quat = turn * quat
    }
    let matrix = mat4Compose(position: pos, rotation: quat, scale: scale)
    let rgb = srgbHexToLinear(color)
    let instance = InstanceData(modelMatrix: matrix, color: Vec4(rgb.x, rgb.y, rgb.z, 1))
    data[shape, default: RecipeData()].instances.append(instance)
  }

  func box(
    _ x: Float,
    _ y: Float,
    _ z: Float,
    _ w: Float,
    _ h: Float,
    _ d: Float,
    _ color: UInt32,
    _ angle: Float,
    _ rotation: Quat?
  ) {
    add("box", x, y, z, w, h, d, color, angle, rotation)
  }

  func rod(_ a: Vec3, _ b: Vec3, _ diameter: Float, _ color: UInt32) {
    let v = b - a
    let len = vec3Length(v)
    let mid = vec3Lerp(a, b, 0.5)
    let dir = len > 0 ? (v / len) : kUpAxis
    let rot = quatFromUnitVectors(kUpAxis, dir)
    add("cylinder", mid.x, mid.y, mid.z, diameter, len, diameter, color, 0, rot)
  }

  /// Instances are already stored in contiguous `[InstanceData]` arrays;
  /// retained for parity with `Recipe.pack()` in `models.ts`.
  @discardableResult
  func pack() -> Recipe {
    self
  }
}
