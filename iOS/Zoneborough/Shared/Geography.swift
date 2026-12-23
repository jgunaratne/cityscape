import Foundation

// MARK: Types

struct TerrainSample: Equatable {
  let d: Double
  let kind: Int
  let h: Double
}

enum GeographyId: String, CaseIterable, Codable {
  case nyc
  case sf
  case sea
  case la
}

struct GeographyPlace: Equatable {
  let name: String
  let x: Int
  let z: Int
  let zoom: Double

  init(_ name: String, _ x: Int, _ z: Int, _ zoom: Double) {
    self.name = name
    self.x = x
    self.z = z
    self.zoom = zoom
  }
}

struct GeographyGrid: Equatable {
  let x0: Int
  let z0: Int
  let x1: Int
  let z1: Int
  let stepX: Int
  let stepZ: Int

  init(_ x0: Int, _ z0: Int, _ x1: Int, _ z1: Int, _ stepX: Int, _ stepZ: Int) {
    self.x0 = x0
    self.z0 = z0
    self.x1 = x1
    self.z1 = z1
    self.stepX = stepX
    self.stepZ = stepZ
  }
}

struct GeographySegment: Equatable {
  let x0: Int
  let z0: Int
  let x1: Int
  let z1: Int

  init(_ x0: Int, _ z0: Int, _ x1: Int, _ z1: Int) {
    self.x0 = x0
    self.z0 = z0
    self.x1 = x1
    self.z1 = z1
  }
}

struct GeographyDef: Equatable {
  let name: String
  let center: GridPoint
  let description: String
  let places: [GeographyPlace]
  let grids: [GeographyGrid]
  let roads: [GeographySegment]
  let rails: [GeographySegment]
  let park: GeographySegment
}

typealias GeographySpec = GeographyDef

// MARK: Noise and Signed-Distance Helpers

private typealias ChannelPoint = (Double, Double, Double)

private struct WaterCandidate {
  let d: Double
  let kind: Int
}

private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
  let t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
  return t * t * (3.0 - 2.0 * t)
}

private func noise2(_ x: Double, _ z: Double, _ seed: Int = 0) -> Double {
  let ixFloor = floor(x)
  let izFloor = floor(z)
  let ix = Int(ixFloor)
  let iz = Int(izFloor)
  let fx = x - ixFloor
  let fz = z - izFloor
  let ux = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
  let uz = fz * fz * fz * (fz * (fz * 6.0 - 15.0) + 10.0)
  let a = cityHash(ix, iz, seed)
  let b = cityHash(ix + 1, iz, seed)
  let c = cityHash(ix, iz + 1, seed)
  let d = cityHash(ix + 1, iz + 1, seed)
  return a + (b - a) * ux + (c - a) * uz + (a - b - c + d) * ux * uz
}

private func fbm(_ x: Double, _ z: Double, _ octaves: Int = 4, _ seed: Int = 10) -> Double {
  var sum = 0.0
  var amp = 0.5
  var freq = 1.0
  var norm = 0.0
  for i in 0..<octaves {
    sum += amp * noise2(x * freq, z * freq, seed + i * 31)
    norm += amp
    amp *= 0.5
    freq *= 2.03
  }
  return sum / norm
}

private func ridged(_ x: Double, _ z: Double, _ octaves: Int = 4, _ seed: Int = 70) -> Double {
  var sum = 0.0
  var amp = 0.5
  var freq = 1.0
  var norm = 0.0
  for i in 0..<octaves {
    let n = 1.0 - abs(noise2(x * freq, z * freq, seed + i * 47) * 2.0 - 1.0)
    sum += amp * n * n
    norm += amp
    amp *= 0.5
    freq *= 2.11
  }
  return sum / norm
}

private func distSegment(
  _ px: Double,
  _ pz: Double,
  _ ax: Double,
  _ az: Double,
  _ bx: Double,
  _ bz: Double
) -> Double {
  let vx = bx - ax
  let vz = bz - az
  let wx = px - ax
  let wz = pz - az
  let c1 = vx * wx + vz * wz
  if c1 <= 0.0 { return hypot(px - ax, pz - az) }
  let c2 = vx * vx + vz * vz
  if c2 <= c1 { return hypot(px - bx, pz - bz) }
  let t = c1 / c2
  return hypot(px - (ax + t * vx), pz - (az + t * vz))
}

