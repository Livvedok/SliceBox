// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

typealias V3 = SIMD3<Double>
func length(_ v: V3) -> Double { simd_length(v) }
func unit(_ v: V3) -> V3 {
  let l = length(v)
  return l > 1e-12 ? v / l : V3(0, 0, 1)
}

struct Bounds: Codable, Sendable {
  var min: V3
  var max: V3
  init(_ points: [V3]) {
    min = V3(repeating: .infinity)
    max = V3(repeating: -.infinity)
    for p in points {
      min = simd_min(min, p)
      max = simd_max(max, p)
    }
  }
  var size: V3 { max - min }
  var center: V3 { (min + max) / 2 }
  func contains(_ p: V3, margin: Double = 0) -> Bool {
    p.x >= min.x - margin && p.y >= min.y - margin && p.z >= min.z - margin && p.x <= max.x + margin
      && p.y <= max.y + margin && p.z <= max.z + margin
  }
  func intersectsRay(_ origin: V3, _ direction: V3, _ limit: Double) -> Bool {
    var lo = 0.0
    var hi = limit
    for k in 0..<3 {
      if abs(direction[k]) < 1e-12 {
        if origin[k] < min[k] || origin[k] > max[k] { return false }
      } else {
        let a = (min[k] - origin[k]) / direction[k]
        let b = (max[k] - origin[k]) / direction[k]
        lo = Swift.max(lo, Swift.min(a, b))
        hi = Swift.min(hi, Swift.max(a, b))
        if hi < lo { return false }
      }
    }
    return true
  }
}

struct Triangle: Codable, Sendable {
  var a: V3
  var b: V3
  var c: V3
  var normal: V3 { unit(simd_cross(b - a, c - a)) }
  var area: Double { length(simd_cross(b - a, c - a)) / 2 }
  var center: V3 { (a + b + c) / 3 }
  var bounds: Bounds { Bounds([a, b, c]) }
  var vertices: [V3] { [a, b, c] }
  func ray(_ origin: V3, _ direction: V3) -> Double? {
    let e1 = b - a
    let e2 = c - a
    let h = simd_cross(direction, e2)
    let det = simd_dot(e1, h)
    if abs(det) < 1e-10 { return nil }
    let inv = 1 / det
    let s = origin - a
    let u = inv * simd_dot(s, h)
    if u < -1e-8 || u > 1 + 1e-8 { return nil }
    let q = simd_cross(s, e1)
    let v = inv * simd_dot(direction, q)
    if v < -1e-8 || u + v > 1 + 1e-8 { return nil }
    let t = inv * simd_dot(e2, q)
    return t > 1e-6 ? t : nil
  }
  func section(z: Double) -> (V3, V3)? {
    var pts = [V3]()
    let v = vertices
    for i in 0..<3 {
      let p = v[i]
      let q = v[(i + 1) % 3]
      if (p.z <= z && q.z > z) || (q.z <= z && p.z > z) {
        pts.append(p + (q - p) * ((z - p.z) / (q.z - p.z)))
      }
    }
    return pts.count == 2 && length(pts[0] - pts[1]) > 1e-9 ? (pts[0], pts[1]) : nil
  }
}

