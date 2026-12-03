// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct MeshAudit: Codable, Sendable {
  var triangles = 0, boundaryEdges = 0, nonManifoldEdges = 0, inconsistentEdges = 0
  var nonManifoldVertices = 0, degenerateFaces = 0, duplicateFaces = 0, nonFiniteVertices = 0
  var valid: Bool {
    triangles > 0 && boundaryEdges == 0 && nonManifoldEdges == 0 && inconsistentEdges == 0
      && nonManifoldVertices == 0 && degenerateFaces == 0 && duplicateFaces == 0
      && nonFiniteVertices == 0
  }
  init(_ mesh: Mesh) {
    triangles = mesh.triangles.count
    nonFiniteVertices =
      mesh.triangles.flatMap(\.vertices).filter {
        !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite
      }.count
    if nonFiniteVertices > 0 { return }
    var lookup = [VertexKey: Int]()
    var incident = [[Int]]()
    var edgeFaces = [EdgeKey: [Int]]()
    var orientation = [EdgeKey: Int]()
    var seenFaces = Set<[Int]>()
    for (index, t) in mesh.triangles.enumerated() {
      var ids = [Int]()
      for p in t.vertices {
        let key = VertexKey(p)
        let id: Int
        if let existing = lookup[key] {
          id = existing
        } else {
          id = lookup.count
          lookup[key] = id
          incident.append([])
        }
        ids.append(id)
        incident[id].append(index)
      }
      if Set(ids).count < 3 || t.area < 1e-10 { degenerateFaces += 1 }
      if !seenFaces.insert(ids.sorted()).inserted { duplicateFaces += 1 }
      for i in 0..<3 {
        let a = ids[i]
        let b = ids[(i + 1) % 3]
        let key = EdgeKey(a, b)
        edgeFaces[key, default: []].append(index)
        orientation[key, default: 0] += a < b ? 1 : -1
      }
    }
    var neighbors = Array(repeating: [Int](), count: triangles)
    for (edge, items) in edgeFaces {
      if items.count == 1 { boundaryEdges += 1 }
      if items.count > 2 { nonManifoldEdges += 1 }
      if items.count == 2 {
        if orientation[edge] != 0 { inconsistentEdges += 1 }
        neighbors[items[0]].append(items[1])
        neighbors[items[1]].append(items[0])
      }
    }
    for items in incident {
      var remaining = Set(items)
      guard let start = remaining.first else { continue }
      remaining.remove(start)
      var stack = [start]
      while let face = stack.popLast() {
        for other in neighbors[face] where remaining.remove(other) != nil { stack.append(other) }
      }
      if !remaining.isEmpty { nonManifoldVertices += 1 }
    }
  }
  static func checked(_ mesh: Mesh, includeSTL: Bool = true) throws {
    let original = MeshAudit(mesh)
    guard original.valid else {
      throw SliceBoxError.message(
        "Invalid mesh result: \(original.boundaryEdges) open edges, \(original.nonManifoldEdges) non-manifold edges, \(original.inconsistentEdges) inconsistent edges, \(original.nonManifoldVertices) non-manifold vertices, \(original.degenerateFaces) degenerate and \(original.duplicateFaces) duplicate faces. No original was replaced."
      )
    }
    if includeSTL {
      let quantized = mesh.map { V3(Double(Float($0.x)), Double(Float($0.y)), Double(Float($0.z))) }
      guard MeshAudit(quantized).valid else {
        throw SliceBoxError.message(
          "The result loses valid topology at STL precision. Use different dimensions or precision; no original was replaced."
        )
      }
    }
  }
}
