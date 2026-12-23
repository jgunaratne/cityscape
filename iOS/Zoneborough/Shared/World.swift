import Foundation

// Precomputed 0.5-tile grid matching terrain vertices [-0.5 .. kGridN - 0.5].
let GRID_SIDE: Int = kGridN * 2 + 1

private let kHillThreshold: Double = 0.04
private let kMountainThreshold: Double = 4.5
private let kGridMaxCoord: Double = Double(kGridN) - 0.5

// MARK: Noise and Distance Helpers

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

// MARK: Default Azure Terrain Math

func river(_ x: Double) -> Double {
  let mid = Double(kGridMid)
  let t = x - mid
  let s = sin(0.095 * t)
  return mid
    + 7.4
    + 0.98 * sin(0.29 * t)
    - 0.3 * sin(0.65 * t)
    - 0.065 * t
    + 4.0 * s * s * s
}

func riverF(_ x: Float) -> Float {
  Float(river(Double(x)))
}

private func bankRiver(_ x: Double, _ z: Double) -> Double {
  let t = x - Double(kGridMid)
  let width = 2.47 + 0.44 * cos(0.4 * t) + 0.16 * sin(t * 1.57)
  return abs(z - river(x)) - width
}

private func bankSea(_ x: Double, _ z: Double) -> Double {
  let n = (fbm(x * 0.045, z * 0.045, 3, 211) - 0.5) * 7.5
  let u = clamp((x - 32.0) / 128.0, 0.0, 1.0)
  let coastZ = 159.0 - 43.0 * pow(u, 1.15) + 3.4 * sin(x * 0.085) + n
  let dCoast = (coastZ - z) * 0.89
  let dIsle =
    hypot((x - 144.0) * 0.85, z - 144.0) - (3.6 + 1.4 * fbm(x * 0.2, z * 0.2, 2, 313))
  return max(dCoast, -dIsle)
}

private func lakeDist(
  _ x: Double,
  _ z: Double,
  _ cx: Double,
  _ cz: Double,
  _ rx: Double,
  _ rz: Double,
  _ angle: Double,
  _ seed: Int
) -> Double {
  let dx = x - cx
  let dz = z - cz
  let c = cos(angle)
  let s = sin(angle)
  let lx = (dx * c + dz * s) / rx
  let lz = (-dx * s + dz * c) / rz
  let warp = (fbm(x * 0.11, z * 0.11, 3, seed) - 0.5) * 0.45
  return (hypot(lx, lz) - (1.0 + warp)) * min(rx, rz)
}

private func bankLakes(_ x: Double, _ z: Double) -> Double {
  let d1 = lakeDist(x, z, 22, 68, 6.8, 4.8, 0.35, 401)
  let d2 = lakeDist(x, z, 136, 40, 7.6, 5.2, -0.4, 503)
  let d3 = lakeDist(x, z, 46, 122, 6.6, 4.8, 0.25, 607)
  return min(min(d1, d2), d3)
}

private func computeBank(_ x: Double, _ z: Double) -> TerrainSample {
  let dr = bankRiver(x, z)
  let ds = bankSea(x, z)
  let dl = bankLakes(x, z)
  if dr <= ds && dr <= dl { return TerrainSample(d: dr, kind: 1, h: 0.0) }
  if ds <= dl { return TerrainSample(d: ds, kind: 2, h: 0.0) }
  return TerrainSample(d: dl, kind: 3, h: 0.0)
}

