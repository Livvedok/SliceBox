// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyBoxConnections {
  static func candidates(fit:AssemblyBoxFit,mesh:Mesh,tree:BVH,options:AssemblyDetectionOptions,flag:CancellationFlag)throws ->[AssemblyDetectionCandidate] {
    let grid=fit.grid,total=Double(grid.ids.count)*pow(grid.step,3)
    var graph=Array(repeating:[Int](),count:fit.leaves.count)
    for (i,e) in fit.connections.enumerated(){graph[e.a].append(i);graph[e.b].append(i)}
    func component(_ seed:Int,excluding edge:Int)->Set<Int> {
      var visited:Set<Int>=[seed],queue=[seed],cursor=0
      while cursor<queue.count {
        let v=queue[cursor];cursor+=1
        for e in graph[v] where e != edge {let link=fit.connections[e],n=link.a==v ? link.b:link.a
          if visited.insert(n).inserted{queue.append(n)}
        }
      };return visited
    }
    struct Joint {var side:Set<Int>,links:[Int]}
    var joints=[Joint](),seen=Set<String>()
    func append(_ side:Set<Int>) {
      let complement=Set(fit.leaves.indices).subtracting(side)
      let a=side.reduce(0){$0+fit.leaves[$1].indices.count},b=complement.reduce(0){$0+fit.leaves[$1].indices.count}
      let selected=a<b ? side:complement,key=selected.sorted().map(String.init).joined(separator:",")
      guard !selected.isEmpty,seen.insert(key).inserted else{return}
      let links=fit.connections.indices.filter{selected.contains(fit.connections[$0].a) != selected.contains(fit.connections[$0].b)}
      if !links.isEmpty {joints.append(Joint(side:selected,links:links))}
    }
    for edge in fit.connections.indices {
      let c=fit.connections[edge],side=component(c.a,excluding:edge)
      if !side.contains(c.b){append(side)}
    }
    // Minimum interface cuts recover appendages whose box boundary is spread
    // across several neighbors. This avoids treating a small box-graph cycle
    // as evidence that a wrist or shoulder cannot be separated.
    let root=fit.leaves.indices.max{fit.leaves[$0].indices.count<fit.leaves[$1].indices.count}!
    let n=fit.leaves.count
    for seed in fit.leaves.indices where seed != root {
      if flag.cancelled{throw CancellationError()}
      var capacity=Array(repeating:Array(repeating:0.0,count:n),count:n)
      for c in fit.connections {let weight=Double(c.points.count);capacity[c.a][c.b]+=weight;capacity[c.b][c.a]+=weight}
      while true {
        var parent=Array(repeating:-1,count:n),queue=[seed],cursor=0;parent[seed]=seed
        while cursor<queue.count,parent[root]<0 {
          let a=queue[cursor];cursor+=1
          for b in 0..<n where parent[b]<0 && capacity[a][b]>1e-8 {parent[b]=a;queue.append(b)}
        }
        if parent[root]<0{break}
        var flow=Double.infinity,v=root
        while v != seed {flow=min(flow,capacity[parent[v]][v]);v=parent[v]}
        v=root
        while v != seed {let p=parent[v];capacity[p][v]-=flow;capacity[v][p]+=flow;v=p}
      }
      var side:Set<Int>=[seed],queue=[seed],cursor=0
      while cursor<queue.count {let a=queue[cursor];cursor+=1
        for b in 0..<n where capacity[a][b]>1e-8 && side.insert(b).inserted {queue.append(b)}
      }
      append(side)
    }
    var result=[AssemblyDetectionCandidate]()
    for connection in joints {
      if flag.cancelled{throw CancellationError()}
      let side=connection.side,count=side.reduce(0){$0+fit.leaves[$1].indices.count},volume=Double(count)*pow(grid.step,3)
      guard volume>total*options.minimumVolumeFraction,Double(count)<Double(grid.ids.count)*0.45 else{continue}
      let points=connection.links.flatMap{fit.connections[$0].points}
      var inside=V3.zero,outside=V3.zero,weight=0.0
      var adjacent=Set<Int>()
      for link in connection.links {
        let e=fit.connections[link],a=side.contains(e.a) ? e.a:e.b,b=a==e.a ? e.b:e.a,w=Double(e.points.count)
        inside+=fit.leaves[a].box.center*w;outside+=fit.leaves[b].box.center*w;weight+=w;adjacent.insert(a);adjacent.insert(b)
      }
      inside/=weight;outside/=weight
      let joint=points.reduce(V3.zero,+)/Double(points.count)
      let toward=unit(inside-joint),indices=side.sorted().flatMap{fit.leaves[$0].indices}
      let target=indices.max{simd_dot(grid.points[$0]-joint,toward)<simd_dot(grid.points[$1]-joint,toward)}.map{grid.points[$0]}
      var support=stride(from:0,to:indices.count,by:max(1,indices.count/48)).prefix(48).map{grid.points[indices[$0]]}
      for axis in 0..<3 {
        if let i=indices.min(by:{grid.points[$0][axis]<grid.points[$1][axis]}){support.append(grid.points[i])}
        if let i=indices.max(by:{grid.points[$0][axis]<grid.points[$1][axis]}){support.append(grid.points[i])}
      }
      if let target{support.append(target)}
      let direction=unit(outside-inside),contactBox=AssemblyFittedBox.fit(points,cell:grid.step*0.05)
      var normals=[direction,contactBox.axes[2]]
      for index in adjacent.sorted() {for axis in fit.leaves[index].box.axes where abs(simd_dot(axis,direction))>0.6 {normals.append(axis)}}
      var unique=[V3]()
      for n in normals where !unique.contains(where:{abs(simd_dot($0,n))>0.97}){unique.append(n)}
      var ranked=[AssemblyDetectionCandidate]()
      for n in unique {
        let da=simd_dot(inside-joint,n),db=simd_dot(outside-joint,n)
        let lo=min(da,db),hi=max(da,db)
        guard hi-lo>grid.step*0.4 else{continue}
        var samples=[(Double,PlaneSection,PlaneCutRegion)]()
        for i in 0...18 {
          let offset=lo+(hi-lo)*(0.08+0.84*Double(i)/18),point=joint+n*offset
          let section=try PlaneSection.build(mesh:mesh,tree:tree,point:point,normal:n,flag:flag)
          guard !section.ambiguous else{continue}
          let projected=joint-n*simd_dot(joint-point,n)
          let region=section.region(at:projected) ?? section.regions.filter{length($0.interior-projected)<$0.radius+grid.step}.min{length($0.interior-projected)<length($1.interior-projected)}
          if let region,region.holes.isEmpty,region.area>grid.step*grid.step*0.1 {samples.append((offset,section,region))}
        }
        guard !samples.isEmpty else{continue}
        for (i,sample) in samples.enumerated() {
          let (_,section,r)=sample
          let left=samples.prefix(i).map{$0.2.area}.max() ?? r.area,right=samples.dropFirst(i+1).map{$0.2.area}.max() ?? r.area
          let expansion=max(0,log(max(left,right)/r.area))
          let compactness=pow(volume,2.0/3.0)/r.area
          // Prefer a substantial region attached through a small neck. Do not
          // slide to an extremity merely because the last contour is tiny.
          let interior=i>0 && i<samples.count-1
          let valley=min(left,right)>r.area*1.05
          guard compactness>0.45,interior || expansion>0.3 else{continue}
          let score=log(max(0.01,compactness))+min(2,expansion)*(valley ? 1.2:0.45)+log1p(volume)*0.2
            var c=AssemblyDetectionCandidate(point:section.point,normal:n,region:r,whole:false,score:score,neck:expansion,step:grid.step)
            c.boxes=side.sorted();c.expectedVolume=volume
            c.expectedPoint=target
            c.expectedSamples=support
            ranked.append(c)
        }
      }
      var alternatives=[AssemblyDetectionCandidate]()
      for c in ranked.sorted(by:{$0.score>$1.score}) {
        if alternatives.contains(where:{abs(simd_dot($0.normal,c.normal))>0.995 && length($0.region.interior-c.region.interior)<grid.step*0.15}){continue}
        alternatives.append(c);if alternatives.count>=4{break}
      }
      result.append(contentsOf:alternatives)
    }
    return result.sorted{$0.score>$1.score}
  }
}
