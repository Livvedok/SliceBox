// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import simd

struct AssemblyPaintGrid {
  let strokes:[AssemblyStroke],size:Double
  var cells=[RepairCell:[Int]](),large=[Int]()
  static func largeRange(_ a:RepairCell,_ b:RepairCell)->Bool {
    let x=b.x-a.x+1,y=b.y-a.y+1,z=b.z-a.z+1
    return x>4096 || y>4096 || z>4096 || x*y*z>4096
  }
  init(_ strokes:[AssemblyStroke]) {
    self.strokes=strokes
    size=max(0.1,(strokes.map(\.radius).sorted().dropFirst(strokes.count/2).first ?? 1)*2)
    for (i,s) in strokes.enumerated(){
      let a=RepairCell(s.point-V3(repeating:s.radius),size),b=RepairCell(s.point+V3(repeating:s.radius),size)
      if Self.largeRange(a,b) {large.append(i);continue}
      for x in a.x...b.x {for y in a.y...b.y {for z in a.z...b.z {cells[RepairCell(x,y,z),default:[]].append(i)}}}
    }
  }
  func sample(_ p:V3,normal:V3,base:Int)->(Int,Double) {
    let indices=(cells[RepairCell(p,size)] ?? [])+large
    for i in indices.sorted(by:>) {
      let s=strokes[i],d=p-s.point,dist=length(d)
      if dist<s.radius,abs(simd_dot(d,s.normal))<s.radius*0.45,simd_dot(normal,s.normal)>0.1 {
        return(s.label,min(1,max(0,(s.radius-dist)/(s.radius*0.15))))
      }
    };return(base,1)
  }
  func near(_ t:Triangle)->Bool {
    let b=t.bounds,a=RepairCell(b.min,size),z=RepairCell(b.max,size)
    var indices=Set(large)
    if Self.largeRange(a,z) {indices.formUnion(strokes.indices)}
    else {for x in a.x...z.x {for y in a.y...z.y {for v in a.z...z.z {indices.formUnion(cells[RepairCell(x,y,v)] ?? [])}}}}
    return indices.contains{let s=strokes[$0];return simd_dot(t.normal,s.normal)>0.1 && t.distanceSquared(s.point)<s.radius*s.radius}
  }
}
enum AssemblyPaint {
  static func split(_ t:Triangle)->[Triangle] {
    let a=(t.a+t.b)/2,b=(t.b+t.c)/2,c=(t.c+t.a)/2
    return [Triangle(a:t.a,b:a,c:c),Triangle(a:a,b:t.b,c:b),Triangle(a:c,b:b,c:t.c),Triangle(a:a,b:b,c:c)]
  }
  static func edge(_ t:Triangle)->Double {max(length(t.a-t.b),length(t.b-t.c),length(t.c-t.a))}
  static func display(mesh:Mesh,plan:AssemblyPlan,selected:UUID?,radius:Double)->(Mesh,[Int],[NSColor]) {
    let grid=AssemblyPaintGrid(plan.strokes),selectedLabel=plan.parts.first{$0.id==selected}?.label
    let target=max(0.1,min(radius/3,simd_reduce_max(mesh.bounds.size)/60))
    var faces=[Triangle](),sourceFaces=[Int](),colors=[NSColor]()
    let budget=max(mesh.triangles.count,400000)
    var palette=[Int:NSColor]()
    for label in [0]+plan.parts.map(\.label) {
      if label==0 {palette[label]=NSColor(calibratedRed:0.47,green:0.53,blue:0.56,alpha:1);continue}
      let c=EditingVisuals.result(label-1)
      palette[label]=selectedLabel==nil || selectedLabel==label ? c:c.blended(withFraction:0.55,of:.darkGray) ?? c
    }
    func color(_ label:Int)->NSColor {
      palette[label] ?? .gray
    }
    if plan.strokes.isEmpty {
      faces=mesh.triangles;sourceFaces=Array(mesh.triangles.indices);colors.reserveCapacity(mesh.triangles.count*3)
      for i in mesh.triangles.indices {let c=color(plan.labels[i] ?? 0);colors.append(c);colors.append(c);colors.append(c)}
      return (mesh,sourceFaces,colors)
    }
    func append(_ t:Triangle,index:Int,depth:Int) {
      if depth<6,edge(t)>target,faces.count+mesh.triangles.count<budget,grid.near(t) {
        for child in split(t){append(child,index:index,depth:depth+1)};return
      }
      faces.append(t);sourceFaces.append(index)
      let base=plan.labels[index] ?? 0
      for p in t.vertices {let (label,amount)=grid.sample(p,normal:t.normal,base:base);colors.append(amount>=1 ? color(label):color(base).blended(withFraction:amount,of:color(label)) ?? color(label))}
    }
    for (i,t) in mesh.triangles.enumerated(){append(t,index:i,depth:0)}
    return(Mesh(triangles:faces),sourceFaces,colors)
  }
  static func partition(source:NativeSolid,original:Mesh,plan:AssemblyPlan,part:AssemblyPart,step:Double,flag:CancellationFlag)throws ->(NativeSolid,NativeSolid) {
    let grid=AssemblyPaintGrid(plan.strokes),target=max(0.05,min(step*0.7,(plan.strokes.map(\.radius).min() ?? step)*0.3))
    var own=[Triangle](),other=[Triangle]()
    func append(_ t:Triangle,index:Int,depth:Int)throws {
      if flag.cancelled {throw CancellationError()}
      if depth<7,edge(t)>target,grid.near(t) {for child in split(t){try append(child,index:index,depth:depth+1)};return}
      let label=grid.sample(t.center,normal:t.normal,base:plan.labels[index] ?? 0).0
      if label==part.label {own.append(t)}else{other.append(t)}
      guard own.count+other.count<=1_000_000 else {throw SliceBoxError.message("The painted boundary needs too many samples. Increase brush size or cut spacing.")}
    }
    for (i,t) in original.triangles.enumerated(){try append(t,index:i,depth:0)}
    guard !own.isEmpty,!other.isEmpty else {throw SliceBoxError.message("\(part.name): paint both a target region and some remaining body.")}
    let a=BVH(own),b=BVH(other),bounds=ModelEditing.padded(original.bounds,step*3)
    var last:Error?
    for bias in [0.0,step*0.1,-step*0.1,step*0.2] {
      do {
        let mask=try ModelEditing.field(bounds:bounds,step:step,flag:flag){sqrt(b.nearestSquared($0))-sqrt(a.nearestSquared($0))+part.paintOffset+bias}
        let (cut,rest)=try source.split(mask)
        guard cut.triangleCount>0,rest.triangleCount>0 else {throw SliceBoxError.message("The paint does not define two nonempty volumes.")}
        try MeshAudit.checked(cut.mesh());try MeshAudit.checked(rest.mesh())
        return(cut,rest)
      }catch {if flag.cancelled {throw CancellationError()};last=error}
    };throw last ?? SliceBoxError.message("Could not construct the painted cut.")
  }
}
