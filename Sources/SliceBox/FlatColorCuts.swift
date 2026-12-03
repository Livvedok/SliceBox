// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension ModelEditing {
  // A planar Voronoi partition of area-weighted painted-region centers. Unlike
  // surface-distance fields, every generated interface is an exact plane.
  static func flatColorParts(_ mesh: Mesh, paint: [Int:Int], flag: CancellationFlag) throws -> [(Mesh,Int)] {
    let groups = Set(mesh.triangles.indices.map { paint[$0] ?? 0 }).sorted()
    guard groups.count >= 2 else { throw SliceBoxError.message("Paint at least two regions before splitting.") }
    var centers = [V3]()
    for group in groups {
      var sum = V3.zero, area = 0.0
      for (i,t) in mesh.triangles.enumerated() where (paint[i] ?? 0) == group {
        sum += t.center*t.area; area += t.area
      }
      guard area > 1e-10 else { throw SliceBoxError.message("A painted region has no usable surface area.") }
      centers.append(sum/area)
    }
    let bounds = mesh.bounds
    // Symmetric paint can have coincident centers. Use stable representatives
    // on the actual painted surface instead of inventing a cone or noisy seam.
    for i in centers.indices {
      if centers.indices.contains(where: { $0 != i && length(centers[$0]-centers[i]) < 0.0001 }) {
        let faces = mesh.triangles.enumerated().filter { (paint[$0.offset] ?? 0) == groups[i] }
        if let face = faces.max(by: { $0.element.area < $1.element.area }) {
          centers[i] = face.element.center * 0.9 + bounds.center * 0.1
        }
      }
    }
    let source = try NativeSolid(mesh)
    var result = [(Mesh,Int)]()
    func append(_ solid: NativeSolid,group: Int) throws {
      let mesh = try solid.mesh()
      guard !mesh.triangles.isEmpty else {
        throw SliceBoxError.message("A flat color region has no volume. Refine its painted area or use Follow paint boundaries.")
      }
      do { try MeshAudit.checked(mesh); result.append((mesh,group)) }
      catch {
        let islands = try solid.parts()
        guard islands.count > 1 else { throw error }
        for island in islands { let mesh = try island.mesh(); try MeshAudit.checked(mesh); result.append((mesh,group)) }
      }
    }
    for i in groups.indices {
      if flag.cancelled { throw CancellationError() }
      var own = source
      for j in groups.indices where j != i {
        let delta = centers[i]-centers[j]
        guard length(delta)>1e-7 else { throw SliceBoxError.message("Two painted regions have indistinguishable centers. Refine the regions.") }
        let n = unit(delta), offset = simd_dot((centers[i]+centers[j])/2,n)
        own = try own.plane(n,offset,positive:true)
      }
      try append(own,group:groups[i])
    }
    let volume = try source.mesh().volume
    guard abs(result.reduce(0) { $0+$1.0.volume }-volume) < max(0.1,volume*0.00001) else {
      throw SliceBoxError.message("Flat color cuts did not preserve the original volume.")
    }
    return result
  }
}