private func hillRaw(_ x: Double, _ z: Double) -> Double {
  // NW mountain range framing the initial 3D view, plus forested foothill spur.
  let d1 = distSegment(x, z, 4, 50, 18, 32)
  let d2 = distSegment(x, z, 18, 32, 33, 17)
  let d3 = distSegment(x, z, 33, 17, 48, 3)
  let dSpine = min(min(d1, d2), d3)
  let warp = (fbm(x * 0.065, z * 0.065, 3, 701) - 0.5) * 6.5
  let dw = dSpine + warp

  let dSpur = distSegment(x, z, 51, 34, 56, 49) + warp * 0.6
  let spurEnv = smoothstep(10.5, 0, dSpur)

  let hillEnv = max(smoothstep(17.5, 0, dw), spurEnv * 0.78)
  let mtnEnv = smoothstep(11.8, 0, dw)

  var h = 0.0
  if hillEnv > 0.0 {
    let baseHills = hillEnv * (1.2 + 2.4 * fbm(x * 0.08, z * 0.08, 4, 809))
    let peaks = pow(mtnEnv, 1.3) * (2.8 + 9.5 * ridged(x * 0.072, z * 0.072, 4, 911))
    h = baseHills + peaks
  }

  // Secondary gentle forested hills in the SW.
  let dSW =
    distSegment(x, z, 8, 116, 22, 130) + (fbm(x * 0.075, z * 0.075, 3, 1013) - 0.5) * 5.0
  let swEnv = smoothstep(13.5, 0, dSW)
  if swEnv > 0.0 {
    h = max(h, swEnv * (1.0 + 3.5 * fbm(x * 0.085, z * 0.085, 4, 1103)))
  }

  return h
}

private func computeElevation(_ x: Double, _ z: Double, _ bInfo: TerrainSample) -> Double {
  let d = bInfo.d
  if d < 0.49 {
    let deep = bInfo.kind == 2 ? -1.15 : -0.55
    return max(deep, (d - 0.49) * 0.49)
  }
  return hillRaw(x, z) * smoothstep(0.4, 2.5, d)
}

private func sampleTerrain(id: String, isAzure: Bool, x: Double, z: Double) -> TerrainSample {
  isAzure ? computeBank(x, z) : Geography.sample(id, x, z)
}

private func sampleHeight(
  isAzure: Bool,
  x: Double,
  z: Double,
  info: TerrainSample
) -> Double {
  if isAzure || info.d < 0.49 {
    return computeElevation(x, z, info)
  }
  return max(0.0, info.h) * smoothstep(0.4, 2.5, info.d)
}

private func sampleGrid(_ grid: [Float], _ x: Double, _ z: Double) -> Double {
  let gx = (x + 0.5) * 2.0
  let gz = (z + 0.5) * 2.0
  let ixFloor = floor(gx)
  let izFloor = floor(gz)
  let ix = Int(ixFloor)
  let iz = Int(izFloor)
  let fx = gx - ixFloor
  let fz = gz - izFloor
  if fx == 0.0 && fz == 0.0 {
    return Double(grid[iz * GRID_SIDE + ix])
  }
  let ix1 = ix + 1 < GRID_SIDE ? ix + 1 : ix
  let iz1 = iz + 1 < GRID_SIDE ? iz + 1 : iz
  let a = Double(grid[iz * GRID_SIDE + ix])
  let b = Double(grid[iz * GRID_SIDE + ix1])
  let c = Double(grid[iz1 * GRID_SIDE + ix])
  let d = Double(grid[iz1 * GRID_SIDE + ix1])
  return a + (b - a) * fx + (c - a) * fz + (a - b - c + d) * fx * fz
}

// MARK: Terrain

final class Terrain {
  let id: String
  let BANK_GRID: [Float]
  let ELEV_GRID: [Float]
  let RUGGED_GRID: [UInt8]
  let center: GridPoint?

  private let waterKind: [UInt8]
  private let isAzureTerrain: Bool

  fileprivate init(
    id: String,
    bankGrid: [Float],
    elevGrid: [Float],
    ruggedGrid: [UInt8],
    waterKind: [UInt8],
    center: GridPoint?
  ) {
    self.id = id
    self.BANK_GRID = bankGrid
    self.ELEV_GRID = elevGrid
    self.RUGGED_GRID = ruggedGrid
    self.waterKind = waterKind
    self.center = center
    self.isAzureTerrain = (id == "azure")
  }