// Signed distance to a variable-width polyline; negative inside the channel.
private func distChannel(_ px: Double, _ pz: Double, _ pts: [ChannelPoint]) -> Double {
  guard pts.count >= 2 else { return .infinity }
  var best = Double.infinity
  for i in 0..<(pts.count - 1) {
    let (ax, az, aw) = pts[i]
    let (bx, bz, bw) = pts[i + 1]
    let vx = bx - ax
    let vz = bz - az
    let c2 = vx * vx + vz * vz
    var t = 0.0
    if c2 > 0.0 {
      t = clamp(((px - ax) * vx + (pz - az) * vz) / c2, 0.0, 1.0)
    }
    let d = hypot(px - (ax + t * vx), pz - (az + t * vz)) - (aw + (bw - aw) * t)
    if d < best { best = d }
  }
  return best
}

// Signed distance to an ellipse; negative inside.
private func distEllipse(
  _ px: Double,
  _ pz: Double,
  _ cx: Double,
  _ cz: Double,
  _ rx: Double,
  _ rz: Double,
  _ angle: Double = 0.0,
  _ warp: Double = 0.0
) -> Double {
  let dx = px - cx
  let dz = pz - cz
  let c = cos(angle)
  let s = sin(angle)
  let lx = (dx * c + dz * s) / rx
  let lz = (-dx * s + dz * c) / rz
  return (hypot(lx, lz) - (1.0 + warp)) * min(rx, rz)
}

// Signed distance to an axis-aligned rounded box; negative inside.
private func distBox(
  _ px: Double,
  _ pz: Double,
  _ x0: Double,
  _ z0: Double,
  _ x1: Double,
  _ z1: Double,
  _ r: Double = 0.0
) -> Double {
  let cx = (x0 + x1) * 0.5
  let cz = (z0 + z1) * 0.5
  let hx = (x1 - x0) * 0.5 - r
  let hz = (z1 - z0) * 0.5 - r
  let dx = abs(px - cx) - hx
  let dz = abs(pz - cz) - hz
  return hypot(max(dx, 0.0), max(dz, 0.0)) + min(max(dx, dz), 0.0) - r
}

private func pickWater(_ a: WaterCandidate, _ b: WaterCandidate) -> WaterCandidate {
  b.d < a.d ? b : a
}

private func pickWater(
  _ a: WaterCandidate,
  _ b: WaterCandidate,
  _ c: WaterCandidate
) -> WaterCandidate {
  var best = a
  if b.d < best.d { best = b }
  if c.d < best.d { best = c }
  return best
}

// MARK: New York City

private let nycHudson: [ChannelPoint] = [
  (64, -8, 3.6),
  (64.5, 22, 3.4),
  (65.5, 58, 3.6),
  (66.2, 92, 3.8),
  (66.5, 114, 4.4),
]

private let nycHarlem: [ChannelPoint] = [
  (66, 17, 2.0),
  (76, 16, 1.9),
  (87, 17.5, 2.0),
  (92, 26, 2.2),
  (94, 38, 2.6),
]

private let nycEastRiver: [ChannelPoint] = [
  (91.5, 113, 4.2),
  (93.5, 98, 3.6),
  (94.5, 76, 3.3),
  (95, 52, 3.4),
  (96, 37, 3.8),
  (104, 29, 4.6),
  (124, 25, 6.2),
  (164, 22, 8.5),
]

private let nycKillVanKull: [ChannelPoint] = [
  (16, 121, 2.4),
  (16, 148, 2.8),
]

private let nycNorthKill: [ChannelPoint] = [
  (16, 121, 2.2),
  (42, 120.5, 2.3),
  (62, 120, 2.8),
]

private let nycNarrows: [ChannelPoint] = [
  (76, 125, 9.5),
  (77, 136, 9.2),
  (82, 148, 16),
]

