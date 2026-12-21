import Foundation
import Metal
import simd

// MARK: Vertex and Mesh Containers

/// Standard mesh vertex (48-byte stride due to 16-byte SIMD3<Float> alignment).
/// Always bind using `MemoryLayout<VertexPNU>.offset(of:)` and `.stride` (or `makeVertexDescriptor`).
struct VertexPNU {
  var position: SIMD3<Float>
  var normal: SIMD3<Float>
  var uv: SIMD2<Float>

  static func makeVertexDescriptor(bufferIndex: Int = 0) -> MTLVertexDescriptor {
    let desc = MTLVertexDescriptor()
    desc.attributes[0].format = .float3
    desc.attributes[0].offset = MemoryLayout<VertexPNU>.offset(of: \.position) ?? 0
    desc.attributes[0].bufferIndex = bufferIndex
    desc.attributes[1].format = .float3
    desc.attributes[1].offset = MemoryLayout<VertexPNU>.offset(of: \.normal) ?? 16
    desc.attributes[1].bufferIndex = bufferIndex
    desc.attributes[2].format = .float2
    desc.attributes[2].offset = MemoryLayout<VertexPNU>.offset(of: \.uv) ?? 32
    desc.attributes[2].bufferIndex = bufferIndex
    desc.layouts[bufferIndex].stride = MemoryLayout<VertexPNU>.stride
    desc.layouts[bufferIndex].stepRate = 1
    desc.layouts[bufferIndex].stepFunction = .perVertex
    return desc
  }
}

struct MeshBuffers {
  let vertexBuffer: MTLBuffer
  let indexBuffer: MTLBuffer
  let indexCount: Int
  let vertexCount: Int
}

struct MeshData {
  var vertices: [VertexPNU]
  var indices: [UInt32]

  func makeMTLBuffers(device: MTLDevice, label: String? = nil) -> MeshBuffers? {
    guard !vertices.isEmpty, !indices.isEmpty else { return nil }
    let vBytes = vertices.count * MemoryLayout<VertexPNU>.stride
    let iBytes = indices.count * MemoryLayout<UInt32>.stride
    guard
      let vb = vertices.withUnsafeBytes({ ptr in
        ptr.baseAddress.flatMap {
          device.makeBuffer(bytes: $0, length: vBytes, options: .storageModeShared)
        }
      }),
      let ib = indices.withUnsafeBytes({ ptr in
        ptr.baseAddress.flatMap {
          device.makeBuffer(bytes: $0, length: iBytes, options: .storageModeShared)
        }
      })
    else {
      return nil
    }
    if let label = label {
      vb.label = "\(label).vertices"
      ib.label = "\(label).indices"
    }
    return MeshBuffers(
      vertexBuffer: vb,
      indexBuffer: ib,
      indexCount: indices.count,
      vertexCount: vertices.count
    )
  }

  /// Computes area-weighted smooth normals across shared indexed vertices,
  /// matching Three.js `BufferGeometry.computeVertexNormals()` for indexed meshes.
  mutating func computeVertexNormals() {
    for i in vertices.indices {
      vertices[i].normal = Vec3(0, 0, 0)
    }
    let triCount = indices.count / 3
    for t in 0..<triCount {
      let ia = Int(indices[t * 3])
      let ib = Int(indices[t * 3 + 1])
      let ic = Int(indices[t * 3 + 2])
      let pa = vertices[ia].position
      let pb = vertices[ib].position
      let pc = vertices[ic].position
      let cb = pc - pb
      let ab = pa - pb
      let n = simd_cross(cb, ab)
      vertices[ia].normal += n
      vertices[ib].normal += n
      vertices[ic].normal += n
    }
    for i in vertices.indices {
      vertices[i].normal = vec3Normalize(vertices[i].normal)
    }
  }

  /// Unshares vertices per triangle and assigns each triangle's outward CCW face normal.
  mutating func computeFlatNormals() {
    let triCount = indices.count / 3
    var outVerts: [VertexPNU] = []
    var outIndices: [UInt32] = []
    outVerts.reserveCapacity(triCount * 3)
    outIndices.reserveCapacity(triCount * 3)
    for t in 0..<triCount {
      var va = vertices[Int(indices[t * 3])]
      var vb = vertices[Int(indices[t * 3 + 1])]
      var vc = vertices[Int(indices[t * 3 + 2])]
      let n = vec3Normalize(simd_cross(vb.position - va.position, vc.position - va.position))
      va.normal = n
      vb.normal = n
      vc.normal = n
      let base = UInt32(outVerts.count)
      outVerts.append(va)
      outVerts.append(vb)
      outVerts.append(vc)
      outIndices.append(base)
      outIndices.append(base + 1)
      outIndices.append(base + 2)
    }
    vertices = outVerts
    indices = outIndices
  }

