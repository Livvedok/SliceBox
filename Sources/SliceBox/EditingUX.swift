// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SwiftUI
import simd

enum EditingToolGroup: String, CaseIterable { case cut = "Separate", shape = "Shape", arrange = "Arrange" }
enum EditingPreviewMode: String, CaseIterable { case result = "Result", compare = "Compare", separated = "Separate" }
enum EditingVisuals {
  static let colors: [NSColor] = [.systemGray,.systemTeal,.systemOrange,.systemPurple,.systemBlue,.systemPink,.systemYellow,.systemGreen,.systemIndigo,.systemRed]
  static func part(_ index: Int) -> NSColor { colors[((index % colors.count)+colors.count)%colors.count] }
  static func result(_ index: Int) -> NSColor { part(index % 9 + 1) }
  static let axis: [Color] = [.red,.green,.blue]
}
extension ModelEditTool {
  var group: EditingToolGroup {
    switch self {
    case .cut,.freeCut,.split,.part,.assembly,.shapeCut: return .cut
    case .hollow,.drill,.label,.fill,.repair: return .shape
    default: return .arrange
    }
  }
  var icon: String {
    switch self {
    case .shapeCut:return "cube.transparent"
    case .assembly:return "puzzlepiece.extension"
    case .repair: return "bandage"
    case .cut: return "square.split.2x1"
    case .freeCut: return "scissors"
    case .part: return "paintpalette"
    case .split: return "square.stack.3d.up"
    case .hollow: return "cube.transparent"
    case .drill: return "circle.dashed.inset.filled"
    case .label: return "textformat"
    case .fill: return "cube.fill"
    case .copy: return "square.on.square"
    case .mirror: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
    case .boolean: return "circle.lefthalf.filled"
    case .combine: return "square.stack.3d.down.right"
    case .align: return "align.horizontal.center"
    }
  }
  var hint: String {
    switch self {
    case .shapeCut:return "Add spheres, boxes or cylinders. Resize the handles, combine cutters, then preview all parts and fitted keys together."
    case .assembly:return "Detect assembly parts, refine colored boundaries or shaped cutters, then preview all cuts and fitted pins together."
    case .repair: return "Clean damaged geometry, stitch seams and close holes. Preview the validated repair before applying."
    case .cut: return "Position the plane or draw a line across the model. Preview both sides before applying."
    case .freeCut: return "Click to draw a cutting path. Drag its numbered points to refine the shape."
    case .part: return "Create regions automatically or paint them by hand. Each color becomes a solid part."
    case .split: return "Turn disconnected shells into individual parts."
    case .hollow: return "Set the wall thickness, then preview the shell. Add drainage holes with Drill."
    case .drill: return "Click the model to place a hole. The orange guide shows its size and direction."
    case .label: return "Enter your label, then click the model to place it."
    case .copy: return "Create evenly spaced copies in the workspace."
    case .mirror: return "Choose the axis to reflect the selected model."
    case .boolean: return "Select two or more models. The primary model is the starting shape."
    case .combine: return "Select the models to combine into one object."
    case .align: return "Select several models. Others align to the primary model."
    case .fill: return "Choose enclosed cavities to fill, or leave all unchecked to fill every cavity."
    }
  }
  var interaction: EditorTool? {
    switch self { case .cut,.freeCut: return .editSketch; case .drill,.label: return .editPick; case .part: return .editPaint; default: return nil }
  }
  var interactionTitle: String {
    switch self { case .cut: return "Draw cut"; case .freeCut: return "Draw path"; case .part: return "Paint regions"; default: return "Place on surface" }
  }
}
extension AppState {
  var editingSelectionBounds: Bounds? {
    guard let model else { return nil }
    if let cached = editingBoundsMemo, cached.id == model.id, cached.transform == model.transform {
      let same = cached.mesh.triangles.withUnsafeBufferPointer { old in
        model.mesh.triangles.withUnsafeBufferPointer { new in old.baseAddress == new.baseAddress && old.count == new.count }
      }
      if same { return cached.bounds }
    }
    let bounds = model.world.bounds
    editingBoundsMemo = (model.id,model.transform,model.mesh,bounds)
    return bounds
  }
  var editingReadiness: String? {
    guard !selectedModels.isEmpty else { return "Select a model in the viewport or model list." }
    if editingTool == .assembly || editingTool == .shapeCut {
      guard let plan=model?.assemblyPlan,plan.parts.contains(where:{$0.enabled}) else{return editingTool == .shapeCut ? "Add a sphere, box or cylinder to start a cut plan.":"Detect parts or add an assembly region first."}
      if editingTool == .shapeCut,plan.parts.contains(where:{$0.enabled && [.paint,.shell].contains($0.kind)}) {return "Painted regions and existing shells use Assembly builder. Disable them to use Shape cut."}
      if plan.parts.filter(\.enabled).count>12 {return "Enable up to 12 assembly cuts."}
    }
    if let readiness=cutPlanReadiness { return readiness }
    if editingTool == .repair {
      if !(0...2).contains(editOptions.repairWeld) {return "Seam tolerance must be 0–2 mm."}
      if editOptions.repairMode == "Preserve detail",editOptions.repairCloseHoles,!(0.01...10000).contains(editOptions.repairMaxHole) {return "Maximum hole size must be 0.01–10,000 mm."}
      if editOptions.repairMode == "Rebuild solid" {
        if !(0.1...3).contains(editOptions.repairResolution) {return "Rebuild resolution must be 0.1–3 mm."}
        if !(0...6).contains(editOptions.repairGapWidth) {return "Bridge gap width must be 0–6 mm."}
      }
    }
    if [.boolean,.combine,.align].contains(editingTool), selectedModels.count < 2 {
      return "Select at least two models. Hold ⌘ to add another model to the selection."
    }
    if editingTool == .cut,editOptions.cutScope == "One area" {
      if cutContourPreparing { return "Preparing the model's cut contours…" }
      if let error=cutContourError { return error }
      if cutSection?.ambiguous == true { return "This plane passes through a contour junction. Move it slightly before picking an area." }
      if selectedCutRegion == nil { return "Pick one closed cut contour on the figure. Move the plane if the target shares an outline with another part." }
    }
    if editingTool == .freeCut, editOptions.path.count < 2 { return "Add at least two path points on the model." }
    if editingTool == .label, editOptions.labelType == "Text", editOptions.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter the text for your label." }
    if editingTool == .part, let model {
      let paint = model.editColors ?? [:]
      var groups = Set(paint.values)
      if paint.count < model.mesh.triangles.count { groups.insert(0) }
      if groups.count < 2 { return "Auto-create regions or paint two colors before previewing." }
    }
    return nil
  }
  func discardEditingPreview() { editingPreview = nil }
  func setEditingInteraction(_ action: EditorTool, gizmo: TransformGizmoMode? = nil) {
    guard !busy, editingPreview == nil else { return }
    tool = action
    showTransformGizmo = gizmo != nil
    if let gizmo { gizmoMode = gizmo }
  }
  func previewOffset(_ index: Int) -> V3 {
    let offsets = previewOffsets()
    return offsets.indices.contains(index) ? offsets[index] : .zero
  }
}

