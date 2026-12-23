import Foundation

// MARK: Urban Core Types

struct UrbanCoreInfo: Codable, Equatable, Hashable {
  var x: Double
  var z: Double
  var radius: Double
}

// MARK: File-Local Helpers

private let kMinCoreRadius: Double = 6.0
private let kMaxCoreRadius: Double = 30.0
private let kMediumBandFactor: Double = 2.15

private struct Point2D {
  let x: Double
  let z: Double
}

private struct PointDist {
  let p: Point2D
  let d: Double
}

private func quantile(_ sorted: [Double], _ p: Double) -> Double {
  guard !sorted.isEmpty else { return 0.0 }
  let idx = Double(sorted.count - 1) * clamp(p, 0.0, 1.0)
  let lo = Int(floor(idx))
  let hi = Int(ceil(idx))
  if lo == hi { return sorted[lo] }
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - Double(lo))
}

private func median(_ values: [Double]) -> Double {
  guard !values.isEmpty else { return 0.0 }
  return quantile(values.sorted(), 0.5)
}

private func filterOutliers(_ withDist: [PointDist]) -> [PointDist] {
  if withDist.count < 6 { return withDist }
  let ds = withDist.map { $0.d }
  let q25 = quantile(ds, 0.25)
  let q50 = quantile(ds, 0.5)
  let q75 = quantile(ds, 0.75)
  let iqr = q75 - q25
  let fence = max(12.0, max(q75 + 2.0 * iqr, q50 * 2.5))
  let filtered = withDist.filter { $0.d <= fence }
  return filtered.isEmpty ? withDist : filtered
}

// MARK: UrbanCore Namespace

enum UrbanCore {
  typealias Info = UrbanCoreInfo

  static let TYPICAL_TOWN_PEAK: Int = 1000

  static func urbanCore(_ city: City?) -> UrbanCoreInfo {
    guard let city = city else {
      return UrbanCoreInfo(x: Double(kGridMid), z: Double(kGridMid), radius: 0.0)
    }
    return urbanCore(type: city.type, level: city.level, center: city.center)
  }

  static func urbanCore(
    type: [UInt8],
    level: [UInt8]? = nil,
    center: GridPoint? = nil
  ) -> UrbanCoreInfo {
    let fallbackX = center.map { Double($0.x) } ?? Double(kGridMid)
    let fallbackZ = center.map { Double($0.z) } ?? Double(kGridMid)

    if type.isEmpty {
      return UrbanCoreInfo(x: fallbackX, z: fallbackZ, radius: 0.0)
    }

    let rawSide = Int(floor(sqrt(Double(type.count)) + 0.5))
    let side = rawSide != 0 ? rawSide : kGridN
    let validLevel = (level?.count == type.count) ? level : nil

    var inhabited: [Point2D] = []
    var vacant: [Point2D] = []

    for i in 0..<type.count {
      let t = Int(type[i])
      if !isZone(t) { continue }
      let pt = Point2D(x: Double(i % side), z: Double(i / side))
      if let lvl = validLevel, lvl[i] == 0 {
        vacant.append(pt)
      } else {
        inhabited.append(pt)
      }
    }

    if inhabited.isEmpty {
      return UrbanCoreInfo(x: fallbackX, z: fallbackZ, radius: 0.0)
    }

    var cx = fallbackX
    var cz = fallbackZ

    if center == nil {
      let medX = median(inhabited.map { $0.x })
      let medZ = median(inhabited.map { $0.z })
      let withDist =
        inhabited
        .map { PointDist(p: $0, d: hypot($0.x - medX, $0.z - medZ)) }
        .sorted { $0.d < $1.d }

      let inliers = filterOutliers(withDist)
      let trimCount =
        inliers.count >= 10 ? max(1, Int(floor(Double(inliers.count) * 0.9))) : inliers.count
      var sumX = 0.0
      var sumZ = 0.0
      for i in 0..<trimCount {
        sumX += inliers[i].p.x
        sumZ += inliers[i].p.z
      }
      cx = sumX / Double(trimCount)
      cz = sumZ / Double(trimCount)
    }

    let inhabitedWithDist =
      inhabited
      .map { PointDist(p: $0, d: hypot($0.x - cx, $0.z - cz)) }
      .sorted { $0.d < $1.d }

    let coreInliers = filterOutliers(inhabitedWithDist)
    let inlierMax = coreInliers[coreInliers.count - 1].d
    var extentDists = coreInliers.map { $0.d }

    // Include nearby approaching lots when scaling bands without letting distant stubs distort them.
    let approachLimit = max(24.0, inlierMax * 1.45)
    for vp in vacant {
      let d = hypot(vp.x - cx, vp.z - cz)
      if d <= approachLimit {
        extentDists.append(d)
      }
    }
    extentDists.sort()

    let extent = quantile(extentDists, 0.9)
    let radius = clamp(extent * 0.36, kMinCoreRadius, kMaxCoreRadius)

    return UrbanCoreInfo(x: cx, z: cz, radius: radius)
  }

  static func preferredTier(_ core: UrbanCoreInfo?, _ x: Double, _ z: Double) -> Int {
    guard
      let core = core,
      core.x.isFinite,
      core.z.isFinite,
      core.radius.isFinite,
      core.radius > 0.0,
      x.isFinite,
      z.isFinite
    else {
      return 1
    }
    let d = hypot(x - core.x, z - core.z)
    if d <= core.radius { return 3 }
    if d <= core.radius * kMediumBandFactor { return 2 }
    return 1
  }

  static func preferredTier(_ core: UrbanCoreInfo?, _ x: Int, _ z: Int) -> Int {
    preferredTier(core, Double(x), Double(z))
  }
}