  /// Scales positions and transforms normals by the inverse-transpose scale,
  /// matching Three.js `BufferGeometry.scale`.
  mutating func scale(_ sx: Float, _ sy: Float, _ sz: Float) {
    let s = Vec3(sx, sy, sz)
    let inv = Vec3(sx != 0 ? 1.0 / sx : 0, sy != 0 ? 1.0 / sy : 0, sz != 0 ? 1.0 / sz : 0)
    for i in vertices.indices {
      vertices[i].position *= s
      vertices[i].normal = vec3Normalize(vertices[i].normal * inv)
    }
  }

  /// Translates all vertex positions, matching Three.js `BufferGeometry.translate`.
  mutating func translate(_ tx: Float, _ ty: Float, _ tz: Float) {
    let offset = Vec3(tx, ty, tz)
    for i in vertices.indices {
      vertices[i].position += offset
    }
  }

  /// Rotates positions and normals about the X axis, matching Three.js `BufferGeometry.rotateX`.
  mutating func rotateX(_ angle: Float) {
    let c = cos(angle)
    let s = sin(angle)
    for i in vertices.indices {
      let p = vertices[i].position
      vertices[i].position = Vec3(p.x, p.y * c - p.z * s, p.y * s + p.z * c)
      let n = vertices[i].normal
      vertices[i].normal = vec3Normalize(Vec3(n.x, n.y * c - n.z * s, n.y * s + n.z * c))
    }
  }
}

// MARK: Tower Shape Constants and Namespace

enum TowerShapes {
  static let TWIST: Float = .pi / 3.0
  static let TAPER: Float = 0.32
  static let CUT: Float = 0.28

  static let keys: [String] = [
    "twistGlass",
    "twistGlassFar",
    "roundGlassFar",
    "taperGlass",
    "slopeGlass",
  ]

  static func roundFacade(_ segments: Int) -> MeshData {
    Primitives.roundFacade(segments)
  }

  static func makeAll() -> [String: MeshData] {
    Primitives.towerShapes()
  }
}

// MARK: Procedural Geometry Builders

enum Primitives {
  // MARK: Box

  /// Matches Three.js `BoxGeometry` with face order `+X, -X, +Y, -Y, +Z, -Z`,
  /// disjoint per-face vertices, UVs, and CCW outward-facing winding.
  static func box(
    width: Float = 1,
    height: Float = 1,
    depth: Float = 1,
    widthSegments: Int = 1,
    heightSegments: Int = 1,
    depthSegments: Int = 1
  ) -> MeshData {
    let ws = max(1, widthSegments)
    let hs = max(1, heightSegments)
    let ds = max(1, depthSegments)

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    var numberOfVertices: UInt32 = 0

    func buildPlane(
      _ u: Int,
      _ v: Int,
      _ w: Int,
      _ udir: Float,
      _ vdir: Float,
      _ planeWidth: Float,
      _ planeHeight: Float,
      _ planeDepth: Float,
      _ gridX: Int,
      _ gridY: Int
    ) {
      let segmentWidth = planeWidth / Float(gridX)
      let segmentHeight = planeHeight / Float(gridY)
      let widthHalf = planeWidth * 0.5
      let heightHalf = planeHeight * 0.5
      let depthHalf = planeDepth * 0.5
      let gridX1 = gridX + 1
      let gridY1 = gridY + 1
      var vertexCounter: UInt32 = 0

      for iy in 0..<gridY1 {
        let y = Float(iy) * segmentHeight - heightHalf
        for ix in 0..<gridX1 {
          let x = Float(ix) * segmentWidth - widthHalf

          var pos = Vec3(0, 0, 0)
          pos[u] = x * udir
          pos[v] = y * vdir
          pos[w] = depthHalf

          var norm = Vec3(0, 0, 0)
          norm[w] = planeDepth > 0 ? 1 : -1

          let uv = Vec2(Float(ix) / Float(gridX), 1.0 - Float(iy) / Float(gridY))
          vertices.append(VertexPNU(position: pos, normal: norm, uv: uv))
          vertexCounter += 1
        }
      }

      for iy in 0..<gridY {
        for ix in 0..<gridX {
          let a = numberOfVertices + UInt32(ix + gridX1 * iy)
          let b = numberOfVertices + UInt32(ix + gridX1 * (iy + 1))
          let c = numberOfVertices + UInt32((ix + 1) + gridX1 * (iy + 1))
          let d = numberOfVertices + UInt32((ix + 1) + gridX1 * iy)
          indices.append(a)
          indices.append(b)
          indices.append(d)
          indices.append(b)
          indices.append(c)
          indices.append(d)
        }
      }

      numberOfVertices += vertexCounter
    }

    buildPlane(2, 1, 0, -1, -1, depth, height, width, ds, hs)   // px
    buildPlane(2, 1, 0, 1, -1, depth, height, -width, ds, hs)   // nx
    buildPlane(0, 2, 1, 1, 1, width, depth, height, ws, ds)     // py
    buildPlane(0, 2, 1, 1, -1, width, depth, -height, ws, ds)   // ny
    buildPlane(0, 1, 2, 1, -1, width, height, depth, ws, hs)    // pz
    buildPlane(0, 1, 2, -1, -1, width, height, -depth, ws, hs)  // nz

    return MeshData(vertices: vertices, indices: indices)
  }