struct Mesh: Codable, Sendable {
  var triangles: [Triangle]
  var shellGroups: [[Int]]? = nil
  var bounds: Bounds {
    var lo=V3(repeating:Double.infinity),hi=V3(repeating:-Double.infinity)
    for t in triangles { lo=simd_min(lo,simd_min(t.a,simd_min(t.b,t.c)));hi=simd_max(hi,simd_max(t.a,simd_max(t.b,t.c))) }
    return Bounds([lo,hi])
  }
  var volume: Double {
    abs(triangles.reduce(0) { $0 + simd_dot($1.a, simd_cross($1.b, $1.c)) / 6 })
  }
  func map(_ f: (V3) -> V3) -> Mesh {
    Mesh(
      triangles: triangles.map { Triangle(a: f($0.a), b: f($0.b), c: f($0.c)) },
      shellGroups: shellGroups)
  }
  var connectedSolids: [Mesh] {
    guard let groups = shellGroups else { return [self] }
    return groups.map { g in Mesh(triangles: g.map { triangles[$0] }) }
  }
  func preparedSolids() -> Mesh {
    if shellGroups != nil { return self }
    // Component discovery needs connectivity only, not the complete edge and
    // vertex-neighbor graph used by full neighbor analysis.
    var parent=Array(triangles.indices),rank=Array(repeating:UInt8(0),count:triangles.count)
    var firstFace=[VertexKey:Int]()
    firstFace.reserveCapacity(triangles.count/2)
    func root(_ node: Int) -> Int {
      var p=node
      while parent[p] != p { parent[p]=parent[parent[p]];p=parent[p] }
      return p
    }
    for (i,t) in triangles.enumerated() {
      for p in [t.a,t.b,t.c] {
        let key=VertexKey(p)
        if let other=firstFace[key] {
          var a=root(i),b=root(other)
          if a != b { if rank[a]<rank[b] { swap(&a,&b) };parent[b]=a;if rank[a]==rank[b] { rank[a]+=1 } }
        } else { firstFace[key]=i }
      }
    }
    var components = [[Int]]()
    var groupsByRoot=[Int:Int]()
    for i in triangles.indices {
      let r=root(i)
      if let g=groupsByRoot[r] { components[g].append(i) }
      else { groupsByRoot[r]=components.count;components.append([i]) }
    }
    func signed(_ group: [Int]) -> Double {
      group.reduce(0) { v, i in
        let t = triangles[i]
        return v + simd_dot(t.a, simd_cross(t.b, t.c)) / 6
      }
    }
    let positive = components.filter { signed($0) >= 0 }
    let negative = components.filter { signed($0) < 0 }
    var mesh = self
    if positive.isEmpty && !negative.isEmpty {
      mesh.triangles = triangles.map { Triangle(a: $0.a, b: $0.c, c: $0.b) }
      mesh.shellGroups = components
      return mesh
    }
    var groups = positive
    for cavity in negative {
      let point = triangles[cavity[0]].center
      let containers = positive.indices.filter {
        Bounds(positive[$0].flatMap { triangles[$0].vertices }).contains(point)
      }
      if let parent = containers.min(by: { abs(signed(positive[$0])) < abs(signed(positive[$1])) })
      {
        groups[parent] += cavity
      } else {
        for i in cavity {
          let t = mesh.triangles[i]
          mesh.triangles[i] = Triangle(a: t.a, b: t.c, c: t.b)
        }
        groups.append(cavity)
      }
    }
    mesh.shellGroups = groups
    return mesh
  }
  static func box(size: V3, center: V3 = .zero) -> Mesh {
    let d = size / 2
    let v = [
      V3(-d.x, -d.y, -d.z), V3(d.x, -d.y, -d.z), V3(d.x, d.y, -d.z), V3(-d.x, d.y, -d.z),
      V3(-d.x, -d.y, d.z), V3(d.x, -d.y, d.z), V3(d.x, d.y, d.z), V3(-d.x, d.y, d.z),
    ].map { $0 + center }
    let indices = [
      [0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4], [1, 2, 6], [1, 6, 5],
      [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7],
    ]
    return Mesh(triangles: indices.map { Triangle(a: v[$0[0]], b: v[$0[1]], c: v[$0[2]]) })
  }
  static func rod(from a: V3, to b: V3, r0: Double, r1: Double, sides: Int = 12) -> Mesh {
    let axis = unit(b - a)
    let u = unit(simd_cross(axis, abs(axis.z) > 0.9 ? V3(1, 0, 0) : V3(0, 0, 1)))
    let v = simd_cross(axis, u)
    var ts = [Triangle]()
    for i in 0..<sides {
      let t = Double(i) * 2 * Double.pi / Double(sides)
      let s = Double(i + 1) * 2 * Double.pi / Double(sides)
      let d = u * cos(t) + v * sin(t)
      let e = u * cos(s) + v * sin(s)
      let p = a + d * r0
      let q = a + e * r0
      let r = b + d * r1
      let w = b + e * r1
      ts += [
        Triangle(a: p, b: q, c: r), Triangle(a: q, b: w, c: r), Triangle(a: a, b: q, c: p),
        Triangle(a: b, b: r, c: w),
      ]
    }
    return Mesh(triangles: ts)
  }
}

