// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

// References are model-local and deliberately reject disappeared/merged areas.
struct CutSurfaceReference:Codable,Equatable,Sendable {
  var seed:V3,area:Double,radius:Double,count:Int
  var valid:Bool {AssemblyPlan.finite(seed) && area.isFinite && area>0 && radius.isFinite && radius>0 && (1...256).contains(count)}
}
struct CutSurfaceArea:Sendable {
  var index:Int,mesh:Mesh,boundary:[V3],seed:V3,area:Double,radius:Double
  func reference(count:Int)->CutSurfaceReference {CutSurfaceReference(seed:seed,area:area,radius:radius,count:count)}
}
final class CutSurfaceAreas:@unchecked Sendable {
  let areas:[CutSurfaceArea],trees:[BVH]
  init(_ areas:[CutSurfaceArea]) {self.areas=areas;trees=areas.map{BVH($0.mesh.triangles)}}
  static func build(source:NativeSolid,cutter:NativeSolid,flag:CancellationFlag)throws ->CutSurfaceAreas {
    if flag.cancelled{throw CancellationError()}
    let inside=try source.boolean(cutter,2).mesh(),surface=BVH(try cutter.mesh().triangles),material=BVH(try source.mesh().triangles)
    var faces=[Triangle]()
    for (i,t) in inside.triangles.enumerated() {
      if i%256==0,flag.cancelled{throw CancellationError()}
      guard let (other,d)=surface.nearestTriangle(t.center,limit:1e-8),d<1e-8,simd_dot(t.normal,other.normal)>0.999,
        [0.001,0.01].contains(where:{material.contains(t.center+t.normal*$0) && material.contains(t.center-t.normal*$0)}) else{continue}
      faces.append(t)
    }
    struct Edge:Hashable {let a:String,b:String
      init(_ p:V3,_ q:V3){func key(_ v:V3)->String {"\(Int64((v.x*100000).rounded()))/\(Int64((v.y*100000).rounded()))/\(Int64((v.z*100000).rounded()))"};let x=key(p),y=key(q);a=min(x,y);b=max(x,y)}
    }
    var parent=Array(faces.indices),edges=[Edge:Int]()
    func root(_ i:Int)->Int {var n=i;while parent[n] != n {parent[n]=parent[parent[n]];n=parent[n]};return n}
    for (i,t) in faces.enumerated(){for (a,b) in [(t.a,t.b),(t.b,t.c),(t.c,t.a)] {
      let edge=Edge(a,b);if let j=edges[edge]{parent[root(i)]=root(j)}else{edges[edge]=i}
    }}
    let grouped=Dictionary(grouping:faces.indices,by:{root($0)})
    let groups=grouped.values.map{indices in indices.map{faces[$0]}}.sorted{a,b in
      let p=Bounds(a.flatMap(\.vertices)).center,q=Bounds(b.flatMap(\.vertices)).center
      return p.x != q.x ? p.x<q.x:p.y != q.y ? p.y<q.y:p.z<q.z
    }
    guard groups.count<=256 else{throw SliceBoxError.message("Too many cut areas. Simplify the cut or repair the model first.")}
    let areas=groups.enumerated().map{index,triangles in
      var boundary=[Edge:(Int,V3,V3)]()
      for t in triangles {for (a,b) in [(t.a,t.b),(t.b,t.c),(t.c,t.a)]{let e=Edge(a,b);boundary[e]=((boundary[e]?.0 ?? 0)+1,a,b)}}
      let mesh=Mesh(triangles:triangles),largest=triangles.max{$0.area<$1.area}!
      return CutSurfaceArea(index:index,mesh:mesh,boundary:boundary.values.filter{$0.0==1}.flatMap{[$0.1,$0.2]},seed:largest.center,area:triangles.reduce(0){$0+$1.area},radius:max(0.01,length(mesh.bounds.size)*0.5))
    }
    return CutSurfaceAreas(areas)
  }
  func area(at p:V3,tolerance:Double=0.002)->Int? {
    var best=tolerance*tolerance,result:Int?
    for i in trees.indices {let d=trees[i].nearestSquared(p,limit:best);if d<best {best=d;result=i}}
    return result
  }
  func resolved(_ references:[CutSurfaceReference])->Set<Int>? {
    var result=Set<Int>()
    for ref in references {
      guard ref.valid,ref.count==areas.count else{return nil}
      let matches=areas.indices.compactMap{i -> (Int,Double)? in
        let a=areas[i],ratio=a.area/ref.area
        guard (0.5...2).contains(ratio) else{return nil}
        let limit=max(0.05,ref.radius*0.35),d=trees[i].nearestSquared(ref.seed,limit:limit*limit)
        return d<limit*limit ? (i,d):nil
      }.sorted{$0.1<$1.1}
      guard let first=matches.first,matches.count<2 || matches[1].1-first.1>1e-8 else{return nil}
      result.insert(first.0)
    }
    return result
  }
  func selected(_ references:[CutSurfaceReference]?)throws ->Set<Int> {
    guard let references else{return Set(areas.indices)}
    guard !references.isEmpty,let result=resolved(references),result.count==references.count else{throw SliceBoxError.message("Select the highlighted cut areas again. A selected area moved, disappeared or merged with another area.")}
    return result
  }
}