  // MARK: Rounded Box

  /// Matches Three.js `RoundedBoxGeometry(width, height, depth, segments, radius)`.
  static func roundedBox(
    width: Float = 1,
    height: Float = 1,
    depth: Float = 1,
    segments: Int = 2,
    radius: Float = 0.014
  ) -> MeshData {
    let segs = max(0, segments) * 2 + 1
    let r = min(min(width * 0.5, height * 0.5), min(depth * 0.5, radius))
    if segs == 1 {
      return box(width: width, height: height, depth: depth)
    }

    let base = box(
      width: 1,
      height: 1,
      depth: 1,
      widthSegments: segs,
      heightSegments: segs,
      depthSegments: segs
    )

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(base.indices.count)
    indices.reserveCapacity(base.indices.count)

    for (i, idx) in base.indices.enumerated() {
      vertices.append(base.vertices[Int(idx)])
      indices.append(UInt32(i))
    }

    let halfBox = Vec3(width, height, depth) * 0.5 - Vec3(repeating: r)
    let faceVerts = vertices.count / 6
    let halfSegmentSize = 0.5 / Float(segs)

    for i in vertices.indices {
      let pos = vertices[i].position
      var normal = pos
      normal.x -= signF(normal.x) * halfSegmentSize
      normal.y -= signF(normal.y) * halfSegmentSize
      normal.z -= signF(normal.z) * halfSegmentSize
      normal = vec3Normalize(normal)

      let newPos = Vec3(
        halfBox.x * signF(pos.x) + normal.x * r,
        halfBox.y * signF(pos.y) + normal.y * r,
        halfBox.z * signF(pos.z) + normal.z * r
      )

      let side = i / faceVerts
      let uv: Vec2
      switch side {
      case 0:  // right (+X)
        let dir = Vec3(1, 0, 0)
        uv = Vec2(
          roundedBoxUV(dir, normal, uvAxis: 2, projAxis: 1, radius: r, sideLength: depth),
          1.0 - roundedBoxUV(dir, normal, uvAxis: 1, projAxis: 2, radius: r, sideLength: height)
        )
      case 1:  // left (-X)
        let dir = Vec3(-1, 0, 0)
        uv = Vec2(
          1.0 - roundedBoxUV(dir, normal, uvAxis: 2, projAxis: 1, radius: r, sideLength: depth),
          1.0 - roundedBoxUV(dir, normal, uvAxis: 1, projAxis: 2, radius: r, sideLength: height)
        )
      case 2:  // top (+Y)
        let dir = Vec3(0, 1, 0)
        uv = Vec2(
          1.0 - roundedBoxUV(dir, normal, uvAxis: 0, projAxis: 2, radius: r, sideLength: width),
          roundedBoxUV(dir, normal, uvAxis: 2, projAxis: 0, radius: r, sideLength: depth)
        )
      case 3:  // bottom (-Y)
        let dir = Vec3(0, -1, 0)
        uv = Vec2(
          1.0 - roundedBoxUV(dir, normal, uvAxis: 0, projAxis: 2, radius: r, sideLength: width),
          1.0 - roundedBoxUV(dir, normal, uvAxis: 2, projAxis: 0, radius: r, sideLength: depth)
        )
      case 4:  // front (+Z)
        let dir = Vec3(0, 0, 1)
        uv = Vec2(
          1.0 - roundedBoxUV(dir, normal, uvAxis: 0, projAxis: 1, radius: r, sideLength: width),
          1.0 - roundedBoxUV(dir, normal, uvAxis: 1, projAxis: 0, radius: r, sideLength: height)
        )
      default:  // back (-Z)
        let dir = Vec3(0, 0, -1)
        uv = Vec2(
          roundedBoxUV(dir, normal, uvAxis: 0, projAxis: 1, radius: r, sideLength: width),
          1.0 - roundedBoxUV(dir, normal, uvAxis: 1, projAxis: 0, radius: r, sideLength: height)
        )
      }

      vertices[i] = VertexPNU(position: newPos, normal: normal, uv: uv)
    }

    return MeshData(vertices: vertices, indices: indices)
  }

