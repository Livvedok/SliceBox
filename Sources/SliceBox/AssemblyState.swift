// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd
import SwiftUI

extension AppState {
  var assemblyPart:AssemblyPart? {model?.assemblyPlan?.parts.first{$0.id==assemblySelectedPart}}
  func mutateAssembly(modelID:UUID,partID:UUID?,context:UUID,checkpoint shouldCheckpoint:Bool=true,_ body:(inout AssemblyPlan)->Void) {
    guard !busy,[.assembly,.shapeCut].contains(editingTool),editingContextID==context,selected==modelID,
      let i=selectedIndex,var plan=project.models[i].assemblyPlan,
      partID==nil || plan.parts.contains(where:{$0.id==partID}) else {return}
    if shouldCheckpoint {checkpoint()}
    body(&plan);plan.revision+=1
    if editingTool == .shapeCut {for j in plan.parts.indices {plan.parts[j].keysStale=true}}
    project.models[i].assemblyPlan=plan;editOptionsRevision+=1;changed()
    editingGuideRevision+=1;updateAssemblySection();updateCutSurface()
  }
  func setAssemblyPart(_ id:UUID,modelID:UUID,context:UUID,_ body:(inout AssemblyPart)->Void) {
    mutateAssembly(modelID:modelID,partID:id,context:context){plan in
      guard let i=plan.parts.firstIndex(where:{$0.id==id}) else{return}
      var candidate=plan.parts[i];body(&candidate)
      guard [candidate.planePoint,candidate.planeNormal,candidate.regionSeed,candidate.partSeed,candidate.center,candidate.rotation,candidate.size].allSatisfy(AssemblyPlan.finite),
        length(candidate.planeNormal)>1e-8,simd_reduce_min(candidate.size)>0.01,simd_reduce_max(candidate.size)<100000,
        [candidate.pinWidth,candidate.pinLength,candidate.pinClearance,candidate.pinSpacing,candidate.paintOffset].allSatisfy({$0.isFinite}),
        (0.3...30).contains(candidate.pinWidth),(0.3...40).contains(candidate.pinLength),(0...2).contains(candidate.pinClearance),candidate.pinSpacing>=0 else{return}
      plan.parts[i]=candidate;plan.parts[i].keysStale=true
    }
  }
  func detectAssemblyParts() {
    guard let model,!busy else{return}
    let context=editingContextID,options=assemblyDetectionOptions,flag=begin("Detecting assembly boundaries")
    Task {
      do {
        let plan=try await Task.detached(priority:.userInitiated){try AssemblyDetector.detect(model.mesh,options:options,flag:flag)}.value
        guard !flag.cancelled,selected==model.id,editingContextID==context,let i=selectedIndex else{throw CancellationError()}
        checkpoint();project.models[i].assemblyPlan=plan;assemblySelectedPart=nil
        changed();end()
        status=plan.parts.isEmpty ? "No distinct branches found. Add a painted region or a shaped cutter.":"\(plan.parts.count) proposed parts. Review boundaries and pins, then preview the assembly."
      }catch{end(error)}
    }
  }
  func addAssemblyPart(_ kind:AssemblyCutKind) {
    guard let model,let i=selectedIndex,!busy else{return}
    checkpoint()
    var plan=model.assemblyPlan ?? AssemblyPlan(sourceFaces:model.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(model.mesh))
    guard plan.parts.count<12 else{status="An assembly supports up to 12 cuts.";return}
    let label=(plan.parts.map(\.label).max() ?? 0)+1,b=model.mesh.bounds
    var p=AssemblyPart(name:"Part \(label)",label:label);p.kind=kind;p.center=b.center;p.size=max(b.size*0.35,V3(repeating:1))
    p.planePoint=b.center;p.regionSeed=b.center;p.partSeed=b.center
    if kind == .paint {p.pins=false}
    if editingTool == .shapeCut {var direction=V3.zero;direction[(label-1)%3]=1;p.center=b.center+direction*b.size*0.35;p.size=max(b.size*0.5,V3(repeating:1));p.name="\(kind == .ellipsoid ? "Sphere" : kind == .box ? "Box" : kind == .cylinder ? "Cylinder" : "Plane") \(label)";p.wholePlane=true}
    plan.parts.append(p);plan.revision+=1
    project.models[i].assemblyPlan=plan;assemblySelectedPart=p.id;changed()
    tool=kind == .paint ? .editPaint:.select
    status=kind == .paint ? "Paint the surface of the new part. Hold Shift to orbit; wheel to zoom.":"Adjust the cutter. Only its intersection with the model is detached."
  }
  func deleteAssemblyPart(_ id:UUID) {
    guard let model else{return}
    mutateAssembly(modelID:model.id,partID:id,context:editingContextID){plan in
      let label=plan.parts.first{$0.id==id}?.label
      plan.parts.removeAll{$0.id==id};plan.labels=plan.labels.filter{$0.value != label};plan.strokes.removeAll{$0.label==label};plan.paintRevision+=1
    }
    assemblySelectedPart=self.model?.assemblyPlan?.parts.first?.id
  }
  func moveAssemblyPart(_ id:UUID,by offset:Int) {
    guard let model else{return}
    mutateAssembly(modelID:model.id,partID:id,context:editingContextID){p in
      guard let i=p.parts.firstIndex(where:{$0.id==id}),p.parts.indices.contains(i+offset) else{return}
      p.parts.swapAt(i,i+offset)
    }
  }
  func refreshAssemblyPins() {
    guard let model,let part=assemblyPart,let plan=model.assemblyPlan,!busy else{return}
    let combined=editingTool == .shapeCut
    let context=editingContextID,revision=plan.revision,step=editOptions.precision,flag=begin("Fitting assembly pins")
    Task {
      do {
        let fitted=try await Task.detached(priority:.userInitiated){
          if combined {return try ShapeCutLayout(model:model,flag:flag).refreshed(part.id,flag:flag)}
          // Respect earlier cuts when fitting the selected joint.
          var remaining=try NativeSolid(model.mesh)
          for p in plan.parts where p.enabled {
            let pair=try AssemblyGeometry.pair(source:remaining,mesh:remaining.mesh(),part:p,plan:plan,original:model.mesh,step:step,flag:flag)
            if p.id==part.id {return try AssemblyJoinery.prepare(pair.0.mesh(),pair.1.mesh(),part:p,flag:flag)}
            remaining=try AssemblyJoinery.apply(pair.0,pair.1,part:p,flag:flag).1
          }
          throw SliceBoxError.message("Enable this part before fitting its pins.")
        }.value
        guard !flag.cancelled,selected==model.id,editingContextID==context,let i=selectedIndex,
          project.models[i].assemblyPlan?.revision==revision,let j=project.models[i].assemblyPlan?.parts.firstIndex(where:{$0.id==part.id}) else{throw CancellationError()}
        checkpoint();project.models[i].assemblyPlan?.parts[j]=fitted;changed();end()
        status=fitted.warning.isEmpty ? "\(fitted.keys.count) fitted pins. Preview checks the complete assembly.":fitted.warning
      }catch{end(error)}
    }
  }
  func updateAssemblySection() {
    assemblySectionTask?.cancel();assemblySectionFlag.cancel();assemblySection=nil
    guard [.assembly,.shapeCut].contains(editingTool),let model,let part=assemblyPart,part.kind == .plane else{return}
    let revision=model.assemblyPlan?.revision,flag=CancellationFlag();assemblySectionFlag=flag
    assemblySectionTask=Task {
      do {
        try await Task.sleep(nanoseconds:80_000_000)
        let section=try await Task.detached(priority:.userInitiated){try PlaneSection.build(mesh:model.mesh,point:part.planePoint,normal:part.planeNormal,flag:flag)}.value
        guard !flag.cancelled,[.assembly,.shapeCut].contains(editingTool),self.model?.id==model.id,self.model?.assemblyPlan?.revision==revision,assemblySelectedPart==part.id else{return}
        assemblySection=section
      }catch{}
    }
  }
  @discardableResult func selectAssemblySurfacePart(id:UUID,face:Int,point:V3)->Bool {
    guard let model,model.id==id,model.mesh.triangles.indices.contains(face),let plan=model.assemblyPlan else{return false}
    let local=simd_inverse(model.transform.matrix)*(point-model.transform.position),n=model.mesh.triangles[face].normal
    let label=AssemblyPaintGrid(plan.strokes).sample(local,normal:n,base:plan.labels[face] ?? 0).0
    guard let part=plan.parts.first(where:{$0.label==label}) else{return false}
    assemblySelectedPart=part.id;showTransformGizmo=false;modelResizeMode=false;return true
  }
  func assemblySurfacePick(id:UUID,face:Int,point:V3) {
    guard let model,model.id==id,let part=assemblyPart,model.mesh.triangles.indices.contains(face) else{return}
    let local=simd_inverse(model.transform.matrix)*(point-model.transform.position),n=model.mesh.triangles[face].normal
    if tool == .editPaint {
      guard (model.assemblyPlan?.strokes.count ?? 0)<4096 else{status="Brush sample limit reached. Undo recent strokes or clear the selected region before painting again.";return}
      if !paintStrokeActive {checkpoint();paintStrokeActive=true;assemblyLastPaintPoint=nil}
      let radius=max(0.1,editOptions.brushRadius/abs(model.transform.scale)),label=assemblyBrushErase ? 0:part.label
      let previous=assemblyLastPaintPoint ?? local,steps=min(32,max(1,Int(ceil(length(local-previous)/max(0.02,radius*0.25)))))
      mutateAssembly(modelID:id,partID:part.id,context:editingContextID,checkpoint:false){plan in
        guard plan.strokes.count+steps<=4096 else{return}
        for i in 1...steps {plan.strokes.append(AssemblyStroke(point:previous+(local-previous)*Double(i)/Double(steps),normal:n,radius:radius,label:label))}
        if let j=plan.parts.firstIndex(where:{$0.id==part.id}) {plan.parts[j].kind = .paint;plan.parts[j].keysStale=true}
        plan.paintRevision+=1
      }
      assemblyLastPaintPoint=local;return
    }
    if tool == .editPick {
      setAssemblyPart(part.id,modelID:id,context:editingContextID){p in
        if assemblyPickTarget {p.partSeed=local-n*0.01}
        else if p.kind == .plane {
          let normal=unit(p.planeNormal);p.regionSeed=local-normal*simd_dot(local-p.planePoint,normal)
          if let r=assemblySection?.region(at:p.regionSeed){p.regionSeed=r.interior}
        } else {p.center=local}
      }
      tool = .select;return
    }
    if let plan=model.assemblyPlan {
      let label=AssemblyPaintGrid(plan.strokes).sample(local,normal:n,base:plan.labels[face] ?? 0).0
      if let p=plan.parts.first(where:{$0.label==label}) {assemblySelectedPart=p.id}
    }
  }
}
