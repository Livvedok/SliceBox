// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct CutPlanJoint {
  var negative:Int,positive:Int
  var point:V3
}
struct CutPlanPin {
  var joint:CutPlanJoint,options:EditOptions,plane:Int
}
final class CutPlanJoinery {
  let model:EditorModel,steps:[CutPlaneStep],meshes:[Mesh],solids:[NativeSolid],trees:[BVH],sections:[PlaneSection]
  init(model:EditorModel,steps:[CutPlaneStep],flag:CancellationFlag)throws {
    self.model=model;self.steps=steps
    meshes=try ModelEditing.partitionPlanes(model:model,steps:steps,flag:flag)
    solids=try meshes.map(NativeSolid.init);trees=meshes.map{BVH($0.triangles)}
    let original=try NativeSolid(model.world).mesh(),tree=BVH(original.triangles)
    sections=try steps.map{step in let (p,n)=ModelEditing.plane(for:model,options:step.options)
      return try PlaneSection.build(mesh:original,tree:tree,point:p,normal:n,flag:flag)
    }
  }
  func dimensions(_ options:EditOptions,index:Int)->EditOptions {
    var o=options
    if let c=o.keyOverrides[index] {
      o.connectorHeight=c.height;o.connectorWidth=c.width;o.connectorTop=c.top;o.tolerance=c.tolerance
      o.connectorFlip=c.flip;o.connectorType=c.shape;o.rotate=c.rotation;o.connectorAngle=c.angle;o.connectorByAngle=c.byAngle
    };return o
  }
  func allowed(_ point:V3,plane:Int,options:EditOptions)throws ->Bool {
    let section=sections[plane],normal=options.connectorFlip ? -section.normal:section.normal
    guard abs(simd_dot(point-section.point,section.normal))<0.001 else{return false}
    guard steps[plane].options.cutScope == "One area" else{return true}
    guard let region=section.selected(options:steps[plane].options,model:model) else{return false}
    let samples=try ModelEditing.keySamples(normal:normal,options:options)
    return samples.allSatisfy{region.contains(section.projected(point+$0))}
  }
  func locate(_ point:V3,plane:Int,options:EditOptions)throws ->CutPlanJoint? {
    guard try allowed(point,plane:plane,options:options) else{return nil}
    let n=sections[plane].normal,samples=try ModelEditing.keySamples(normal:options.connectorFlip ? -n:n,options:options)
    var matches=[CutPlanJoint]()
    for a in meshes.indices where trees[a].bounds.contains(point,margin:0.001) && trees[a].nearestSquared(point,limit:0.000001)<0.000001 {
      guard [0.001,0.01,0.05].contains(where:{trees[a].contains(point-n*$0)}) else{continue}
      for b in meshes.indices where a != b && trees[b].bounds.contains(point,margin:0.001) && trees[b].nearestSquared(point,limit:0.000001)<0.000001 {
        guard [0.001,0.01,0.05].contains(where:{trees[b].contains(point+n*$0)}),
          samples.allSatisfy({v in trees[a].containsOrTouches(point+v) || trees[b].containsOrTouches(point+v)}) else{continue}
        matches.append(CutPlanJoint(negative:a,positive:b,point:point))
      }
    }
    return matches.count==1 ? matches[0]:nil
  }
  func candidates(plane:Int,avoiding:[CutPlanPin],flag:CancellationFlag)throws ->[V3] {
    guard steps.indices.contains(plane) else{throw SliceBoxError.message("The selected cut plane no longer exists.")}
    let o=steps[plane].options,section=sections[plane],n=section.normal
    let envelope=try ModelEditing.keySamples(normal:o.connectorFlip ? -n:n,options:o)
    let region=o.cutScope == "One area" ? section.selected(options:o,model:model):nil
    let socketTemplate=try ModelEditing.connector(at:.zero,normal:o.connectorFlip ? -n:n,options:o,clearance:o.tolerance)
    let socketBounds=socketTemplate.bounds
    let obstacles=try avoiding.map{pin -> (solid:NativeSolid,bounds:Bounds) in
      let direction=sections[pin.plane].normal*(pin.options.connectorFlip ? -1:1)
      let mesh=try ModelEditing.connector(at:pin.joint.point,normal:direction,options:pin.options,clearance:pin.options.tolerance)
      return (try NativeSolid(mesh),mesh.bounds)
    }
    var candidates=[KeyCandidate](),failure:Error?

    let negative=meshes.indices.filter{i in meshes[i].triangles.contains{simd_dot($0.normal,n)>0.999999 && abs(simd_dot($0.center-section.point,n))<0.001}}
    let positive=meshes.indices.filter{i in meshes[i].triangles.contains{simd_dot($0.normal,n)<(-0.999999) && abs(simd_dot($0.center-section.point,n))<0.001}}
    for a in negative {for b in positive where a != b {
      if flag.cancelled{throw CancellationError()}
      let ba=meshes[a].bounds,bb=meshes[b].bounds
      guard simd_reduce_min(simd_min(ba.max,bb.max)-simd_max(ba.min,bb.min))>=(-0.001) else{continue}
      let found=ModelEditing.boundaryKeys(meshes[a],meshes[b],options:o,excluding:[],faceFilter:{t in
        simd_dot(t.normal,n)>0.999999 && abs(simd_dot(t.center-section.point,n))<0.001
      }) {p,_ in
        if flag.cancelled{return false}
        guard abs(simd_dot(p-section.point,n))<0.001 else{return false}
        guard region.map({r in envelope.allSatisfy{r.contains(section.projected(p+$0))}}) ?? (o.cutScope != "One area") else{return false}
        // Spacing is local to a plane. Across planes, reject actual socket collisions
        // instead of suppressing safe pins merely because their centers are close.
        let nearby=obstacles.filter{simd_reduce_min(simd_min(socketBounds.max+p,$0.bounds.max)-simd_max(socketBounds.min+p,$0.bounds.min))>0}
        if nearby.isEmpty{return true}
        do {
          let socket=try NativeSolid(socketTemplate.map{$0+p})
          for obstacle in nearby {if try obstacle.solid.boolean(socket,2).volume>0.0001{return false}}
          return true
        } catch {failure=error;return false}
      }
      if let failure{throw failure}
      candidates+=found
    }}
    candidates.sort{$0.margin>$1.margin}
    return ModelEditing.spacedKeys(candidates,options:o).map(\.point)
  }
  func plannedPins(flag:CancellationFlag)throws ->[CutPlanPin] {
    var result=[CutPlanPin]()
    for (plane,step) in steps.enumerated() where step.options.connectors {
      if flag.cancelled{throw CancellationError()}
      let o=step.options,n=sections[plane].normal
      let keys=o.keys.isEmpty ? try candidates(plane:plane,avoiding:result,flag:flag):o.keys
      guard !keys.isEmpty else{throw SliceBoxError.message("Plane \(plane+1): no keys fit the retained mating surfaces after all cuts. Reduce their size, adjust the area, or keep both sides.")}
      guard keys.count<=100 else{throw SliceBoxError.message("Plane \(plane+1) exceeds 100 keys.")}
      for (index,p) in keys.enumerated() {
        let point=p-n*simd_dot(p-sections[plane].point,n),effective=dimensions(o,index:index)
        guard let joint=try locate(point,plane:plane,options:effective) else{throw SliceBoxError.message("Plane \(plane+1), key \(index+1): move the key inside one retained mating surface and away from other cut intersections.")}
        result.append(CutPlanPin(joint:joint,options:effective,plane:plane))
      }
    };return result
  }
  func apply(flag:CancellationFlag)throws ->[Mesh] {
    var output=solids,used=[NativeSolid]()
    for (index,pin) in try plannedPins(flag:flag).enumerated() {
      if flag.cancelled{throw CancellationError()}
      let o=pin.options,j=pin.joint,n=sections[pin.plane].normal,direction=o.connectorFlip ? -n:n
      let male=try NativeSolid(ModelEditing.connector(at:j.point,normal:direction,options:o,clearance:0))
      let socket=try NativeSolid(ModelEditing.connector(at:j.point,normal:direction,options:o,clearance:o.tolerance))
      let maleIndex=o.connectorFlip ? j.positive:j.negative,socketIndex=o.connectorFlip ? j.negative:j.positive
      let a=try solids[j.negative].boolean(male,2).volume,b=try solids[j.positive].boolean(male,2).volume
      let sa=try solids[j.negative].boolean(socket,2).volume,sb=try solids[j.positive].boolean(socket,2).volume
      guard a>male.volume*0.1,b>male.volume*0.1,abs(a+b-male.volume)<max(0.0001,male.volume*0.0001),
        abs(sa+sb-socket.volume)<max(0.0001,socket.volume*0.0001) else{throw SliceBoxError.message("Plane \(pin.plane+1), key \(index+1): the key or socket extends outside its two mating parts. Reduce its size or move it.")}
      for previous in used {
        if try previous.boolean(socket,2).volume>0.0001 {throw SliceBoxError.message("Keys from different cuts overlap. Move them farther apart or reduce their size.")}
      }
      output[maleIndex]=try output[maleIndex].boolean(male,0)
      output[socketIndex]=try output[socketIndex].boolean(socket,1)
      used.append(socket)
    }
    var result=[Mesh]()
    for (i,solid) in output.enumerated() {
      if flag.cancelled{throw CancellationError()}
      let mesh=try solid.mesh();try MeshAudit.checked(mesh)
      guard mesh.connectedSolids.count==1 else{throw SliceBoxError.message("Keys leave a loose fragment in part \(i+1). Move or resize the nearby keys.")}
      result.append(mesh)
    };return result
  }
}
extension ModelEditing {
  static func cutPlanKeys(model:EditorModel,steps:[CutPlaneStep],plane:Int,flag:CancellationFlag)throws ->[V3] {
    let joints=try CutPlanJoinery(model:model,steps:steps,flag:flag)
    var others=[CutPlanPin]()
    for (i,step) in steps.enumerated() where i != plane && step.options.connectors {
      let section=joints.sections[i]
      for (index,p) in step.options.keys.enumerated() {
        let point=p-section.normal*simd_dot(p-section.point,section.normal)
        others.append(CutPlanPin(joint:CutPlanJoint(negative:0,positive:0,point:point),options:joints.dimensions(step.options,index:index),plane:i))
      }
    }
    return try joints.candidates(plane:plane,avoiding:others,flag:flag)
  }
}
