// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import simd

struct CutSurfaceGeometryKey:Equatable {
  var context:UUID,part:UUID?,kind:AssemblyCutKind?,vectors:[V3],precision:Double,coordinates:String
}
struct CutSurfacePreview:@unchecked Sendable {
  let id:UUID,model:UUID,context:UUID,part:UUID?,surface:CutSurfaceAreas
}
extension AppState {
  var surfaceAreaReferences:[CutSurfaceReference]? {
    editingTool == .shapeCut ? assemblyPart?.surfaceAreas:editOptions.surfaceAreas
  }
  func updateCutSurface() {
    guard workflow == .edit,editingPreview==nil,let model,
      editingTool == .freeCut && editOptions.path.count>=2 || editingTool == .shapeCut && assemblyPart.map({[.box,.ellipsoid,.cylinder].contains($0.kind)})==true else{
      cutSurfaceTask?.cancel();cutSurfaceFlag.cancel();cutSurfaceRequest=UUID();cutSurfacePreview=nil;cutSurfacePreparing=false;cutSurfaceError=nil;cutSurfaceGeometryKey=nil;return
    }
    let partForKey=editingTool == .shapeCut ? assemblyPart:nil
    let key=CutSurfaceGeometryKey(context:editingContextID,part:partForKey?.id,kind:partForKey?.kind,vectors:partForKey.map{[$0.center,$0.rotation,$0.size]} ?? ([editOptions.point,editOptions.normal,editOptions.planeRotation]+editOptions.path),precision:partForKey == nil ? editOptions.precision:0,coordinates:partForKey == nil ? editOptions.coordinateSystem:"")
    if key==cutSurfaceGeometryKey,cutSurfaceSourceSignature?.matches(model)==true,(cutSurfacePreview != nil || cutSurfacePreparing){return}
    cutSurfaceTask?.cancel();cutSurfaceFlag.cancel();cutSurfaceRequest=UUID()
    cutSurfacePreview=nil;cutSurfaceError=nil;cutSurfacePreparing=false
    cutSurfaceGeometryKey=key;cutSurfaceSourceSignature=CutSourceSignature(model)
    let context=editingContextID,request=cutSurfaceRequest,part=editingTool == .shapeCut ? assemblyPart:nil,options=editOptions
    let flag=CancellationFlag();cutSurfaceFlag=flag;cutSurfacePreparing=true
    cutSurfaceTask=Task {
      do {
        try await Task.sleep(nanoseconds:180_000_000)
        let surface=try await Task.detached(priority:.userInitiated){
          let cutter:Mesh
          if let part {cutter=AssemblyGeometry.cutter(part)}
          else {
            let mask=try ModelEditing.freeCutMask(model:model,options:options,flag:flag).mesh(),inverse=simd_inverse(model.transform.matrix)
            cutter=mask.map{inverse*($0-model.transform.position)}
          }
          return try CutSurfaceAreas.build(source:NativeSolid(model.mesh),cutter:NativeSolid(cutter),flag:flag)
        }.value
        guard !flag.cancelled,cutSurfaceRequest==request,editingContextID==context,selected==model.id,editingPreview==nil else{return}
        cutSurfacePreview=CutSurfacePreview(id:request,model:model.id,context:context,part:part?.id,surface:surface);cutSurfacePreparing=false
      }catch{
        guard !flag.cancelled,cutSurfaceRequest==request else{return}
        cutSurfacePreparing=false;if !(error is CancellationError){cutSurfaceError=error.localizedDescription}
      }
    }
  }
  func setSurfaceAreaReferences(_ refs:[CutSurfaceReference]?,previewID:UUID?=nil) {
    guard !busy,editingPreview==nil,let model,previewID==nil || cutSurfacePreview?.id==previewID else{return}
    if refs != nil {tool = .select;showTransformGizmo=false}
    if editingTool == .shapeCut,let part=assemblyPart {
      setAssemblyPart(part.id,modelID:model.id,context:editingContextID){$0.surfaceAreas=refs;$0.keys=[]}
    }else if editingTool == .freeCut {editOptions.surfaceAreas=refs;editOptions.keys=[];editOptions.keyOverrides=[:]}
  }
  func toggleSurfaceArea(_ index:Int,previewID:UUID) {
    guard let preview=cutSurfacePreview,preview.context==editingContextID,preview.model==selected,preview.id==previewID,preview.surface.areas.indices.contains(index) else{return}
    var selected=surfaceAreaReferences.flatMap{preview.surface.resolved($0)} ?? []
    if selected.contains(index){selected.remove(index)}else{selected.insert(index)}
    setSurfaceAreaReferences(selected.sorted().map{preview.surface.areas[$0].reference(count:preview.surface.areas.count)},previewID:previewID)
  }
  func clearCutPlanes() {
    guard !busy,editingTool == .cut else{return}
    // Clear the implicit first plane as well as queued planes, local picks and keys.
    chooseEditingTool(.cut);editOptions.cutScope="Whole model";cutPlanCleared=true;showTransformGizmo=true;status="All planes removed. Add a plane to start again."
  }
  func clearShapeCutters() {
    guard !busy,editingTool == .shapeCut,let model else{return}
    mutateAssembly(modelID:model.id,partID:nil,context:editingContextID){plan in
      plan.parts=[];plan.labels=[:];plan.strokes=[];plan.paintRevision+=1
    }
    assemblySelectedPart=nil;editingContextID=UUID();cutSurfacePreview=nil
    status="All cutting shapes removed. Undo restores the cut plan."
  }
}
struct CutSurfaceAreaControls:View {
  @EnvironmentObject var state:AppState
  var body:some View {
    let preview=state.cutSurfacePreview,scoped=state.surfaceAreaReferences != nil
    VStack(alignment:.leading,spacing:8){
      Text("CUT AREAS").font(.system(size:10,weight:.semibold)).foregroundStyle(Palette.muted)
      Picker("Cut areas",selection:Binding(get:{scoped},set:{state.setSurfaceAreaReferences($0 ? []:nil)})) {
        Text("All areas").tag(false);Text("Choose areas").tag(true)
      }.pickerStyle(.segmented)
      if state.cutSurfacePreparing {Label("Updating cut areas…",systemImage:"hourglass").font(.caption).foregroundStyle(Palette.muted)}
      if let error=state.cutSurfaceError {Text(error).font(.caption).foregroundStyle(.orange)}
      if let preview {
        let selected=scoped ? (state.surfaceAreaReferences.flatMap{preview.surface.resolved($0)} ?? []):Set(preview.surface.areas.indices)
        if preview.surface.areas.isEmpty {Text("Move the cutter or extend the path until it crosses the model.").font(.caption).foregroundStyle(Palette.muted)}
        if scoped {
          LazyVGrid(columns:[GridItem(.adaptive(minimum:76))],spacing:6){ForEach(preview.surface.areas,id:\.index){area in
            Button{state.toggleSurfaceArea(area.index,previewID:preview.id)}label:{Label("Area \(area.index+1)",systemImage:selected.contains(area.index) ? "checkmark.circle.fill":"circle").font(.system(size:11)).padding(6).frame(maxWidth:.infinity).background(selected.contains(area.index) ? Color.yellow.opacity(0.15):Palette.field).clipShape(RoundedRectangle(cornerRadius:6))}.buttonStyle(.plain).foregroundStyle(selected.contains(area.index) ? .yellow:Palette.muted)
          }}
          Text("Click highlighted surfaces or the area buttons. Select several to cut them together; gray areas stay connected.").font(.system(size:10)).foregroundStyle(Palette.muted)
          if !selected.isEmpty {Button("Clear area selection"){state.setSurfaceAreaReferences([],previewID:preview.id)}.buttonStyle(.plain).font(.caption)}
        }else{Text("\(preview.surface.areas.count) cut area(s) · teal surfaces").font(.system(size:10)).foregroundStyle(Palette.muted)}
      }
    }
  }
}
