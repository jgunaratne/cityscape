import Foundation
import simd

// MARK: SIMD Typealiases

typealias Vec2 = SIMD2<Float>
typealias Vec3 = SIMD3<Float>
typealias Vec4 = SIMD4<Float>
typealias Quat = simd_quatf
typealias Mat4 = simd_float4x4

// MARK: Scalar and Vector Helpers

@inline(__always)
func clampF(_ v: Float, _ lo: Float, _ hi: Float) -> Float {
  min(max(v, lo), hi)
}

@inline(__always)
func lerpF(_ a: Float, _ b: Float, _ t: Float) -> Float {
  a + (b - a) * t
}

@inline(__always)
func smoothstepF(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
  if e0 == e1 {
    return x < e0 ? 0 : 1
  }
  let t = clampF((x - e0) / (e1 - e0), 0, 1)
  return t * t * (3.0 - 2.0 * t)
}

@inline(__always)
func vec3Lerp(_ a: Vec3, _ b: Vec3, _ t: Float) -> Vec3 {
  a + (b - a) * t
}

@inline(__always)
func vec3Length(_ v: Vec3) -> Float {
  simd_length(v)
}

@inline(__always)
func vec3Normalize(_ v: Vec3) -> Vec3 {
  let lenSq = simd_length_squared(v)
  guard lenSq > 0 else { return Vec3(0, 0, 0) }
  return v / sqrt(lenSq)
}

// MARK: Quaternion Helpers

let quatIdentity: Quat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

@inline(__always)
func quatFromAxisAngle(_ axis: Vec3, _ angle: Float) -> Quat {
  let lenSq = simd_length_squared(axis)
  guard lenSq > 0 else { return quatIdentity }
  let n = axis / sqrt(lenSq)
  let half = angle * 0.5
  let s = sin(half)
  return simd_quatf(ix: n.x * s, iy: n.y * s, iz: n.z * s, r: cos(half))
}

@inline(__always)
func quatFromYaw(_ angle: Float) -> Quat {
  let half = angle * 0.5
  return simd_quatf(ix: 0, iy: sin(half), iz: 0, r: cos(half))
}

/// Matches Three.js `Quaternion.setFromEuler` with order `'XYZ'`.
func quatFromEulerXYZ(_ x: Float, _ y: Float, _ z: Float) -> Quat {
  let c1 = cos(x * 0.5)
  let c2 = cos(y * 0.5)
  let c3 = cos(z * 0.5)
  let s1 = sin(x * 0.5)
  let s2 = sin(y * 0.5)
  let s3 = sin(z * 0.5)
  return simd_quatf(
    ix: s1 * c2 * c3 + c1 * s2 * s3,
    iy: c1 * s2 * c3 - s1 * c2 * s3,
    iz: c1 * c2 * s3 + s1 * s2 * c3,
    r: c1 * c2 * c3 - s1 * s2 * s3
  )
}

/// Matches Three.js `Quaternion.setFromUnitVectors`, safely handling parallel
/// and anti-parallel unit vectors (including Float32 rounding noise).
func quatFromUnitVectors(_ from: Vec3, _ to: Vec3) -> Quat {
  let r = simd_dot(from, to) + 1.0
  let c = simd_cross(from, to)
  let q: Quat
  if r < Float.ulpOfOne || (r < 1e-5 && simd_length_squared(c) < 1e-10) {
    if abs(from.x) > abs(from.z) {
      q = simd_quatf(ix: -from.y, iy: from.x, iz: 0, r: 0)
    } else {
      q = simd_quatf(ix: 0, iy: -from.z, iz: from.y, r: 0)
    }
  } else {
    q = simd_quatf(ix: c.x, iy: c.y, iz: c.z, r: r)
  }
  let lenSq = simd_length_squared(q.vector)
  guard lenSq > 0 else { return quatIdentity }
  return simd_normalize(q)
}

@inline(__always)
func quatMultiply(_ a: Quat, _ b: Quat) -> Quat {
  a * b
}

// MARK: Matrix Helpers

/// Matches Three.js `Matrix4.compose(position, quaternion, scale)` in column-major layout.
func mat4Compose(position: Vec3, rotation: Quat, scale: Vec3) -> Mat4 {
  let x = rotation.imag.x
  let y = rotation.imag.y
  let z = rotation.imag.z
  let w = rotation.real

  let x2 = x + x
  let y2 = y + y
  let z2 = z + z
  let xx = x * x2
  let xy = x * y2
  let xz = x * z2
  let yy = y * y2
  let yz = y * z2
  let zz = z * z2
  let wx = w * x2
  let wy = w * y2
  let wz = w * z2

  let sx = scale.x
  let sy = scale.y
  let sz = scale.z

  return Mat4(
    columns: (
      Vec4((1.0 - (yy + zz)) * sx, (xy + wz) * sx, (xz - wy) * sx, 0),
      Vec4((xy - wz) * sy, (1.0 - (xx + zz)) * sy, (yz + wx) * sy, 0),
      Vec4((xz + wy) * sz, (yz - wx) * sz, (1.0 - (xx + yy)) * sz, 0),
      Vec4(position.x, position.y, position.z, 1)
    )
  )
}