  // MARK: Cylinder and Cone

  /// Matches Three.js `CylinderGeometry`.
  static func cylinder(
    radiusTop: Float = 0.5,
    radiusBottom: Float = 0.5,
    height: Float = 1,
    radialSegments: Int = 24,
    heightSegments: Int = 1,
    openEnded: Bool = false,
    thetaStart: Float = 0,
    thetaLength: Float = .pi * 2.0
  ) -> MeshData {
    let rSegs = max(3, radialSegments)
    let hSegs = max(1, heightSegments)
    let halfHeight = height * 0.5

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    var index: UInt32 = 0
    var indexArray: [[UInt32]] = []
    indexArray.reserveCapacity(hSegs + 1)

    let slope = height != 0 ? (radiusBottom - radiusTop) / height : 0

    for y in 0...hSegs {
      var indexRow: [UInt32] = []
      indexRow.reserveCapacity(rSegs + 1)
      let v = Float(y) / Float(hSegs)
      let radius = v * (radiusBottom - radiusTop) + radiusTop

      for x in 0...rSegs {
        let u = Float(x) / Float(rSegs)
        let theta = u * thetaLength + thetaStart
        let sinTheta = sin(theta)
        let cosTheta = cos(theta)

        let pos = Vec3(radius * sinTheta, -v * height + halfHeight, radius * cosTheta)
        let norm = vec3Normalize(Vec3(sinTheta, slope, cosTheta))
        let uv = Vec2(u, 1.0 - v)

        vertices.append(VertexPNU(position: pos, normal: norm, uv: uv))
        indexRow.append(index)
        index += 1
      }
      indexArray.append(indexRow)
    }

    for x in 0..<rSegs {
      for y in 0..<hSegs {
        let a = indexArray[y][x]
        let b = indexArray[y + 1][x]
        let c = indexArray[y + 1][x + 1]
        let d = indexArray[y][x + 1]

        if radiusTop > 0 || y != 0 {
          indices.append(a)
          indices.append(b)
          indices.append(d)
        }
        if radiusBottom > 0 || y != hSegs - 1 {
          indices.append(b)
          indices.append(c)
          indices.append(d)
        }
      }
    }

    func generateCap(top: Bool) {
      let centerIndexStart = index
      let radius = top ? radiusTop : radiusBottom
      let sign: Float = top ? 1 : -1

      for _ in 1...rSegs {
        vertices.append(
          VertexPNU(
            position: Vec3(0, halfHeight * sign, 0),
            normal: Vec3(0, sign, 0),
            uv: Vec2(0.5, 0.5)
          )
        )
        index += 1
      }

      let centerIndexEnd = index

      for x in 0...rSegs {
        let u = Float(x) / Float(rSegs)
        let theta = u * thetaLength + thetaStart
        let cosTheta = cos(theta)
        let sinTheta = sin(theta)

        vertices.append(
          VertexPNU(
            position: Vec3(radius * sinTheta, halfHeight * sign, radius * cosTheta),
            normal: Vec3(0, sign, 0),
            uv: Vec2(cosTheta * 0.5 + 0.5, sinTheta * 0.5 * sign + 0.5)
          )
        )
        index += 1
      }

      for x in 0..<rSegs {
        let c = centerIndexStart + UInt32(x)
        let i = centerIndexEnd + UInt32(x)
        if top {
          indices.append(i)
          indices.append(i + 1)
          indices.append(c)
        } else {
          indices.append(i + 1)
          indices.append(i)
          indices.append(c)
        }
      }
    }

    if !openEnded {
      if radiusTop > 0 { generateCap(top: true) }
      if radiusBottom > 0 { generateCap(top: false) }
    }

    return MeshData(vertices: vertices, indices: indices)
  }

  /// Matches Three.js `ConeGeometry`.
  static func cone(
    radius: Float = 0.5,
    height: Float = 1,
    radialSegments: Int = 9,
    heightSegments: Int = 1,
    openEnded: Bool = false,
    thetaStart: Float = 0,
    thetaLength: Float = .pi * 2.0
  ) -> MeshData {
    cylinder(
      radiusTop: 0,
      radiusBottom: radius,
      height: height,
      radialSegments: radialSegments,
      heightSegments: heightSegments,
      openEnded: openEnded,
      thetaStart: thetaStart,
      thetaLength: thetaLength
    )
  }

