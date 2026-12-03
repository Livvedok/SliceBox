// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum ConnectorKind: String, CaseIterable {
  case round = "Round pin", square = "Square pin", hex = "Hexagonal pin"
  case taperedRound = "Tapered round", quadrangular = "Quadrangular frustum", hexagonal = "Hexagonal frustum", dovetail = "Trapezoid key"
  static func resolve(_ name: String) -> ConnectorKind {
    if name == "Interlocking dovetail" { return .dovetail }
    return ConnectorKind(rawValue:name) ?? .hexagonal
  }
  var usesAngle: Bool { [.taperedRound,.quadrangular,.hexagonal].contains(self) }
  var tapered: Bool { [.taperedRound,.quadrangular,.hexagonal,.dovetail].contains(self) }
}
struct KeyCandidate { let point: V3, normal: V3, margin: Double }
extension ModelEditing {
  static func keySamples(normal: V3, options: EditOptions) throws -> [V3] {
    let mesh = try connector(at:.zero,normal:normal,options:options,clearance:abs(options.tolerance)+0.15)
    var points = [VertexKey:V3]()
    for p in mesh.triangles.flatMap(\.vertices) {
      points[VertexKey(p)] = p
      let middle = p-normal*simd_dot(p,normal)
      points[VertexKey(middle)] = middle
    }
    points[VertexKey(.zero)] = .zero
    return Array(points.values)
  }
  static func cutSection(_ mesh: Mesh,point: V3,normal: V3) -> [(V3,V3)] {
    mesh.triangles.compactMap { triangle in
      let vertices = triangle.vertices
      var points = [V3]()
      for i in 0..<3 {
        let a = vertices[i], b = vertices[(i+1)%3]
        let da = simd_dot(a-point,normal), db = simd_dot(b-point,normal)
        if (da <= 0 && db > 0) || (da > 0 && db <= 0) { points.append(a+(b-a)*(da/(da-db))) }
      }
      return points.count == 2 && length(points[0]-points[1])>1e-7 ? (points[0],points[1]) : nil
    }
  }
  static func planeKeyCandidates(points: [V3],segments: [(V3,V3)],origin: V3,normal: V3,options: EditOptions,
    fits: (V3) -> Bool) -> [KeyCandidate] {
    guard !points.isEmpty else { return [] }
    let (u,v,_) = basis(normal)
    func uv(_ p: V3) -> SIMD2<Double> { SIMD2(simd_dot(p-origin,u),simd_dot(p-origin,v)) }
    let projected = points.map(uv)
    let lo = SIMD2(projected.map(\.x).min()!,projected.map(\.y).min()!)
    let hi = SIMD2(projected.map(\.x).max()!,projected.map(\.y).max()!)
    let span = hi-lo
    let pitch = max(0.5,min(2,options.connectorWidth*0.4),sqrt(max(0,span.x*span.y)/40000))
    let nx = max(1,Int(ceil(span.x/pitch))), ny = max(1,Int(ceil(span.y/pitch)))
    let edges = segments.map { (uv($0.0),uv($0.1)) }
    func margin(_ p: SIMD2<Double>) -> Double {
      var best = Double.infinity
      for (a,b) in edges {
        let d = b-a
        let t = max(0,min(1,simd_dot(p-a,d)/max(1e-20,simd_dot(d,d))))
        best = min(best,simd_length_squared(p-a-d*t))
      }
      return best.isFinite ? sqrt(best) : min(span.x,span.y)/2
    }
    var candidates = [KeyCandidate]()
    let center = (lo+hi)/2
    candidates.append(KeyCandidate(point:origin+u*center.x+v*center.y,normal:normal,margin:margin(center)))
    for x in 0..<nx { for y in 0..<ny {
      let p = lo + SIMD2((Double(x)+0.5)*span.x/Double(nx),(Double(y)+0.5)*span.y/Double(ny))
      candidates.append(KeyCandidate(point:origin+u*p.x+v*p.y,normal:normal,margin:margin(p)))
    } }
    candidates.sort { $0.margin > $1.margin }
    var valid = [KeyCandidate]()
    for candidate in candidates where fits(candidate.point) {
      valid.append(candidate)
      if options.connectorCount == 1 || valid.count >= 512 { break }
    }
    return valid
  }
  static func spacedKeys(_ candidates: [KeyCandidate],options: EditOptions,excluding: [V3] = []) -> [KeyCandidate] {
    let count = max(0,min(100,options.connectorCount))
    guard count > 0, !candidates.isEmpty else { return [] }
    let envelope = try? keySamples(normal:V3(0,0,1),options:options)
    let diameter = (envelope?.map { length(V3($0.x,$0.y,0)) }.max() ?? (options.connectorWidth/2+abs(options.tolerance)+0.15))*2
    let spacing = max(options.connectorSpacing,diameter)
    let available = candidates.filter { c in !excluding.contains { length($0-c.point)<spacing } }
    guard !available.isEmpty else { return [] }
    var best = [KeyCandidate](), bestMargin = -Double.infinity
    for step in 0..<min(64,available.count) {
      let index = step*max(1,available.count-1)/max(1,min(64,available.count)-1)
      var placed = [available[index]]
      for candidate in available where placed.count < count {
        if placed.allSatisfy({ length($0.point-candidate.point)>=spacing }) { placed.append(candidate) }
      }
      let margin = placed.map(\.margin).min() ?? 0
      if placed.count > best.count || (placed.count == best.count && margin>bestMargin) { best = placed; bestMargin = margin }
    }
    return best
  }
  static func adaptiveKeys(mesh: Mesh,options: EditOptions) -> [V3] {
    guard options.finite,options.connectorCount>0,options.connectorWidth>0.5 else { return [] }
    let field = MeshField(mesh)
    func contains(_ p: V3) -> Bool { field.components.contains { $0.contains(p) } }
    if !options.path.isEmpty {
      let n = unit(options.normal), bounds = mesh.bounds
      var candidates = [KeyCandidate]()
      let pitch = max(0.75,min(2,options.connectorWidth*0.5))
      let span = length(bounds.size)
      for (a,b) in zip(options.path,options.path.dropFirst()) {
        let steps = max(1,Int(ceil(length(b-a)/pitch)))
        for i in 0...steps {
          let p = a+(b-a)*Double(i)/Double(steps)
          let direction = freeCutNormal(at:p,options:options)
          guard let samples = try? keySamples(normal:options.connectorFlip ? -direction:direction,options:options) else { return [] }
          for h in stride(from:-span,through:span,by:pitch) {
            let q = p+n*h
            if contains(q),samples.allSatisfy({ contains(q+$0) }) {
              candidates.append(KeyCandidate(point:q,normal:direction,margin:sqrt(field.bvh.nearestSquared(q))))
            }
          }
        }
      }
      candidates.sort { $0.margin>$1.margin }
      return spacedKeys(candidates,options:options).map(\.point)
    }
    let n = unit(options.normal)
    let segments = cutSection(mesh,point:options.point,normal:n)
    guard let samples = try? keySamples(normal:options.connectorFlip ? -n:n,options:options) else { return [] }
    let candidates = planeKeyCandidates(points:segments.flatMap { [$0.0,$0.1] },segments:segments,
      origin:options.point,normal:n,options:options) { p in contains(p) && samples.allSatisfy { contains(p+$0) } }
    return spacedKeys(candidates,options:options).map(\.point)
  }
  static func boundaryKeys(_ a: Mesh,_ b: Mesh,options: EditOptions,excluding: [V3],faceFilter: ((Triangle)->Bool)? = nil,allowed: (V3,V3) -> Bool = { _,_ in true }) -> [KeyCandidate] {
    let aTree = BVH(a.triangles), bTree = BVH(b.triangles)
    let tolerance = max(0.001,options.precision*0.05)
    let faces = a.triangles.filter { $0.area>1e-6 && (faceFilter?($0) ?? true) && bTree.nearestSquared($0.center)<tolerance*tolerance }
    var planes = [String:[Triangle]]()
    for face in faces {
      let n = face.normal, d = simd_dot(face.center,n)
      let key = "\(Int((n.x*10000).rounded()))/\(Int((n.y*10000).rounded()))/\(Int((n.z*10000).rounded()))/\(Int((d*1000).rounded()))"
      planes[key,default:[]].append(face)
    }
    var candidates = [KeyCandidate]()
    for key in planes.keys.sorted() {
      let faces = planes[key]!, normal = faces[0].normal, origin = faces[0].center
      guard let samples = try? keySamples(normal:options.connectorFlip ? -normal:normal,options:options) else { continue }
      let points = faces.flatMap(\.vertices)
      let segments = faces.flatMap { [($0.a,$0.b),($0.b,$0.c),($0.c,$0.a)] }
      let found = planeKeyCandidates(points:points,segments:segments,origin:origin,normal:normal,options:options) { p in
        guard allowed(p,normal),aTree.contains(p-normal*0.05),bTree.contains(p+normal*0.05) else { return false }
        return samples.allSatisfy { v in
          let q = p+v
          return aTree.contains(q) || bTree.contains(q)
            || aTree.contains(q-normal*0.0005) || bTree.contains(q+normal*0.0005)
        }
      }
      candidates += found
    }
    candidates.sort { $0.margin>$1.margin }
    return spacedKeys(candidates,options:options,excluding:excluding)
  }
}
