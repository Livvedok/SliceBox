// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

@MainActor enum EditingUXTests {
  static func run() throws {
    let state = AppState()
    try EngineTests.check(state.editingReadiness != nil,"Editing gives guidance when selection is empty")
    var model = EditorModel(name:"UX fixture",mesh:.box(size:V3(20,20,20),center:V3(0,0,10)))
    model.transform.position = .zero
    state.project.models = [model]; state.selected = model.id; state.activateEditing()
    state.chooseEditingTool(.freeCut)
    try EngineTests.check(state.tool == .editSketch && state.editingReadiness != nil,"Free cut starts in draw mode with point guidance")
    state.editOptions.path = [V3(-10,0,10),V3(10,0,10)]
    try EngineTests.check(state.editingReadiness == nil,"A valid path enables preview")
    state.chooseEditingTool(.boolean)
    try EngineTests.check(state.editingReadiness != nil,"Boolean explains the multi-selection requirement")
    state.chooseEditingTool(.part)
    try EngineTests.check(state.editingReadiness != nil,"Unpainted model explains region setup")
    state.project.models[0].editColors = [0:1]
    try EngineTests.check(state.editingReadiness == nil,"Paint plus unpainted faces are separate regions")
    state.chooseEditingTool(.cut)
    let view = ModelSceneView(frame:NSRect(x:0,y:0,width:800,height:600))
    view.state = state; view.scene = SCNScene()
    let world = SCNNode(); world.name = "world"; world.eulerAngles.x = -.pi/2
    view.scene!.rootNode.addChildNode(world)
    let camera = SCNNode(); camera.camera = SCNCamera(); view.scene!.rootNode.addChildNode(camera); view.pointOfView = camera
    view.setupCamera(); view.rebuild()
    let node = world.childNode(withName:"model:\(model.id)",recursively:false)!
    let geometry = node.geometry
    let revision = state.sceneRevision
    state.editOptions.point.z += 1
    view.refreshEditingGuides()
    try EngineTests.check(state.sceneRevision == revision && node === world.childNode(withName:"model:\(model.id)",recursively:false) && node.geometry === geometry,
      "Dragging an editing guide reuses model geometry instead of rebuilding the scene")
    var translated = model.transform; translated.position = V3(8,4,7)
    _ = state.applyGizmoTransform(translated,model:model.id,context:state.editingContextID,start:true)
    view.rebuild()
    let moved = world.childNode(withName:"model:\(model.id)",recursively:false)!
    try EngineTests.check(moved.geometry === geometry,"Moving a model reuses cached local vertex buffers")
    let vertex = model.mesh.triangles[0].a
    let actual = moved.convertPosition(SCNVector3(vertex.x,vertex.y,vertex.z),to:nil)
    let expected = view.worldPoint(translated.apply(vertex))
    try EngineTests.check(length(V3(Double(actual.x-expected.x),Double(actual.y-expected.y),Double(actual.z-expected.z))) < 0.0001,
      "GPU placement matches exported model coordinates")
    state.undo()
    // Use an interior plane for two visible pieces.
    var options = EditOptions(); options.point.z = 10
    let split = try ModelEditing.run(tool:.cut,models:[model],options:options,flag:CancellationFlag())
    state.editingPreview = split; view.rebuild()
    try EngineTests.check(node.parent == nil,"Full scene refresh releases old model nodes")
    let original = world.childNode(withName:"model:\(model.id)",recursively:false)!
    try EngineTests.check(original.isHidden,"Result preview hides only consumed originals")
    state.editingPreviewMode = .compare; view.refreshEditingGuides()
    try EngineTests.check(!original.isHidden && original.opacity < 0.2,"Compare mode shows original as a faint reference")
    state.editingPreviewMode = .separated; state.previewSeparation = 20
    let before = state.project.models[0].transform
    let a = split.meshes[0].bounds,b = split.meshes[1].bounds
    let gap = abs(a.center.z+state.previewOffset(0).z-b.center.z-state.previewOffset(1).z)-(a.size.z+b.size.z)/2
    try EngineTests.check(gap>19.9,"Separate mode provides the requested gap between parts")
    view.refreshEditingGuides(); view.focusSelection()
    try EngineTests.check(state.project.models[0].transform == before && state.editingPreview?.meshes[0].bounds.min == split.meshes[0].bounds.min,
      "Preview separation and camera focus do not change exported geometry")
    state.selectedPreviewPart = 0; view.refreshEditingGuides()
    let unselected = world.childNode(withName:"editing-preview:1",recursively:true)!
    let multiply = (unselected.geometry?.firstMaterial?.multiply.contents as? NSColor)?.usingColorSpace(.deviceRGB)
    try EngineTests.check(unselected.opacity == 1 && (multiply?.redComponent ?? 1)<0.5,
      "Inspecting a preview part dims other parts without making solids transparent")

    state.discardEditingPreview(); view.rebuild()
    try EngineTests.check(!world.childNode(withName:"model:\(model.id)",recursively:false)!.isHidden,"Discard restores the original view")
    state.setEditingInteraction(.select,gizmo:.rotate)
    try EngineTests.check(state.showTransformGizmo && state.gizmoMode == .rotate,"Rotate mode explicitly shows rotation handles")
    state.setEditingInteraction(.editSketch)
    try EngineTests.check(!state.showTransformGizmo,"Drawing hides model transform handles")
    print("PASS: editing readiness, mode switching, cached guide updates, preview comparison, visual separation, part inspection and original restoration")
  }
}