  // MARK: Sphere and Dome

  /// Matches Three.js `SphereGeometry`.
  static func sphere(
    radius: Float = 0.5,
    widthSegments: Int = 20,
    heightSegments: Int = 10,
    phiStart: Float = 0,
    phiLength: Float = .pi * 2.0,
    thetaStart: Float = 0,
    thetaLength: Float = .pi
  ) -> MeshData {
    let wSegs = max(3, widthSegments)
    let hSegs = max(2, heightSegments)
    let thetaEnd = min(thetaStart + thetaLength, Float.pi)

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    var grid: [[UInt32]] = []
    grid.reserveCapacity(hSegs + 1)
    var index: UInt32 = 0

    for iy in 0...hSegs {
      var row: [UInt32] = []
      row.reserveCapacity(wSegs + 1)
      let v = Float(iy) / Float(hSegs)

      var uOffset: Float = 0
      if iy == 0 && thetaStart == 0 {
        uOffset = 0.5 / Float(wSegs)
      } else if iy == hSegs && thetaEnd == Float.pi {
        uOffset = -0.5 / Float(wSegs)
      }

      let theta = thetaStart + v * thetaLength
      let sinTheta = sin(theta)
      let cosTheta = cos(theta)

      for ix in 0...wSegs {
        let u = Float(ix) / Float(wSegs)
        let phi = phiStart + u * phiLength
        let pos = Vec3(
          -radius * cos(phi) * sinTheta,
          radius * cosTheta,
          radius * sin(phi) * sinTheta
        )
        let norm = vec3Normalize(pos)
        vertices.append(VertexPNU(position: pos, normal: norm, uv: Vec2(u + uOffset, 1.0 - v)))
        row.append(index)
        index += 1
      }
      grid.append(row)
    }

    for iy in 0..<hSegs {
      for ix in 0..<wSegs {
        let a = grid[iy][ix + 1]
        let b = grid[iy][ix]
        let c = grid[iy + 1][ix]
        let d = grid[iy + 1][ix + 1]

        if iy != 0 || thetaStart > 0 {
          indices.append(a)
          indices.append(b)
          indices.append(d)
        }
        if iy != hSegs - 1 || thetaEnd < Float.pi {
          indices.append(b)
          indices.append(c)
          indices.append(d)
        }
      }
    }

    return MeshData(vertices: vertices, indices: indices)
  }

  /// Matches `dome` in `models.ts`: upper hemisphere scaled `(1, 2, 1)` and translated `(0, -0.5, 0)`.
  static func dome() -> MeshData {
    var mesh = sphere(
      radius: 0.5,
      widthSegments: 20,
      heightSegments: 10,
      phiStart: 0,
      phiLength: .pi * 2.0,
      thetaStart: 0,
      thetaLength: .pi * 0.5
    )
    mesh.scale(1, 2, 1)
    mesh.translate(0, -0.5, 0)
    return mesh
  }

  // MARK: Icosahedron

