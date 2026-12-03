// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import simd
import SwiftUI

extension AppState {
  func selectModel(_ id: UUID, extend: Bool = false) {
    guard !busy else { return }
    if extend {
      if id == selected { return }
      if extraSelection.contains(id) {
        extraSelection.remove(id)
      } else {
        extraSelection.insert(id)
      }
    } else {
      selected = id
      extraSelection = []
    }
    editingPreview = nil
    if workflow == .edit { activateEditing();showTransformGizmo=true;modelResizeMode=false }
    sceneRevision += 1
  }
  func activateEditing() {
    workflow = .edit
    guard let model else { return }
    if editingSource != model.id {
      editingSource = model.id
      chooseEditingTool(editingTool)
      focusSelectionRevision += 1
    }
  }
  func chooseEditingTool(_ value: ModelEditTool) {
    cutPlanCleared=false;cutPlanes=[];activeCutPlane=0;singleCutPlaneID=UUID();cutterResizeMode=false;modelResizeMode=false
    editingContextID = UUID()
    editingTool = value
    editingPreview = nil
    tool = .select
    showTransformGizmo = false
    guard let model else { return }
    var options = editOptions
    options.coordinateSystem = "World"
    options.point = model.world.bounds.center
    options.planeSize = max(20,length(model.world.bounds.size)*1.25)
    options.normal = V3(0, 0, 1)
    options.keys = []
    options.keyOverrides = [:]
    options.planeRotation = .zero
    options.path = [];options.surfaceAreas=nil
    options.cavities = []
    options.cutRegionSeedLocal=nil;options.cutRegionModel=nil
    options.cutRegionAreaLocal=0;options.cutRegionRadiusLocal=0;options.cutRegionContourCount=0;options.cutRegionHoleCount=0
    options.selectedAnchor = -1
    if value == .repair {options.repairResolution=max(0.3,min(3,simd_reduce_max(model.world.bounds.size)/80))}
    if value == .drill || value == .label {
      options.point.z = model.world.bounds.max.z
      tool = .editPick
    }
    if value == .freeCut { options.normal = V3(0, 1, 0); tool = .editSketch }
    if value == .part { tool = .editPaint }
    if value == .assembly || value == .shapeCut {assemblySelectedPart=model.assemblyPlan?.parts.first?.id;if let settings=model.assemblyPlan?.detectionOptions{assemblyDetectionOptions=settings};updateAssemblySection()}
    editOptions = options
    status = "\(value.rawValue) · Set up the tool, then preview your changes."
  }
  func segmentModel() {
    guard let model, !busy else { return }
    let flag = begin("Segmenting model surface")
    let precision = editOptions.segmentation
    Task {
      do {
        let colors = try await Task.detached(priority: .userInitiated) {
          try ModelEditing.segment(
            model.world, count: precision == "Low" ? 3 : precision == "High" ? 8 : 5, flag: flag)
        }.value
        if flag.cancelled { throw CancellationError() }
        checkpoint()
        if let index = project.models.firstIndex(where: { $0.id == model.id }) {
          project.models[index].editColors = colors
        }
        changed()
        status = "Geometric regions ready. Refine them with the brush, then preview solid parts."
        end()
      } catch { end(error) }
    }
  }
  func editingImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.png, .jpeg, .tiff]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { editOptions.imagePath = url.path }
  }
  func runEditing(apply: Bool) {
    guard !busy, !selectedModels.isEmpty else { return }
    let models = selectedModels
    let options = editOptions
    let operation = editingTool
    let planes=cutPlanSnapshots
    if operation == .cut,planes.isEmpty {status="Add a cutting plane first.";return}
    if apply, let cached = editingPreview {
      commitEditing(cached)
      return
    }
    let revision = sceneRevision
    let optionsRevision = editOptionsRevision
    let context = editingContextID
    let selection = selectedIDs
    let flag = begin(apply ? "Applying \(operation.rawValue)" : "Previewing \(operation.rawValue)")
    Task {
      do {
        let result = try await Task.detached(priority: .userInitiated) {
          if operation == .cut,planes.count>1 { return try ModelEditing.runCutPlan(model:models[0],steps:planes,flag:flag) }
          return try ModelEditing.run(tool: operation, models: models, options: options, flag: flag)
        }.value
        if flag.cancelled { throw CancellationError() }
        guard editingRequestIsCurrent(scene:revision,options:optionsRevision,context:context,selection:selection) else {
          throw SliceBoxError.message("The selection or editing settings changed. Preview again.")
        }
        if apply {
          commitEditing(result)
        } else {
          editingPreview = result
          sceneRevision += 1
          status = result.repairReport == nil && result.assemblyReport == nil ? "Preview ready. Apply to commit; your originals are still intact.":result.note+". Preview ready; Apply to commit."
        }
        end()
      } catch { end(error) }
    }
  }
  func commitEditing(_ result: EditingResult) {
    cutPlanes=[];activeCutPlane=0
    editingContextID = UUID()
    checkpoint()
    project.models.removeAll { result.consumed.contains($0.id) }
    var ids = [UUID]()
    for (mesh, name) in zip(result.meshes, result.names) {
      var m = EditorModel(name: name, mesh: mesh.preparedSolids())
      m.transform.position = .zero
      project.models.append(m)
      ids.append(m.id)
    }
    selected = ids.first
    extraSelection = Set(ids.dropFirst())
    editingSource = selected
    editingPreview = nil
    changed()
    status =
      "Applied \(editingTool.rawValue): \(ids.count) result(s). Undo restores the original geometry."
    focusSelectionRevision += 1
  }
  func convertCutCoordinates(to system: String) {
    guard let model, system != editOptions.coordinateSystem else { return }
    let (p, n) = ModelEditing.plane(for: model, options: editOptions)
    var options = editOptions
    if system == "Local" {
      let inverse = simd_inverse(model.transform.matrix)
      options.point = inverse * (p - model.transform.position)
      options.normal = unit(inverse * n)
    } else {
      options.point = p
      options.normal = n
    }
    options.coordinateSystem = system
    options.planeRotation = .zero
    editOptions = options
  }
  func refreshConnectors() {
    guard let model,!busy else { return }
    var options = editOptions
    if editingTool == .cut {
      let (p, n) = ModelEditing.plane(for: model, options: options)
      options.point = p
      options.normal = n
      options.planeRotation = .zero
      options.coordinateSystem = "World"
    }
    options.keyOverrides = [:]
    options.keyGeneration = UUID()
    let initial=options,operation=editingTool
    let isCutPlan=operation == .cut && cutPlanes.count>1,planeIndex=activeCutPlane
    var snapshots=cutPlanSnapshots
    if isCutPlan,snapshots.indices.contains(planeIndex){snapshots[planeIndex].options=initial}
    let plan=snapshots
    let flag=CancellationFlag()
    let calculate: @Sendable () throws -> EditOptions = {
      var options=initial
      if isCutPlan {
        options.keys=try ModelEditing.cutPlanKeys(model:model,steps:plan,plane:planeIndex,flag:flag)
      } else if operation == .cut,options.cutScope == "One area" {
        let source=try NativeSolid(model.world)
        let (p,n)=ModelEditing.plane(for:model,options:options)
        let local=try ModelEditing.localPlaneCut(source:source,model:model,point:p,normal:n,options:options,flag:flag)
        options.keys=try local.generatedPins(options:options)
      } else if operation == .freeCut,options.surfaceAreas != nil {
        options.keys=try ModelEditing.scopedFreeCutKeys(model:model,options:options,flag:flag)
      } else { options.keys = ModelEditing.generatedKeys(mesh: model.world, options: options) }
      if flag.cancelled { throw CancellationError() }
      return options
    }
    if isCutPlan || model.mesh.triangles.count>=20_000 {
      let revision=sceneRevision,optionRevision=editOptionsRevision,context=editingContextID,selection=selectedIDs
      let cancellation=begin("Finding pins on the model")
      cancellation.onCancel { flag.cancel() }
      Task {
        do {
          let result=try await Task.detached(priority:.userInitiated,operation:calculate).value
          guard editingRequestIsCurrent(scene:revision,options:optionRevision,context:context,selection:selection) else { throw CancellationError() }
          installConnectors(result);end()
        } catch { end(error) }
      }
    } else {
      do { installConnectors(try calculate()) }
      catch { status="Could not place pins. \(error.localizedDescription)" }
    }
  }
  private func installConnectors(_ options: EditOptions) {
    editOptions = options
    status = options.keys.isEmpty
      ? "No pins fit at \(options.connectorWidth) mm width and \(options.connectorHeight) mm length. Reduce the width or length, or move the cut."
      : "Placed \(options.keys.count) of up to \(options.connectorCount) pins. Drag a key to refine its position."
  }
  func editingPick(id: UUID, face: Int, point: V3, viewDirection: V3) {
    if editingTool == .assembly || editingTool == .shapeCut {assemblySurfacePick(id:id,face:face,point:point);return}
    guard let index = project.models.firstIndex(where: { $0.id == id }), face >= 0,
      face < project.models[index].mesh.triangles.count
    else { return }
    if tool == .editPaint {
      if !paintStrokeActive {
        checkpoint()
        paintStrokeActive = true
      }
      var colors = project.models[index].editColors ?? [:]
      let mesh = project.models[index].world
      let normal = mesh.triangles[face].normal
      let ids: [Int]
      if editOptions.paintShell {
        ids = ModelEditing.shells(mesh).first { $0.1.contains(face) }?.1 ?? [face]
      } else {
        ids =
          mesh.triangles.indices.filter {
            length(mesh.triangles[$0].center - point) <= editOptions.brushRadius
              && simd_dot(mesh.triangles[$0].normal, normal) > 0.3
          } + [face]
      }
      for i in ids { colors[i] = editOptions.brushColor }
      project.models[index].editColors = colors
      editingPreview = nil
      changed()
      status =
        "Painted part color \(editOptions.brushColor). Preview to split it into closed pieces."
      return
    }
    if editingTool == .fill {
      let cavities = ModelEditing.cavityMeshes(project.models[index].world)
      if let i = cavities.firstIndex(where: { $0.1.contains(face) }) {
        if editOptions.cavities.contains(i) {
          editOptions.cavities.remove(i)
        } else {
          editOptions.cavities.insert(i)
        }
      }
      return
    }
    if editingTool == .cut,tool == .editAlign,let target = selected {
      setCutPlane(point:point,normal:project.models[index].world.triangles[face].normal,context:editingContextID,modelID:target)
      tool = .select
      status = "Aligned the cut plane to the picked face."
      return
    }
    editOptions.point = point
    editOptions.coordinateSystem = "World"
    editOptions.planeRotation = .zero
    editOptions.normal =
      tool == .editAlign
      ? project.models[index].world.triangles[face].normal
      : (editOptions.screenDirection
        ? -viewDirection : project.models[index].world.triangles[face].normal)
    if tool == .editAlign { tool = .select }
    status = "Placed \(editingTool.rawValue) on the selected surface. Preview before applying."
  }
  func addCutPoint(_ point: V3, viewDirection: V3) {
    if editingTool == .freeCut {
      if editOptions.path.isEmpty {
        editOptions.point = point
        editOptions.normal = viewDirection
      }
      editOptions.path.append(point)
      editOptions.selectedAnchor = editOptions.path.count - 1
    }
  }
  func sketchCut(from a: V3, to b: V3, viewDirection: V3) {
    guard length(b - a) > 0.1 else { return }
    if editingTool == .cut,let target=selected {
      setCutPlane(point:(a+b)/2,normal:unit(simd_cross(b-a,viewDirection)),context:editingContextID,modelID:target)
    } else {
      editOptions.coordinateSystem = "World"
      editOptions.point = (a+b)/2
      editOptions.normal = unit(simd_cross(b-a,viewDirection))
    }
    tool = .select
  }
}

