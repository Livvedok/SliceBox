// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyGeometry {
  static let sphere:Mesh = {
    let rings=20,sides=40
    var points=[V3(0,0,0.5)]
    for i in 1..<rings {let a=Double(i)*Double.pi/Double(rings);for j in 0..<sides {let b=Double(j)*2*Double.pi/Double(sides);points.append(V3(sin(a)*cos(b),sin(a)*sin(b),cos(a))*0.5)}}
    let bottom=points.count;points.append(V3(0,0,-0.5));var faces=[Triangle]()
    for j in 0..<sides {faces.append(Triangle(a:points[0],b:points[1+j],c:points[1+(j+1)%sides]))}
    for i in 0..<(rings-2) {for j in 0..<sides {
      let a=1+i*sides+j,b=1+i*sides+(j+1)%sides,c=a+sides,d=b+sides
      faces.append(Triangle(a:points[a],b:points[c],c:points[b]));faces.append(Triangle(a:points[b],b:points[c],c:points[d]))
    }}
    for j in 0..<sides {faces.append(Triangle(a:points[bottom],b:points[1+(rings-2)*sides+(j+1)%sides],c:points[1+(rings-2)*sides+j]))}
    var mesh=Mesh(triangles:faces)
    if ModelEditing.signedVolume(mesh)<0 {mesh=Mesh(triangles:faces.map{Triangle(a:$0.a,b:$0.c,c:$0.b)})};return mesh
  }()
  static func cutter(_ part:AssemblyPart)->Mesh {
    let base:Mesh
    switch part.kind {
    case .ellipsoid:base=sphere.map{$0*part.size}
    case .cylinder:base=Mesh.rod(from:V3(0,0,-0.5),to:V3(0,0,0.5),r0:0.5,r1:0.5,sides:48).map{$0*part.size}
    default:base = .box(size:part.size)
    };return base.transformed(by:part.shapeTransform)
  }
  static func interior(_ mesh:Mesh,awayFrom plane:(V3,V3)?=nil)->V3 {
    let tree=BVH(mesh.triangles),b=mesh.bounds
    if tree.contains(b.center) {return b.center}
    let faces=mesh.triangles.sorted {a,b in
      if let (p,n)=plane {return abs(simd_dot(a.center-p,n))>abs(simd_dot(b.center-p,n))};return a.area>b.area
    }
    for t in faces.prefix(256) {for epsilon in [0.01,0.001,0.1] {let p=t.center-t.normal*epsilon;if tree.contains(p){return p}}}
    return mesh.triangles.first?.center ?? b.center
  }
  static func planeOptions(mesh:Mesh,part:AssemblyPart,modelID:UUID,flag:CancellationFlag)throws ->EditOptions {
    var o=part.keyOptions();o.point=part.planePoint;o.normal=unit(part.planeNormal);o.planeSize=max(20,length(mesh.bounds.size)*3)
    if !part.wholePlane {
      let section=try PlaneSection.build(mesh:mesh,point:o.point,normal:o.normal,flag:flag)
      guard !section.ambiguous,let region=section.region(at:part.regionSeed) else {throw SliceBoxError.message("\(part.name): the selected cut area no longer meets this plane. Pick its contour again.")}
      o.cutScope="One area";o.cutRegionModel=modelID;o.cutRegionSeedLocal=region.interior;o.cutRegionAreaLocal=region.area;o.cutRegionRadiusLocal=region.radius
      o.cutRegionContourCount=section.regions.count;o.cutRegionHoleCount=region.holes.count
    };return o
  }
  static func pair(source:NativeSolid,mesh:Mesh,part:AssemblyPart,plan:AssemblyPlan,original:Mesh,step:Double=0.6,flag:CancellationFlag)throws ->(NativeSolid,NativeSolid) {
    if flag.cancelled {throw CancellationError()}
    var a:NativeSolid,b:NativeSolid
    switch part.kind {
    case .plane:
      let id=UUID(),o=try planeOptions(mesh:mesh,part:part,modelID:id,flag:flag)
      if part.wholePlane {a=try source.plane(o.normal,simd_dot(o.point,o.normal),positive:true);b=try source.plane(o.normal,simd_dot(o.point,o.normal),positive:false)}
      else {var model=EditorModel(name:part.name,mesh:mesh);model.id=id;let p=try ModelEditing.localPlaneCut(source:source,model:model,point:o.point,normal:o.normal,options:o,flag:flag);a=p.positive;b=p.negative}
    case .box,.ellipsoid,.cylinder:(a,b)=try source.split(NativeSolid(cutter(part)))
    case .paint:(a,b)=try AssemblyPaint.partition(source:source,original:original,plan:plan,part:part,step:step,flag:flag)
    case .shell:
      let shells=mesh.connectedSolids
      guard let target=shells.first(where:{BVH($0.triangles).contains(part.partSeed)}) else {throw SliceBoxError.message("\(part.name): this shell was already removed by another cut.")}
      a=try NativeSolid(target);b=try source.boolean(a,1)
    }
    guard a.triangleCount>0,b.triangleCount>0 else {throw SliceBoxError.message("\(part.name): the cutter must leave both a part and a body.")}
    if part.kind == .plane {
      let ta=BVH(try a.mesh().triangles),tb=BVH(try b.mesh().triangles)
      if ta.contains(part.partSeed) {} else if tb.contains(part.partSeed) {swap(&a,&b)} else {throw SliceBoxError.message("\(part.name): the target moved outside this cut. Pick the part again.")}
    }
    return(a,b)
  }
}