struct Transform: Codable, Sendable, Equatable {
  var position = V3(0, 0, 6)
  var rotation = V3.zero
  var scale = 1.0
  func apply(_ p: V3) -> V3 {
    var v = p * scale
    let r = rotation * Double.pi / 180
    v = V3(v.x, cos(r.x) * v.y - sin(r.x) * v.z, sin(r.x) * v.y + cos(r.x) * v.z)
    v = V3(cos(r.y) * v.x + sin(r.y) * v.z, v.y, -sin(r.y) * v.x + cos(r.y) * v.z)
    v = V3(cos(r.z) * v.x - sin(r.z) * v.y, sin(r.z) * v.x + cos(r.z) * v.y, v.z)
    return v + position
  }
}

extension Transform {
  var matrix: simd_double3x3 {
    let r = rotation * Double.pi / 180
    let rx = simd_double3x3(
      columns: (V3(1, 0, 0), V3(0, cos(r.x), sin(r.x)), V3(0, -sin(r.x), cos(r.x))))
    let ry = simd_double3x3(
      columns: (V3(cos(r.y), 0, -sin(r.y)), V3(0, 1, 0), V3(sin(r.y), 0, cos(r.y))))
    let rz = simd_double3x3(
      columns: (V3(cos(r.z), sin(r.z), 0), V3(-sin(r.z), cos(r.z), 0), V3(0, 0, 1)))
    return rz * ry * rx * scale
  }
}
extension Mesh {
  func transformed(by transform: Transform) -> Mesh {
    let m = transform.matrix
    let p = transform.position
    return map { m * $0 + p }
  }
  func transformedBounds(_ transform: Transform) -> Bounds {
    let m = transform.matrix
    let p = transform.position
    var lo = V3(repeating: Double.infinity)
    var hi = V3(repeating: -Double.infinity)
    for triangle in triangles {
      for vertex in [triangle.a, triangle.b, triangle.c] {
        let v = m * vertex + p
        lo = simd_min(lo, v)
        hi = simd_max(hi, v)
      }
    }
    return Bounds([lo, hi])
  }
}

enum SliceBoxError: LocalizedError {
  case message(String)
  var errorDescription: String? {
    switch self {
    case .message(let s): return s
    }
  }
}

enum STL {
  static func read(_ url: URL, center: Bool = true) throws -> Mesh {
    let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
    guard size <= 250_000_000 else {
      throw SliceBoxError.message("STL exceeds the 250 MB import limit. Simplify the mesh first.")
    }
    let data = try Data(contentsOf: url)
    var ts = [Triangle]()
    if data.count >= 84 {
      let n = Int(data.uint32(80))
      if n > 0 && 84 + n * 50 == data.count {
        guard n <= 2_000_000 else {
          throw SliceBoxError.message(
            "Mesh exceeds two million triangles. Simplify it before importing.")
        }
        ts.reserveCapacity(n)
        for i in 0..<n {
          let p = 84 + i * 50 + 12
          var v = [V3]()
          for k in 0..<3 {
            v.append(
              V3(
                Double(data.float(p + k * 12)), Double(data.float(p + k * 12 + 4)),
                Double(data.float(p + k * 12 + 8))))
          }
          ts.append(Triangle(a: v[0], b: v[1], c: v[2]))
        }
      }
    }
    if ts.isEmpty, let text = String(data: data, encoding: .utf8) {
      var vs = [V3]()
      for line in text.split(whereSeparator: \.isNewline) {
        let p = line.split(whereSeparator: \.isWhitespace)
        if p.first == "vertex", p.count == 4, let x = Double(p[1]), let y = Double(p[2]),
          let z = Double(p[3])
        {
          vs.append(V3(x, y, z))
        }
      }
      guard !vs.isEmpty && vs.count % 3 == 0 else {
        throw SliceBoxError.message("Malformed ASCII STL vertices.")
      }
      for i in stride(from: 0, to: vs.count, by: 3) {
        ts.append(Triangle(a: vs[i], b: vs[i + 1], c: vs[i + 2]))
      }
    }
    guard !ts.isEmpty else {
      throw SliceBoxError.message("No triangles found. Import a binary or ASCII STL.")
    }
    guard
      ts.allSatisfy({
        $0.vertices.allSatisfy {
          $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_reduce_max(abs($0)) < 1e7
        }
      })
    else { throw SliceBoxError.message("Mesh contains invalid coordinates.") }
    ts = ts.filter { $0.area > 1e-10 }
    guard !ts.isEmpty else { throw SliceBoxError.message("All triangles are degenerate.") }
    // STL has no units. Import as millimeters and center without changing scale.
    let b = Bounds(ts.flatMap(\.vertices))
    let offset = center ? V3(b.center.x, b.center.y, b.min.z) : V3.zero
    return Mesh(triangles: ts).map { $0 - offset }.preparedSolids()
  }
  static func write(_ mesh: Mesh, to url: URL) throws {
    var d = Data(repeating: 0, count: 80)
    d.replaceSubrange(0..<8, with: Data("SliceBox".utf8))
    d.put(UInt32(mesh.triangles.count))
    for t in mesh.triangles {
      for p in [t.normal, t.a, t.b, t.c] {
        d.put(Float(p.x))
        d.put(Float(p.y))
        d.put(Float(p.z))
      }
      d.put(UInt16(0))
    }
    try d.write(to: url, options: .atomic)
  }
}

