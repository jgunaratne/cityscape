import Foundation

// MARK: Grid Constants

let kGridN: Int = 160
let kGridMid: Int = 80
let kGridLen: Int = 160 * 160
let kSatStride: Int = 161

// MARK: Grid Coordinates

struct GridPoint: Codable, Equatable, Hashable {
  var x: Int
  var z: Int

  init(_ x: Int, _ z: Int) {
    self.x = x
    self.z = z
  }

  init(x: Int, z: Int) {
    self.x = x
    self.z = z
  }
}

// MARK: Math and Hashing

@inline(__always)
func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T {
  min(hi, max(lo, v))
}

@inline(__always)
func jsImul(_ a: Int, _ b: Int) -> Int32 {
  Int32(truncatingIfNeeded: a) &* Int32(truncatingIfNeeded: b)
}

@inline(__always)
func jsMod(_ a: Int, _ n: Int) -> Int {
  ((a % n) + n) % n
}

@inline(__always)
func cityHash(_ x: Int, _ z: Int, _ seed: Int = 0) -> Double {
  let ux = UInt32(truncatingIfNeeded: x)
  let uz = UInt32(truncatingIfNeeded: z)
  let us = UInt32(truncatingIfNeeded: seed)
  var h = (ux &* 1_597_334_677) ^ (uz &* 3_812_015_801) ^ (us &* 2_798_796_415)
  h = (h ^ (h >> 16)) &* 2_246_822_519
  h = (h ^ (h >> 13)) &* 3_266_489_917
  return Double(h ^ (h >> 16)) / 4_294_967_296.0
}

@inline(__always)
func cityHashF(_ x: Int, _ z: Int, _ seed: Int = 0) -> Float {
  Float(cityHash(x, z, seed))
}

@inline(__always)
func pick<T>(_ arr: [T], _ f: Double) -> T {
  let n = arr.count
  let idx = Int(floor(f * Double(n)))
  return arr[((idx % n) + n) % n]
}

@inline(__always)
func pickF<T>(_ arr: [T], _ f: Float) -> T {
  let n = arr.count
  let idx = Int(floor(f * Float(n)))
  return arr[((idx % n) + n) % n]
}

// MARK: Terrain Helpers

@inline(__always)
func isAzure(_ terrainId: String?) -> Bool {
  guard let id = terrainId, !id.isEmpty else { return true }
  return id == "azure"
}

@inline(__always)
func isAzure(_ city: City?) -> Bool {
  isAzure(city?.terrainId)
}

// MARK: Safe Array Indexing

extension Array where Element == UInt8 {
  @inline(__always) func safe(_ i: Int) -> Int {
    (i >= 0 && i < count) ? Int(self[i]) : 0
  }
}

extension Array where Element == Int16 {
  @inline(__always) func safe(_ i: Int) -> Int {
    (i >= 0 && i < count) ? Int(self[i]) : 0
  }
}
