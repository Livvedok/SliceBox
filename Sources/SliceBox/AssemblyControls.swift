// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import simd

struct AssemblyControls:View {
  @EnvironmentObject var state:AppState
  var selectedOnly=false
  func binding<T>(_ part:AssemblyPart,_ key:WritableKeyPath<AssemblyPart,T>)->Binding<T> {
    let model=state.selected,context=state.editingContextID
    return Binding(get:{state.model?.assemblyPlan?.parts.first{$0.id==part.id}?[keyPath:key] ?? part[keyPath:key]},set:{value in
      guard let model,state.assemblySelectedPart==part.id || key == \AssemblyPart.enabled else{return};state.setAssemblyPart(part.id,modelID:model,context:context){$0[keyPath:key]=value}
    })
  }
  func vector(_ title:String,_ part:AssemblyPart,_ key:WritableKeyPath<AssemblyPart,V3>,unit:String="mm")->some View {
    VStack(alignment:.leading,spacing:6){Text(title).font(.system(size:11)).foregroundStyle(Palette.muted)
      HStack(spacing:5){ForEach(0..<3,id:\.self){axis in
        NumberEntry(label:["X","Y","Z"][axis],value:Binding(get:{binding(part,key).wrappedValue[axis]},set:{v in var b=binding(part,key).wrappedValue;b[axis]=v;binding(part,key).wrappedValue=b}),unit:unit,compact:true)
      }}
    }
  }
  func pinBinding(_ part:AssemblyPart,index:Int,axis:Int)->Binding<Double> {
    let model=state.selected,context=state.editingContextID
    return Binding(get:{
      let current=state.model?.assemblyPlan?.parts.first{$0.id==part.id}
      return current?.keys.indices.contains(index)==true ? current!.keys[index].point[axis]:part.keys[index].point[axis]
    },set:{value in
      guard let model,value.isFinite,state.assemblySelectedPart==part.id else{return}
      state.setAssemblyPart(part.id,modelID:model,context:context){p in
        if p.keys.indices.contains(index){p.keys[index].point[axis]=value;p.automaticPins=false}
      }
    })
  }
  @ViewBuilder var body:some View {
    if selectedOnly {if let p=state.assemblyPart {selectedControls(p)}} else{assemblyBody}
  }
  var assemblyBody:some View {
    VStack(alignment:.leading,spacing:12){
      Picker("Detection method",selection:Binding(get:{state.assemblyDetectionOptions.selectedMethod},set:{state.assemblyDetectionOptions.method=$0})) {
        ForEach(AssemblyDetectionMethod.allCases,id:\.self){Text($0.rawValue).tag($0)}
      }.font(.system(size:11))
      HStack {
        Text("Detection sensitivity").font(.system(size:11,weight:.medium))
        Spacer();Text("\(Int(state.assemblyDetectionOptions.sensitivity*100))%").font(.system(size:11,design:.monospaced)).foregroundStyle(Palette.mint)
      }
      Slider(value:$state.assemblyDetectionOptions.sensitivity,in:0...1,step:0.05).accessibilityLabel("Detection sensitivity")
      HStack{Text("Larger parts");Spacer();Text("Small details")}.font(.system(size:9)).foregroundStyle(Palette.muted)
      DisclosureGroup("Detection limits") {
        Stepper("Up to \(state.assemblyDetectionOptions.maximumParts) parts",value:$state.assemblyDetectionOptions.maximumParts,in:1...12).font(.system(size:11))
        Text(String(format:"Minimum detail: %.3f%% of solid volume",state.assemblyDetectionOptions.minimumVolumeFraction*100)).font(.system(size:10)).foregroundStyle(Palette.muted)
      }.font(.system(size:10))
      Button(action:state.detectAssemblyParts){Label("Detect assembly parts",systemImage:"sparkle.magnifyingglass").frame(maxWidth:.infinity)}.buttonStyle(QuietButton())
      Text("Higher sensitivity searches finer necks and smaller details. Detect regenerates editable proposals; Undo restores your previous plan. No geometry changes until Apply.").font(.system(size:10)).foregroundStyle(Palette.muted)
      if let plan=state.model?.assemblyPlan {
        if let report=plan.boxFitReport {
          Toggle("Show fitted boxes",isOn:$state.assemblyShowDetectionBoxes).font(.system(size:11))
          Text("\(report.boxes) fitted regions · \(report.iterations) fitting passes · \(report.connections) connections").font(.system(size:10)).foregroundStyle(Palette.muted)
        }
        ScrollView {VStack(spacing:6){ForEach(plan.parts){part in
          HStack(spacing:7){
            Toggle("",isOn:binding(part,\.enabled)).labelsHidden().toggleStyle(.checkbox)
            Button{state.assemblySelectedPart=part.id;state.tool = .select}label:{
              HStack{Circle().fill(Color(nsColor:EditingVisuals.result(part.label-1))).frame(width:9,height:9);Text(part.name);Spacer();Text(part.kind.rawValue).font(.system(size:9))}
                .foregroundStyle(state.assemblySelectedPart==part.id ? Palette.mint:Palette.muted)
            }.buttonStyle(.plain)
            Menu{Button("Move earlier"){state.moveAssemblyPart(part.id,by:-1)};Button("Move later"){state.moveAssemblyPart(part.id,by:1)};Button("Remove"){state.deleteAssemblyPart(part.id)}}label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).frame(width:18)
          }.font(.system(size:11)).padding(8).background(state.assemblySelectedPart==part.id ? Palette.mint.opacity(0.08):Palette.field).clipShape(RoundedRectangle(cornerRadius:6))
        }}}.frame(height:min(160,CGFloat(plan.parts.count)*42))
      }
      Menu{
        Button("Painted region"){state.addAssemblyPart(.paint)}
        Button("Local plane"){state.addAssemblyPart(.plane)}
        Button("Box volume"){state.addAssemblyPart(.box)}
        Button("Ellipsoid volume"){state.addAssemblyPart(.ellipsoid)}
        Button("Cylinder volume"){state.addAssemblyPart(.cylinder)}
      }label:{Label("Add part",systemImage:"plus")}.disabled((state.model?.assemblyPlan?.parts.count ?? 0)>=12)
      if let part=state.assemblyPart {selectedControls(part)}
    }.onAppear{if state.assemblyPart==nil {state.assemblySelectedPart=state.model?.assemblyPlan?.parts.first?.id};state.updateAssemblySection()}
  }
  @ViewBuilder func selectedControls(_ p:AssemblyPart)->some View {
    Divider()
    Text("\(p.name) · boundary").font(.system(size:12,weight:.semibold))
    Picker("Cut shape",selection:binding(p,\.kind)) {ForEach(AssemblyCutKind.allCases.filter{state.editingTool == .shapeCut ? [.plane,.box,.ellipsoid,.cylinder].contains($0):($0 != .shell || p.kind == .shell)},id:\.self){Text($0.rawValue).tag($0)}}.font(.system(size:11))
    if p.kind == .plane {
      vector("Plane position",p,\.planePoint)
      vector("Plane normal",p,\.planeNormal,unit:"")
      Toggle("Cut all contours on this plane",isOn:binding(p,\.wholePlane)).font(.system(size:11))
      if !p.wholePlane {
        Button("Pick cut area on model"){state.assemblyPickTarget=false;state.tool = .editPick}.buttonStyle(QuietButton())
        if let section=state.assemblySection {
          HStack{ForEach(section.regions,id:\.index){r in
            Button("\(r.index+1)"){binding(p,\.regionSeed).wrappedValue=r.interior}.buttonStyle(.bordered).tint(section.region(at:p.regionSeed)?.index==r.index ? .yellow:.gray)
          }}
        }
      }
      Button("Pick which side becomes the part"){state.assemblyPickTarget=true;state.tool = .editPick}.buttonStyle(QuietButton())
      Text("Yellow highlights the chosen seam. Move or rotate its axes in the viewport.").font(.system(size:10)).foregroundStyle(Palette.muted)
    }else if p.kind == .paint {
      HStack{
        Button("Paint surface"){state.tool = .editPaint}.buttonStyle(QuietButton())
        Toggle("Erase",isOn:$state.assemblyBrushErase).font(.system(size:11))
      }
      NumberEntry(label:"Brush radius",value:$state.editOptions.brushRadius,unit:"mm")
      NumberEntry(label:"Boundary offset",value:binding(p,\.paintOffset),unit:"mm")
      NumberEntry(label:"Cut spacing",value:$state.editOptions.precision,unit:"mm")
      Button("Clear this painted region"){
        guard let model=state.model else{return}
        state.mutateAssembly(modelID:model.id,partID:p.id,context:state.editingContextID){plan in
          plan.labels=plan.labels.filter{$0.value != p.label};plan.strokes.removeAll{$0.label==p.label};plan.paintRevision+=1
          if let i=plan.parts.firstIndex(where:{$0.id==p.id}){plan.parts[i].keys=[];plan.parts[i].keysStale=true}
        }
      }.font(.system(size:10)).buttonStyle(.plain).foregroundStyle(Palette.muted)
      Text("Paint directly on the surface. The boundary extends through the solid as a curved cut. Smaller spacing gives a finer seam.").font(.system(size:10)).foregroundStyle(Palette.muted)
    }else if p.kind != .shell {
      vector("Cutter center",p,\.center)
      if state.editingTool != .shapeCut {CutterSizeControls(part:p)}
      vector("Cutter rotation",p,\.rotation,unit:"°")
      Button("Place cutter on surface"){state.assemblyPickTarget=false;state.tool = .editPick}.buttonStyle(QuietButton())
      Text("The highlighted volume becomes a separate part. Adjust the shape before Preview.").font(.system(size:10)).foregroundStyle(Palette.muted)
    }
    if p.kind != .paint && p.kind != .shell {
      if p.kind == .plane {Picker("Cutter axes",selection:$state.planeGizmoMode){Text("Move").tag(TransformGizmoMode.move);Text("Rotate").tag(TransformGizmoMode.rotate)}.pickerStyle(.segmented)}
      else if state.editingTool != .shapeCut {CutterModeControls()}
    }
    if p.kind != .shell {
      if !p.pins && !p.warning.isEmpty {Text(p.warning).font(.system(size:10)).foregroundStyle(.orange)}
      Divider();Toggle("Add fitted key pins",isOn:binding(p,\.pins)).font(.system(size:12))
      if p.pins {
        Picker("Key type",selection:binding(p,\.pinShape)){ForEach(ConnectorKind.allCases,id:\.rawValue){kind in Text(kind.rawValue).tag(kind.rawValue)}}.font(.system(size:11))
        NumberEntry(label:"Width",value:binding(p,\.pinWidth),unit:"mm")
        NumberEntry(label:"Length",value:binding(p,\.pinLength),unit:"mm")
        NumberEntry(label:"Clearance",value:binding(p,\.pinClearance),unit:"mm")
        Stepper(state.editingTool == .shapeCut ? "Up to \(p.pinCount) pins per joint":"Up to \(p.pinCount) pins",value:binding(p,\.pinCount),in:1...6).font(.system(size:11))
        NumberEntry(label:"Spacing",value:binding(p,\.pinSpacing),unit:"mm")
        Toggle("Reduce size to fit narrow joints",isOn:binding(p,\.autoSize)).font(.system(size:11))
        Toggle("Automatically refit on Preview",isOn:binding(p,\.automaticPins)).font(.system(size:11))
        Button("Fit / refresh pins",action:state.refreshAssemblyPins).buttonStyle(QuietButton())
        if p.keysStale {Text(p.automaticPins ? "Joint changed · refresh pins to update guides":"Manual pin layout · checked on Preview").font(.system(size:10)).foregroundStyle(.orange)}
        if !p.warning.isEmpty {Text(p.warning).font(.system(size:10)).foregroundStyle(.orange)}
        ForEach(p.keys.indices,id:\.self){i in
          HStack{Text("K\(i+1)").font(.system(size:10));ForEach(0..<3,id:\.self){axis in
            NumberEntry(label:["X","Y","Z"][axis],value:pinBinding(p,index:i,axis:axis),unit:"",compact:true)
          }}
        }
      }
    }
  }
}