// SwiftUI can retain a field binding after its row has disappeared. Capture its
// edit session and collection generation, never look up the current selection.
struct EditingPointReference {
  let context: UUID
  let generation: UUID
  let index: Int
  let isKey: Bool
}
extension AppState {
  func editingPointReference(isKey: Bool, index: Int) -> EditingPointReference? {
    let points = isKey ? editOptions.keys : editOptions.path
    guard points.indices.contains(index) else { return nil }
    return EditingPointReference(context: editingContextID,
      generation: isKey ? editOptions.keyGeneration : editOptions.pathGeneration,
      index: index, isKey: isKey)
  }
  func editingPoint(_ reference: EditingPointReference?, selectedOnly: Bool = true) -> V3? {
    guard let r = reference, r.context == editingContextID,
      r.generation == (r.isKey ? editOptions.keyGeneration : editOptions.pathGeneration),
      !selectedOnly || editOptions.selectedAnchor == r.index else { return nil }
    let points = r.isKey ? editOptions.keys : editOptions.path
    guard points.indices.contains(r.index) else { return nil }
    return points[r.index]
  }
  func setEditingPoint(_ point: V3, reference: EditingPointReference?) {
    guard let r = reference, editingPoint(r) != nil,
      point.x.isFinite, point.y.isFinite, point.z.isFinite else { return }
    if r.isKey { editOptions.keys[r.index] = point }
    else { editOptions.path[r.index] = point }
  }
  func editingCoordinateBinding(isKey: Bool, index: Int, axis: Int) -> Binding<Double> {
    let reference = editingPointReference(isKey: isKey, index: index)
    let validAxis = (0..<3).contains(axis)
    let fallback = validAxis ? (editingPoint(reference)?[axis] ?? 0) : 0
    return Binding(get: {
      validAxis ? (self.editingPoint(reference)?[axis] ?? fallback) : fallback
    }, set: { value in
      guard validAxis, value.isFinite, var point = self.editingPoint(reference) else { return }
      point[axis] = value
      self.setEditingPoint(point, reference: reference)
    })
  }
  func connectorBinding<T>(_ key: WritableKeyPath<ConnectorSettings, T>,
    reference: EditingPointReference?, defaults: ConnectorSettings) -> Binding<T> {
    Binding(get: {
      guard let r = reference, self.editingPoint(r) != nil else { return defaults[keyPath: key] }
      return (self.editOptions.keyOverrides[r.index] ?? defaults)[keyPath: key]
    }, set: { value in
      guard let r = reference, r.isKey, self.editingPoint(r) != nil else { return }
      var settings = self.editOptions.keyOverrides[r.index] ?? defaults
      settings[keyPath: key] = value
      self.editOptions.keyOverrides[r.index] = settings
    })
  }
}