  func bank(_ x: Double, _ z: Double) -> Double {
    if x >= -0.5 && x <= kGridMaxCoord && z >= -0.5 && z <= kGridMaxCoord {
      return sampleGrid(BANK_GRID, x, z)
    }
    return sampleTerrain(id: id, isAzure: isAzureTerrain, x: x, z: z).d
  }

  func bank(_ x: Int, _ z: Int) -> Double {
    if x >= 0 && x < kGridN && z >= 0 && z < kGridN {
      return Double(BANK_GRID[(z * 2 + 1) * GRID_SIDE + (x * 2 + 1)])
    }
    return sampleTerrain(id: id, isAzure: isAzureTerrain, x: Double(x), z: Double(z)).d
  }

  func bankF(_ x: Float, _ z: Float) -> Float {
    Float(bank(Double(x), Double(z)))
  }

  func water(_ x: Double, _ z: Double) -> Bool {
    bank(x, z) < 0.39
  }

  func water(_ x: Int, _ z: Int) -> Bool {
    bank(x, z) < 0.39
  }

  func waterF(_ x: Float, _ z: Float) -> Bool {
    bank(Double(x), Double(z)) < 0.39
  }

  func elevation(_ x: Double, _ z: Double) -> Double {
    if x >= -0.5 && x <= kGridMaxCoord && z >= -0.5 && z <= kGridMaxCoord {
      return sampleGrid(ELEV_GRID, x, z)
    }
    let info = sampleTerrain(id: id, isAzure: isAzureTerrain, x: x, z: z)
    return sampleHeight(isAzure: isAzureTerrain, x: x, z: z, info: info)
  }

  func elevation(_ x: Int, _ z: Int) -> Double {
    if x >= 0 && x < kGridN && z >= 0 && z < kGridN {
      return Double(ELEV_GRID[(z * 2 + 1) * GRID_SIDE + (x * 2 + 1)])
    }
    let dx = Double(x)
    let dz = Double(z)
    let info = sampleTerrain(id: id, isAzure: isAzureTerrain, x: dx, z: dz)
    return sampleHeight(isAzure: isAzureTerrain, x: dx, z: dz, info: info)
  }

  func elevationF(_ x: Float, _ z: Float) -> Float {
    Float(elevation(Double(x), Double(z)))
  }

  func heightF(_ x: Float, _ z: Float) -> Float {
    Float(elevation(Double(x), Double(z)))
  }

  func rugged(_ x: Double, _ z: Double) -> Bool {
    if water(x, z) { return false }
    let n = Double(kGridN)
    if x >= 0.0 && x < n && z >= 0.0 && z < n && x == floor(x) && z == floor(z) {
      return RUGGED_GRID[Int(z) * kGridN + Int(x)] == 1
    }
    if elevation(x, z) >= kMountainThreshold { return true }
    // Check immediate slope edges around arbitrary points.
    return elevation(x - 0.5, z) >= kMountainThreshold
      || elevation(x + 0.5, z) >= kMountainThreshold
      || elevation(x, z - 0.5) >= kMountainThreshold
      || elevation(x, z + 0.5) >= kMountainThreshold
  }

  func rugged(_ x: Int, _ z: Int) -> Bool {
    if water(x, z) { return false }
    if x >= 0 && x < kGridN && z >= 0 && z < kGridN {
      return RUGGED_GRID[z * kGridN + x] == 1
    }
    return rugged(Double(x), Double(z))
  }

  func ruggedF(_ x: Float, _ z: Float) -> Bool {
    rugged(Double(x), Double(z))
  }