extension Data {
  func uint32(_ i: Int) -> UInt32 {
    withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self).littleEndian }
  }
  func float(_ i: Int) -> Float { Float(bitPattern: uint32(i)) }
  mutating func put<T: FixedWidthInteger>(_ v: T) {
    var x = v.littleEndian
    Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
  }
  mutating func put(_ v: Float) { put(v.bitPattern) }
  mutating func fixed(_ s: String, _ n: Int) {
    let b = Data(s.utf8.prefix(n))
    append(b)
    if b.count < n { append(Data(repeating: 0, count: n - b.count)) }
  }
}

// Median-split BVH used for exact triangle collision queries, including cross-model checks.
final class BVH: @unchecked Sendable {
  let bounds: Bounds
  let triangles: [Triangle]
  let left: BVH?
  let right: BVH?
  init(_ ts: [Triangle]) {
    bounds = Mesh(triangles:ts).bounds
    if ts.count <= 12 {
      triangles = ts
      left = nil
      right = nil
    } else {
      let s = bounds.size
      let k = s.x > s.y ? (s.x > s.z ? 0 : 2) : (s.y > s.z ? 1 : 2)
      var sorted=ts
      let pivot=bounds.center[k]
      var m=sorted.partition { $0.center[k]>=pivot }
      if m==0 || m==ts.count || m<ts.count/16 || m>ts.count-ts.count/16 {
        sorted.sort { $0.center[k]<$1.center[k] };m=ts.count/2
      }
      triangles = []
      left = BVH(Array(sorted[..<m]))
      right = BVH(Array(sorted[m...]))
    }
  }
  func hit(_ origin: V3, _ direction: V3, limit: Double) -> Double? {
    guard bounds.intersectsRay(origin, direction, limit) else { return nil }
    var best = limit
    var found = false
    for t in triangles {
      if let v = t.ray(origin, direction), v < best {
        best = v
        found = true
      }
    }
    if let v = left?.hit(origin, direction, limit: best) {
      best = v
      found = true
    }
    if let v = right?.hit(origin, direction, limit: best) {
      best = v
      found = true
    }
    return found ? best : nil
  }
  func clear(from a: V3, to b: V3, radius: Double = 0) -> Bool {
    let delta = b - a
    let n = length(delta)
    if n < 1e-6 { return true }
    let d = delta / n
    let u = unit(simd_cross(d, abs(d.z) > 0.9 ? V3(1, 0, 0) : V3(0, 0, 1)))
    let v = simd_cross(d, u)
    for off in [V3.zero, u * radius, -u * radius, v * radius, -v * radius] {
      if hit(a + off, d, limit: n) != nil { return false }
    }
    return true
  }
}