  /// Matches Three.js `IcosahedronGeometry(radius, detail)` (flat normals when `detail == 0`,
  /// smooth normalized-position normals when `detail > 0`, with seam-corrected spherical UVs).
  static func icosahedron(radius: Float = 0.5, detail: Int = 0) -> MeshData {
    let d = max(0, detail)
    let t: Float = (1.0 + sqrt(5.0)) * 0.5
    let baseVerts: [Vec3] = [
      Vec3(-1, t, 0), Vec3(1, t, 0), Vec3(-1, -t, 0), Vec3(1, -t, 0),
      Vec3(0, -1, t), Vec3(0, 1, t), Vec3(0, -1, -t), Vec3(0, 1, -t),
      Vec3(t, 0, -1), Vec3(t, 0, 1), Vec3(-t, 0, -1), Vec3(-t, 0, 1),
    ]
    let baseIndices: [Int] = [
      0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
      1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
      3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
      4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
    ]

    var positions: [Vec3] = []
    let cols = d + 1
    positions.reserveCapacity(20 * cols * cols * 3)

    for f in stride(from: 0, to: baseIndices.count, by: 3) {
      let a = baseVerts[baseIndices[f]]
      let b = baseVerts[baseIndices[f + 1]]
      let c = baseVerts[baseIndices[f + 2]]

      var grid: [[Vec3]] = []
      grid.reserveCapacity(cols + 1)
      for i in 0...cols {
        let frac = Float(i) / Float(cols)
        let aj = vec3Lerp(a, c, frac)
        let bj = vec3Lerp(b, c, frac)
        let rows = cols - i
        var row: [Vec3] = []
        row.reserveCapacity(rows + 1)
        for j in 0...rows {
          if j == 0 && i == cols {
            row.append(aj)
          } else {
            row.append(vec3Lerp(aj, bj, Float(j) / Float(rows)))
          }
        }
        grid.append(row)
      }

      for i in 0..<cols {
        let count = 2 * (cols - i) - 1
        for j in 0..<count {
          let k = j / 2
          if j % 2 == 0 {
            positions.append(grid[i][k + 1])
            positions.append(grid[i + 1][k])
            positions.append(grid[i][k])
          } else {
            positions.append(grid[i][k + 1])
            positions.append(grid[i + 1][k + 1])
            positions.append(grid[i + 1][k])
          }
        }
      }
    }

    for i in positions.indices {
      positions[i] = vec3Normalize(positions[i]) * radius
    }

    var uvs: [Vec2] = []
    uvs.reserveCapacity(positions.count)
    for p in positions {
      let u = polyAzimuth(p) / (2.0 * .pi) + 0.5
      let v = polyInclination(p) / .pi + 0.5
      uvs.append(Vec2(u, 1.0 - v))
    }

    // Correct pole/seam UVs matching Three.js PolyhedronGeometry.
    for i in stride(from: 0, to: positions.count, by: 3) {
      let a = positions[i]
      let b = positions[i + 1]
      let c = positions[i + 2]
      let centroid = (a + b + c) / 3.0
      let azi = polyAzimuth(centroid)
      correctPolyUV(&uvs[i], a, azi)
      correctPolyUV(&uvs[i + 1], b, azi)
      correctPolyUV(&uvs[i + 2], c, azi)

      let x0 = uvs[i].x
      let x1 = uvs[i + 1].x
      let x2 = uvs[i + 2].x
      let hi = max(x0, max(x1, x2))
      let lo = min(x0, min(x1, x2))
      if hi > 0.9 && lo < 0.1 {
        if x0 < 0.2 { uvs[i].x += 1.0 }
        if x1 < 0.2 { uvs[i + 1].x += 1.0 }
        if x2 < 0.2 { uvs[i + 2].x += 1.0 }
      }
    }

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(positions.count)
    indices.reserveCapacity(positions.count)

    for i in positions.indices {
      let n = d == 0 ? Vec3(0, 1, 0) : vec3Normalize(positions[i])
      vertices.append(VertexPNU(position: positions[i], normal: n, uv: uvs[i]))
      indices.append(UInt32(i))
    }

    var mesh = MeshData(vertices: vertices, indices: indices)
    if d == 0 {
      mesh.computeVertexNormals()
    }
    return mesh
  }

  // MARK: Gable and Wedge Prisms

  /// Exact `gable` prism from `models.ts`.
  static func gable() -> MeshData {
    makePrism([
      // Front slope (+Z, +Y)
      (Vec3(-0.5, -0.5, 0.5), Vec3(0.5, -0.5, 0.5), Vec3(0.5, 0.5, 0)),
      (Vec3(-0.5, -0.5, 0.5), Vec3(0.5, 0.5, 0), Vec3(-0.5, 0.5, 0)),
      // Back slope (-Z, +Y)
      (Vec3(0.5, -0.5, -0.5), Vec3(-0.5, -0.5, -0.5), Vec3(-0.5, 0.5, 0)),
      (Vec3(0.5, -0.5, -0.5), Vec3(-0.5, 0.5, 0), Vec3(0.5, 0.5, 0)),
      // Bottom (-Y)
      (Vec3(-0.5, -0.5, -0.5), Vec3(0.5, -0.5, -0.5), Vec3(0.5, -0.5, 0.5)),
      (Vec3(-0.5, -0.5, -0.5), Vec3(0.5, -0.5, 0.5), Vec3(-0.5, -0.5, 0.5)),
      // Gable ends (+X and -X)
      (Vec3(0.5, -0.5, 0.5), Vec3(0.5, -0.5, -0.5), Vec3(0.5, 0.5, 0)),
      (Vec3(-0.5, -0.5, -0.5), Vec3(-0.5, -0.5, 0.5), Vec3(-0.5, 0.5, 0)),
    ])
  }

