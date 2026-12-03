import AppKit
// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import simd

final class CancellationFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  private var callbacks = [@Sendable () -> Void]()
  func cancel() {
    lock.lock()
    value = true
    let actions = callbacks
    callbacks = []
    lock.unlock()
    for action in actions { action() }
  }
  func onCancel(_ action: @escaping @Sendable () -> Void) {
    lock.lock()
    if value {
      lock.unlock()
      action()
    } else {
      callbacks.append(action)
      lock.unlock()
    }
  }
  var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return value
  }
}
enum Workflow: String, CaseIterable {
  case edit = "Edit"
}
enum EditorTool: String, CaseIterable {
  case select = "Select"
  case move = "Move"
  case editPick = "Place editing tool"
  case editSketch = "Draw cut"
  case editPaint = "Paint part"
  case editAlign = "Align cut to surface"
  case editCutRegion = "Pick cut area"
}
enum CameraPreset: String, CaseIterable {
  case perspective = "Perspective"
  case top = "Top"
  case front = "Front"
  case right = "Right"
  case bottom = "Bottom"
}

@MainActor final class AppState: ObservableObject {
  @Published var assemblySelectedPart:UUID? {didSet{sceneRevision+=1;updateAssemblySection();updateCutSurface()}}
  @Published var assemblyBrushErase=false
  @Published var assemblyDetectionOptions=AssemblyDetectionOptions()
  @Published var assemblyShowDetectionBoxes=false {didSet{editingGuideRevision+=1}}
  @Published var assemblySection:PlaneSection? {didSet{editingGuideRevision+=1}}
  var assemblySectionTask:Task<Void,Never>?
  var assemblySectionFlag=CancellationFlag()
  var assemblyLastPaintPoint:V3?
  var assemblyPickTarget=false
  var repairAnalysisSignature:CutSourceSignature?,repairAnalysisPending:CutSourceSignature?
  var repairAnalysisTask:Task<Void,Never>?
  var repairAnalysisFlag=CancellationFlag()
  @Published var repairAnalysis:RepairAnalysis? {didSet{editingGuideRevision+=1}}
  @Published var repairAnalysisPreparing=false
  @Published var cutSurfacePreview:CutSurfacePreview? {didSet{editingGuideRevision+=1}}
  @Published var cutSurfacePreparing=false
  @Published var cutSurfaceError:String?
  var cutSurfaceGeometryKey:CutSurfaceGeometryKey?
  var cutSurfaceSourceSignature:CutSourceSignature?
  var cutSurfaceTask:Task<Void,Never>?
  var cutSurfaceFlag=CancellationFlag(),cutSurfaceRequest=UUID()
  let cutContourWorker = CutContourWorker()
  var cutContourSource: CutContourSource?
  var cutContourPending: CutSourceSignature?
  var cutContourTask: Task<Void,Never>?
  var cutContourFlag = CancellationFlag()
  var cutContourRequest = UUID()
  @Published var cutContourPreparing = false
  @Published var cutContourError: String?
  @Published var cutSection: PlaneSection? { didSet { editingGuideRevision += 1 } }
  @Published var project = ProjectFile()
  @Published var selected: UUID? { didSet { if selected != oldValue { editingContextID = UUID(); updateCutContour() } } }
  @Published var workflow = Workflow.edit { didSet { updateCutContour() } }
  var editingBoundsMemo: (id: UUID, transform: Transform, mesh: Mesh, bounds: Bounds)?
  @Published var transformDragLabel: String?
  @Published var editingGuideRevision = 0
  @Published var showTransformGizmo = true { didSet { editingGuideRevision += 1 } }
  @Published var focusSelectionRevision = 0
  @Published var editingPreviewMode = EditingPreviewMode.result { didSet { editingGuideRevision += 1 } }
  var editingPreviewBounds = [Bounds]()
  var previewLayoutMemo: (PreviewLayoutKey,[V3])?
  @Published var previewManualOffsets = [Int:V3]() { didSet { editingGuideRevision += 1 } }
  @Published var previewManualGaps = [Int:Double]() { didSet { editingGuideRevision += 1 } }
  @Published var previewSeparationTarget = PreviewSeparationTarget.all { didSet { editingGuideRevision += 1 } }
  @Published var previewSeparationAxis = PreviewSeparationAxis.automatic { didSet { editingGuideRevision += 1 } }
  @Published var modelResizeMode=false {didSet{editingGuideRevision+=1}}
  @Published var cutterResizeMode=false {didSet{editingGuideRevision+=1}}
  @Published var cutterKeepProportions=true
  @Published var planeGizmoMode = TransformGizmoMode.move { didSet { editingGuideRevision += 1 } }
  @Published var previewSeparation = 15.0 { didSet { editingGuideRevision += 1 } }
  @Published var selectedPreviewPart: Int? { didSet { editingGuideRevision += 1 } }
  @Published var gizmoMode = TransformGizmoMode.move { didSet { editingGuideRevision += 1 } }
  @Published var tool = EditorTool.select { didSet { editingGuideRevision += 1 } }
  @Published var camera = CameraPreset.perspective
  @Published var cameraRevision = 0
  @Published var busy = false
  @Published var progress = 0.0
  @Published var operation = ""
  @Published var status = "Import an STL to edit, cut and export parts. Dimensions are in millimeters."
  @Published var error: String?
  @Published var showAbout = false
  @Published var sceneRevision = 0
  @Published var hasChanges = false
  @Published var extraSelection = Set<UUID>()
  var editingContextID = UUID() {didSet{updateCutSurface()}}
  @Published var editingTool = ModelEditTool.cut { didSet { if editingTool != oldValue { editingContextID = UUID(); updateCutContour() } } }
  var singleCutPlaneID=UUID()
  @Published var cutPlanCleared=false {didSet{editingPreview=nil;editingGuideRevision+=1;editOptionsRevision+=1}}
  @Published var cutPlanes=[CutPlaneStep]() { didSet { editingPreview=nil;editOptionsRevision+=1;editingGuideRevision+=1 } }
  @Published var activeCutPlane=0
  var editOptionsRevision = 0
  @Published var editOptions = EditOptions() { didSet { editingPreview = nil; editOptionsRevision += 1; editingGuideRevision += 1; updateCutContour() } }
  var editingPreviewID = UUID()
  @Published var editingPreview: EditingResult? { didSet {
    if oldValue != nil || editingPreview != nil {
      editingPreviewBounds = editingPreview?.meshes.map(\.bounds) ?? []; previewLayoutMemo = nil
      previewManualOffsets = [:]; previewManualGaps = [:]
      editingPreviewID = UUID(); selectedPreviewPart = nil; editingPreviewMode = .result; sceneRevision += 1
      updateCutSurface()
    }
  } }
  var paintStrokeActive = false
  var editingSource: UUID?
  var selectedModels: [EditorModel] {
    let first = project.models.filter { $0.id == selected }
    return first + project.models.filter { extraSelection.contains($0.id) && $0.id != selected }
  }
  var selectedIDs: Set<UUID> { Set(selectedModels.map(\.id)) }
  var projectURL: URL?
  var cancelFlag = CancellationFlag()
  private var past = [ProjectFile](), future = [ProjectFile]()
  var canUndo: Bool { !past.isEmpty && !busy }
  var canRedo: Bool { !future.isEmpty && !busy }
  var selectedIndex: Int? { project.models.firstIndex { $0.id == selected } }
  var model: EditorModel? { selectedIndex.map { project.models[$0] } }
  var previewSnapshot: () -> NSImage? = { nil }
  func checkpoint() {
    past.append(project)
    if past.count > 25 { past.removeFirst() }
    future = []
  }
  func changed(scene: Bool = true) {
    editingPreview=nil
    hasChanges = true
    if scene { sceneRevision += 1 }
    updateCutContour()
  }
  func undo() {
    guard !busy, let p = past.popLast() else { return }
    editingContextID = UUID()
    future.append(project)
    project = p
    if !project.models.contains(where:{$0.id==selected}) {selected=project.models.first?.id}
    extraSelection=extraSelection.intersection(Set(project.models.map(\.id)))
    editingPreview=nil;editingSource=nil
    changed()
    status = "Undid last edit."
  }
  func redo() {
    guard !busy, let p = future.popLast() else { return }
    editingContextID = UUID()
    past.append(project)
    project = p
    if !project.models.contains(where:{$0.id==selected}) {selected=project.models.first?.id}
    extraSelection=extraSelection.intersection(Set(project.models.map(\.id)))
    editingPreview=nil;editingSource=nil
    changed()
    status = "Redid last edit."
  }
  func editModel(_ body: (inout EditorModel) -> Void, invalidate: Bool = true) {
    guard let i = selectedIndex, !busy else { return }
    checkpoint()
    body(&project.models[i])
    changed()
  }
  func setTransform(_ key: WritableKeyPath<Transform, Double>, _ value: Double) {
    guard value.isFinite, value >= 0.001, value <= 1000 else { return }
    editModel { $0.transform[keyPath: key] = value }
  }
  func setPosition(axis: Int, value: Double) {
    guard value.isFinite, abs(value) <= 100000 else { return }
    editModel { $0.transform.position[axis] = value }
  }
  func setRotation(axis: Int, value: Double) {
    guard value.isFinite, abs(value) <= 36000 else { return }
    editModel { $0.transform.rotation[axis] = value }
  }
  func placeOnGround(clearance: Double = 0) {
    editModel { m in
      let b = m.world.bounds
      m.transform.position.z += clearance - b.min.z
    }
    status =
      clearance == 0 ? "Model placed at Z = 0." : "Model moved to Z = \(Int(clearance)) mm."
  }
  func center() {
    editModel { m in
      let b = m.world.bounds
      m.transform.position.x -= b.center.x
      m.transform.position.y -= b.center.y
    }
  }
  func deleteSelected() {
    let ids=selectedIDs
    guard !busy,!ids.isEmpty else { return }
    checkpoint();project.models.removeAll {ids.contains($0.id)}
    selected=project.models.first?.id;extraSelection=[];cutPlanes=[];activeCutPlane=0;changed()
  }
  func duplicate() {
    guard var m = model, !busy else { return }
    checkpoint()
    m.id = UUID()
    m.name += " copy"
    m.transform.position.x += m.world.bounds.size.x + 5
    project.models.append(m)
    selected = m.id
    activateEditing()
    changed()
  }
  func arrange() {
    guard !busy else { return }
    checkpoint()
    var cursor=0.0
    for i in project.models.indices {
      let b=project.models[i].world.bounds
      project.models[i].transform.position.x += cursor-b.min.x
      project.models[i].transform.position.y -= b.center.y
      cursor += b.size.x+5
    }
    changed();status="Arranged models with 5 mm spacing."
  }
  func begin(_ title: String) -> CancellationFlag {
    busy = true
    progress = 0
    operation = title
    cancelFlag = CancellationFlag()
    return cancelFlag
  }
  func end(_ e: Error? = nil) {
    busy = false
    progress = 0
    if let e {
      if e is CancellationError {
        status = "Cancelled. Your models are unchanged."
      } else {
        error = e.localizedDescription
        status = "Operation stopped."
      }
    }
  }
  func importSTL() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "stl") ?? .data]
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    if panel.runModal() == .OK { importURLs(panel.urls) }
  }
  func importURLs(_ urls: [URL]) {
    guard !busy, !urls.isEmpty else { return }
    let flag = begin("Importing STL")
    Task {
      do {
        let models = try await Task.detached(priority: .userInitiated) {
          try urls.map { url -> EditorModel in
            if flag.cancelled { throw CancellationError() }
            return EditorModel(
              name: url.deletingPathExtension().lastPathComponent, mesh: try STL.read(url))
          }
        }.value
        checkpoint()
            project.models += models
        selected = models.last?.id
        activateEditing()
        changed()
        status = "Imported \(models.count) model(s) as millimeters. Verify dimensions in Transform."
        end()
      } catch { end(error) }
    }
  }
  func loadDemo() {
    guard !busy else { return }
    checkpoint()
    var m = EditorModel(name: "Calibration bridge", mesh: Fixtures.bridge())
    m.transform.position = V3(0, 0, 6)
    project.models.append(m)
    selected = m.id
    activateEditing()
    changed()
    status = "Demo loaded. Choose an editing tool to try the model."
  }
  func dragModel(_ id: UUID, dx: Double, dy: Double, start: Bool) {
    guard !busy, let i = project.models.firstIndex(where: { $0.id == id }) else { return }
    if start {
      checkpoint()
      }
    project.models[i].transform.position.x += dx
    project.models[i].transform.position.y += dy
    changed()
  }
  func exportSTL() { exportManifoldSTL(selectedOnly:false) }
  func exportSelectedSTL() { exportManifoldSTL(selectedOnly:true) }
  private func exportManifoldSTL(selectedOnly:Bool) {
    guard !busy,!project.models.isEmpty else{return}
    let models=selectedOnly ? selectedModels:project.models
    guard !models.isEmpty else{return}
    let panel=NSSavePanel()
    panel.nameFieldStringValue=selectedOnly ? "Selected models.stl":"Models.stl"
    panel.allowedContentTypes=[UTType(filenameExtension:"stl") ?? .data]
    guard panel.runModal() == .OK,let url=panel.url else{return}
    let flag=begin("Validating manifold STL export")
    Task {
      do {
        try await Task.detached(priority:.userInitiated) {
          let mesh=try ModelEditing.fuse(models.flatMap(\.solids))
          try MeshAudit.checked(mesh)
          if flag.cancelled {throw CancellationError()}
          try STL.write(mesh,to:url)
        }.value
        status="Exported a closed manifold STL with consistent winding. Overlapping solids were fused."
        end()
      }catch{end(error)}
    }
  }
  func saveProject(asNew: Bool = false) {
    guard !busy else { return }
    var url = asNew ? nil : projectURL
    if url == nil {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "Untitled.slicebox"
      panel.allowedContentTypes = [UTType(filenameExtension: "slicebox") ?? .json]
      if panel.runModal() == .OK { url = panel.url }
    }
    guard let url else { return }
    do {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      try Self.validate(project)
      let data=try encoder.encode(project)
      guard data.count<300_000_000 else {throw SliceBoxError.message("Project is too large. Export the parts as STLs instead.")}
      try data.write(to:url,options:.atomic)
      projectURL = url
      hasChanges = false
      status = "Saved \(url.lastPathComponent)."
    } catch { self.error = error.localizedDescription }
  }
  func openProject() {
    guard !busy else { return }
    if hasChanges {
      let a = NSAlert()
      a.messageText = "Open another project?"
      a.informativeText = "Save your current model project first if you want to keep its changes."
      a.addButton(withTitle: "Open project")
      a.addButton(withTitle: "Cancel")
      if a.runModal() != .alertFirstButtonReturn { return }
    }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = ["slicebox", "printbox"].compactMap { UTType(filenameExtension: $0) } + [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let d = try Data(contentsOf: url)
      guard d.count < 300_000_000 else { throw SliceBoxError.message("Project file is too large.") }
      let p = try JSONDecoder().decode(ProjectFile.self, from: d)
      try Self.validate(p)
      checkpoint()
      project = p
      project.version=2
      projectURL = url
      selected = p.models.first?.id
      activateEditing()
      changed()
      hasChanges = false
      status = "Opened \(url.lastPathComponent)."
    } catch { self.error = error.localizedDescription }
  }
  static func validate(_ p: ProjectFile) throws {
    guard (1...2).contains(p.version) else { throw SliceBoxError.message("Unsupported project version.") }
    guard p.models.count <= 512, p.models.reduce(0, { $0 + $1.mesh.triangles.count }) <= 2_000_000
    else { throw SliceBoxError.message("Project exceeds mesh limits.") }
    for m in p.models {
      if let plan=m.assemblyPlan {try plan.validate(mesh:m.mesh)}
      let t = m.transform
      let vs=[t.position,t.rotation]+m.mesh.triangles.flatMap(\.vertices)
      guard t.scale.isFinite,t.scale>0,t.scale<=1000,!m.mesh.triangles.isEmpty,
        vs.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_reduce_max(abs($0))<1e7 })
      else { throw SliceBoxError.message("Invalid geometry in project.") }
      if let groups = m.mesh.shellGroups {
        guard groups.count <= m.mesh.triangles.count,
          groups.allSatisfy({
            !$0.isEmpty && $0.allSatisfy { m.mesh.triangles.indices.contains($0) }
          }), Set(groups.flatMap { $0 }).count == m.mesh.triangles.count,
          groups.reduce(0, { $0 + $1.count }) == m.mesh.triangles.count
        else { throw SliceBoxError.message("Invalid shell indices in project.") }
      }
    }
  }
}

enum Fixtures {
  static func bridge() -> Mesh {
    // Three separate closed solids; the cap overlaps posts so union is intentional.
    let solids = [
      Mesh.box(size: V3(6, 12, 18), center: V3(-15, 0, 9)),
      Mesh.box(size: V3(6, 12, 18), center: V3(15, 0, 9)),
      Mesh.box(size: V3(36, 12, 5), center: V3(0, 0, 20)),
    ]
    return Mesh(triangles: solids.flatMap(\.triangles)).preparedSolids()
  }
}