struct EditingSection<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading,spacing: 12) {
      Text(title.uppercased()).font(.system(size: 10,weight: .semibold,design: .monospaced)).foregroundStyle(Palette.muted)
      content
    }.padding(14).frame(maxWidth: .infinity,alignment: .leading)
      .background(Palette.field.opacity(0.38)).clipShape(RoundedRectangle(cornerRadius: 10))
  }
}

struct EditingViewportToolbar: View {
  @EnvironmentObject var state: AppState
  var body: some View {
    HStack(spacing: 5) {
      mode("Select", "cursorarrow", active: state.tool == .select && !state.showTransformGizmo) { state.setEditingInteraction(.select) }
      mode("Move", "move.3d", active: state.showTransformGizmo && state.gizmoMode == .move) { state.setEditingInteraction(.select,gizmo: .move) }
      mode("Rotate", "rotate.3d", active: state.showTransformGizmo && state.gizmoMode == .rotate) { state.setEditingInteraction(.select,gizmo: .rotate) }
      if state.editingTool == .cut,state.editOptions.cutScope == "One area" {
        Divider().frame(height:22)
        mode("Pick area","cursorarrow.click",active:state.tool == .editCutRegion) { state.setEditingInteraction(.editCutRegion) }
      } else if let action = state.editingTool.interaction {
        Divider().frame(height: 22)
        mode(state.editingTool.interactionTitle, state.editingTool.icon, active: state.tool == action) { state.setEditingInteraction(action) }
      }
      Spacer(minLength: 4)
      Button { state.focusSelectionRevision += 1 } label: { Image(systemName: "viewfinder").frame(width: 28,height: 30) }
        .buttonStyle(.plain).help("Focus selection (F)").accessibilityLabel("Focus selection")
      Menu {
        ForEach(CameraPreset.allCases,id: \.self) { preset in
          Button(preset.rawValue) { state.camera = preset; state.cameraRevision += 1 }
        }
        Button("Reset view") { state.cameraRevision += 1 }
      } label: { Image(systemName: "cube").frame(width: 24,height: 30) }.menuStyle(.borderlessButton).frame(width: 35).help("View direction")
    }.padding(7).background(Palette.panel.opacity(0.97)).clipShape(RoundedRectangle(cornerRadius: 10))
      .disabled(state.busy).padding(14)
  }
  func mode(_ title: String,_ icon: String,active: Bool,action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title,systemImage: icon).font(.system(size: 11,weight: .medium)).padding(.horizontal,9).frame(height: 30)
        .foregroundStyle(active ? Palette.mint : Palette.muted)
        .background(active ? Palette.mint.opacity(0.13) : .clear).clipShape(RoundedRectangle(cornerRadius: 6))
    }.buttonStyle(.plain).disabled(state.editingPreview != nil).accessibilityLabel(title)
  }
}