private func nycTerrain(_ x: Double, _ z: Double) -> TerrainSample {
  let nCoast = (fbm(x * 0.075, z * 0.075, 3, 101) - 0.5) * 1.6
  let nFine = (fbm(x * 0.16, z * 0.16, 2, 103) - 0.5) * 0.6

  // Rivers (kind = 1)
  let dHudson = distChannel(x, z, nycHudson) + nCoast * 0.55
  let dHarlem = distChannel(x, z, nycHarlem) + nFine * 0.45
  let dEast = distChannel(x, z, nycEastRiver) + nCoast * 0.55
  let dKills =
    min(distChannel(x, z, nycKillVanKull), distChannel(x, z, nycNorthKill)) + nFine * 0.4
  let dRiver = min(min(dHudson, dHarlem), min(dEast, dKills))

  // Upper NY Bay, The Narrows, Lower Bay, and Atlantic Ocean (kind = 2)
  let dUpperBay = distEllipse(x, z, 77, 121, 17.5, 11.5, 0, nCoast * 0.04)
  let dNarrows = distChannel(x, z, nycNarrows) + nCoast * 0.55
  let bayCoastZ = 143.0 - 6.0 * smoothstep(96, 150, x) + nCoast * 1.2
  let dOcean = (bayCoastZ - z) * 0.92
  let dJamaicaBay = distEllipse(x, z, 134, 136, 11, 6.5, -0.15, nCoast * 0.08)
  var dSea = min(min(dUpperBay, dNarrows), min(dOcean, dJamaicaBay))

  // Carve Battery Park tip, Brooklyn/Staten Island shores, and Governors Island cleanly.
  let dManhattanTip = distBox(x, z, 70.5, 102, 87.5, 113.5, 4.5) + nFine * 0.4
  let dGovIsle = distEllipse(x, z, 80, 121.5, 3.2, 2.4, 0.2, nFine * 0.06)
  let dStaten = distBox(x, z, 19, 123, 62, 150, 5.5) + nCoast * 0.5
  let dBrooklyn = distBox(x, z, 97, 94, 152, 136, 5) + nCoast * 0.5
  let dLandCarve = min(min(dManhattanTip, dGovIsle), min(dStaten, dBrooklyn))
  dSea = max(dSea, -dLandCarve)

  // Flushing Meadows / Kissena Lake in Queens (kind = 3)
  let dLake = distEllipse(x, z, 128, 62, 3.2, 2.4, -0.2, nFine * 0.05)

  let w = pickWater(
    WaterCandidate(d: max(dRiver, -dGovIsle), kind: 1),
    WaterCandidate(d: dSea, kind: 2),
    WaterCandidate(d: dLake, kind: 3)
  )

  if w.d < 0.39 {
    return TerrainSample(d: w.d, kind: w.kind, h: 0.0)
  }

  var h = 0.0

  // Washington Heights / Fort Tryon ridge at northern tip of Manhattan.
  let dWashHts = distSegment(x, z, 73.5, 20, 75.5, 27)
  let envWash = smoothstep(3.6, 0, dWashHts)
  if envWash > 0.0 {
    h = max(h, envWash * (0.9 + 1.4 * fbm(x * 0.14, z * 0.14, 3, 121)))
  }

  // NJ Palisades / Watchung hills in NW New Jersey.
  let dPalisades = distSegment(x, z, 49, 7, 50, 26)
  let envPal = smoothstep(5.5, 0, dPalisades)
  let dWatchung = distSegment(x, z, 8, 28, 28, 8)
  let envWat = smoothstep(10.5, 0, dWatchung)
  if envPal > 0.0 || envWat > 0.0 {
    let njH =
      max(envPal * 2.1, envWat * 3.4) * (0.65 + 0.7 * ridged(x * 0.08, z * 0.08, 3, 131))
    h = max(h, njH)
  }

  // Staten Island Todt Hill (south of Verrazzano bridge corridor z = 132).
  let dTodt = distSegment(x, z, 31, 139, 43, 144)
  let envTodt = smoothstep(4.5, 0, dTodt)
  if envTodt > 0.0 {
    h = max(h, envTodt * (1.1 + 1.5 * fbm(x * 0.12, z * 0.12, 3, 149)))
  }

  // Far NE Bronx/Westchester wooded hills.
  let dBronxHills = distSegment(x, z, 136, 4, 154, 12)
  let envBronx = smoothstep(7.5, 0, dBronxHills)
  if envBronx > 0.0 {
    h = max(h, envBronx * (0.8 + 1.6 * fbm(x * 0.1, z * 0.1, 3, 157)))
  }

  return TerrainSample(d: w.d, kind: w.kind, h: h)
}

// MARK: San Francisco Bay Area

private let sfGoldenGate: [ChannelPoint] = [
  (28, 51, 5.8),
  (47, 51, 4.4),
  (64, 51, 6.2),
]

private let sfCentralBay: [ChannelPoint] = [
  (94, 16, 22),
  (102, 42, 20),
  (104, 68, 20),
  (108, 96, 19.5),
  (116, 124, 18.5),
  (126, 144, 12),
]

