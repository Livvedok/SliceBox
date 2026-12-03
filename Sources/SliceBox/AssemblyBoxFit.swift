// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct AssemblyFittedBox:Codable,Equatable,Sendable {
  var center:V3
  var axes:[V3]
  var size:V3
  var cells:Int
  var volume:Double {size.x*size.y*size.z}
  var corners:[V3] {(0..<8).map{i in center+axes[0]*size.x*(i&1==0 ? -0.5:0.5)+axes[1]*size.y*(i&2==0 ? -0.5:0.5)+axes[2]*size.z*(i&4==0 ? -0.5:0.5)}}
  static func fit(_ points:[V3],cell:Double,frames:[[V3]]=[])->AssemblyFittedBox {
    let mean=points.reduce(V3.zero,+)/Double(points.count)
    var covariance=simd_double3x3(0)
    for p in points {let d=p-mean;for j in 0..<3 {covariance[j]+=d*d[j]}}
    var eigenvectors=matrix_identity_double3x3
    for _ in 0..<16 {
      var p=0,q=1
      for (a,b) in [(0,2),(1,2)] where abs(covariance[a][b])>abs(covariance[p][q]) {p=a;q=b}
      if abs(covariance[p][q])<1e-10 {break}
      let angle=0.5*atan2(2*covariance[p][q],covariance[q][q]-covariance[p][p]),c=cos(angle),s=sin(angle)
      var turn=matrix_identity_double3x3;turn[p][p]=c;turn[q][q]=c;turn[p][q] = -s;turn[q][p]=s
      covariance=turn.transpose*covariance*turn;eigenvectors=eigenvectors*turn
    }
    var order=[0,1,2];order.sort{covariance[$0][$0]>covariance[$1][$1]}
    var axes=order.map{unit(eigenvectors[$0])}
    for i in 0..<2 {let k=(0..<3).max{abs(axes[i][$0])<abs(axes[i][$1])}!;if axes[i][k]<0{axes[i] = -axes[i]}}
    axes[2]=unit(simd_cross(axes[0],axes[1]));axes[1]=unit(simd_cross(axes[2],axes[0]))
    func enclosing(_ frame:[V3])->AssemblyFittedBox {
      var lo=V3(repeating:.infinity),hi=V3(repeating:-.infinity)
      for p in points {let d=p-mean,v=V3(simd_dot(d,frame[0]),simd_dot(d,frame[1]),simd_dot(d,frame[2]));lo=simd_min(lo,v);hi=simd_max(hi,v)}
      let padding=V3(frame[0].absoluteSum,frame[1].absoluteSum,frame[2].absoluteSum)*cell
      let mid=(lo+hi)/2,center=mean+frame[0]*mid.x+frame[1]*mid.y+frame[2]*mid.z
      return AssemblyFittedBox(center:center,axes:frame,size:hi-lo+padding,cells:points.count)
    }
    let candidates=[axes,[V3(1,0,0),V3(0,1,0),V3(0,0,1)]]+frames
    return candidates.map(enclosing).min{$0.volume<$1.volume}!
  }
}
private extension V3 {var absoluteSum:Double {abs(x)+abs(y)+abs(z)}}
struct AssemblyBoxFitReport:Codable,Equatable,Sendable {
  var cellSize:Double,occupiedCells:Int,iterations:Int,boxes:Int,connections:Int
  var initialBoxVolume:Double,fittedBoxVolume:Double
}
struct AssemblySolidGrid {
  let origin:V3,step:Double,nx:Int,ny:Int,nz:Int
  let ids:[Int],points:[V3],lookup:[Int:Int]
  static let offsets:[SIMD3<Int>] = (-1...1).flatMap{x in (-1...1).flatMap{y in (-1...1).compactMap{z in
    let d=abs(x)+abs(y)+abs(z);return d>0 && d<=2 ? SIMD3(x,y,z):nil
  }}}
  static func build(mesh:Mesh,tree:BVH,resolution:Int,flag:CancellationFlag)throws ->AssemblySolidGrid {
    let b=mesh.bounds,step=simd_reduce_max(b.size)/Double(resolution),origin=b.min-V3(repeating:step*0.37)
    let sizes=SIMD3<Int>(Int(ceil(b.size.x/step))+2,Int(ceil(b.size.y/step))+2,Int(ceil(b.size.z/step))+2)
    guard step>0,sizes.x*sizes.y*sizes.z<2_000_000 else{throw SliceBoxError.message("Box fitting grid exceeds its resolution limit.")}
    var ids=[Int](),points=[V3](),lookup=[Int:Int]()
    for y in 0..<sizes.y {for x in 0..<sizes.x {
      if flag.cancelled{throw CancellationError()}
      let p=origin+V3((Double(x)+0.5)*step,(Double(y)+0.5)*step,-step)
      var hits=[Double]();tree.allHits(p,V3(0,0,1),into:&hits);hits.sort()
      var unique=[Double]()
      for d in hits where unique.last.map({d-$0>step*1e-6}) ?? true {unique.append(d)}
      guard unique.count%2==0 else{continue}
      for k in stride(from:0,to:unique.count,by:2) {
        let low=p.z+unique[k],high=p.z+unique[k+1]
        let a=max(0,Int(ceil((low-origin.z)/step-0.5))),z=min(sizes.z-1,Int(floor((high-origin.z)/step-0.5)))
        if a>z{continue}
        for zz in a...z {let id=x+sizes.x*(y+sizes.y*zz)
          if lookup[id] != nil{continue}
          lookup[id]=ids.count;ids.append(id);points.append(origin+V3(Double(x)+0.5,Double(y)+0.5,Double(zz)+0.5)*step)
        }
      }
    }}
    guard !ids.isEmpty else{throw SliceBoxError.message("The model is too thin for box fitting at this sensitivity. Increase sensitivity or repair the mesh.")}
    return AssemblySolidGrid(origin:origin,step:step,nx:sizes.x,ny:sizes.y,nz:sizes.z,ids:ids,points:points,lookup:lookup)
  }
  func neighbors(_ index:Int)->[Int] {
    let id=ids[index],x=id%nx,y=(id/nx)%ny,z=id/(nx*ny)
    return Self.offsets.compactMap{d in let a=x+d.x,b=y+d.y,c=z+d.z
      guard a>=0,b>=0,c>=0,a<nx,b<ny,c<nz else{return nil};return lookup[a+nx*(b+ny*c)]
    }
  }
  func components(_ indices:[Int])->[[Int]] {
    var remaining=Set(indices),result=[[Int]]()
    for start in indices where remaining.remove(start) != nil {
      var group=[start],cursor=0
      while cursor<group.count {for n in neighbors(group[cursor]) where remaining.remove(n) != nil {group.append(n)};cursor+=1}
      result.append(group)
    };return result
  }
}
struct AssemblyBoxLeaf {var indices:[Int];var box:AssemblyFittedBox}
struct AssemblyBoxConnection {var a:Int,b:Int,points:[V3]}
struct AssemblyBoxFit {
  var grid:AssemblySolidGrid,leaves:[AssemblyBoxLeaf],connections:[AssemblyBoxConnection],report:AssemblyBoxFitReport
}
enum AssemblyBoxFitting {
  static func fit(mesh:Mesh,tree:BVH,options:AssemblyDetectionOptions,flag:CancellationFlag)throws ->AssemblyBoxFit {
    let grid=try AssemblySolidGrid.build(mesh:mesh,tree:tree,resolution:56+Int(options.sensitivity*40),flag:flag)
    func leaf(_ indices:[Int],frames:[[V3]]=[])->AssemblyBoxLeaf {AssemblyBoxLeaf(indices:indices,box:.fit(indices.map{grid.points[$0]},cell:grid.step,frames:frames))}
    var leaves=grid.components(Array(grid.ids.indices)).map{leaf($0)}
    guard leaves.count<=64 else{throw SliceBoxError.message("More than 64 disconnected regions were sampled. Use Split first or reduce detection sensitivity.")}
    let initial=leaves.reduce(0){$0+$1.box.volume},maxBoxes=12+Int(options.sensitivity*28)
    let minCells=max(4,Int(Double(grid.ids.count)*options.minimumVolumeFraction)),voxel=pow(grid.step,3)
    var iterations=0
    while leaves.count<maxBoxes {
      if flag.cancelled{throw CancellationError()}
      var bestGain=0.0,bestIndex:Int?,bestChildren=[AssemblyBoxLeaf]()
      for (i,parent) in leaves.enumerated() where parent.indices.count>=minCells*2 {
        for axis in parent.box.axes {
          let sorted=parent.indices.sorted{simd_dot(grid.points[$0],axis)<simd_dot(grid.points[$1],axis)}
          let lo=simd_dot(grid.points[sorted[0]],axis),hi=simd_dot(grid.points[sorted.last!],axis)
          // Split physical box space, not equal populations: a hand or a hat
          // can occupy only a few percent of the parent solid's voxels.
          for fraction in [0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8,0.9] {
            let value=lo+(hi-lo)*fraction
            var low=0,high=sorted.count
            while low<high {let mid=(low+high)/2;if simd_dot(grid.points[sorted[mid]],axis)<=value{low=mid+1}else{high=mid}}
            let k=low
            guard k>=minCells,sorted.count-k>=minCells else{continue}
            let a=leaf(Array(sorted[..<k]),frames:[parent.box.axes]),b=leaf(Array(sorted[k...]),frames:[parent.box.axes])
            // Refitting child boxes must recover enough empty space to pay for
            // another primitive. This keeps bulky heads/bodies together.
            let complexity=Double(grid.ids.count)*voxel/Double(maxBoxes)*0.03
            let gain=parent.box.volume-a.box.volume-b.box.volume-complexity
            guard gain>bestGain,gain>parent.box.volume*(0.008-options.sensitivity*0.005) else{continue}
            bestGain=gain;bestIndex=i;bestChildren=[a,b]
          }
        }
      }
      guard let bestIndex else{break}
      var children=[AssemblyBoxLeaf]()
      for child in bestChildren {for group in grid.components(child.indices){children.append(leaf(group,frames:[child.box.axes]))}}
      guard leaves.count-1+children.count<=64 else{break}
      leaves.remove(at:bestIndex);leaves.insert(contentsOf:children,at:bestIndex);iterations+=1
    }
    // Recover actual solid adjacency; touching box bounds alone would falsely
    // join nearby fingers or an arm to the torso across an air gap.
    var owner=[Int:Int]()
    for (i,l) in leaves.enumerated(){for p in l.indices{owner[p]=i}}
    var contacts=[EdgeKey:[V3]]()
    for p in grid.ids.indices {guard let a=owner[p] else{continue};for n in grid.neighbors(p) {
      guard let b=owner[n],a<b else{continue}
      contacts[EdgeKey(a,b),default:[]].append((grid.points[p]+grid.points[n])/2)
    }}
    let connections=contacts.keys.sorted{$0.a==$1.a ? $0.b<$1.b:$0.a<$1.a}.map{AssemblyBoxConnection(a:$0.a,b:$0.b,points:contacts[$0]!)}
    let report=AssemblyBoxFitReport(cellSize:grid.step,occupiedCells:grid.ids.count,iterations:iterations,boxes:leaves.count,connections:connections.count,initialBoxVolume:initial,fittedBoxVolume:leaves.reduce(0){$0+$1.box.volume})
    return AssemblyBoxFit(grid:grid,leaves:leaves,connections:connections,report:report)
  }
}