/// Right-handed perspective projection matrix mapping `z in [-near, -far]` to Metal NDC `[0, 1]`.
func mat4Perspective(fovYRadians: Float, aspect: Float, near: Float, far: Float) -> Mat4 {
  let yScale = 1.0 / tan(fovYRadians * 0.5)
  let xScale = yScale / aspect
  let zRange = near - far
  let zScale = far / zRange
  let wz = (far * near) / zRange
  return Mat4(
    columns: (
      Vec4(xScale, 0, 0, 0),
      Vec4(0, yScale, 0, 0),
      Vec4(0, 0, zScale, -1),
      Vec4(0, 0, wz, 0)
    )
  )
}

/// Right-handed orthographic projection matrix mapping `z in [-near, -far]` to Metal NDC `[0, 1]`.
func mat4Ortho(
  left: Float,
  right: Float,
  bottom: Float,
  top: Float,
  near: Float,
  far: Float
) -> Mat4 {
  let rl = right - left
  let tb = top - bottom
  let fn = far - near
  return Mat4(
    columns: (
      Vec4(2.0 / rl, 0, 0, 0),
      Vec4(0, 2.0 / tb, 0, 0),
      Vec4(0, 0, -1.0 / fn, 0),
      Vec4(-(right + left) / rl, -(top + bottom) / tb, -near / fn, 1)
    )
  )
}

/// Right-handed view matrix transforming world space into camera space (looking down `-Z`),
/// with Three.js-style guards for coincident `eye`/`target` and collinear `up`.
func mat4LookAt(eye: Vec3, target: Vec3, up: Vec3) -> Mat4 {
  var zAxis = eye - target
  if simd_length_squared(zAxis) == 0 {
    zAxis.z = 1
  }
  zAxis = simd_normalize(zAxis)

  var xAxis = simd_cross(up, zAxis)
  if simd_length_squared(xAxis) == 0 {
    if abs(up.z) == 1 {
      zAxis.x += 0.0001
    } else {
      zAxis.z += 0.0001
    }
    zAxis = simd_normalize(zAxis)
    xAxis = simd_cross(up, zAxis)
  }
  xAxis = simd_normalize(xAxis)
  let yAxis = simd_cross(zAxis, xAxis)

  return Mat4(
    columns: (
      Vec4(xAxis.x, yAxis.x, zAxis.x, 0),
      Vec4(xAxis.y, yAxis.y, zAxis.y, 0),
      Vec4(xAxis.z, yAxis.z, zAxis.z, 0),
      Vec4(-simd_dot(xAxis, eye), -simd_dot(yAxis, eye), -simd_dot(zAxis, eye), 1)
    )
  )
}

// MARK: Color Helpers

@inline(__always)
private func srgbChannelToLinear(_ c: Float) -> Float {
  c < 0.04045 ? c * 0.0773993808 : pow(c * 0.9478672986 + 0.0521327014, 2.4)
}

/// Unpacks a `0xRRGGBB` sRGB hex integer to `[0, 1]` sRGB components.
@inline(__always)
func srgbHexToRGB(_ hex: UInt32) -> Vec3 {
  let r = Float((hex >> 16) & 0xff) / 255.0
  let g = Float((hex >> 8) & 0xff) / 255.0
  let b = Float(hex & 0xff) / 255.0
  return Vec3(r, g, b)
}

/// Unpacks a `0xRRGGBB` sRGB hex integer to linear-sRGB, matching Three.js `Color.setHex`.
@inline(__always)
func srgbHexToLinear(_ hex: UInt32) -> Vec3 {
  let c = srgbHexToRGB(hex)
  return Vec3(
    srgbChannelToLinear(c.x),
    srgbChannelToLinear(c.y),
    srgbChannelToLinear(c.z)
  )
}

/// Linearly interpolates two `0xRRGGBB` sRGB hex colors.
func lerpHexColor(_ a: UInt32, _ b: UInt32, _ t: Float) -> UInt32 {
  let k = clampF(t, 0, 1)
  let ca = srgbHexToRGB(a)
  let cb = srgbHexToRGB(b)
  let c = ca + (cb - ca) * k
  let r = UInt32(clampF(round(c.x * 255.0), 0, 255))
  let g = UInt32(clampF(round(c.y * 255.0), 0, 255))
  let bl = UInt32(clampF(round(c.z * 255.0), 0, 255))
  return (r << 16) | (g << 8) | bl
}

// MARK: Ray

struct Ray {
  var origin: Vec3
  var direction: Vec3

  func intersectPlaneY(_ y: Float) -> Vec3? {
    let denom = direction.y
    if abs(denom) < 1e-8 {
      return nil
    }
    let t = (y - origin.y) / denom
    if t < 0 {
      return nil
    }
    return origin + direction * t
  }
}
