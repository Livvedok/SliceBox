// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import simd

enum CutterHandleMode:String,CaseIterable {case move="Move",rotate="Rotate",resize="Resize"}
extension AppState {
  var cutterHandleMode:CutterHandleMode {
    get{cutterResizeMode ? .resize:(planeGizmoMode == .move ? .move:.rotate)}
    set{cutterResizeMode=newValue == .resize;planeGizmoMode=newValue == .rotate ? .rotate:.move;tool = .select;showTransformGizmo=false}
  }
  static func cutterSize(_ size:V3,axis:Int,value:Double,linked:Bool)->V3? {
    guard (0..<3).contains(axis),value.isFinite,value>=0.1,value<=10000,size[axis]>0 else{return nil}
    let next=linked ? size*(value/size[axis]):V3(axis==0 ? value:size.x,axis==1 ? value:size.y,axis==2 ? value:size.z)
    return simd_reduce_min(next)>=0.1 && simd_reduce_max(next)<=10000 ? next:nil
  }
  func resizeCutter(_ id:UUID,axis:Int,value:Double) {
    guard let model,let part=assemblyPart,part.id==id,let next=Self.cutterSize(part.size,axis:axis,value:value,linked:cutterKeepProportions) else{return}
    setAssemblyPart(id,modelID:model.id,context:editingContextID){$0.size=next}
  }
}
struct CutterModeControls:View {
  @EnvironmentObject var state:AppState
  var body:some View {
    Picker("Cutter handles",selection:Binding(get:{state.cutterHandleMode},set:{state.cutterHandleMode=$0})) {
      ForEach(CutterHandleMode.allCases,id:\.self){Text($0.rawValue).tag($0)}
    }.pickerStyle(.segmented)
  }
}
struct CutterSizeControls:View {
  @EnvironmentObject var state:AppState
  let part:AssemblyPart
  var body:some View {
    VStack(alignment:.leading,spacing:8){
      HStack {
        Text("Size").font(.system(size:11,weight:.medium));Spacer()
        Button{state.cutterKeepProportions.toggle()}label:{Label(state.cutterKeepProportions ? "Linked":"Independent",systemImage:state.cutterKeepProportions ? "link":"link.slash")}
          .buttonStyle(.plain).font(.system(size:10)).foregroundStyle(Palette.mint).help("Linked resizes every axis proportionally. Independent changes one axis.")
      }
      HStack(spacing:5){ForEach(0..<3,id:\.self){axis in
        NumberEntry(label:["X","Y","Z"][axis],value:Binding(get:{(state.assemblyPart?.id==part.id ? state.assemblyPart!.size:part.size)[axis]*abs(state.model?.transform.scale ?? 1)},set:{v in
          state.resizeCutter(part.id,axis:axis,value:v/abs(state.model?.transform.scale ?? 1))
        }),unit:"mm",compact:true)
      }}
      Text("Resize: drag a colored face handle for an axis, or a white corner for all axes. During a drag, hold Shift for proportional resizing.")
        .font(.system(size:10)).foregroundStyle(Palette.muted)
    }
  }
}
struct ShapeCutControls:View {
  @EnvironmentObject var state:AppState
  let kinds:[AssemblyCutKind]=[.ellipsoid,.box,.cylinder,.plane]
  func title(_ kind:AssemblyCutKind)->String {kind == .ellipsoid ? "Sphere":kind == .box ? "Box":kind == .cylinder ? "Cylinder":"Plane"}
  func icon(_ kind:AssemblyCutKind)->String {kind == .ellipsoid ? "circle":kind == .box ? "cube":kind == .cylinder ? "cylinder":"square.split.2x1"}
  var body:some View {
    VStack(alignment:.leading,spacing:12){
      Text("ADD A CUTTING SHAPE").font(.system(size:10,weight:.semibold)).foregroundStyle(Palette.muted)
      LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){ForEach(kinds,id:\.self){kind in
        Button{state.addAssemblyPart(kind);state.cutterHandleMode = kind == .plane ? .move:.resize}label:{Label(title(kind),systemImage:icon(kind)).frame(maxWidth:.infinity)}.buttonStyle(QuietButton()).animatedHelp(.tool(.shapeCut))
          .disabled((state.model?.assemblyPlan?.parts.count ?? 0)>=12)
      }}
      Text("Add a shape, then position it over the part you want to separate.")
        .font(.system(size:10)).foregroundStyle(Palette.muted)
      if let plan=state.model?.assemblyPlan {
        HStack{Text("CUT PLAN");Spacer();Button("Clear all",action:state.clearShapeCutters).buttonStyle(.plain).foregroundStyle(.orange).disabled(plan.parts.isEmpty);Text("\(plan.parts.count) / 12")}.font(.system(size:10,weight:.semibold)).foregroundStyle(Palette.muted)
        ScrollView {VStack(spacing:6){ForEach(plan.parts){p in
          HStack(spacing:8){
            Toggle("Enable \(p.name)",isOn:Binding(get:{state.model?.assemblyPlan?.parts.first{$0.id==p.id}?.enabled ?? p.enabled},set:{v in if let model=state.model {state.setAssemblyPart(p.id,modelID:model.id,context:state.editingContextID){$0.enabled=v}}})).labelsHidden()
            Button{state.selectViewportObject(.cutter(p.id))}label:{HStack{Circle().fill(Color(nsColor:EditingVisuals.result(p.label-1))).frame(width:8,height:8);Text(p.name);Spacer()}}.buttonStyle(.plain)
            Button{state.deleteAssemblyPart(p.id)}label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).help("Remove \(p.name)")
          }.font(.system(size:11)).padding(9).background(state.assemblySelectedPart==p.id ? Palette.mint.opacity(0.12):Palette.field).clipShape(RoundedRectangle(cornerRadius:6))
        }}}.frame(height:min(138,CGFloat(plan.parts.count)*47))
      }
      if let part=state.assemblyPart,[.box,.ellipsoid,.cylinder].contains(part.kind) {CutSurfaceAreaControls()}
      if state.assemblyPart != nil {AssemblyControls(selectedOnly:true)}
    }.onAppear{if state.assemblyPart==nil {state.assemblySelectedPart=state.model?.assemblyPlan?.parts.first?.id}}
  }
}
