// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum ViewportInteractionTests {
  @MainActor static func run() throws {
    let state = AppState()
    var model = EditorModel(name:"Axis fixture",mesh:.box(size:V3(20,10,15),center:V3(12,7,9)))
    model.transform.position = V3(20,30,15)
    model.transform.rotation = V3(17,34,21)
    state.project.models = [model]; state.selected = model.id
    state.workflow = .edit
    let view = ModelSceneView(frame:NSRect(x:0,y:0,width:800,height:600))
    view.state = state; view.scene = SCNScene()
    let camera = SCNNode(); camera.camera = SCNCamera()
    view.scene!.rootNode.addChildNode(camera); view.pointOfView = camera
    view.defaultCameraController.interactionMode = .orbitTurntable
    view.setupCamera()
    try EngineTests.check(view.leftShift(.init(rawValue:0x20002)) && !view.leftShift(.init(rawValue:0x20004)), "Only Left Shift activates the camera override")
    for tool in ModelEditTool.allCases {
      state.chooseEditingTool(tool)
      state.editOptions.path = [V3(1,2,3),V3(4,5,6)]
      state.editOptions.keys = [V3(1,2,3)]
      let options = state.editOptions, transform = state.model!.transform, selection = state.selected
      let initial = camera.simdTransform
      let event = NSEvent.mouseEvent(with:.leftMouseDown,location:NSPoint(x:400,y:300),
        modifierFlags:.init(rawValue:0x20002),timestamp:0,windowNumber:0,context:nil,eventNumber:0,clickCount:1,pressure:1)!
      view.mouseDown(with:event)
      try EngineTests.check(view.cameraPointerGesture && view.editingDrag == nil && view.gizmoDrag == nil,
        "Left Shift pointer input takes priority over the active editing tool")
      view.orbitCamera(dx:32,dy:17)
      try EngineTests.check(camera.simdTransform != initial,"Shift camera orbit works with \(tool.rawValue)")
      let before = camera.simdPosition
      view.cameraScroll(dx:0,dy:1,precise:false)
      try EngineTests.check(camera.simdPosition != before,"Mouse wheel zoom works with \(tool.rawValue)")
      view.cameraScroll(dx:4,dy:3,precise:true)
      view.zoomCamera(0.1)
      let release = NSEvent.mouseEvent(with:.leftMouseUp,location:NSPoint(x:400,y:300),
        modifierFlags:.init(rawValue:0x20002),timestamp:1,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:0)!
      view.mouseUp(with:release)
      try EngineTests.check(state.editOptions == options && state.model?.transform == transform && state.selected == selection,
        "Camera gestures preserve tool settings, model and selection for \(tool.rawValue)")
    }
    state.camera = .top; view.setupCamera()
    let oldScale = camera.camera!.orthographicScale
    view.zoomCamera(0.2)
    try EngineTests.check(camera.camera!.orthographicScale < oldScale,"Orthographic zoom adjusts camera scale")
    for _ in 0..<100 { view.zoomCamera(1) }
    try EngineTests.check(camera.camera!.orthographicScale >= 0.5,"Orthographic zoom is bounded")
    state.camera = .perspective; view.setupCamera()
    for _ in 0..<100 { view.zoomCamera(1) }
    let t = view.defaultCameraController.target
    try EngineTests.check(simd_length(camera.simdPosition - SIMD3<Float>(Float(t.x),Float(t.y),Float(t.z))) >= 1.99,"Perspective zoom cannot cross the orbit target")
    let pivot = model.transform.apply(model.mesh.bounds.center)
    for axis in 0..<3 {
      var direction = V3.zero; direction[axis] = 1
      for angle in [0.3, Double.pi / 2, Double.pi, -Double.pi * 1.5] {
        let rotated = model.transform.rotatedAround(pivot,axis:axis,radians:angle)
        let turn = simd_double3x3(simd_quatd(angle:angle,axis:direction))
        for point in [model.mesh.bounds.center,V3(3,5,8),V3(-4,6,2)] {
          try EngineTests.check(simd_length(rotated.apply(point) - (pivot + turn * (model.transform.apply(point)-pivot))) < 1e-7,
            "World-axis rotation preserves the pivot and composed geometry")
        }
      }
      var moved = model.transform; moved.position[axis] += 12
      try EngineTests.check(state.applyGizmoTransform(moved,model:model.id,context:state.editingContextID,start:true),"Axis move applies")
      try EngineTests.check(state.model?.transform == moved,"Axis move updates only the intended transform")
      state.undo()
      try EngineTests.check(state.model?.transform == model.transform,"One Undo restores the entire axis drag")
      state.redo(); state.undo()
    }
    let staleContext = state.editingContextID
    state.chooseEditingTool(.cut)
    try EngineTests.check(!state.applyGizmoTransform(model.transform,model:model.id,context:staleContext,start:true),"Stale handle callbacks cannot change a new edit session")
    state.busy = true
    let frozen = camera.simdTransform
    view.orbitCamera(dx:30,dy:20); view.zoomCamera(0.2)
    try EngineTests.check(camera.simdTransform == frozen,"Busy operations reject camera input")
    print("PASS: Left Shift camera routing for all \(ModelEditTool.allCases.count) editing tools, mouse/trackpad zoom, camera limits, XYZ transforms, pivot rotation and Undo/Redo")
  }
}