private func sfTerrain(_ x: Double, _ z: Double) -> TerrainSample {
  let nCoast = (fbm(x * 0.065, z * 0.065, 3, 211) - 0.5) * 2.2
  let nFine = (fbm(x * 0.16, z * 0.16, 2, 223) - 0.5) * 0.7

  // Pacific Ocean along the west coast.
  let oceanX = 35.5 + 1.8 * sin(z * 0.045) + nCoast * 0.85
  let dPacific = (x - oceanX) * 0.94

  // Golden Gate Strait (z = 46..56) connecting Pacific to SF Bay.
  let dGoldenGate = distChannel(x, z, sfGoldenGate) + nFine * 0.45

  // San Francisco Bay and San Pablo Bay.
  let dCentralBay = distChannel(x, z, sfCentralBay) + nCoast * 0.85

  let dMarin = distBox(x, z, 28, -4, 71, 45.5, 4) + nCoast * 0.5
  let dSFNorth = distBox(x, z, 37, 56.5, 83, 114, 4.5) + nCoast * 0.45
  let dSFSouth = distBox(x, z, 38, 108, 94, 164, 5) + nCoast * 0.55
  let dEastBay = distBox(x, z, 122, 34, 164, 164, 4) + nCoast * 0.55
  let dSouthShore = distBox(x, z, 90, 146, 164, 164, 4) + nCoast * 0.5
  let dRichmondNorth = distBox(x, z, 126, -4, 164, 40, 4) + nCoast * 0.5
  let dTreasureIsle = distEllipse(x, z, 101.5, 69, 4.2, 3.4, 0, nFine * 0.05)
  let dAlcatraz = distEllipse(x, z, 72, 49, 2.2, 1.4, -0.2, nFine * 0.05)

  // Flat Golden Gate Bridge approach tips.
  let dBridgeMarin = distBox(x, z, 44.5, 36, 49.5, 45.5, 0.8)
  let dBridgeSF = distBox(x, z, 44.5, 56.5, 49.5, 66, 0.8)

  let dLandWest = min(min(dMarin, dSFNorth), dSFSouth)
  let dLandEast = min(min(dEastBay, dSouthShore), dRichmondNorth)
  let dLandIsles = min(min(dTreasureIsle, dAlcatraz), min(dBridgeMarin, dBridgeSF))
  let dLand = min(min(dLandWest, dLandEast), dLandIsles)

  var dSea = min(min(dPacific, dGoldenGate), dCentralBay)
  dSea = max(dSea, -dLand)

  // Keep the Golden Gate strait channel open across x = 40..54, z = 47.4..54.6.
  let dStraitCut = distBox(x, z, 32, 47.4, 58, 54.6, 0.5)
  dSea = min(dSea, dStraitCut)

  // Lake Merced (SW SF) and Lake Merritt (Oakland).
  let dMerced = distEllipse(x, z, 41.5, 118, 2.3, 3.6, 0.15, nFine * 0.05)
  let dMerritt = distEllipse(x, z, 134, 62, 2.6, 2.2, 0.3, nFine * 0.05)
  let dLake = min(dMerced, dMerritt)

  let w = pickWater(
    WaterCandidate(d: dSea, kind: 2),
    WaterCandidate(d: dLake, kind: 3)
  )

  if w.d < 0.39 {
    return TerrainSample(d: w.d, kind: w.kind, h: 0.0)
  }

  var h = 0.0

  // Marin Headlands and Mt. Tamalpais (bridge corridor x 44..50, z 35..46 stays flat).
  let dTam = distSegment(x, z, 32, 10, 44, 24)
  let dHeadlands = distSegment(x, z, 31, 30, 39, 41)
  let envMarin = max(smoothstep(10.5, 0, dTam), smoothstep(6.2, 0, dHeadlands) * 0.78)
  if envMarin > 0.0 {
    let bridgeMask = smoothstep(2.2, 5.2, abs(x - 47.0))
    let marinMask = (z > 33.0 && x > 42.0 && x < 52.0) ? bridgeMask : 1.0
    h = max(h, marinMask * envMarin * (1.5 + 5.2 * ridged(x * 0.085, z * 0.085, 4, 233)))
  }

  // Twin Peaks / Mount Sutro / Mount Davidson in central SF.
  let dTwinPeaks = distSegment(x, z, 53, 88, 57, 97)
  let envTP = smoothstep(5.5, 0, dTwinPeaks)
  if envTP > 0.0 {
    h = max(h, envTP * (1.3 + 3.6 * ridged(x * 0.11, z * 0.11, 3, 241)))
  }

  // Lands End bluff at NW tip of SF (clear of bridge corridor x = 47).
  let dLandsEnd = distSegment(x, z, 39, 59, 42, 60)
  let envLE = smoothstep(2.2, 0, dLandsEnd)
  if envLE > 0.0 {
    h = max(h, envLE * (0.8 + 1.4 * fbm(x * 0.15, z * 0.15, 2, 251)))
  }

  // San Bruno Mountain south of SF Mission.
  let dSanBruno = distSegment(x, z, 60, 125, 68, 129)
  let envSB = smoothstep(5.0, 0, dSanBruno)
  if envSB > 0.0 {
    h = max(h, envSB * (1.2 + 3.1 * ridged(x * 0.095, z * 0.095, 3, 263)))
  }

  // Oakland / Berkeley Hills (x >= 146).
  let dEBHills = distSegment(x, z, 150, 44, 155, 134)
  let envEB = smoothstep(7.5, 0, dEBHills)
  if envEB > 0.0 {
    h = max(h, envEB * (1.4 + 4.8 * ridged(x * 0.08, z * 0.08, 4, 271)))
  }

  return TerrainSample(d: w.d, kind: w.kind, h: h)
}

