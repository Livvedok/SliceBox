// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct PlaneCutRegion: Sendable {
  let index: Int
  let outer: [V3]
  let holes: [[V3]]
  let polygon: [SIMD2<Double>]
  let holePolygons: [[SIMD2<Double>]]
  let interior: V3
  let area: Double
  let radius: Double
  func contains(_ p: SIMD2<Double>) -> Bool {
    PlaneSection.inside(p,polygon:polygon) && !holePolygons.contains { PlaneSection.inside(p,polygon:$0) }
  }
}
struct PlaneSection: Sendable {
  let id = UUID()
  let point: V3,normal: V3,u: V3,v: V3
  let segments: [(V3,V3)]
  let regions: [PlaneCutRegion]
  let ambiguous: Bool
  func projected(_ p: V3) -> SIMD2<Double> { SIMD2(simd_dot(p-point,u),simd_dot(p-point,v)) }
  func region(at p: V3) -> PlaneCutRegion? { regions.first { $0.contains(projected(p)) } }
  func selected(options: EditOptions,model: EditorModel) -> PlaneCutRegion? {
    guard regions.count == options.cutRegionContourCount,options.cutRegionModel == model.id,let seed = options.cutRegionSeedLocal,
      let region = region(at:model.transform.apply(seed)) else { return nil }
    let scale = abs(model.transform.scale)
    // A contour that suddenly merges into the torso is no longer the picked
    // wrist/limb area. Require a fresh pick rather than silently widening a cut.
    guard region.holes.count == options.cutRegionHoleCount,region.area <= options.cutRegionAreaLocal*scale*scale*3.5,
      region.radius <= options.cutRegionRadiusLocal*scale*1.6 else { return nil }
    return region
  }
  static func inside(_ p: SIMD2<Double>,polygon: [SIMD2<Double>]) -> Bool {
    guard polygon.count>=3 else { return false }
    var result = false
    for i in polygon.indices {
      let a = polygon[i],b = polygon[(i+1)%polygon.count],d = b-a
      let t = max(0,min(1,simd_dot(p-a,d)/max(1e-20,simd_dot(d,d))))
      if simd_length_squared(p-a-d*t)<1e-12 { return true }
      if (a.y>p.y) != (b.y>p.y),p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x { result.toggle() }
    }
    return result
  }
  static func area(_ polygon: [SIMD2<Double>]) -> Double {
    polygon.indices.reduce(0) { sum,i in
      let a=polygon[i],b=polygon[(i+1)%polygon.count];return sum+(a.x*b.y-b.x*a.y)/2
    }
  }
  static func build(mesh: Mesh,tree: BVH? = nil,point: V3,normal: V3,flag: CancellationFlag? = nil) throws -> PlaneSection {
    if flag?.cancelled == true { throw CancellationError() }
    let (u,v,n) = ModelEditing.basis(normal)
    func uv(_ p: V3) -> SIMD2<Double> { SIMD2(simd_dot(p-point,u),simd_dot(p-point,v)) }
    var raw = [(V3,V3)]()
    var checked = 0
    func triangle(_ triangle: Triangle) throws {
      checked += 1
      if checked % 512 == 0,flag?.cancelled == true { throw CancellationError() }
      let vertices=triangle.vertices
      var hits = [V3]()
      for i in 0..<3 {
        let a=vertices[i],b=vertices[(i+1)%3],da=simd_dot(a-point,n),db=simd_dot(b-point,n)
        if (da<=0 && db>0) || (da>0 && db<=0) { hits.append(a+(b-a)*(da/(da-db))) }
      }
      if hits.count==2,length(hits[0]-hits[1])>1e-7 { raw.append((hits[0],hits[1])) }
    }
    func visit(_ node: BVH) throws {
      let center=node.bounds.center,half=node.bounds.size/2
      let distance=simd_dot(center-point,n),radius=simd_dot(half,abs(n))
      guard abs(distance)<=radius+1e-7 else { return }
      if radius<1e-10,abs(distance)<1e-7 { return }
      for face in node.triangles { try triangle(face) }
      if let left=node.left { try visit(left) }
      if let right=node.right { try visit(right) }
    }
    if let tree { try visit(tree) } else { for face in mesh.triangles { try triangle(face) } }
    var lookup = [VertexKey:Int](),points = [V3](),edges = Set<EdgeKey>()
    func id(_ p: V3) -> Int {
      let key=VertexKey(p)
      if let id=lookup[key] { return id }
      let id=points.count;lookup[key]=id;points.append(p);return id
    }
    for (a,b) in raw { let i=id(a),j=id(b);if i != j { edges.insert(EdgeKey(i,j)) } }
    var neighbors=Array(repeating:[Int](),count:points.count)
    for edge in edges { neighbors[edge.a].append(edge.b);neighbors[edge.b].append(edge.a) }
    let ambiguous=neighbors.contains { !$0.isEmpty && $0.count != 2 }
    guard !ambiguous else { return PlaneSection(point:point,normal:n,u:u,v:v,segments:raw,regions:[],ambiguous:true) }
    var visited=Set<Int>(),loops=[[V3]]()
    for start in points.indices where !visited.contains(start) && neighbors[start].count==2 {
      var previous = -1,current=start,loop=[V3]()
      repeat {
        guard visited.insert(current).inserted else { break }
        loop.append(points[current])
        let next=neighbors[current].first { $0 != previous }!
        previous=current;current=next
      } while current != start
      if current==start,loop.count>=3,abs(area(loop.map(uv)))>1e-8 { loops.append(loop) }
    }
    let polygons=loops.map { $0.map(uv) },areas=polygons.map { abs(area($0)) }
    var parents=[Int?](repeating:nil,count:loops.count)
    for i in loops.indices {
      parents[i]=loops.indices.filter { $0 != i && areas[$0]>areas[i]+1e-8 && inside(polygons[i][0],polygon:polygons[$0]) }.min { areas[$0]<areas[$1] }
    }
    func depth(_ i: Int) -> Int { var result=0,p=parents[i];while let j=p { result+=1;p=parents[j] };return result }
    var unsorted=[PlaneCutRegion]()
    for i in loops.indices where depth(i)%2==0 {
      let children=loops.indices.filter { parents[$0]==i }
      let polygon=polygons[i],holes=children.map { polygons[$0] }
      func insideMaterial(_ p: SIMD2<Double>) -> Bool { inside(p,polygon:polygon) && !holes.contains { inside(p,polygon:$0) } }
      let signed=area(polygon)
      var centroid=SIMD2<Double>.zero
      for j in polygon.indices {
        let a=polygon[j],b=polygon[(j+1)%polygon.count]
        centroid += (a+b)*(a.x*b.y-b.x*a.y)
      }
      centroid /= 6*signed
      var interior: SIMD2<Double>? = insideMaterial(centroid) ? centroid : nil
      if interior == nil {
        let order=polygon.indices.sorted { simd_length_squared(polygon[($0+1)%polygon.count]-polygon[$0])>simd_length_squared(polygon[($1+1)%polygon.count]-polygon[$1]) }
        for j in order {
          let a=polygon[j],b=polygon[(j+1)%polygon.count],d=b-a
          let inward=SIMD2(-d.y,d.x)*(signed>0 ? 1.0 : -1.0)/max(1e-12,simd_length(d))
          for epsilon in [0.01,0.001,0.0001] {
            let candidate=(a+b)/2+inward*epsilon
            if insideMaterial(candidate) { interior=candidate;break }
          }
          if interior != nil { break }
        }
      }
      guard let interior else { continue }
      let world=point+u*interior.x+v*interior.y
      let radius=loops[i].map { length($0-world) }.max() ?? 0
      unsorted.append(PlaneCutRegion(index:0,outer:loops[i],holes:children.map { loops[$0] },polygon:polygon,holePolygons:holes,interior:world,area:areas[i]-children.reduce(0) { $0+areas[$1] },radius:radius))
    }
    unsorted.sort { a,b in let x=uv(a.interior),y=uv(b.interior);return abs(x.x-y.x)>1e-6 ? x.x<y.x : x.y<y.y }
    let regions=unsorted.enumerated().map { i,r in PlaneCutRegion(index:i,outer:r.outer,holes:r.holes,polygon:r.polygon,holePolygons:r.holePolygons,interior:r.interior,area:r.area,radius:r.radius) }
    return PlaneSection(point:point,normal:n,u:u,v:v,segments:raw,regions:regions,ambiguous:false)
  }
}