struct EditingPreviewControls: View {
  @EnvironmentObject var state: AppState
  var separationValue: Binding<Double> {
    Binding(get: {
      if state.previewSeparationTarget == .selected { return state.selectedPreviewPart.flatMap { state.previewManualGaps[$0] } ?? 0 }
      return state.previewSeparation
    },set: { value in
      if state.previewSeparationTarget == .selected { state.setSelectedPreviewGap(value) }
      else { state.previewSeparation = value }
    })
  }
  var body: some View {
    if let result = state.editingPreview {
      VStack(alignment: .leading,spacing: 10) {
        HStack {
          Label("Preview · \(result.meshes.count) parts",systemImage: "eye").font(.system(size: 12,weight: .semibold))
          Spacer()
          Button("Discard",action: state.discardEditingPreview).buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
        Picker("Preview display",selection: $state.editingPreviewMode) {
          ForEach(EditingPreviewMode.allCases,id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
          .onChange(of: state.editingPreviewMode) { _, mode in if mode == .separated { state.ensureSelectedPreviewSeparation() } }
        if let report=result.assemblyReport {
          Text(report.summary).font(.system(size:10)).foregroundStyle(Palette.mint)
          DisclosureGroup("Joint details") {
            ForEach(Array(report.joints.enumerated()),id:\.offset){_,joint in
              Text(joint.pins==0 ? "\(joint.name) · plain seam":String(format:"%@ · %d pins · %.2f × %.2f mm",joint.name,joint.pins,joint.width,joint.length))
                .font(.system(size:10)).foregroundStyle(Palette.muted).frame(maxWidth:.infinity,alignment:.leading)
            }
          }.font(.system(size:10))
        }
        if state.editingPreviewMode == .separated {
          Picker("Move",selection: $state.previewSeparationTarget) {
            ForEach(PreviewSeparationTarget.allCases,id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented).labelsHidden()
            .onChange(of: state.previewSeparationTarget) { _, target in
              if target == .selected { state.ensureSelectedPreviewSeparation() }
            }
          Picker("Separation axis",selection: $state.previewSeparationAxis) {
            ForEach(PreviewSeparationAxis.allCases,id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented).labelsHidden()
            .onChange(of: state.previewSeparationAxis) { _,_ in state.previewManualOffsets = [:]; state.previewManualGaps = [:]; state.ensureSelectedPreviewSeparation() }
          HStack {
            Text("Gap").font(.system(size: 10)).foregroundStyle(Palette.muted)
            Slider(value: separationValue,in: 0...80).accessibilityLabel("Preview gap")
              .disabled(state.previewSeparationTarget == .selected && state.selectedPreviewPart == nil)
            Text("\(Int(separationValue.wrappedValue)) mm").font(.system(size: 10,design: .monospaced)).frame(width: 40)
          }
          HStack {
            Button("Reassemble",action: state.reassemblePreview).buttonStyle(.plain).font(.system(size: 10))
            Spacer()
            Text(state.previewSeparationTarget == .selected ? "Click a part, then adjust its gap" : "One axis · clear gap between parts").font(.system(size: 9)).foregroundStyle(Palette.muted)
          }
          Text("Visual separation only · applied positions stay unchanged").font(.system(size: 9)).foregroundStyle(Palette.muted)
        }
        ScrollView(.horizontal,showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(result.meshes.indices,id: \.self) { i in
              Button { state.selectedPreviewPart = state.selectedPreviewPart == i ? nil : i } label: {
                HStack(spacing: 5) { Circle().fill(Color(nsColor: EditingVisuals.result(i))).frame(width: 7,height: 7); Text("\(i+1)") }
                  .font(.system(size: 10,weight: .medium)).padding(.horizontal,9).padding(.vertical,6)
                  .background(state.selectedPreviewPart == i ? Palette.mint.opacity(0.2) : Palette.field).clipShape(Capsule())
              }.buttonStyle(.plain).help(result.names.indices.contains(i) ? result.names[i] : "Part \(i+1)")
            }
          }
        }
      }.padding(14).frame(width: 310).background(Palette.panel.opacity(0.98)).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.mint.opacity(0.25)))
    }
  }
}