extension BVH {
  func containsOrTouches(_ p: V3) -> Bool {
    // Shared-wall classification tolerance: 0.1 micrometers, below one M7 pixel.
    let e = 0.0001
    return [
      V3.zero, V3(e, 0, 0), V3(-e, 0, 0), V3(0, e, 0), V3(0, -e, 0), V3(0, 0, e), V3(0, 0, -e),
    ].contains { contains(p + $0) }
  }
  func allHits(_ origin: V3, _ direction: V3, into hits: inout [Double]) {
    guard bounds.intersectsRay(origin, direction, 1e9) else { return }
    for t in triangles { if let d = t.ray(origin, direction) { hits.append(d) } }
    left?.allHits(origin, direction, into: &hits)
    right?.allHits(origin, direction, into: &hits)
  }
  func contains(_ p: V3) -> Bool {
    guard bounds.contains(p) else { return false }
    var hits = [Double]()
    allHits(p, unit(V3(1, 0.3713907, 0.529117)), into: &hits)
    hits.sort()
    var count = 0
    var last = -Double.infinity
    for h in hits where h - last > 1e-6 {
      count += 1
      last = h
    }
    return count % 2 == 1
  }
}

struct VertexKey: Hashable {
  let x: Int64
  let y: Int64
  let z: Int64
  init(_ p: V3) {
    x = Int64((p.x * 10000).rounded())
    y = Int64((p.y * 10000).rounded())
    z = Int64((p.z * 10000).rounded())
  }
}
struct EdgeKey: Hashable {
  let a: Int
  let b: Int
  init(_ x: Int, _ y: Int) {
    a = min(x, y)
    b = max(x, y)
  }
}
struct Topology: Sendable {
  var vertices = [V3]()
  var neighbors = [[Int]]()
  var incident = [[Int]]()
  var boundaryEdges = 0
  var nonManifoldEdges = 0
  var windingErrors = 0
  init(_ mesh: Mesh) {
    var lookup = [VertexKey: Int]()
    var edges = [EdgeKey: (Int, Int)]()
    for (ti, t) in mesh.triangles.enumerated() {
      var ids = [Int]()
      for p in t.vertices {
        let key = VertexKey(p)
        let i: Int
        if let n = lookup[key] {
          i = n
        } else {
          i = vertices.count
          lookup[key] = i
          vertices.append(p)
          neighbors.append([])
          incident.append([])
        }
        ids.append(i)
        incident[i].append(ti)
      }
      for k in 0..<3 {
        let a = ids[k]
        let b = ids[(k + 1) % 3]
        let key = EdgeKey(a, b)
        let old = edges[key] ?? (0, 0)
        edges[key] = (old.0 + 1, old.1 + (a < b ? 1 : -1))
        neighbors[a].append(b)
        neighbors[b].append(a)
      }
    }
    for val in edges.values {
      if val.0 == 1 { boundaryEdges += 1 }
      if val.0 > 2 { nonManifoldEdges += 1 }
      if val.0 == 2 && val.1 != 0 { windingErrors += 1 }
    }
    neighbors = neighbors.map { Array(Set($0)).sorted() }
  }
  // Every connected flat minimum is one island seed, including minima on later branches.
  func minima(tolerance: Double = 0.0001) -> [(V3, Int)] {
    var seen = Set<Int>()
    var result = [(V3, Int)]()
    for i in vertices.indices where !seen.contains(i) {
      var stack = [i]
      var group = [Int]()
      seen.insert(i)
      var lower = false
      while let k = stack.popLast() {
        group.append(k)
        for j in neighbors[k] {
          if vertices[j].z < vertices[k].z - tolerance { lower = true }
          if abs(vertices[j].z - vertices[k].z) <= tolerance && !seen.contains(j) {
            seen.insert(j)
            stack.append(j)
          }
        }
      }
      if !lower, let k = group.min(by: { vertices[$0].z < vertices[$1].z }),
        let face = incident[k].first
      {
        result.append((vertices[k], face))
      }
    }
    return result
  }
}