// MARK: Seattle and Puget Sound

private let seaSound: [ChannelPoint] = [
  (39, -6, 14.5),
  (37, 36, 14),
  (38, 76, 14),
  (34, 118, 12.5),
  (30, 166, 13.5),
]

private let seaElliott: [ChannelPoint] = [
  (48, 84, 9.5),
  (60, 86, 9.0),
  (67, 89, 5.5),
]

private let seaDuwamish: [ChannelPoint] = [
  (68, 93, 2.2),
  (68, 128, 2.1),
  (73, 144, 1.9),
  (78, 164, 1.8),
]

private let seaSalmonBay: [ChannelPoint] = [
  (51, 55, 2.2),
  (63, 55.5, 2.0),
  (74, 57, 2.1),
]

private let seaMontlakeCut: [ChannelPoint] = [
  (86, 57, 1.9),
  (98, 56.5, 1.9),
  (112, 57, 2.2),
]

private let seaLakeWash: [ChannelPoint] = [
  (120, 14, 10.5),
  (121, 54, 11.5),
  (121, 96, 12.2),
  (120, 136, 10.5),
  (118, 148, 7.0),
]

private func seaTerrain(_ x: Double, _ z: Double) -> TerrainSample {
  let nCoast = (fbm(x * 0.065, z * 0.065, 3, 307) - 0.5) * 2.0
  let nFine = (fbm(x * 0.16, z * 0.16, 2, 317) - 0.5) * 0.65

  // Puget Sound N-S corridor (kind = 2).
  let dSound = distChannel(x, z, seaSound) + nCoast * 0.85

  // Elliott Bay cutting east into Downtown Seattle (kind = 2).
  let dElliott = distChannel(x, z, seaElliott) + nFine * 0.45

  let dKitsap = distBox(x, z, -4, 4, 23, 154, 4.5) + nCoast * 0.6
  let dWestSeattle = distBox(x, z, 43.5, 97, 63, 148, 4.5) + nCoast * 0.45
  let dSeattleMain = distBox(x, z, 55, -4, 164, 164, 4) + nCoast * 0.55
  let dSouthLink = distBox(x, z, 48, 134, 72, 164, 3)

  // Carve Elliott Bay into the mainland after defining the two peninsulas.
  let dPeninsulas = min(min(dKitsap, dWestSeattle), min(dSeattleMain, dSouthLink))
  let shore = max(dSound, -dPeninsulas)
  let dSea = min(shore, dElliott)

  // Artificial Duwamish Waterway (kind = 1).
  let dDuwamish = distChannel(x, z, seaDuwamish)

  // Artificial Ship Canal / Salmon Bay / Montlake Cut (kind = 1).
  let dSalmonBay = distChannel(x, z, seaSalmonBay)
  let dMontlakeCut = distChannel(x, z, seaMontlakeCut)
  let dRiver = min(min(dDuwamish, dSalmonBay), dMontlakeCut)

  // Lake Union (kind = 3).
  let dLakeUnion = distEllipse(x, z, 80, 58.5, 7.2, 6.2, 0.1, nFine * 0.05)

  // Lake Washington (kind = 3) with Mercer Island carved inside.
  let dLakeWashRaw = distChannel(x, z, seaLakeWash) + nCoast * 0.65
  let dMercer = distBox(x, z, 117.5, 84, 124.5, 108, 3.2) + nFine * 0.35
  let dLakeWash = max(dLakeWashRaw, -dMercer)

  // Green Lake in North Seattle (kind = 3).
  let dGreenLake = distEllipse(x, z, 82, 33, 3.4, 2.5, -0.2, nFine * 0.05)

  let dLake = min(min(dLakeUnion, dLakeWash), dGreenLake)

  let w = pickWater(
    WaterCandidate(d: dRiver, kind: 1),
    WaterCandidate(d: dSea, kind: 2),
    WaterCandidate(d: dLake, kind: 3)
  )

  if w.d < 0.39 {
    return TerrainSample(d: w.d, kind: w.kind, h: 0.0)
  }

  var h = 0.0

  // Queen Anne / Magnolia gentle ridge.
  let dQueenAnne = distSegment(x, z, 60, 63, 66, 67)
  let envQA = smoothstep(3.8, 0, dQueenAnne)
  if envQA > 0.0 {
    h = max(h, envQA * (0.9 + 1.8 * fbm(x * 0.13, z * 0.13, 3, 331)))
  }

  // Capitol Hill / First Hill crest (clear of SR-520 z = 62 and I-90 z = 94).
  let dCapHill = distSegment(x, z, 95, 73, 98, 85)
  let envCap = smoothstep(4.2, 0, dCapHill)
  if envCap > 0.0 {
    h = max(h, envCap * (0.95 + 2.0 * fbm(x * 0.12, z * 0.12, 3, 337)))
  }

  // Beacon Hill ridge south of I-90.
  let dBeacon = distSegment(x, z, 88, 108, 92, 126)
  let envBeacon = smoothstep(4.8, 0, dBeacon)
  if envBeacon > 0.0 {
    h = max(h, envBeacon * (0.9 + 1.9 * fbm(x * 0.11, z * 0.11, 3, 347)))
  }

  // West Seattle ridge south of bridge corridor z = 104.
  let dWSHill = distSegment(x, z, 49, 116, 54, 128)
  let envWS = smoothstep(4.5, 0, dWSHill)
  if envWS > 0.0 {
    h = max(h, envWS * (1.0 + 1.7 * fbm(x * 0.12, z * 0.12, 3, 353)))
  }

  // Kitsap / Olympic foothills on far west.
  let dKitsapHills = distSegment(x, z, 6, 16, 10, 142)
  let envKit = smoothstep(7.2, 0, dKitsapHills)
  if envKit > 0.0 {
    h = max(h, envKit * (1.4 + 4.4 * ridged(x * 0.08, z * 0.08, 4, 367)))
  }

  // Cascade foothills along far eastern edge.
  let dCascades = distSegment(x, z, 155, 10, 156, 148)
  let envCas = smoothstep(5.5, 0, dCascades)
  if envCas > 0.0 {
    h = max(h, envCas * (1.6 + 5.2 * ridged(x * 0.075, z * 0.075, 4, 379)))
  }

  return TerrainSample(d: w.d, kind: w.kind, h: h)
}