  /// Exact `wedge` prism from `models.ts`.
  static func wedge() -> MeshData {
    makePrism([
      // Sloped face (+Y, +Z)
      (Vec3(-0.5, -0.5, 0.5), Vec3(0.5, -0.5, 0.5), Vec3(0.5, 0.5, -0.5)),
      (Vec3(-0.5, -0.5, 0.5), Vec3(0.5, 0.5, -0.5), Vec3(-0.5, 0.5, -0.5)),
      // Back vertical face (-Z)
      (Vec3(0.5, -0.5, -0.5), Vec3(-0.5, -0.5, -0.5), Vec3(-0.5, 0.5, -0.5)),
      (Vec3(0.5, -0.5, -0.5), Vec3(-0.5, 0.5, -0.5), Vec3(0.5, 0.5, -0.5)),
      // Bottom (-Y)
      (Vec3(-0.5, -0.5, -0.5), Vec3(0.5, -0.5, -0.5), Vec3(0.5, -0.5, 0.5)),
      (Vec3(-0.5, -0.5, -0.5), Vec3(0.5, -0.5, 0.5), Vec3(-0.5, -0.5, 0.5)),
      // Side ends (+X and -X)
      (Vec3(0.5, -0.5, 0.5), Vec3(0.5, -0.5, -0.5), Vec3(0.5, 0.5, -0.5)),
      (Vec3(-0.5, -0.5, -0.5), Vec3(-0.5, -0.5, 0.5), Vec3(-0.5, 0.5, -0.5)),
    ])
  }

  // MARK: Plane

  /// Matches Three.js `PlaneGeometry` in the XY plane facing `+Z`.
  /// Call `rotateX(-.pi / 2)` on the returned mesh for an XZ horizontal plane facing `+Y`.
  static func plane(
    width: Float = 1,
    height: Float = 1,
    widthSegments: Int = 1,
    heightSegments: Int = 1
  ) -> MeshData {
    let gridX = max(1, widthSegments)
    let gridY = max(1, heightSegments)
    let gridX1 = gridX + 1
    let gridY1 = gridY + 1
    let widthHalf = width * 0.5
    let heightHalf = height * 0.5
    let segmentWidth = width / Float(gridX)
    let segmentHeight = height / Float(gridY)

    var vertices: [VertexPNU] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(gridX1 * gridY1)
    indices.reserveCapacity(gridX * gridY * 6)

    for iy in 0..<gridY1 {
      let y = Float(iy) * segmentHeight - heightHalf
      for ix in 0..<gridX1 {
        let x = Float(ix) * segmentWidth - widthHalf
        vertices.append(
          VertexPNU(
            position: Vec3(x, -y, 0),
            normal: Vec3(0, 0, 1),
            uv: Vec2(Float(ix) / Float(gridX), 1.0 - Float(iy) / Float(gridY))
          )
        )
      }
    }

    for iy in 0..<gridY {
      for ix in 0..<gridX {
        let a = UInt32(ix + gridX1 * iy)
        let b = UInt32(ix + gridX1 * (iy + 1))
        let c = UInt32((ix + 1) + gridX1 * (iy + 1))
        let d = UInt32((ix + 1) + gridX1 * iy)
        indices.append(a)
        indices.append(b)
        indices.append(d)
        indices.append(b)
        indices.append(c)
        indices.append(d)
      }
    }

    return MeshData(vertices: vertices, indices: indices)
  }

  // MARK: Tower Shapes (from towerShapes.ts)

  /// Cylindrical facade with horizontal side UVs scaled by 3, matching `roundFacade` in `towerShapes.ts`.
  static func roundFacade(_ segments: Int) -> MeshData {
    var mesh = cylinder(radiusTop: 0.5, radiusBottom: 0.5, height: 1, radialSegments: segments)
    for i in mesh.vertices.indices {
      if abs(mesh.vertices[i].normal.y) < 0.5 {
        mesh.vertices[i].uv.x *= 3.0
      }
    }
    return mesh
  }

  static func twistGlass() -> MeshData {
    sculptTower(.twist, segments: 28)
  }

  static func twistGlassFar() -> MeshData {
    sculptTower(.twist, segments: 8)
  }

  static func roundGlassFar() -> MeshData {
    roundFacade(16)
  }

  static func taperGlass() -> MeshData {
    sculptTower(.taper, segments: 4)
  }

  static func slopeGlass() -> MeshData {
    sculptTower(.slope, segments: 4)
  }

  /// All sculpted curtain-wall tower meshes keyed identically to `towerShapes` in `towerShapes.ts`.
  static func towerShapes() -> [String: MeshData] {
    [
      "twistGlass": twistGlass(),
      "twistGlassFar": twistGlassFar(),
      "roundGlassFar": roundGlassFar(),
      "taperGlass": taperGlass(),
      "slopeGlass": slopeGlass(),
    ]
  }
}

// MARK: Private Helpers

private enum SculptShape {
  case twist
  case taper
  case slope
}

