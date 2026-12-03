// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import simd

enum ViewportObjectTarget:Equatable {case model,plane,cutter(UUID)}
extension AppState {
  var viewportObjectTarget:ViewportObjectTarget {
    if showTransformGizmo {return .model}
    if editingTool == .cut,!cutPlanCleared {return .plane}
    if [.assembly,.shapeCut].contains(editingTool),let part=assemblyPart {return .cutter(part.id)}
    return .model
  }
  var viewportObjectName:String {
    switch viewportObjectTarget {
    case .model:return model?.name ?? "Select an object"
    case .plane:return "Cut plane \(activeCutPlane+1)"
    case .cutter:return assemblyPart?.name ?? "Cutter"
    }
  }
  var viewportCanResize:Bool {
    switch viewportObjectTarget {
    case .model:return model != nil
    case .plane:return false
    case .cutter:return assemblyPart.map{[.box,.ellipsoid,.cylinder].contains($0.kind)} ?? false
    }
  }
  var viewportObjectMode:CutterHandleMode? {
    guard tool == .select || tool == .move else{return nil}
    switch viewportObjectTarget {
    case .model:return modelResizeMode ? .resize:(showTransformGizmo ? (gizmoMode == .move ? .move:.rotate):nil)
    case .plane:return planeGizmoMode == .move ? .move:.rotate
    case .cutter:return assemblyPart?.kind == .plane ? (planeGizmoMode == .move ? .move:.rotate):cutterHandleMode
    }
  }
  func selectViewportObject(_ target:ViewportObjectTarget) {
    guard !busy,editingPreview==nil,model != nil else{return}
    editingContextID=UUID();tool = .select;modelResizeMode=false
    switch target {
    case .model:showTransformGizmo=true
    case .plane:guard editingTool == .cut else{return};showTransformGizmo=false
    case .cutter(let id):
      guard [.assembly,.shapeCut].contains(editingTool),model?.assemblyPlan?.parts.contains(where:{$0.id==id})==true else{return}
      assemblySelectedPart=id;showTransformGizmo=false
    }
  }
  func selectViewportMode(_ mode:CutterHandleMode) {
    guard !busy,editingPreview==nil,model != nil,mode != .resize || viewportCanResize else{return}
    tool = .select
    switch viewportObjectTarget {
    case .model:
      showTransformGizmo=true;modelResizeMode=mode == .resize
      gizmoMode=mode == .rotate ? .rotate:.move
    case .plane:
      modelResizeMode=false;planeGizmoMode=mode == .rotate ? .rotate:.move
    case .cutter:
      modelResizeMode=false;cutterHandleMode=mode
    }
  }
}
struct ViewportObjectToolbar:View {
  @EnvironmentObject var state:AppState
  @State private var exactValues=false
  var body:some View {
    VStack(alignment:.leading,spacing:8){
      HStack(spacing:8){
        Circle().fill(Palette.mint).frame(width:6,height:6)
        Menu {
          Button("Model · \(state.model?.name ?? "None")"){state.selectViewportObject(.model)}
          if state.editingTool == .cut,!state.cutPlanCleared {Button("Cut plane"){state.selectViewportObject(.plane)}}
          if [.assembly,.shapeCut].contains(state.editingTool),let plan=state.model?.assemblyPlan {
            ForEach(plan.parts){p in Button("Cutter · \(p.name)"){state.selectViewportObject(.cutter(p.id))}}
          }
        } label:{Text(state.editingPreview == nil ? state.viewportObjectName:"Result preview").font(.system(size:11,weight:.semibold)).lineLimit(1)}
          .menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true).disabled(state.editingPreview != nil)
        Spacer(minLength:0)
        Button{state.focusSelectionRevision+=1}label:{Image(systemName:"viewfinder").frame(width:26,height:24)}.buttonStyle(.plain).help("Fit selection (F)").accessibilityLabel("Focus selection")
        Menu{ForEach(CameraPreset.allCases,id:\.self){p in Button(p.rawValue){state.camera=p;state.cameraRevision+=1}};Button("Reset view"){state.cameraRevision+=1}}label:{Image(systemName:"cube").frame(width:22,height:24)}.menuStyle(.borderlessButton).frame(width:26)
        Button{exactValues.toggle()}label:{Image(systemName:"slider.horizontal.3").frame(width:26,height:24)}.buttonStyle(.plain).help("Exact position and size").disabled(state.editingPreview != nil || state.model==nil)
          .popover(isPresented:$exactValues){ViewportExactValues().environmentObject(state).padding(18).frame(width:300).background(Palette.panel).preferredColorScheme(.dark)}
      }
      if state.editingPreview != nil {
        Label("Inspect the parts, then Apply to edit them.",systemImage:"eye").font(.system(size:11)).foregroundStyle(Palette.muted)
      }else{
        HStack(spacing:5){
          Button{state.setEditingInteraction(.select);state.showTransformGizmo=false;state.modelResizeMode=false}label:{Image(systemName:"cursorarrow").frame(width:27,height:32)}.buttonStyle(.plain).help("Select an object in the scene")
          mode(.move,"move.3d",.move);mode(.rotate,"rotate.3d",.rotate)
          if state.viewportCanResize {mode(.resize,"arrow.up.left.and.arrow.down.right",.resize)}
          Spacer(minLength:0)
          if state.viewportObjectMode == .resize,case .cutter=state.viewportObjectTarget {
            Button{state.cutterKeepProportions.toggle()}label:{Label(state.cutterKeepProportions ? "Keep shape":"Stretch axes",systemImage:state.cutterKeepProportions ? "link":"link.slash").font(.system(size:10)).padding(.horizontal,5).frame(height:32)}
              .buttonStyle(.plain).foregroundStyle(Palette.mint).help(state.cutterKeepProportions ? "Keep proportions":"Stretch one axis at a time")
          }
          if let action=state.editingTool.interaction {
            Button{state.setEditingInteraction(action)}label:{Image(systemName:state.editingTool.icon).frame(width:27,height:32)}.buttonStyle(.plain).help(state.editingTool.interactionTitle)
          }
          if state.editingTool == .cut,state.editOptions.cutScope == "One area" {
            Button{state.setEditingInteraction(.editCutRegion)}label:{Image(systemName:"cursorarrow.click").frame(width:27,height:32)}.buttonStyle(.plain).help("Pick the area to cut")
          }
        }
        Text(instruction).font(.system(size:10)).foregroundStyle(Palette.muted).lineLimit(2)
      }
    }.padding(11).frame(maxWidth:520).background(Palette.panel.opacity(0.97)).clipShape(RoundedRectangle(cornerRadius:12))
      .overlay(RoundedRectangle(cornerRadius:12).stroke(.white.opacity(0.06)))
      .disabled(state.busy).frame(maxWidth:.infinity,alignment:.center).padding(14)
  }
  var instruction:String {
    switch state.viewportObjectMode {
    case .move:return "Drag an arrow to move. Red X · green Y · blue Z."
    case .rotate:return "Drag a colored ring to turn the selected object."
    case .resize:return state.viewportObjectTarget == .model ? "Drag a white handle to resize the model proportionally.":(state.cutterKeepProportions ? "Drag to keep proportions. Choose Stretch axes to change one dimension.":"Colored handles stretch an axis. White corners keep proportions.")
    case nil:return "Click a model or cutter in the scene to select it."
    }
  }
  func mode(_ mode:CutterHandleMode,_ icon:String,_ diagram:OperationDiagram)->some View {
    Button{state.selectViewportMode(mode)}label:{
      VStack(spacing:4){Image(systemName:icon).font(.system(size:16));Text(mode.rawValue).font(.system(size:10,weight:.medium))}
        .frame(minWidth:60,maxWidth:.infinity).frame(height:43)
        .foregroundStyle(state.viewportObjectMode==mode ? Palette.mint:Palette.muted)
        .background(state.viewportObjectMode==mode ? Palette.mint.opacity(0.13):.clear).clipShape(RoundedRectangle(cornerRadius:7))
    }.buttonStyle(.plain).accessibilityLabel(mode.rawValue+" "+state.viewportObjectName).animatedHelp(.action(diagram))
  }
}
struct ViewportExactValues:View {
  @EnvironmentObject var state:AppState
  @ViewBuilder var body:some View {
    let context=state.editingContextID
    VStack(alignment:.leading,spacing:12){
      Text(state.viewportObjectName).font(.system(size:13,weight:.semibold)).lineLimit(1)
      switch state.viewportObjectTarget {
      case .model:ModelTransformControls()
      case .plane:
        vector("Position",values:state.model.map{ModelEditing.plane(for:$0,options:state.editOptions).0} ?? state.editOptions.point){axis,value in
          guard let model=state.model else{return};let (p,n)=ModelEditing.plane(for:model,options:state.editOptions);var next=p;next[axis]=value
          state.setCutPlane(point:next,normal:n,context:context,modelID:model.id)
        }
        Text("Use the rings in the scene to change the angle.").font(.caption).foregroundStyle(Palette.muted)
      case .cutter:
        if let part=state.assemblyPart,let model=state.model {
          let local=part.kind == .plane ? part.planePoint:part.center
          vector("Position",values:model.transform.apply(local)){axis,value in
            var world=model.transform.apply(local);world[axis]=value
            let next=simd_inverse(model.transform.matrix)*(world-model.transform.position)
            state.setAssemblyPart(part.id,modelID:model.id,context:context){p in
              if p.kind == .plane {p.regionSeed+=next-p.planePoint;p.planePoint=next}else{p.center=next}
            }
          }
          if [.box,.ellipsoid,.cylinder].contains(part.kind){CutterSizeControls(part:part)}
        }
      }
    }
  }
  func vector(_ title:String,values:V3,set:@escaping(Int,Double)->Void)->some View {
    VStack(alignment:.leading,spacing:6){Text(title).font(.caption).foregroundStyle(Palette.muted)
      HStack{ForEach(0..<3,id:\.self){axis in NumberEntry(label:["X","Y","Z"][axis],value:Binding(get:{values[axis]},set:{set(axis,$0)}),unit:"mm",compact:true)}}
    }
  }
}