// MARK: Los Angeles Basin

private let laRiver: [ChannelPoint] = [
  (30, 13, 2.0),
  (58, 14, 2.2),
  (82, 16, 2.3),
  (87, 30, 2.4),
  (88, 52, 2.6),
  (88, 82, 2.7),
  (83, 110, 2.8),
  (81, 131, 3.2),
]

private func laTerrain(_ x: Double, _ z: Double) -> TerrainSample {
  let nCoast = (fbm(x * 0.06, z * 0.06, 3, 401) - 0.5) * 2.1
  let nFine = (fbm(x * 0.16, z * 0.16, 2, 409) - 0.5) * 0.65

  // LA River (kind = 1).
  let dRiver = distChannel(x, z, laRiver) + nFine * 0.35

  // Santa Monica Bay and Pacific Ocean (kind = 2).
  let coastX: Double
  if z < 46.0 {
    coastX = 12.0 - (46.0 - z) * 0.4
  } else {
    let u = clamp((z - 46.0) / 72.0, 0.0, 1.0)
    coastX = 14.0 + 26.0 * pow(u, 0.72) + sin(u * .pi) * 2.2
  }
  let dSMB = (x - (coastX + nCoast * 0.75)) * 0.92

  let southZ = 134.0 + 22.0 * smoothstep(90, 152, x) + nCoast * 0.85
  let dSouthOcean = (southZ - z) * 0.92

  let dHarborBay = distBox(x, z, 54, 130, 94, 158, 3) + nFine * 0.35
  let dMarina = distEllipse(x, z, 32, 79, 3.4, 2.2, 0.1, nFine * 0.04)

  var dSea = min(min(dSMB, dSouthOcean), min(dHarborBay, dMarina))

  let dMalibu = distBox(x, z, -4, -4, 38, 43, 4) + nCoast * 0.5
  let dPV = distEllipse(x, z, 46, 127, 9.5, 8.5, -0.25, nCoast * 0.05)
  let dTerminal = distBox(x, z, 66, 131, 80, 136, 1.2)
  let dSanPedroLand = distBox(x, z, 48, 122, 60, 136, 2)
  let dLongBeachLand = distBox(x, z, 86, 124, 106, 137, 2)

  let dLand = min(min(min(dMalibu, dPV), dTerminal), min(dSanPedroLand, dLongBeachLand))
  dSea = max(dSea, -dLand)

  // Echo Park / Silver Lake reservoir (kind = 3).
  let dEchoLake = distEllipse(x, z, 76, 54, 2.4, 2.1, 0.15, nFine * 0.04)

  let w = pickWater(
    WaterCandidate(d: dRiver, kind: 1),
    WaterCandidate(d: dSea, kind: 2),
    WaterCandidate(d: dEchoLake, kind: 3)
  )

  if w.d < 0.39 {
    return TerrainSample(d: w.d, kind: w.kind, h: 0.0)
  }

  var h = 0.0

  // Santa Monica Mountains / Hollywood Hills (Cahuenga Pass x 73..83 stays flat).
  let dSMMtn = distSegment(x, z, 10, 31, 66, 25)
  let envSMM = smoothstep(7.5, 0, dSMMtn)
  if envSMM > 0.0 {
    let passMask = smoothstep(73, 67, x)
    h = max(h, passMask * envSMM * (1.2 + 4.0 * ridged(x * 0.085, z * 0.085, 4, 421)))
  }

  // San Gabriel Mountains along northern/northeastern edge.
  let dSGMtn = distSegment(x, z, 95, 16, 154, 18)
  let envSGM = smoothstep(13.5, 0, dSGMtn)
  if envSGM > 0.0 {
    h = max(h, envSGM * (2.0 + 7.5 * ridged(x * 0.072, z * 0.072, 4, 433)))
  }

  // Palos Verdes Peninsula coastal hills.
  let dPVHill = distSegment(x, z, 42, 126, 49, 130)
  let envPV = smoothstep(4.2, 0, dPVHill)
  if envPV > 0.0 {
    h = max(h, envPV * (1.1 + 2.2 * fbm(x * 0.12, z * 0.12, 3, 443)))
  }

  return TerrainSample(d: w.d, kind: w.kind, h: h)
}