private func sculptTower(_ shape: SculptShape, segments: Int = 1) -> MeshData {
  let widthSegs = segments > 10 ? 4 : 1
  var mesh = Primitives.box(
    width: 1,
    height: 1,
    depth: 1,
    widthSegments: widthSegs,
    heightSegments: segments,
    depthSegments: widthSegs
  )
  for i in mesh.vertices.indices {
    let p = mesh.vertices[i].position
    let x = p.x
    let z = p.z
    let t = p.y + 0.5
    switch shape {
    case .twist:
      let c = cos(t * TowerShapes.TWIST)
      let s = sin(t * TowerShapes.TWIST)
      mesh.vertices[i].position = Vec3(x * c + z * s, t - 0.5, z * c - x * s)
    case .taper:
      let scale = 1.0 - t * (1.0 - TowerShapes.TAPER)
      mesh.vertices[i].position = Vec3(x * scale, t - 0.5, z * scale)
    case .slope:
      // Clip the last floors instead of stretching the windows up the slope.
      let y = t * (1.0 - TowerShapes.CUT * (0.5 - x))
      mesh.vertices[i].position.y = y - 0.5
      if mesh.vertices[i].normal.y == 0 {
        mesh.vertices[i].uv.y = y
      }
    }
  }
  mesh.computeVertexNormals()
  return mesh
}

@inline(__always)
private func signF(_ v: Float) -> Float {
  if v > 0 { return 1 }
  if v < 0 { return -1 }
  return 0
}

private func roundedBoxUV(
  _ faceDir: Vec3,
  _ normal: Vec3,
  uvAxis: Int,
  projAxis: Int,
  radius: Float,
  sideLength: Float
) -> Float {
  let totArcLength = 2.0 * Float.pi * radius / 4.0
  let centerLength = max(sideLength - 2.0 * radius, 0)
  let total = totArcLength + centerLength
  guard total > 0 else { return 0 }
  let halfArc = Float.pi / 4.0

  var tempNormal = normal
  tempNormal[projAxis] = 0
  tempNormal = vec3Normalize(tempNormal)

  let arcUvRatio = 0.5 * totArcLength / total
  let denom = sqrt(simd_length_squared(tempNormal) * simd_length_squared(faceDir))
  let angle: Float = denom == 0 ? (.pi * 0.5) : acos(clampF(simd_dot(tempNormal, faceDir) / denom, -1, 1))
  let arcAngleRatio = 1.0 - (angle / halfArc)

  if signF(tempNormal[uvAxis]) == 1 {
    return arcAngleRatio * arcUvRatio
  } else {
    let lenUv = centerLength / total
    return lenUv + arcUvRatio + arcUvRatio * (1.0 - arcAngleRatio)
  }
}

@inline(__always)
private func polyAzimuth(_ v: Vec3) -> Float {
  atan2(v.z, -v.x)
}

@inline(__always)
private func polyInclination(_ v: Vec3) -> Float {
  atan2(-v.y, sqrt(v.x * v.x + v.z * v.z))
}

@inline(__always)
private func correctPolyUV(_ uv: inout Vec2, _ v: Vec3, _ azimuth: Float) {
  if azimuth < 0 && uv.x == 1 {
    uv.x -= 1
  }
  if v.x == 0 && v.z == 0 {
    uv.x = azimuth / (2.0 * .pi) + 0.5
  }
}

private func makePrism(_ tris: [(Vec3, Vec3, Vec3)]) -> MeshData {
  var vertices: [VertexPNU] = []
  var indices: [UInt32] = []
  vertices.reserveCapacity(tris.count * 3)
  indices.reserveCapacity(tris.count * 3)

  for (a, b, c) in tris {
    let n = vec3Normalize(simd_cross(b - a, c - a))
    let ax = abs(n.x)
    let ay = abs(n.y)
    let az = abs(n.z)
    let projectUV: (Vec3) -> Vec2 = { p in
      if ax >= ay && ax >= az {
        return Vec2(p.z + 0.5, p.y + 0.5)
      } else if ay >= az {
        return Vec2(p.x + 0.5, p.z + 0.5)
      } else {
        return Vec2(p.x + 0.5, p.y + 0.5)
      }
    }
    let base = UInt32(vertices.count)
    vertices.append(VertexPNU(position: a, normal: n, uv: projectUV(a)))
    vertices.append(VertexPNU(position: b, normal: n, uv: projectUV(b)))
    vertices.append(VertexPNU(position: c, normal: n, uv: projectUV(c)))
    indices.append(base)
    indices.append(base + 1)
    indices.append(base + 2)
  }

  return MeshData(vertices: vertices, indices: indices)
}
