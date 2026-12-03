// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension ModelEditing {
  static func scopedFreeCut(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->EditingResult {
    let (local,volume,pinOptions)=try freeCutPlan(model:model,options:o,flag:flag)
    return try ShapeCutEngine.run(model:local,options:o,flag:flag,volumeOverrides:[local.assemblyPlan!.parts[0].id:volume],pinOptions:pinOptions)
  }
  static func scopedFreeCutKeys(model:EditorModel,options:EditOptions,flag:CancellationFlag)throws ->[V3] {
    var options=options;options.keys=[];options.keyOverrides=[:]
    let (local,volume,pinOptions)=try freeCutPlan(model:model,options:options,flag:flag),id=local.assemblyPlan!.parts[0].id
    let layout=try ShapeCutLayout(model:local,flag:flag,volumeOverrides:[id:volume],pinOptions:pinOptions)
    return try layout.pins(flag:flag).0.map{$0.key.point}
  }
  private static func freeCutPlan(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->(EditorModel,Mesh,[UUID:EditOptions]) {
    let volume=try freeCutMask(model:model,options:o,flag:flag).mesh(),tree=BVH(volume.triangles),scale=abs(model.transform.scale)
    var part=AssemblyPart(name:"Free cut",label:1);part.kind = .box;part.pins=o.connectors
    part.surfaceAreas=o.surfaceAreas?.map{CutSurfaceReference(seed:model.transform.apply($0.seed),area:$0.area*scale*scale,radius:$0.radius*scale,count:$0.count)}
    part.pinWidth=o.connectorWidth;part.pinLength=o.connectorHeight;part.pinClearance=o.tolerance
    part.pinSpacing=o.connectorSpacing;part.pinCount=o.connectorCount;part.pinShape=o.connectorType;part.autoSize=false
    part.automaticPins=o.keys.isEmpty
    for point in o.keys {
      guard let (face,d)=tree.nearestTriangle(point,limit:0.01),d<0.01 else{throw SliceBoxError.message("A free-cut pin is outside the cutting surface. Refit the pins.")}
      part.keys.append(AssemblyKey(point:point,normal:face.normal))
    }
    var local=model;local.mesh=model.world;local.transform=Transform()
    local.assemblyPlan=AssemblyPlan(sourceFaces:local.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(local.mesh),parts:[part])
    return (local,volume,[part.id:o])
  }

  static func freeCutMask(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->NativeSolid {
    if flag.cancelled{throw CancellationError()}
    let (point,n)=plane(for:model,options:o),(u,v,_)=basis(n)
    var path=[SIMD2<Double>]()
    for p in o.path {
      let q=SIMD2(simd_dot(p-point,u),simd_dot(p-point,v))
      if path.last.map({simd_length($0-q)>0.00001}) ?? true {path.append(q)}
    }
    guard path.count>=2 else{throw SliceBoxError.message("Draw at least two distinct free-cut anchors.")}
    let bounds=model.mesh.bounds
    let vertices=(0..<8).map{i in model.transform.apply(V3(i&1==0 ? bounds.min.x:bounds.max.x,i&2==0 ? bounds.min.y:bounds.max.y,i&4==0 ? bounds.min.z:bounds.max.z))}
    let margin=max(1,length(bounds.size)*abs(model.transform.scale)*0.05)
    let projected=vertices.map{SIMD2(simd_dot($0-point,u),simd_dot($0-point,v))}+path
    let lo=projected.reduce(SIMD2(repeating:Double.infinity),simd_min)-SIMD2(repeating:margin),hi=projected.reduce(SIMD2(repeating:-Double.infinity),simd_max)+SIMD2(repeating:margin)
    let closed=path.count>=4 && simd_length(path[0]-path.last!)<0.001
    var polygon=closed ? Array(path.dropLast()):path
    if !closed {
      func exit(_ p:SIMD2<Double>,_ d:SIMD2<Double>)->SIMD2<Double> {
        var t=Double.infinity
        for axis in 0..<2 where abs(d[axis])>1e-10 {let q=((d[axis]>0 ? hi[axis]:lo[axis])-p[axis])/d[axis];if q>=0 {t=min(t,q)}}
        return p+d*t
      }
      let first=exit(path[0],-simd_normalize(path[1]-path[0])),last=exit(path.last!,simd_normalize(path.last!-path[path.count-2]))
      polygon=[first]+path+[last]
      let w=hi.x-lo.x,h=hi.y-lo.y,perimeter=2*(w+h)
      func position(_ p:SIMD2<Double>)->Double {
        if abs(p.y-lo.y)<0.00001{return p.x-lo.x}
        if abs(p.x-hi.x)<0.00001{return w+p.y-lo.y}
        if abs(p.y-hi.y)<0.00001{return w+h+hi.x-p.x}
        return 2*w+h+hi.y-p.y
      }
      let start=position(last),end=position(first)+(position(first)<=start ? perimeter:0)
      let stops:[(Double,SIMD2<Double>)]=[(0,lo),(w,SIMD2(hi.x,lo.y)),(w+h,hi),(2*w+h,SIMD2(lo.x,hi.y))]
      for (t,p) in (stops+stops.map{($0.0+perimeter,$0.1)}).sorted(by:{$0.0<$1.0}) where t>start+0.000001 && t<end-0.000001 {polygon.append(p)}
    }
    var clean=[SIMD2<Double>]()
    for p in polygon where clean.last.map({simd_length($0-p)>0.00001}) ?? true {clean.append(p)}
    guard clean.count>=3,abs(PlaneSection.area(clean))>0.000001 else{throw SliceBoxError.message("The cutting path encloses no area. Move an anchor or extend the path.")}
    let distances=vertices.map{simd_dot($0-point,n)},bottom=distances.min()!-margin,top=distances.max()!+margin
    let mesh=try NativeSolid.extrude([clean],depth:top-bottom).mesh().map{point+u*$0.x+v*$0.y+n*($0.z+bottom)}
    if flag.cancelled{throw CancellationError()}
    return try NativeSolid(mesh)
  }
}