// MARK: Presets and Lookup

let geographies: [String: GeographyDef] = [
  "nyc": GeographyDef(
    name: "New York City",
    center: GridPoint(80, 96),
    description:
      "Slender Manhattan island with Central Park, flanked by the Hudson and East Rivers, Upper New York Harbor, New Jersey, Brooklyn, Queens, the Bronx, and Staten Island.",
    places: [
      GeographyPlace("Lower & Midtown Manhattan", 80, 96, 1.0),
      GeographyPlace("Central Park", 80, 62, 0.9),
      GeographyPlace("Brooklyn & East River", 106, 102, 0.82),
      GeographyPlace("New York Harbor & Narrows", 74, 124, 0.72),
    ],
    grids: [
      GeographyGrid(72, 38, 88, 50, 4, 4),
      GeographyGrid(72, 52, 75, 72, 3, 4),
      GeographyGrid(84, 52, 88, 72, 4, 4),
      GeographyGrid(72, 74, 88, 108, 4, 4),
      GeographyGrid(102, 48, 142, 88, 5, 5),
      GeographyGrid(100, 92, 142, 130, 5, 5),
      GeographyGrid(24, 52, 58, 112, 5, 5),
      GeographyGrid(88, 6, 126, 13, 5, 4),
    ],
    roads: [
      GeographySegment(52, 34, 86, 34),
      GeographySegment(50, 86, 88, 86),
      GeographySegment(50, 104, 88, 104),
      GeographySegment(80, 74, 112, 74),
      GeographySegment(80, 96, 112, 96),
      GeographySegment(78, 106, 112, 106),
      GeographySegment(52, 132, 104, 132),
      GeographySegment(74, 34, 74, 108),
      GeographySegment(86, 24, 86, 108),
      GeographySegment(82, 10, 82, 34),
    ],
    rails: [
      GeographySegment(32, 92, 80, 92),
      GeographySegment(80, 20, 80, 108),
      GeographySegment(80, 80, 128, 80),
      GeographySegment(80, 102, 124, 102),
    ],
    park: GeographySegment(76, 52, 83, 72)
  ),
  "sf": GeographyDef(
    name: "San Francisco Bay",
    center: GridPoint(76, 70),
    description:
      "Hilly San Francisco peninsula and Golden Gate strait with a flat bridge corridor to Marin, Golden Gate Park, Treasure Island, the Bay Bridge, and the East Bay plain.",
    places: [
      GeographyPlace("Downtown SF & Embarcadero", 76, 70, 1.0),
      GeographyPlace("Golden Gate Bridge", 47, 51, 0.85),
      GeographyPlace("Golden Gate Park", 47, 79, 0.9),
      GeographyPlace("Oakland & East Bay", 128, 72, 0.8),
    ],
    grids: [
      GeographyGrid(65, 60, 81, 82, 4, 4),
      GeographyGrid(65, 84, 81, 106, 4, 4),
      GeographyGrid(39, 64, 60, 74, 4, 4),
      GeographyGrid(39, 84, 46, 112, 4, 5),
      GeographyGrid(125, 50, 142, 92, 4, 5),
      GeographyGrid(125, 96, 142, 134, 5, 5),
      GeographyGrid(54, 16, 68, 34, 4, 4),
    ],
    roads: [
      GeographySegment(47, 36, 47, 66),
      GeographySegment(80, 69, 126, 69),
      GeographySegment(84, 116, 126, 116),
      GeographySegment(47, 66, 78, 66),
      GeographySegment(76, 60, 76, 114),
      GeographySegment(128, 44, 128, 138),
    ],
    rails: [
      GeographySegment(76, 68, 128, 68),
      GeographySegment(79, 62, 79, 144),
      GeographySegment(130, 44, 130, 140),
    ],
    park: GeographySegment(38, 76, 56, 81)
  ),
  "sea": GeographyDef(
    name: "Seattle & Puget Sound",
    center: GridPoint(76, 80),
    description:
      "Puget Sound and Elliott Bay framing downtown Seattle, connected by the Ship Canal and Duwamish Waterway to Lake Union, Lake Washington, Mercer Island, and West Seattle.",
    places: [
      GeographyPlace("Downtown Seattle & Elliott Bay", 76, 80, 1.0),
      GeographyPlace("Lake Union & Ship Canal", 80, 59, 0.9),
      GeographyPlace("West Seattle", 52, 104, 0.85),
      GeographyPlace("Lake Washington & Bellevue", 124, 80, 0.72),
    ],
    grids: [
      GeographyGrid(73, 69, 89, 91, 4, 4),
      GeographyGrid(73, 96, 82, 132, 4, 5),
      GeographyGrid(64, 22, 104, 50, 5, 5),
      GeographyGrid(46, 99, 60, 110, 4, 4),
      GeographyGrid(137, 46, 148, 120, 4, 5),
      GeographyGrid(15, 40, 21, 100, 3, 5),
    ],
    roads: [
      GeographySegment(48, 104, 84, 104),
      GeographySegment(90, 94, 144, 94),
      GeographySegment(92, 62, 144, 62),
      GeographySegment(76, 44, 76, 72),
      GeographySegment(88, 46, 88, 70),
      GeographySegment(78, 70, 78, 130),
    ],
    rails: [
      GeographySegment(78, 28, 78, 136),
      GeographySegment(80, 92, 144, 92),
      GeographySegment(52, 106, 80, 106),
    ],
    park: GeographySegment(95, 60, 103, 66)
  ),
  "la": GeographyDef(
    name: "Los Angeles Basin",
    center: GridPoint(82, 66),
    description:
      "Expansive coastal basin bordered by Santa Monica Bay, Palos Verdes, and the San Pedro harbors, crossed by the Los Angeles River below the Santa Monica and San Gabriel Mountains.",
    places: [
      GeographyPlace("Downtown LA & LA River", 82, 66, 1.0),
      GeographyPlace("Santa Monica Bay", 34, 66, 0.85),
      GeographyPlace("San Pedro & Long Beach Harbor", 72, 132, 0.82),
      GeographyPlace("Hollywood & Griffith Park", 70, 42, 0.85),
    ],
    grids: [
      GeographyGrid(72, 58, 84, 78, 4, 4),
      GeographyGrid(38, 52, 68, 74, 5, 5),
      GeographyGrid(42, 82, 78, 114, 6, 6),
      GeographyGrid(92, 46, 138, 118, 6, 6),
      GeographyGrid(24, 7, 72, 17, 5, 4),
      GeographyGrid(86, 122, 118, 130, 5, 4),
    ],
    roads: [
      GeographySegment(34, 62, 124, 62),
      GeographySegment(38, 96, 124, 96),
      GeographySegment(76, 10, 76, 126),
      GeographySegment(56, 133, 92, 133),
      GeographySegment(72, 50, 108, 50),
      GeographySegment(72, 74, 108, 74),
    ],
    rails: [
      GeographySegment(32, 64, 122, 64),
      GeographySegment(74, 10, 74, 126),
      GeographySegment(44, 94, 118, 94),
    ],
    park: GeographySegment(66, 38, 76, 44)
  ),
]

enum Geography {
  static let orderedIds: [String] = ["nyc", "sf", "sea", "la"]

  static func contains(_ id: String) -> Bool {
    geographies[id] != nil
  }

  static func sample(_ id: String, _ x: Double, _ z: Double) -> TerrainSample {
    switch id {
    case "nyc": return nycTerrain(x, z)
    case "sf": return sfTerrain(x, z)
    case "sea": return seaTerrain(x, z)
    case "la": return laTerrain(x, z)
    default:
      preconditionFailure("Unknown geography: \(id)")
    }
  }
}
