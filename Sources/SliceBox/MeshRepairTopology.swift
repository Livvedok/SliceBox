// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct RepairFaceKey: Hashable {let a:Int,b:Int,c:Int
  init(_ f:SIMD3<Int>){let s=[f.x,f.y,f.z].sorted();a=s[0];b=s[1];c=s[2]}
}
struct RepairCell: Hashable {let x:Int64,y:Int64,z:Int64
  init(_ p:V3,_ size:Double){x=Int64(floor(p.x/size));y=Int64(floor(p.y/size));z=Int64(floor(p.z/size))}
  init(_ x:Int64,_ y:Int64,_ z:Int64){self.x=x;self.y=y;self.z=z}
}
struct RepairEdge {let face:Int,a:Int,b:Int}
struct RepairTopology {
  var points=[V3](),faces=[SIMD3<Int>]()
  var removed=0,welded=0,flipped=0,holes=0
  init(_ mesh:Mesh,options:EditOptions,flag:CancellationFlag)throws {
    var lookup=[VertexKey:Int]()
    for (i,t) in mesh.triangles.enumerated(){
      if i%512==0,flag.cancelled {throw CancellationError()}
      guard t.vertices.allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_reduce_max(abs($0))<1e7}) else {throw SliceBoxError.message("Repair requires finite model coordinates below 10 million mm.")}
      var ids=[Int]()
      for p in t.vertices {let key=VertexKey(p);if let v=lookup[key]{ids.append(v)}else{lookup[key]=points.count;ids.append(points.count);points.append(p)}}
      if Set(ids).count<3 || t.area<1e-10 {removed+=1;continue}
      faces.append(SIMD3(ids[0],ids[1],ids[2]))
    }
    deduplicate()
    if options.repairWeld>0 {try weld(tolerance:options.repairWeld,flag:flag);deduplicate()}
    guard !faces.isEmpty else {throw SliceBoxError.message("No non-degenerate surface remains to repair.")}
  }
  mutating func deduplicate(){
    struct Bucket {var first:Int;var plus:Int;var minus:Int;var positive:SIMD3<Int>;var negative:SIMD3<Int>}
    var buckets=[RepairFaceKey:Bucket]()
    for (i,f) in faces.enumerated(){
      if Set([f.x,f.y,f.z]).count<3 || triangle(f).area<1e-10 {removed+=1;continue}
      let key=RepairFaceKey(f),positive=((f.x>f.y ? 1:0)+(f.x>f.z ? 1:0)+(f.y>f.z ? 1:0))%2==0
      if var bucket=buckets[key] {if positive {bucket.plus+=1;bucket.positive=f}else{bucket.minus+=1;bucket.negative=f};buckets[key]=bucket}
      else {buckets[key]=Bucket(first:i,plus:positive ? 1:0,minus:positive ? 0:1,positive:f,negative:f)}
    }
    var clean=[SIMD3<Int>]()
    for b in buckets.values.sorted(by:{$0.first<$1.first}) {
      let total=b.plus+b.minus
      if b.plus==b.minus {removed+=total}
      else {clean.append(b.plus>b.minus ? b.positive:b.negative);removed+=total-1}
    };faces=clean
  }
  func triangle(_ f:SIMD3<Int>)->Triangle {Triangle(a:points[f.x],b:points[f.y],c:points[f.z])}
  var mesh:Mesh {Mesh(triangles:faces.map(triangle))}
  func edges()->[EdgeKey:[RepairEdge]] {
    var result=[EdgeKey:[RepairEdge]]();result.reserveCapacity(faces.count*3/2)
    for (i,f) in faces.enumerated(){for (a,b) in [(f.x,f.y),(f.y,f.z),(f.z,f.x)] {result[EdgeKey(a,b),default:[]].append(RepairEdge(face:i,a:a,b:b))}}
    return result
  }
  mutating func weld(tolerance:Double,flag:CancellationFlag)throws {
    let all=edges(),boundary=Set(all.values.filter{$0.count==1}.flatMap{[$0[0].a,$0[0].b]}).sorted()
    var grid=[RepairCell:[Int]](),parent=Array(points.indices)
    for (i,v) in boundary.enumerated(){
      if i%512==0,flag.cancelled {throw CancellationError()}
      let p=points[v],cell=RepairCell(p,tolerance)
      var best:Int?,distance=tolerance*tolerance
      for x in -1...1 {for y in -1...1 {for z in -1...1 {
        for other in grid[RepairCell(cell.x+Int64(x),cell.y+Int64(y),cell.z+Int64(z))] ?? [] where all[EdgeKey(v,other)]==nil {
          let d=simd_length_squared(p-points[other]);if d<=distance {best=other;distance=d}
        }
      }}}
      if let best {parent[v]=best;welded+=1}else{grid[cell,default:[]].append(v)}
    }
    faces=faces.map{SIMD3(parent[$0.x],parent[$0.y],parent[$0.z])}
  }
  mutating func orient(flag:CancellationFlag)throws -> [Int] {
    let all=edges();var neighbors=Array(repeating:[(Int,Bool)](),count:faces.count)
    for entries in all.values where entries.count==2 {
      let a=entries[0],b=entries[1],same=a.a==b.a
      neighbors[a.face].append((b.face,same));neighbors[b.face].append((a.face,same))
    }
    var flips=[Bool?](repeating:nil,count:faces.count),component=[Int](repeating:-1,count:faces.count),next=0
    for start in faces.indices where flips[start]==nil {
      flips[start]=false;component[start]=next;var stack=[start],members=[Int]()
      while let face=stack.popLast(){
        members.append(face)
        if flag.cancelled {throw CancellationError()}
        for (other,same) in neighbors[face]{
          let expected=flips[face]! != same
          if let current=flips[other] {guard current==expected else {throw SliceBoxError.message("The surface is not consistently orientable. Use Rebuild solid for this damage.")}}
          else {flips[other]=expected;component[other]=next;stack.append(other)}
        }
      }
      if members.filter({flips[$0]==true}).count>members.count/2 {for id in members {flips[id] = !(flips[id]!)}}
      next+=1
    }
    for i in faces.indices where flips[i]==true {let f=faces[i];faces[i]=SIMD3(f.x,f.z,f.y);flipped+=1}
    return component
  }
  mutating func cap(options:EditOptions,flag:CancellationFlag)throws {
    let components=try orient(flag:flag),all=edges(),boundary=all.values.filter{$0.count==1}.map{$0[0]}
    guard !boundary.isEmpty else {return}
    guard options.repairCloseHoles else {throw SliceBoxError.message("Open edges remain. Enable Close holes or use Rebuild solid.")}
    var outgoing=[Int:RepairEdge](),incoming=Set<Int>()
    for edge in boundary {
      guard outgoing[edge.b]==nil,incoming.insert(edge.a).inserted else {throw SliceBoxError.message("A boundary branches at a non-manifold junction. Use Rebuild solid to resolve it.")}
      outgoing[edge.b]=edge
    }
    struct Loop {let ids:[Int],component:Int,normal:V3,center:V3,area:Double}
    var loops=[Loop](),seen=Set<Int>()
    for start in outgoing.keys.sorted() where !seen.contains(start){
      var ids=[Int](),v=start
      repeat {
        guard let edge=outgoing[v],seen.insert(v).inserted else {throw SliceBoxError.message("An open seam could not form a closed boundary. Increase seam tolerance or use Rebuild solid.")}
        ids.append(v);v=edge.a
      }while v != start
      guard ids.count>=3 else {throw SliceBoxError.message("The boundary is too small to cap.")}
      let box=Bounds(ids.map{points[$0]})
      guard length(box.size)<=options.repairMaxHole else {throw SliceBoxError.message(String(format:"A hole spans %.2f mm, above the %.2f mm limit. Increase Maximum hole size or use Rebuild solid.",length(box.size),options.repairMaxHole))}
      let center=ids.reduce(V3.zero){$0+points[$1]}/Double(ids.count)
      let n=ids.indices.reduce(V3.zero){$0+simd_cross(points[ids[$1]]-center,points[ids[($1+1)%ids.count]]-center)}
      guard length(n)>1e-10 else {throw SliceBoxError.message("The boundary cannot be projected safely. Use Rebuild solid.")}
      loops.append(Loop(ids:ids,component:components[outgoing[start]!.face],normal:unit(n),center:center,area:length(n)/2))
      guard loops.count<=4096 else {throw SliceBoxError.message("More than 4,096 open boundary loops were found. Use Rebuild solid for heavily fragmented surfaces.")}
    }
    var remaining=Set(loops.indices)
    while let first=remaining.max(by:{loops[$0].area<loops[$1].area}){
      if flag.cancelled {throw CancellationError()}
      let outer=loops[first],(u,v,n)=ModelEditing.basis(outer.normal)
      let group=remaining.filter {i in
        let loop=loops[i]
        return loop.component==outer.component && abs(simd_dot(loop.normal,n))>0.99999 && loop.ids.allSatisfy{abs(simd_dot(points[$0]-outer.center,n))<0.001}
      }.sorted()
      let indices=group.contains(first) ? group:[first]
      var ids=[Int](),xy=[Double](),sizes=[Int32]()
      for i in indices {remaining.remove(i);sizes.append(Int32(loops[i].ids.count));for id in loops[i].ids {let p=points[id]-outer.center;ids.append(id);xy += [simd_dot(p,u),simd_dot(p,v)]}}
      var triangles=[Int32](repeating:0,count:(ids.count+indices.count*2)*3)
      let count=xy.withUnsafeBufferPointer{x in sizes.withUnsafeBufferPointer{s in pb_triangulate(x.baseAddress,s.baseAddress,Int32(sizes.count),&triangles,Int32(triangles.count))}}
      guard count>0,count%3==0 else {throw SliceBoxError.message("Could not triangulate the hole without crossing its boundary. Use Rebuild solid. \(String(cString:pb_error()))")}
      for i in stride(from:0,to:Int(count),by:3){faces.append(SIMD3(ids[Int(triangles[i])],ids[Int(triangles[i+1])],ids[Int(triangles[i+2])]))}
      holes+=indices.count
    }
  }
  mutating func orientShells(flag:CancellationFlag)throws {
    let component=try orient(flag:flag),groups=Dictionary(grouping:faces.indices,by:{component[$0]}).values.map{Array($0)}
    guard groups.count<=1024 else {throw SliceBoxError.message("Too many loose surface patches. Use Rebuild solid.")}
    let meshes=groups.map{Mesh(triangles:$0.map{triangle(faces[$0])})},trees=meshes.map{BVH($0.triangles)},bounds=meshes.map(\.bounds)
    for i in groups.indices {
      if flag.cancelled {throw CancellationError()}
      var containers=[Int]()
      for j in groups.indices where i != j && bounds[j].contains(bounds[i].min) && bounds[j].contains(bounds[i].max) {
        var inside=true
        for (k,face) in meshes[i].triangles.enumerated(){if k%512==0,flag.cancelled {throw CancellationError()};if !trees[j].contains(face.center){inside=false;break}}
        if inside {containers.append(j)}
      }
      // Preserve relative cavity/solid winding. Nested outward solids should
      // union, not turn into invented cavities; a globally inverted hollow
      // object needs all of its shells reversed together.
      let outer=containers.max(by:{abs(ModelEditing.signedVolume(meshes[$0]))<abs(ModelEditing.signedVolume(meshes[$1]))}) ?? i
      if ModelEditing.signedVolume(meshes[outer])<0 {for id in groups[i]{let f=faces[id];faces[id]=SIMD3(f.x,f.z,f.y);flipped+=1}}
    }
  }
}