  func terrainName(_ x: Double, _ z: Double) -> String {
    if water(x, z) {
      let kind: Int
      if x >= -0.5 && x <= kGridMaxCoord && z >= -0.5 && z <= kGridMaxCoord {
        let ix = clamp(Int(floor((x + 0.5) * 2.0 + 0.5)), 0, GRID_SIDE - 1)
        let iz = clamp(Int(floor((z + 0.5) * 2.0 + 0.5)), 0, GRID_SIDE - 1)
        kind = Int(waterKind[iz * GRID_SIDE + ix])
      } else {
        kind = sampleTerrain(id: id, isAzure: isAzureTerrain, x: x, z: z).kind
      }
      return kind == 1 ? "River" : (kind == 2 ? "Sea" : "Lake")
    }
    let elev = elevation(x, z)
    if elev >= kMountainThreshold { return "Mountain" }
    if elev > kHillThreshold { return "Hills" }
    return "Plain"
  }

  func terrainName(_ x: Int, _ z: Int) -> String {
    terrainName(Double(x), Double(z))
  }
}

// MARK: Terrain Cache and Lookup

// Terrain templates are cached per region landscape. Simulation callers keep
// the instance on their city, so concurrent rooms never share an active map.
private let terrainCacheLock = NSLock()
private var terrainCache: [String: Terrain] = [:]

private func buildTerrain(id: String) -> Terrain {
  let isAzure = (id == "azure")
  let count = GRID_SIDE * GRID_SIDE
  var bankGrid = [Float](repeating: 0, count: count)
  var elevGrid = [Float](repeating: 0, count: count)
  var waterKind = [UInt8](repeating: 0, count: count)  // 1=River, 2=Sea, 3=Lake

  for iz in 0..<GRID_SIDE {
    let z = Double(iz) * 0.5 - 0.5
    let row = iz * GRID_SIDE
    for ix in 0..<GRID_SIDE {
      let x = Double(ix) * 0.5 - 0.5
      let info = sampleTerrain(id: id, isAzure: isAzure, x: x, z: z)
      let idx = row + ix
      bankGrid[idx] = Float(info.d)
      waterKind[idx] = UInt8(info.kind)
      elevGrid[idx] = Float(sampleHeight(isAzure: isAzure, x: x, z: z, info: info))
    }
  }

  var ruggedGrid = [UInt8](repeating: 0, count: kGridLen)
  for tz in 0..<kGridN {
    for tx in 0..<kGridN {
      let centerIdx = (tz * 2 + 1) * GRID_SIDE + (tx * 2 + 1)
      if Double(bankGrid[centerIdx]) < 0.39 { continue }
      var maxH: Float = 0
      for dz in 0...2 {
        let r = (tz * 2 + dz) * GRID_SIDE
        for dx in 0...2 {
          let h = elevGrid[r + tx * 2 + dx]
          if h > maxH { maxH = h }
        }
      }
      if Double(maxH) >= kMountainThreshold {
        ruggedGrid[tz * kGridN + tx] = 1
      }
    }
  }

  return Terrain(
    id: id,
    bankGrid: bankGrid,
    elevGrid: elevGrid,
    ruggedGrid: ruggedGrid,
    waterKind: waterKind,
    center: geographies[id]?.center
  )
}

func isValidTerrainId(_ id: String) -> Bool {
  id == "azure" || Geography.contains(id)
}

func terrainFor(_ id: String = "azure") -> Terrain {
  terrainCacheLock.lock()
  if let cached = terrainCache[id] {
    terrainCacheLock.unlock()
    return cached
  }
  terrainCacheLock.unlock()

  precondition(isValidTerrainId(id), "Unknown terrain: \(id)")
  let terrain = buildTerrain(id: id)

  terrainCacheLock.lock()
  if let existing = terrainCache[id] {
    terrainCacheLock.unlock()
    return existing
  }
  terrainCache[id] = terrain
  terrainCacheLock.unlock()
  return terrain
}

func terrainOf(_ city: City?) -> Terrain {
  if let city = city {
    return city.terrain
  }
  return terrainFor("azure")
}
