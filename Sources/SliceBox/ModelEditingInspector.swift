// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import simd

struct ModelEditingInspector: View {
  @EnvironmentObject var state: AppState
  func value<T>(_ key: WritableKeyPath<EditOptions, T>) -> Binding<T> {
    Binding(get: { state.editOptions[keyPath: key] }, set: { state.editOptions[keyPath: key] = $0 })
  }
  func number(_ title: String, _ key: WritableKeyPath<EditOptions, Double>, unit: String = "mm")
    -> some View
  { NumberEntry(label: title, value: value(key), unit: unit) }
  func choice(_ title: String, _ key: WritableKeyPath<EditOptions, String>, _ options: [String])
    -> some View
  {
    Picker(title, selection: value(key)) { ForEach(options, id: \.self) { Text($0).tag($0) } }.font(
      .system(size: 11))
  }
  func integer(_ title: String, _ key: WritableKeyPath<EditOptions, Int>, range: ClosedRange<Int>)
    -> some View
  {
    Stepper("\(title): \(state.editOptions[keyPath:key])", value: value(key), in: range).font(
      .system(size: 11))
  }
  @State private var choosingTool=true
  @State private var showExplanation=false
  @State private var browsingGroup = EditingToolGroup.cut
  var body: some View {
    VStack(spacing: 0) {
      toolBrowser.padding(16)
      Divider()
      ScrollView {
        VStack(alignment: .leading,spacing: 14) {
          HStack(spacing:10){
            Image(systemName:state.editingTool.icon).font(.system(size:22)).foregroundStyle(Palette.mint)
            Text(state.editingTool.friendlyName).font(.system(size:18,weight:.semibold)).animatedHelp(.tool(state.editingTool))
            Spacer()
            Button{showExplanation.toggle()}label:{Image(systemName:"questionmark.circle").font(.system(size:17))}.buttonStyle(.plain).foregroundStyle(Palette.muted).accessibilityLabel("Explain this tool")
              .popover(isPresented:$showExplanation){AnimatedOperationCard(guide:.tool(state.editingTool))}
          }
          Text(OperationGuide.tool(state.editingTool).summary).font(.system(size:12)).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
          if let readiness = state.editingReadiness {
            Label(readiness,systemImage: "info.circle").font(.system(size: 11)).foregroundStyle(.orange)
              .padding(11).frame(maxWidth: .infinity,alignment: .leading).background(Color.orange.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 8))
          }
          EditingSection(title: "Make it yours") {
            Group {
              switch state.editingTool {
              case .shapeCut: ShapeCutControls()
              case .assembly: AssemblyControls()
              case .repair: MeshRepairControls()
              case .hollow: hollow
              case .drill: drill
              case .copy: copy
              case .mirror: mirror
              case .split: Text("Each disconnected shell becomes a separate part. Enclosed cavities stay with their shell.").font(.system(size: 12)).foregroundStyle(Palette.muted)
              case .cut,.freeCut: cut
              case .boolean: boolean
              case .label: label
              case .combine: combine
              case .align: align
              case .fill: fill
              case .part: part
              }
            }.disabled(state.model == nil || state.busy)
          }
          EditingSection(title: "Output") {
            Toggle("Keep a copy of the original",isOn: Binding(get:{state.keepEditingOriginal},set:{state.setKeepEditingOriginal($0)})).font(.system(size: 12))
            if state.selectedModels.count > 1 {
              Text("\(state.selectedModels.count) models selected · \(state.model?.name ?? "") is primary.")
                .font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
          }
        }.padding(16)
      }
      Divider()
      actionBar.padding(16).background(Palette.panel)
    }.background(Palette.panel.opacity(0.7)).disabled(state.busy)
      .onAppear { browsingGroup = state.editingTool.group;choosingTool=state.model==nil }
      .onChange(of: state.editingTool) { _, tool in browsingGroup = tool.group;choosingTool=false;showExplanation=false }
  }
  var toolBrowser: some View {
    VStack(alignment: .leading,spacing: 12) {
      HStack {
        Text("CHOOSE A TOOL").font(.system(size: 10,weight: .bold,design: .monospaced)).foregroundStyle(Palette.muted)
        Spacer()
        Button(choosingTool ? "Done":"Change tool"){withAnimation(.easeInOut(duration:0.18)){choosingTool.toggle()}}.buttonStyle(.plain).font(.system(size:11,weight:.medium)).foregroundStyle(Palette.mint)
        Button { state.chooseEditingTool(state.editingTool) } label: { Image(systemName: "arrow.counterclockwise") }
          .buttonStyle(.plain).help("Reset this tool").accessibilityLabel("Reset tool")
      }
      if choosingTool {
      Picker("Tool category",selection: $browsingGroup) {
        ForEach(EditingToolGroup.allCases,id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      LazyVGrid(columns: [GridItem(.flexible()),GridItem(.flexible())],spacing: 6) {
        ForEach(ModelEditTool.allCases.filter { $0.group == browsingGroup }) { tool in
          Button {
            if state.editingTool != tool { state.chooseEditingTool(tool) };choosingTool=false
          } label: {
            VStack(alignment:.leading,spacing:6){
              HStack{Image(systemName:tool.icon).font(.system(size:19,weight:.medium));Spacer();if state.editingTool==tool {Image(systemName:"checkmark.circle.fill").font(.system(size:11))}}
              Text(tool.friendlyName).font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
              Text(tool.shortCaption).font(.system(size:9)).foregroundStyle(Palette.muted).lineLimit(1)
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading).frame(height:77)
              .foregroundStyle(state.editingTool==tool ? Palette.mint:Color.white.opacity(0.8))
              .background(state.editingTool==tool ? Palette.mint.opacity(0.11):Palette.field.opacity(0.45))
              .clipShape(RoundedRectangle(cornerRadius:9))
              .overlay(RoundedRectangle(cornerRadius:9).stroke(state.editingTool==tool ? Palette.mint.opacity(0.45):.clear))
          }.buttonStyle(.plain).animatedHelp(.tool(tool))
        }
      }
      }
    }.disabled(state.busy)
  }
  var actionBar: some View {
    VStack(alignment: .leading,spacing: 10) {
      HStack(spacing: 6) {
        Circle().fill(state.editingPreview == nil ? Color.orange : Palette.mint).frame(width: 6,height: 6)
        Text(state.editingPreview == nil ? "Preview your changes before applying" : "Preview ready · originals are safe")
          .font(.system(size: 10)).foregroundStyle(Palette.muted)
      }
      HStack(spacing: 8) {
        Button { state.runEditing(apply: false) } label: {
          Label(state.editingPreview == nil ? "Preview result" : "Update preview",systemImage: "eye").frame(maxWidth: .infinity)
        }.buttonStyle(QuietButton()).animatedHelp(.action(.preview)).disabled(state.editingReadiness != nil || state.busy)
        Button { state.runEditing(apply: true) } label: {
          Label("Apply changes",systemImage: "checkmark").frame(maxWidth: .infinity)
        }.buttonStyle(MintButton()).animatedHelp(.action(.apply)).disabled(state.editingPreview == nil || state.busy)
      }
      if state.editingPreview != nil {
        Button("Discard preview",action: state.discardEditingPreview).buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.muted)
      }
    }
  }
  func interactionButton(_ title: String,_ action: EditorTool) -> some View {
    Button { state.setEditingInteraction(action) } label: {
      HStack { Image(systemName: state.tool == action ? "checkmark.circle.fill" : "cursorarrow"); Text(title) }
        .font(.system(size: 11,weight: .medium)).foregroundStyle(state.tool == action ? Palette.mint : Palette.muted)
    }.buttonStyle(QuietButton())
  }
  var precision: some View { number("Mesh precision", \.precision) }
  var hollow: some View {
    VStack(alignment: .leading, spacing: 12) {
      choice("Mode", \.hollowMode, ["Inner", "Outer", "Bottom through"])
      number("Wall thickness", \.wall)
      precision
      Toggle("Keep main cavity only", isOn: value(\.mainCavity)).font(.system(size: 11))
      choice("Infill", \.infill, ["None", "Scaffold", "Hive", "Grid"])
      if state.editOptions.infill != "None" {
        number("Infill spacing", \.infillSpacing)
        number("Infill width", \.infillWidth)
      }
      Text(
        "Inner preserves the outside; Outer peels the outside thickness; Bottom through opens the bottom into the inner cavity."
      ).font(.system(size: 10)).foregroundStyle(Palette.muted)
    }
  }
  var placement: some View {
    VStack(alignment: .leading, spacing: 10) {
      interactionButton("Place on surface",.editPick)
      DisclosureGroup("Exact placement") {
        VStack(spacing: 10) { vector("Position", \.point); vector("Direction", \.normal,unit: "") }.padding(.top,10)
      }.font(.system(size: 11))
      number("Rotation", \.rotate, unit: "°")
    }
  }
  var drill: some View {
    VStack(alignment: .leading, spacing: 12) {
      Toggle("Penetrating hole", isOn: value(\.penetrating)).font(.system(size: 11))
      if state.editOptions.penetrating {
        Toggle("Limit penetration depth", isOn: value(\.limitedDepth)).font(.system(size: 11))
      }
      number("Hole diameter", \.diameter)
      number("Hole depth", \.depth)
      number("Sidewall angle", \.holeAngle, unit: "°")
      integer("Polygon edges", \.edges, range: 3...128)
      Toggle("Retain removed plug", isOn: value(\.retainPlug)).font(.system(size: 11))
      Toggle("Drill along view direction", isOn: value(\.screenDirection)).font(.system(size: 11))
      placement
    }
  }
  var copy: some View {
    VStack(alignment: .leading, spacing: 12) {
      integer("Total including original", \.count, range: 1...200)
      integer("Columns X", \.columns, range: 1...30)
      integer("Rows Y", \.rows, range: 1...30)
      number("X interval", \.intervalX)
      number("Y interval", \.intervalY)
      Toggle("Copy in Z direction", isOn: value(\.copyZ)).font(.system(size: 11))
      if state.editOptions.copyZ { number("Z interval", \.intervalZ) }
      Toggle("Model-only spacing", isOn: value(\.modelOnly)).font(.system(size: 11))
      protectiveFrame
    }
  }
  var protectiveFrame: some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle("Add protective frame", isOn: value(\.frame)).font(.system(size: 11))
      if state.editOptions.frame {
        number("Frame thickness", \.frameThickness)
        number("Frame clearance", \.frameMargin)
      }
    }
  }
  var mirror: some View {
    Picker("Mirror axis", selection: value(\.axis)) {
      Text("X").tag(0)
      Text("Y").tag(1)
      Text("Z").tag(2)
    }.pickerStyle(.segmented)
  }
  var boolean: some View {
    VStack(alignment: .leading, spacing: 10) {
      choice("Operation", \.booleanMode, ["Union", "Difference", "Intersection"])
      Text(
        "Difference subtracts the other selected models from the primary model. Inputs must be closed solids. Preview keeps the original operands intact."
      ).font(.system(size: 11)).foregroundStyle(Palette.muted)
    }
  }
  @ViewBuilder var cut:some View {
    if state.editingTool == .cut,state.cutPlanCleared {CutPlanControls()}else{cutSettings}
  }
  var cutSettings: some View {
    VStack(alignment: .leading, spacing: 12) {
      if state.editingTool == .cut { CutPlanControls() }
      if state.editingTool == .cut {
        Picker("Cut scope",selection:value(\.cutScope)) {
          Text("Whole model").tag("Whole model")
          Text("One area").tag("One area")
        }.pickerStyle(.segmented).labelsHidden()
          .onChange(of: state.editOptions.cutScope) { _, scope in
            state.editOptions.keys=[];state.editOptions.keyOverrides=[:]
            if scope == "One area" { state.setEditingInteraction(.editCutRegion) }
            else { state.setEditingInteraction(.select) }
          }
        if state.cutContourPreparing {
          HStack(spacing:6) { ProgressView().controlSize(.small);Text("Preparing cut outline…").font(.system(size:10)) }.foregroundStyle(Palette.muted)
        } else if let error=state.cutContourError {
          Text(error).font(.system(size:10)).foregroundStyle(.orange)
        } else if state.editOptions.cutScope == "One area" {
          interactionButton(state.selectedCutRegion == nil ? "Pick target area" : "Change target area",.editCutRegion)
          if let section=state.cutSection,!section.regions.isEmpty {
            ScrollView(.horizontal,showsIndicators:false) {
              HStack(spacing:6) {
                ForEach(section.regions,id: \.index) { area in
                  Button { state.selectCutRegion(area,sectionID:section.id) } label: {
                    Text("Area \(area.index+1)").font(.system(size:10,weight:.medium)).padding(.horizontal,10).padding(.vertical,7)
                      .background(state.selectedCutRegion?.index == area.index ? Color.yellow.opacity(0.18) : Palette.field)
                      .foregroundStyle(state.selectedCutRegion?.index == area.index ? Color.yellow : Palette.muted)
                      .clipShape(Capsule())
                  }.buttonStyle(.plain).help(String(format:"%.1f mm² cross-section",area.area))
                }
              }
            }
          }
          if let region=state.selectedCutRegion {
            Label("Area \(region.index+1) selected · yellow outline only",systemImage:"checkmark.circle.fill").font(.system(size:10)).foregroundStyle(.yellow)
          }
          Text("Choose one outlined area. Neighboring areas stay connected. Move the plane if you need a different outline.")
            .font(.system(size:10)).foregroundStyle(Palette.muted)
        } else if let section=state.cutSection {
          Text("\(section.regions.count) cut area(s) · live teal outline").font(.system(size:10)).foregroundStyle(Palette.muted)
        }
        HStack(spacing: 5) {
          ForEach(0..<3) { axis in
            Button {
              guard let model = state.model else { return }
              let (point,_) = ModelEditing.plane(for:model,options:state.editOptions)
              var normal = V3.zero; normal[axis] = 1
              state.setCutPlane(point:point,normal:normal,context:state.editingContextID,modelID:model.id)
            } label: {
              Text(["Side · X","Front · Y","Flat · Z"][axis]).font(.system(size: 10,weight: .medium))
                .frame(maxWidth: .infinity).padding(.vertical,8).background(EditingVisuals.axis[axis].opacity(0.12))
                .foregroundStyle(EditingVisuals.axis[axis]).clipShape(RoundedRectangle(cornerRadius: 5))
            }.buttonStyle(.plain)
          }
        }
        if let model = state.model {
          let (point,normal) = ModelEditing.plane(for: model,options: state.editOptions)
          let bounds = state.editingSelectionBounds ?? model.world.bounds
          let corners = [bounds.min,bounds.max]
          let range = corners.map { simd_dot($0,normal) }
          let extent = length(bounds.size)
          let offset = Binding<Double>(get: {
            guard let current = state.model else { return 0 }
            let (p,n) = ModelEditing.plane(for: current,options: state.editOptions)
            return simd_dot(p,n)
          },set: { value in
            guard let current = state.model else { return }
            let (p,n) = ModelEditing.plane(for: current,options: state.editOptions)
            state.setCutPlane(point:p+n*(value-simd_dot(p,n)),normal:n,context:state.editingContextID,modelID:current.id)
          })
          HStack {
            Text("Plane position").font(.system(size: 11,weight: .medium))
            Spacer()
            Text(String(format: "%.2f mm",offset.wrappedValue)).font(.system(size: 10,design: .monospaced)).foregroundStyle(Palette.mint)
          }
          Slider(value: offset,in: min(range.min() ?? 0,simd_dot(point,normal))-extent*0.5...max(range.max() ?? 1,simd_dot(point,normal))+extent*0.5)
            .accessibilityLabel("Cut plane position")
          Text("Drag the cyan center in the scene, or slide to position the cut.").font(.system(size: 10)).foregroundStyle(Palette.muted)
        }
        HStack {
          interactionButton("Draw line",.editSketch)
          interactionButton("Pick a face",.editAlign)
        }
        DisclosureGroup("Exact position & direction") {
          VStack(spacing: 12) {
            Picker("Coordinates",selection: Binding(get: { state.editOptions.coordinateSystem },set: { state.convertCutCoordinates(to: $0) })) {
              Text("World").tag("World"); Text("Local").tag("Local")
            }
            vector("Plane origin", \.point)
            vector("Plane normal", \.normal,unit: "")
            vector("Plane rotation", \.planeRotation,unit: "°")
            number("Plane size", \.planeSize)
          }.padding(.top,10)
        }.font(.system(size: 11))
      } else {
        Text(
          "Draw an open path across the model. Click to add anchors; drag the numbered anchors to refine the cutting surface. The surface extends through the viewing direction."
        ).font(.system(size: 11)).foregroundStyle(Palette.muted)
        interactionButton("Add path points",.editSketch)
        CutSurfaceAreaControls()
        precision
        vector("Extrusion direction", \.normal, unit: "")
        ForEach(Array(state.editOptions.path.indices), id: \.self) { i in
          let reference = state.editingPointReference(isKey: false, index: i)
          HStack {
            Button("Anchor \(i+1)") {
              if state.editingPoint(reference, selectedOnly: false) != nil { state.editOptions.selectedAnchor = i }
            }
            Spacer()
            Button("×") {
              guard state.editingPoint(reference, selectedOnly: false) != nil else { return }
              state.editOptions.path.remove(at: i)
              state.editOptions.selectedAnchor = -1
            }
          }.buttonStyle(QuietButton())
        }
        if state.editOptions.path.indices.contains(state.editOptions.selectedAnchor) {
          anchorPosition(isKey: false)
        }
        Button("Close path") {
          if state.editOptions.path.count >= 3,let first=state.editOptions.path.first,let last=state.editOptions.path.last,length(first-last)>0.001 {
            state.editOptions.path.append(first)
          }
        }.buttonStyle(QuietButton())
        Button("Delete cutting path") { state.editOptions.path = [] }.buttonStyle(QuietButton())
      }
      choice("Keep", \.keepSide, ["Both", "Positive", "Negative"])
      Button("Flip cutting direction") { state.editOptions.normal = -state.editOptions.normal }
        .buttonStyle(QuietButton())
      Toggle("Add assembly pins", isOn: value(\.connectors)).font(.system(size: 11)).animatedHelp(.action(.pins))
        .onChange(of: state.editOptions.connectors) { _, enabled in
          if enabled && state.editOptions.keys.isEmpty { state.refreshConnectors() }
        }
      if state.editOptions.connectors { connectors }
    }
  }
  var connectors: some View {
    VStack(alignment: .leading, spacing: 12) {
      if state.editingTool == .cut && state.cutPlanes.count>1 {
        Text("Keys fit the complete cut sequence. Finish all cut areas, then refresh keys for each plane.")
          .font(.system(size:10)).foregroundStyle(Palette.muted)
      }
      choice(
        "Key shape", \.connectorType,
        ConnectorKind.allCases.map(\.rawValue))
      number("Key height", \.connectorHeight)
      number("Base width", \.connectorWidth)
      let kind = ConnectorKind.resolve(state.editOptions.connectorType)
      if kind != .round && kind != .taperedRound { number("Profile rotation", \.rotate,unit:"°") }
      if kind.tapered {
      if kind.usesAngle { Toggle("Define top by angle", isOn: value(\.connectorByAngle)).font(.system(size: 11)) }
      if kind.usesAngle && state.editOptions.connectorByAngle {
        number("Side angle", \.connectorAngle, unit: "°")
      } else {
        number("Top width", \.connectorTop)
      }
      }
      number("Fit clearance", \.tolerance)
      number("Minimum spacing", \.connectorSpacing)
      integer("Maximum keys", \.connectorCount, range: 1...100)
      Toggle("Flip key / socket side", isOn: value(\.connectorFlip)).font(.system(size: 11))
      HStack {
        Button("Refresh keys", action: state.refreshConnectors)
        Button("Delete all keys") {
          state.editOptions.keys = []
          state.editOptions.connectors = false
        }
      }.buttonStyle(QuietButton())
      Button("Add key at plane center") {
        state.convertCutCoordinates(to: "World")
        state.editOptions.keys.append(state.editOptions.point)
      }.buttonStyle(QuietButton())
      ForEach(Array(state.editOptions.keys.indices), id: \.self) { i in
        let reference = state.editingPointReference(isKey: true, index: i)
        Button("Key \(i+1)") {
          if state.editingPoint(reference, selectedOnly: false) != nil { state.editOptions.selectedAnchor = i }
        }.buttonStyle(QuietButton())
      }
      if state.editOptions.keys.indices.contains(state.editOptions.selectedAnchor) {
        anchorPosition(isKey: true)
        selectedKeySettings
      }
      if ConnectorKind.resolve(state.editOptions.connectorType) == .dovetail {
        Text("Trapezoidal footprint. Profile rotation sets the direction of its wider edge.").font(.system(size: 10)).foregroundStyle(Palette.muted)
      }
    }
  }
  var selectedKeySettings: some View {
    let i = state.editOptions.selectedAnchor
    let defaults = ConnectorSettings(
      height: state.editOptions.connectorHeight, width: state.editOptions.connectorWidth,
      top: state.editOptions.connectorTop, tolerance: state.editOptions.tolerance,
      flip: state.editOptions.connectorFlip, shape: state.editOptions.connectorType,
      rotation: state.editOptions.rotate, angle: state.editOptions.connectorAngle,
      byAngle: state.editOptions.connectorByAngle)
    let reference = state.editingPointReference(isKey: true, index: i)
    func custom(_ key: WritableKeyPath<ConnectorSettings, Double>) -> Binding<Double> {
      state.connectorBinding(key, reference: reference, defaults: defaults)
    }
    func customBool(_ key: WritableKeyPath<ConnectorSettings, Bool>) -> Binding<Bool> {
      state.connectorBinding(key, reference: reference, defaults: defaults)
    }
    return VStack(alignment: .leading, spacing: 10) {
      Text("Selected key overrides").font(.system(size: 10))
      NumberEntry(label: "Height", value: custom(\.height), unit: "mm")
      NumberEntry(label: "Base width", value: custom(\.width), unit: "mm")
      let kind = ConnectorKind.resolve((state.editOptions.keyOverrides[i] ?? defaults).shape)
      if kind.tapered { NumberEntry(label: "Top width", value: custom(\.top), unit: "mm") }
      NumberEntry(label: "Tolerance", value: custom(\.tolerance), unit: "mm")
      NumberEntry(label: "Roll", value: custom(\.rotation), unit: "°")
      if kind.usesAngle {
        Toggle("Define selected top by angle", isOn: customBool(\.byAngle)).font(.system(size: 11))
        NumberEntry(label: "Side angle", value: custom(\.angle), unit: "°")
      }
      Toggle("Flip selected key", isOn: customBool(\.flip)).font(.system(size: 11))
      Picker(
        "Selected shape",
        selection: state.connectorBinding(\.shape, reference: reference, defaults: defaults)
      ) {
        ForEach(ConnectorKind.allCases.map(\.rawValue), id: \.self)
        { Text($0).tag($0) }
      }
      Button("Reset selected key") {
        if state.editingPoint(reference) != nil { state.editOptions.keyOverrides.removeValue(forKey: i) }
      }
        .buttonStyle(QuietButton())
    }
  }
  func vector(_ title: String, _ key: WritableKeyPath<EditOptions, V3>, unit: String = "mm")
    -> some View
  {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.system(size: 10)).foregroundStyle(Palette.muted)
      HStack {
        ForEach(0..<3) { axis in
          VStack(spacing: 3) {
            Text(["X", "Y", "Z"][axis]).font(.system(size: 10,weight: .semibold)).foregroundStyle(EditingVisuals.axis[axis])
            TextField(
              "",
              value: Binding(
                get: { state.editOptions[keyPath: key][axis] },
                set: { state.editOptions[keyPath: key][axis] = $0 }), format: .number
            ).textFieldStyle(.roundedBorder).font(.system(size: 11))
            Text(unit).font(.system(size: 8)).foregroundStyle(Palette.muted)
          }
        }
      }
    }
  }
  func anchorPosition(isKey: Bool) -> some View {
    let index = state.editOptions.selectedAnchor
    return VStack(alignment: .leading, spacing: 5) {
      Text(isKey ? "Selected key position" : "Selected anchor position").font(.system(size: 10))
      HStack {
        ForEach(0..<3) { axis in
          TextField(
            ["X", "Y", "Z"][axis],
            value: state.editingCoordinateBinding(isKey: isKey, index: index, axis: axis), format: .number
          ).textFieldStyle(.roundedBorder)
        }
      }
    }
  }
  var label: some View {
    VStack(alignment: .leading, spacing: 12) {
      choice("Source", \.labelType, ["Text", "Image"])
      if state.editOptions.labelType == "Text" {
        TextField("Label text", text: value(\.text)).textFieldStyle(.roundedBorder)
        choice("Typeface", \.font, ["Sans", "Serif", "Mono"])
      } else {
        Button("Choose image…", action: state.editingImage).buttonStyle(QuietButton())
        Text(URL(fileURLWithPath: state.editOptions.imagePath).lastPathComponent).font(
          .system(size: 10)
        ).lineLimit(1)
        number("Black level", \.black, unit: "")
        number("White level", \.white, unit: "")
        number("Gamma", \.gamma, unit: "")
      }
      choice("Mode", \.labelMode, ["Emboss", "Engrave"])
      number("Width", \.labelWidth)
      number("Relief depth", \.labelDepth)
      Toggle("Flip label for a stamp", isOn: value(\.flip)).font(.system(size: 11))
      placement
    }
  }
  var combine: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(
        "Combine the selected models into one editable model. Separate closed shells are preserved; use Boolean Union to fuse intersecting surfaces."
      ).font(.system(size: 11)).foregroundStyle(Palette.muted)
      protectiveFrame
    }
  }
  var align: some View {
    VStack(alignment: .leading, spacing: 12) {
      choice("X alignment", \.alignX, ["None", "Min", "Center", "Max"])
      choice("Y alignment", \.alignY, ["None", "Min", "Center", "Max"])
      choice("Z alignment", \.alignZ, ["None", "Min", "Center", "Max"])
      Text(
        "Other selected models align to the primary model."
      ).font(.system(size: 11)).foregroundStyle(Palette.muted)
    }
  }
  var fill: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let model = state.model {
        let cavities = ModelEditing.cavityMeshes(model.world)
        Text("\(cavities.count) enclosed cavity shell(s)").font(.system(size: 11))
        ForEach(Array(cavities.indices), id: \.self) { i in
          Toggle(
            "Cavity \(i+1) · \(String(format:"%.2f",cavities[i].0.volume/1000)) mL",
            isOn: Binding(
              get: { state.editOptions.cavities.contains(i) },
              set: {
                if $0 {
                  state.editOptions.cavities.insert(i)
                } else {
                  state.editOptions.cavities.remove(i)
                }
              })
          ).font(.system(size: 11))
        }
      }
      Text(
        "No selected cavities means fill all. Enclosed voids can be filled; open drainage channels remain open."
      ).font(.system(size: 10)).foregroundStyle(Palette.muted)
    }
  }
  var part: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker("Seams",selection:value(\.colorBoundaryMode)) {
        Text("Flat seams").tag("Flat"); Text("Follow paint").tag("Follow paint")
      }.pickerStyle(.segmented).labelsHidden().help("Flat fits exact planar seams to painted-region centers. Follow paint reconstructs curved boundaries.")
      Picker("Joint",selection:value(\.partConnectors)) {
        Text("Plain cut").tag(false); Text("Key pins").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      Button("Auto-create regions",action: state.segmentModel).buttonStyle(QuietButton())
      Text("Paint region").font(.system(size: 11,weight: .medium))
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 5),count: 5),spacing: 6) {
        ForEach(0..<10) { i in
          Button { state.editOptions.brushColor = i; state.setEditingInteraction(.editPaint) } label: {
            Text(i == 0 ? "Erase" : "\(i)").font(.system(size: 10,weight: .bold)).frame(maxWidth: .infinity).frame(height: 30)
              .foregroundStyle([0,3,4,8].contains(i) ? Color.white : Color.black)
              .background(Color(nsColor: EditingVisuals.part(i)))
              .clipShape(RoundedRectangle(cornerRadius: 6))
              .overlay(RoundedRectangle(cornerRadius: 6).stroke(state.editOptions.brushColor == i ? Color.white : .clear,lineWidth: 2))
          }.buttonStyle(.plain).help(i == 0 ? "Erase painted region" : "Paint region \(i)")
        }
      }
      number("Brush radius", \.brushRadius)
      Toggle("Paint connected shell", isOn: value(\.paintShell)).font(.system(size: 11))
      interactionButton("Paint regions",.editPaint)
      DisclosureGroup("Precision & region detail") {
        VStack(spacing: 12) {
          precision
          choice("Auto-region detail", \.segmentation,["Low","Medium","High"])
          Text("Smaller mesh spacing captures finer boundaries and takes longer to preview.").font(.system(size: 10)).foregroundStyle(Palette.muted)
        }.padding(.top,10)
      }.font(.system(size: 11))
      if state.editOptions.partConnectors {
        choice("Key type", \.connectorType,ConnectorKind.allCases.map(\.rawValue))
        number("Pin diameter / width", \.connectorWidth)
        number("Pin length", \.connectorHeight)
        let kind = ConnectorKind.resolve(state.editOptions.connectorType)
        if kind.tapered { number("Top width", \.connectorTop) }
        if kind != .round && kind != .taperedRound { number("Profile rotation", \.rotate,unit:"°") }
        number("Fit clearance", \.tolerance)
        number("Pin spacing", \.connectorSpacing)
        integer("Keys per boundary", \.connectorCount,range:1...20)
      }
      Button("Clear painted regions") { state.editModel { $0.editColors = nil } }.buttonStyle(
        QuietButton())
    }
  }
}
