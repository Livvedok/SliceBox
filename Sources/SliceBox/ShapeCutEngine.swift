// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct ShapeCutPin {
  var part:Int,a:Int,b:Int,key:AssemblyKey,options:EditOptions
}
// All Boolean cutters are partitioned before any joinery is added. A later cut
// can therefore never silently cut an already-fitted pin away from its socket.
final class ShapeCutLayout {
  let model:EditorModel,parts:[AssemblyPart],meshes:[Mesh],solids:[NativeSolid],trees:[BVH]
  let cutters:[Int:BVH],sections:[Int:PlaneSection],pinOptions:[UUID:EditOptions]
  init(model:EditorModel,flag:CancellationFlag,volumeOverrides:[UUID:Mesh]=[:],pinOptions:[UUID:EditOptions]=[:],keepSide:String="Both")throws {
    if flag.cancelled{throw CancellationError()}
    guard let plan=model.assemblyPlan else{throw SliceBoxError.message("Add a shape cutter first.")}
    try plan.validate(mesh:model.mesh)
    self.pinOptions=pinOptions;self.model=model;parts=plan.parts.filter(\.enabled)
    guard !parts.isEmpty,parts.count<=12,parts.allSatisfy({[.plane,.box,.ellipsoid,.cylinder].contains($0.kind)}) else{throw SliceBoxError.message("Use 1–12 enabled shape or plane cutters. Painted regions and shells use Assembly builder.")}
    let original=try NativeSolid(model.mesh).mesh()
    var local=EditorModel(name:model.name,mesh:original);local.id=model.id
    var steps=[CutPlaneStep](),volumes=[Int:Mesh](),cutters=[Int:BVH](),sections=[Int:PlaneSection]()
    for (i,part) in parts.enumerated() {
      if flag.cancelled{throw CancellationError()}
      if part.kind == .plane {
        let options=try AssemblyGeometry.planeOptions(mesh:original,part:part,modelID:local.id,flag:flag)
        steps.append(CutPlaneStep(options:options))
        sections[i]=try PlaneSection.build(mesh:original,point:options.point,normal:options.normal,flag:flag)
      } else {
        let mesh=volumeOverrides[part.id] ?? AssemblyGeometry.cutter(part);try MeshAudit.checked(mesh)
        volumes[i]=mesh;cutters[i]=BVH(mesh.triangles)
        var o=part.keyOptions();o.connectors=false;o.surfaceAreas=part.surfaceAreas;o.keepSide=keepSide
        steps.append(CutPlaneStep(options:o))
      }
    }
    self.cutters=cutters;self.sections=sections
    meshes=try ModelEditing.partitionPlanes(model:local,steps:steps,flag:flag,volumes:volumes)
    solids=try meshes.map(NativeSolid.init);trees=meshes.map{BVH($0.triangles)}
  }
  func onInterface(_ t:Triangle,part:Int)->Bool {
    if let cutter=cutters[part] {
      guard let (surface,d)=cutter.nearestTriangle(t.center,limit:0.000001),d<0.000001 else{return false}
      return simd_dot(t.normal,surface.normal)>0.99999
    }
    guard let section=sections[part],abs(simd_dot(t.center-section.point,section.normal))<0.001,simd_dot(t.normal,section.normal)<(-0.99999) else{return false}
    return parts[part].wholePlane || section.region(at:t.center)?.index==section.region(at:parts[part].regionSeed)?.index
  }
  func options(for part:AssemblyPart,key:Int?=nil)->EditOptions {
    var o=pinOptions[part.id] ?? part.keyOptions()
    if let key,let custom=o.keyOverrides[key] {
      o.connectorHeight=custom.height;o.connectorWidth=custom.width;o.connectorTop=custom.top;o.tolerance=custom.tolerance
      o.connectorFlip=custom.flip;o.connectorType=custom.shape;o.rotate=custom.rotation;o.connectorAngle=custom.angle;o.connectorByAngle=custom.byAngle
    }
    return o
  }
  func socket(_ pin:ShapeCutPin)throws ->NativeSolid {
    try NativeSolid(ModelEditing.connector(at:pin.key.point,normal:pin.options.connectorFlip ? -pin.key.normal:pin.key.normal,options:pin.options,clearance:pin.options.tolerance))
  }
  func locate(_ key:AssemblyKey,part:Int,options:EditOptions,flag:CancellationFlag)throws ->ShapeCutPin? {
    guard AssemblyPlan.finite(key.point),AssemblyPlan.finite(key.normal),length(key.normal)>1e-8 else{return nil}
    let n=unit(key.normal),p=key.point
    if let cutter=cutters[part] {
      guard let (t,d)=cutter.nearestTriangle(p,limit:0.000001),d<0.000001,simd_dot(t.normal,n)>0.98 else{return nil}
    }else if let section=sections[part] {
      guard abs(simd_dot(p-section.point,section.normal))<0.001,simd_dot(n,-section.normal)>0.99999 else{return nil}
      if !parts[part].wholePlane {
        guard let region=section.region(at:parts[part].regionSeed),region.contains(section.projected(p)) else{return nil}
      }
    }else{return nil}
    let samples=try ModelEditing.keySamples(normal:options.connectorFlip ? -n:n,options:options)
    var matches=[ShapeCutPin]()
    for a in meshes.indices where trees[a].bounds.contains(p,margin:0.001) && trees[a].nearestSquared(p,limit:0.000001)<0.000001 {
      if flag.cancelled{throw CancellationError()}
      guard trees[a].contains(p-n*0.01) else{continue}
      for b in meshes.indices where a != b && trees[b].bounds.contains(p,margin:0.001) && trees[b].nearestSquared(p,limit:0.000001)<0.000001 {
        guard trees[b].contains(p+n*0.01),samples.allSatisfy({trees[a].containsOrTouches(p+$0) || trees[b].containsOrTouches(p+$0)}) else{continue}
        matches.append(ShapeCutPin(part:part,a:a,b:b,key:AssemblyKey(point:p,normal:n),options:options))
      }
    }
    guard matches.count==1 else{return nil}
    let pin=matches[0]
    // Exact material coverage complements the sampled footprint, including
    // sockets near an overlapping cutter or a concave/curved source wall.
    let male=try NativeSolid(ModelEditing.connector(at:p,normal:options.connectorFlip ? -n:n,options:options,clearance:0)),socket=try self.socket(pin)
    for shape in [male,socket] {
      let a=try solids[pin.a].boolean(shape,2).volume,b=try solids[pin.b].boolean(shape,2).volume
      guard a>shape.volume*0.1,b>shape.volume*0.1,abs(a+b-shape.volume)<max(0.0001,shape.volume*0.0001) else{return nil}
    }
    return pin
  }
  func overlaps(_ pin:ShapeCutPin,obstacles:[ShapeCutPin])throws ->Bool {
    let mesh=try ModelEditing.connector(at:pin.key.point,normal:pin.options.connectorFlip ? -pin.key.normal:pin.key.normal,options:pin.options,clearance:pin.options.tolerance),bounds=mesh.bounds
    var shape:NativeSolid?
    for obstacle in obstacles {
      let other=try ModelEditing.connector(at:obstacle.key.point,normal:obstacle.options.connectorFlip ? -obstacle.key.normal:obstacle.key.normal,options:obstacle.options,clearance:obstacle.options.tolerance),b=other.bounds
      if simd_reduce_min(simd_min(bounds.max,b.max)-simd_max(bounds.min,b.min))<=0 {continue}
      if shape==nil {shape=try NativeSolid(mesh)}
      if try shape!.boolean(NativeSolid(other),2).volume>0.0001{return true}
    };return false
  }
  func fitted(part:Int,avoiding:[ShapeCutPin],flag:CancellationFlag)throws ->(AssemblyPart,[ShapeCutPin]) {
    var result=parts[part];result.keys=[];result.warning="";result.keysStale=false
    if !result.pins{return(result,[])}
    var patches=[String:(a:Int,b:Int,faces:[Triangle])]()
    for a in meshes.indices {for (i,t) in meshes[a].triangles.enumerated() {
      if i%512==0,flag.cancelled{throw CancellationError()}
      guard t.area>1e-8,onInterface(t,part:part) else{continue}
      for b in meshes.indices where b != a && trees[b].bounds.contains(t.center,margin:0.001) {
        // A nearby third cell at a cut intersection is not a mating face.
        // Use geometric coincidence here, rather than the pin search radius.
        if trees[b].nearestSquared(t.center,limit:1e-12)<1e-12 && trees[b].contains(t.center+t.normal*0.01) {
          let id="\(a)/\(b)"
          if patches[id]==nil {patches[id]=(a,b,[])}
          patches[id]!.faces.append(t)
        }
      }
    }}
    let ordered=patches.keys.sorted{l,r in let a=patches[l]!,b=patches[r]!;return a.a==b.a ? a.b<b.b:a.a<b.a}
    let scales=result.autoSize ? [1.0,0.75,0.5]:[1.0]
    for scale in scales {
      result.pinWidth=parts[part].pinWidth*scale;result.pinLength=parts[part].pinLength*scale
      guard result.pinWidth>max(0.5,3*(result.pinClearance+0.15)) else{continue}
      let o=options(for:result);var pins=[ShapeCutPin](),complete = !ordered.isEmpty
      for id in ordered {
        let patch=patches[id]!,faces=patch.faces.sorted{$0.area>$1.area}
        var count=0
        for t in faces.prefix(3000) {
          if flag.cancelled{throw CancellationError()}
          for p in [t.center,(t.center+t.a)*0.5,(t.center+t.b)*0.5,(t.center+t.c)*0.5] {
            guard pins.filter({$0.a==patch.a && $0.b==patch.b}).allSatisfy({length($0.key.point-p)>=max(result.pinSpacing,result.pinWidth*1.7)}),
              let pin=try locate(AssemblyKey(point:p,normal:t.normal),part:part,options:o,flag:flag),pin.a==patch.a,pin.b==patch.b,
              try !overlaps(pin,obstacles:avoiding+pins) else{continue}
            pins.append(pin);count+=1
            guard pins.count<=100 else{throw SliceBoxError.message("This cutter needs more than 100 keys. Use fewer cuts or fewer pins per joint.")}
            if count>=result.pinCount{break}
          }
          if count>=result.pinCount{break}
        }
        if count==0 {
          complete=false;break
        }
      }
      if complete {result.keys=pins.map(\.key);return(result,pins)}
    }
    result.warning="No key fits the final mating parts. Reduce its size, move the cutter, or disable pins."
    return(result,[])
  }
  func pins(flag:CancellationFlag)throws ->([ShapeCutPin],[AssemblyPart]) {
    var manual=[ShapeCutPin]()
    for (i,p) in parts.enumerated() where p.pins && !p.automaticPins {
      guard !p.keys.isEmpty else{throw SliceBoxError.message("\(p.name): add or refresh its keys first.")}
      for (index,key) in p.keys.enumerated() {
        guard let pin=try locate(key,part:i,options:options(for:p,key:index),flag:flag),try !overlaps(pin,obstacles:manual) else{throw SliceBoxError.message("\(p.name): a manual key leaves its two mating parts or overlaps another socket. Move or refit it.")}
        manual.append(pin)
      }
    }
    var placed=manual,fittedParts=parts
    for (i,p) in parts.enumerated() where p.pins && p.automaticPins {
      let (fitted,new)=try fitted(part:i,avoiding:placed,flag:flag)
      guard !new.isEmpty else{throw SliceBoxError.message("\(p.name): \(fitted.warning)")}
      fittedParts[i]=fitted;placed+=new
    }
    return(placed,fittedParts)
  }
  func refreshed(_ id:UUID,flag:CancellationFlag)throws ->AssemblyPart {
    guard let i=parts.firstIndex(where:{$0.id==id}) else{throw SliceBoxError.message("Enable this cutter before fitting keys.")}
    var obstacles=[ShapeCutPin]()
    for (j,p) in parts.enumerated() where j != i && p.pins {
      for (index,key) in p.keys.enumerated() {if let pin=try locate(key,part:j,options:options(for:p,key:index),flag:flag){obstacles.append(pin)}}
    }
    return try fitted(part:i,avoiding:obstacles,flag:flag).0
  }
}
enum ShapeCutEngine {
  static func run(model:EditorModel,options:EditOptions,flag:CancellationFlag,volumeOverrides:[UUID:Mesh]=[:],pinOptions:[UUID:EditOptions]=[:])throws ->EditingResult {
    let layout=try ShapeCutLayout(model:model,flag:flag,volumeOverrides:volumeOverrides,pinOptions:pinOptions,keepSide:volumeOverrides.isEmpty ? "Both":options.keepSide)
    let (pins,fitted)=try layout.pins(flag:flag)
    var solids=layout.solids
    for pin in pins {
      if flag.cancelled{throw CancellationError()}
      let male=try NativeSolid(ModelEditing.connector(at:pin.key.point,normal:pin.options.connectorFlip ? -pin.key.normal:pin.key.normal,options:pin.options,clearance:0))
      let a=pin.options.connectorFlip ? pin.b:pin.a,b=pin.options.connectorFlip ? pin.a:pin.b
      solids[a]=try solids[a].boolean(male,0)
      solids[b]=try solids[b].boolean(layout.socket(pin),1)
    }
    var meshes=[Mesh]()
    for solid in solids {
      if flag.cancelled{throw CancellationError()}
      let mesh=try solid.mesh();try MeshAudit.checked(mesh)
      guard mesh.connectedSolids.count==1 else{throw SliceBoxError.message("A key creates a loose fragment. Move or resize it and preview again.")}
      let world=mesh.transformed(by:model.transform);try MeshAudit.checked(world);meshes.append(world)
    }
    let report=AssemblyReport(joints:fitted.map{AssemblyJointReport(name:$0.name,kind:$0.kind.rawValue,pins:$0.pins ? $0.keys.count:0,width:$0.pinWidth,length:$0.pinLength)},pieces:meshes.count)
    return EditingResult(meshes:meshes,names:meshes.indices.map{model.name+" · Part \($0+1)"},consumed:options.keepOriginal ? []:[model.id],note:report.summary,assemblyReport:report)
  }
}
