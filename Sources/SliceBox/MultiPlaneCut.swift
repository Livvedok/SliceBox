// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd
import SwiftUI

struct CutPlaneStep: Identifiable,Equatable,Sendable {
  var id=UUID()
  var options: EditOptions
}
extension AppState {
  var keepEditingOriginal: Bool { editingTool == .cut && !cutPlanes.isEmpty ? cutPlanSnapshots.contains{$0.options.keepOriginal}:editOptions.keepOriginal }
  func setKeepEditingOriginal(_ keep:Bool) {
    editOptions.keepOriginal=keep
    if !cutPlanes.isEmpty {cutPlanes=cutPlanes.map{var p=$0;p.options.keepOriginal=keep;return p}}
  }
  var cutPlanSnapshots: [CutPlaneStep] {
    if cutPlanCleared{return []}
    guard !cutPlanes.isEmpty else { return [CutPlaneStep(id:singleCutPlaneID,options:editOptions)] }
    var result=cutPlanes
    if result.indices.contains(activeCutPlane) { result[activeCutPlane].options=editOptions }
    return result
  }
  var currentCutPlaneReadiness: String? {
    if cutContourPreparing { return "Preparing cut contours…" }
    if let error=cutContourError { return error }
    if cutSection?.segments.isEmpty != false { return "Move the plane inside the model before adding another." }
    if editOptions.cutScope == "One area",selectedCutRegion == nil { return "Pick a closed cut contour for this plane." }
    return nil
  }
  func addCutPlane() {
    if cutPlanCleared,!busy,editingTool == .cut,model != nil {chooseEditingTool(.cut);return}
    guard !busy,editingTool == .cut,currentCutPlaneReadiness==nil,let model,cutPlanes.count<12 else { return }
    var steps=cutPlanSnapshots
    let (point,normal)=ModelEditing.plane(for:model,options:editOptions)
    var next=editOptions
    next.point=point+normal*5;next.normal=normal;next.coordinateSystem="World";next.planeRotation = .zero
    next.cutRegionModel=nil;next.cutRegionSeedLocal=nil;next.cutRegionContourCount=0;next.cutRegionHoleCount=0
    next.cutRegionAreaLocal=0;next.cutRegionRadiusLocal=0;next.keys=[];next.keyOverrides=[:]
    steps.append(CutPlaneStep(options:next));cutPlanes=steps;activeCutPlane=steps.count-1
    editingContextID=UUID();editOptions=next;tool = .select;showTransformGizmo=false
    status="Plane \(activeCutPlane+1) added. Position it and choose its cut area."
  }
  func selectCutPlane(_ index: Int) {
    guard !busy,editingTool == .cut else{return}
    if (cutPlanes.isEmpty && index==0) || (cutPlanes.indices.contains(index) && index==activeCutPlane) {
      showTransformGizmo=false;modelResizeMode=false;tool = .select;return
    }
    guard cutPlanes.indices.contains(index) else{return}
    cutPlanes=cutPlanSnapshots;activeCutPlane=index;editingContextID=UUID()
    editOptions=cutPlanes[index].options;tool = .select;showTransformGizmo=false
  }
  func removeCutPlane(_ index: Int) {
    guard !busy,cutPlanes.indices.contains(index) else { return }
    var steps=cutPlanSnapshots;steps.remove(at:index)
    if steps.isEmpty { cutPlanes=[];activeCutPlane=0;return }
    let next=index<activeCutPlane ? activeCutPlane-1:min(activeCutPlane,steps.count-1)
    cutPlanes=steps;activeCutPlane=next;editingContextID=UUID();editOptions=steps[next].options;tool = .select
  }
  var cutPlanReadiness: String? {
    guard editingTool == .cut,cutPlanes.count>1,let model else { return nil }
    guard let source=cutContourSource,source.signature.matches(model) else { return "Preparing the model for the cut sequence…" }
    for (i,step) in cutPlanSnapshots.enumerated() {
      let (p,n)=ModelEditing.plane(for:model,options:step.options)
      guard let section=try? PlaneSection.build(mesh:source.mesh,tree:source.tree,point:p,normal:n),!section.segments.isEmpty else { return "Plane \(i+1): move it inside the model." }
      if step.options.cutScope == "One area",section.ambiguous || section.selected(options:step.options,model:model)==nil { return "Plane \(i+1): choose a valid cut area." }
    }
    return nil
  }
}
extension ModelEditing {
  static func runCutPlan(model: EditorModel,steps: [CutPlaneStep],flag: CancellationFlag) throws -> EditingResult {
    guard (1...12).contains(steps.count) else { throw SliceBoxError.message("Use 1–12 cutting planes.") }
    if flag.cancelled {throw CancellationError()}
    if steps.count==1 {return try run(tool:.cut,models:[model],options:steps[0].options,flag:flag)}
    let source=try NativeSolid(model.world)
    var meshes:[Mesh]
    if steps.contains(where:{$0.options.connectors}) {
      meshes=try CutPlanJoinery(model:model,steps:steps,flag:flag).apply(flag:flag)
    } else {
      meshes=try partitionPlanes(model:model,steps:steps,flag:flag)
    }

    var names=meshes.indices.map { model.name+" · Part \($0+1)" }
    if steps.contains(where:{$0.options.keepOriginal}) {let original=try source.mesh();try MeshAudit.checked(original);meshes.insert(original,at:0);names.insert(model.name+" original",at:0)}
    return EditingResult(meshes:meshes,names:names,consumed:[model.id],note:"\(steps.count) planes applied as one cut sequence.")
  }
}
struct CutPlanControls: View {
  @EnvironmentObject var state: AppState
  var body: some View {
    VStack(alignment:.leading,spacing:9) {
      HStack {
        Text("CUT SEQUENCE").font(.system(size:10,weight:.semibold)).foregroundStyle(Palette.muted)
        Spacer()
        if !state.cutPlanCleared {Button("Clear all",action:state.clearCutPlanes).buttonStyle(.plain).font(.system(size:10)).foregroundStyle(.orange)}
        Text("\(state.cutPlanCleared ? 0:max(1,state.cutPlanes.count)) / 12 planes").font(.system(size:10)).foregroundStyle(Palette.muted)
      }
      ForEach(Array(state.cutPlanSnapshots.enumerated()),id:\.element.id) { index,step in
        HStack {
          Button {state.selectCutPlane(index)} label: {
            HStack {
              Circle().fill(index==state.activeCutPlane ? Palette.mint:Color.purple.opacity(0.7)).frame(width:6,height:6)
              Text("Plane \(index+1)").fontWeight(.medium)
              Spacer()
              Text(step.options.cutScope).foregroundStyle(Palette.muted)
              if index==state.activeCutPlane {Image(systemName:"pencil")}
            }.font(.system(size:11)).padding(9).background(index==state.activeCutPlane ? Palette.mint.opacity(0.1):Palette.field).clipShape(RoundedRectangle(cornerRadius:6))
          }.buttonStyle(.plain)
          if state.cutPlanes.count>1 {Button {state.removeCutPlane(index)} label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).help("Remove plane \(index+1)")}
        }
      }
      Button(action:state.addCutPlane) {Label(state.cutPlanCleared ? "Add a plane":"Add another plane",systemImage:"plus.circle").frame(maxWidth:.infinity)}.buttonStyle(QuietButton())
        .disabled(state.model==nil || (!state.cutPlanCleared && state.currentCutPlaneReadiness != nil) || state.cutPlanes.count>=12)
      Text("Set this plane and its area, then add another. Preview runs every plane on the primary model; Apply is one undoable edit.").font(.system(size:10)).foregroundStyle(Palette.muted)
    }
  }
}
