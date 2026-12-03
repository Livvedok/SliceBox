// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum TransformGizmoMode: String, CaseIterable { case move, rotate }
struct TransformGizmoDrag {
  let model: UUID, context: UUID
  let mode: TransformGizmoMode
  let axis: Int
  let transform: Transform
  let pivot: V3, planeNormal: V3, start: V3
  var previous: V3
  var angle = 0.0
  var checkpointed = false
}

extension Transform {
  func rotatedAround(_ pivot: V3, axis: Int, radians: Double) -> Transform {
    guard (0..<3).contains(axis), radians.isFinite else { return self }
    var direction = V3.zero; direction[axis] = 1
    let turn = simd_double3x3(simd_quatd(angle: radians, axis: direction))
    let rotationMatrix = turn * (matrix * (1 / scale))
    let y = asin(max(-1, min(1, -rotationMatrix.columns.0.z)))
    let x: Double, z: Double
    if abs(cos(y)) > 1e-8 {
      x = atan2(rotationMatrix.columns.1.z, rotationMatrix.columns.2.z)
      z = atan2(rotationMatrix.columns.0.y, rotationMatrix.columns.0.x)
    } else {
      x = 0
      z = atan2(-rotationMatrix.columns.1.x, rotationMatrix.columns.1.y)
    }
    var result = self
    result.rotation = V3(x,y,z) * 180 / .pi
    result.position = pivot + turn * (position - pivot)
    return result
  }
}
extension AppState {
  func applyGizmoTransform(_ transform: Transform, model id: UUID, context: UUID, start: Bool) -> Bool {
    guard !busy, selected == id, editingContextID == context,
      let i = project.models.firstIndex(where: { $0.id == id }),
      transform.scale.isFinite,(0.001...1000).contains(transform.scale),
      [transform.position, transform.rotation].allSatisfy({ p in
        p.x.isFinite && p.y.isFinite && p.z.isFinite && simd_reduce_max(abs(p)) <= 100000
      }) else { return false }
    if start { checkpoint() }
    project.models[i].transform = transform
    changed()
    return true
  }
}

extension ModelSceneView {
  // AppKit preserves the device-specific left/right flags (IOLLEvent.h).
  // The aggregate .shift flag alone would also activate this for Right Shift.
  func leftShift(_ flags: NSEvent.ModifierFlags) -> Bool { flags.rawValue & 0x2 != 0 }
  func refreshCameraControl() {
    allowsCameraControl = false
  }
  func geometryOrbitPivot() -> V3 {
    guard let s=state else { return .zero }
    if s.editingPreview != nil,!s.editingPreviewBounds.isEmpty {
      let indices=s.selectedPreviewPart.map { [$0] } ?? Array(s.editingPreviewBounds.indices)
      let boxes=indices.filter { s.editingPreviewBounds.indices.contains($0) }.map { i -> Bounds in
        let b=s.editingPreviewBounds[i],offset=s.previewOffset(i);return Bounds([b.min+offset,b.max+offset])
      }
      if !boxes.isEmpty { return Bounds(boxes.flatMap { [$0.min,$0.max] }).center }
    }
    if !s.showTransformGizmo,s.editingTool == .cut,s.editOptions.cutScope == "One area",let area=s.selectedCutRegion { return area.interior }
    if !s.showTransformGizmo,[.assembly,.shapeCut].contains(s.editingTool),let part=s.assemblyPart,let model=s.model {return model.transform.apply(part.center)}
    let models=s.selectedModels.isEmpty ? s.project.models:s.selectedModels
    let boxes=models.map { displayedBounds[$0.id] ?? $0.mesh.transformedBounds($0.transform) }
    return boxes.isEmpty ? .zero:Bounds(boxes.flatMap { [$0.min,$0.max] }).center
  }
  func orbitPivot() -> V3 {geometryOrbitPivot()+cameraPanOffset}
  func updateOrbitPivot() {
    let selection=(state?.selectedIDs.map(\.uuidString).sorted().joined(separator:",") ?? "")+"/\(state?.selectedPreviewPart ?? -1)/\(state?.assemblySelectedPart?.uuidString ?? "")/\(state?.showTransformGizmo ?? false)"
    if cameraPivotSelection != selection {cameraPanOffset = .zero;cameraPivotSelection=selection}

    let next=worldPoint(orbitPivot()),old=defaultCameraController.target
    guard next.x != old.x || next.y != old.y || next.z != old.z else {updatePivotGuide();return}
    let transform=pointOfView?.simdTransform
    defaultCameraController.target=next
    if let transform {pointOfView?.simdTransform=transform}
    updatePivotGuide()
  }
  func cancelToolGesture() {
    state?.paintStrokeActive = false
    state?.transformDragLabel = nil
    planeGizmoDrag = nil; cutOriginContext = nil
    modelResizeDrag=nil;cutterResizeDrag=nil;assemblyGizmoDrag=nil;state?.assemblyLastPaintPoint=nil
    editingDrag = nil; cutSketchStart = nil; editDragOrigin = nil; movingCutOrigin = false
    dragID = nil; dragPoint = nil; firstDrag = true; gizmoDrag = nil
    painted = []
  }
  override func flagsChanged(with event: NSEvent) {
    if cutterResizeDrag != nil || modelResizeDrag != nil {super.flagsChanged(with:event);return}
    if leftShift(event.modifierFlags) {
      // Do not resume a half-completed sketch/paint/model drag when Shift is released.
      if modelResizeDrag != nil || cutterResizeDrag != nil || assemblyGizmoDrag != nil || planeGizmoDrag != nil || editingDrag != nil || cutSketchStart != nil || gizmoDrag != nil || dragID != nil || state?.paintStrokeActive == true {
        suppressToolUntilMouseUp = true
      }
      cancelToolGesture()
      defaultCameraController.stopInertia()
    }
    super.flagsChanged(with: event)
  }
  func orbitCamera(dx: Double, dy: Double) {
    guard state?.busy == false, dx.isFinite, dy.isFinite, let camera = pointOfView else { return }
    let controller = defaultCameraController
    controller.pointOfView = camera
    controller.stopInertia()
    updateOrbitPivot()
    let target=controller.target,t=V3(Double(target.x),Double(target.y),Double(target.z))
    let offset=V3(Double(camera.position.x),Double(camera.position.y),Double(camera.position.z))-t
    let distance=max(2,length(offset))
    let yaw=atan2(offset.x,offset.z)-dx*0.008
    let pitch=max(-Double.pi/2+0.015,min(Double.pi/2-0.015,asin(max(-1,min(1,offset.y/distance)))+dy*0.008))
    let p=t+V3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*distance
    camera.position=SCNVector3(p.x,p.y,p.z)
    camera.look(at:target,up:SCNVector3(0,1,0),localFront:SCNVector3(0,0,-1))
    needsDisplay = true
  }
  func zoomCamera(_ amount: Double) {
    guard state?.busy == false, amount.isFinite, let node = pointOfView, let camera = node.camera else { return }
    let factor = exp(max(-1, min(1, -amount)))
    defaultCameraController.stopInertia()
    updateOrbitPivot()
    if camera.usesOrthographicProjection {
      camera.orthographicScale = max(0.5, min(3000, camera.orthographicScale * factor))
    } else {
      let target = defaultCameraController.target
      let t = V3(Double(target.x), Double(target.y), Double(target.z))
      let p = V3(Double(node.position.x), Double(node.position.y), Double(node.position.z))
      let offset = p - t, distance = simd_length(offset)
      guard distance > 1e-8 else { return }
      let next = t + offset / distance * max(2, min(2500, distance * factor))
      node.position = SCNVector3(next.x,next.y,next.z)
    }
    needsDisplay = true
  }
  func panCamera(dx:Double,dy:Double) {
    guard state?.busy == false,dx.isFinite,dy.isFinite,let node=pointOfView,let camera=node.camera else{return}
    defaultCameraController.stopInertia();updateOrbitPivot()
    let target=defaultCameraController.target
    let distance=simd_length(node.simdPosition-SIMD3<Float>(Float(target.x),Float(target.y),Float(target.z)))
    let span=camera.usesOrthographicProjection ? camera.orthographicScale*2:Double(distance)*2*tan(camera.fieldOfView * .pi/360)
    let units=span/max(1,Double(bounds.height))
    let right=simd_act(node.simdOrientation,SIMD3<Float>(1,0,0)),up=simd_act(node.simdOrientation,SIMD3<Float>(0,1,0))
    let delta=right*Float(-dx*units)+up*Float(dy*units)
    let offset=V3(Double(delta.x),-Double(delta.z),Double(delta.y))
    guard length(cameraPanOffset+offset)<100000 else{return}
    cameraPanOffset+=offset;node.simdPosition+=delta
    defaultCameraController.target=SCNVector3(Double(target.x)+Double(delta.x),Double(target.y)+Double(delta.y),Double(target.z)+Double(delta.z))
    updatePivotGuide();needsDisplay=true
  }
  func updatePivotGuide() {
    guard let root=scene?.rootNode else{return}
    let old=root.childNode(withName:"camera-pivot-guide",recursively:false)
    guard length(cameraPanOffset)>0.00001 else{old?.removeFromParentNode();return}
    let guide=old ?? SCNNode(geometry:SCNSphere(radius:0.45))
    if old==nil {
      guide.name="camera-pivot-guide";guide.geometry?.materials=[material(.systemYellow,emission:true)]
      guide.renderingOrder=120;guide.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(guide)
    }
    guide.position=defaultCameraController.target
  }
  override func keyUp(with event:NSEvent) {
    if event.keyCode==49 {spacePressed=false;NSCursor.arrow.set();return}
    super.keyUp(with:event)
  }
  override func resignFirstResponder()->Bool {
    spacePressed=false;cameraPanGesture=false;lastScrollWasPan=false;cancelToolGesture();return super.resignFirstResponder()
  }
  override func otherMouseDown(with event:NSEvent) {
    guard event.buttonNumber==2 else{super.otherMouseDown(with:event);return}
    guard state?.busy == false else{return}
    window?.makeFirstResponder(self);suppressToolUntilMouseUp=true;cancelToolGesture();cameraPanGesture=true;NSCursor.closedHand.set()
  }
  override func otherMouseDragged(with event:NSEvent) {
    if cameraPanGesture {panCamera(dx:event.deltaX,dy:event.deltaY)}else{super.otherMouseDragged(with:event)}
  }
  override func otherMouseUp(with event:NSEvent) {
    if event.buttonNumber==2 {cameraPanGesture=false;NSCursor.arrow.set()}else{super.otherMouseUp(with:event)}
  }
  func cameraScroll(dx: Double, dy: Double, precise: Bool) {
    if precise { orbitCamera(dx: dx, dy: dy) }
    else { zoomCamera((dy != 0 ? dy : dx) * 0.08) }
  }
  override func scrollWheel(with event: NSEvent) {
    guard state?.busy == false else { return }
    if spacePressed {
      suppressToolUntilMouseUp=true;cancelToolGesture();lastScrollWasPan=true
      panCamera(dx:event.scrollingDeltaX,dy:event.scrollingDeltaY);return
    }
    if lastScrollWasPan && !event.momentumPhase.isEmpty {return}
    lastScrollWasPan=false
    if leftShift(event.modifierFlags) && event.hasPreciseScrollingDeltas {
      cameraScroll(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
    } else { zoomCamera(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.02:0.08)) }
  }
  override func magnify(with event: NSEvent) {
    guard state?.busy == false else { return }
    zoomCamera(event.magnification * 2)
  }
  override func rotate(with event: NSEvent) {
    guard state?.busy == false else { return }
    if leftShift(event.modifierFlags) { orbitCamera(dx: Double(event.rotation) * 2, dy: 0) }
    else { super.rotate(with: event) }
  }

  func worldPoint(_ p: V3) -> SCNVector3 { SCNVector3(p.x,p.z,-p.y) }
  override func rightMouseDown(with event: NSEvent) { cancelToolGesture();cameraPointerGesture=true;updateOrbitPivot() }
  override func rightMouseDragged(with event: NSEvent) { orbitCamera(dx:event.deltaX,dy:event.deltaY) }
  override func rightMouseUp(with event: NSEvent) { cameraPointerGesture=false }
  func rebuildTransformGizmo(_ root: SCNNode, _ state: AppState) {
    guard !state.busy, state.showTransformGizmo, [.select,.move].contains(state.tool), state.editingPreview == nil, let model = state.model else { return }
    if state.modelResizeMode {drawModelResize(root,state,model:model);return}
    let pivot = model.transform.apply(modelGeometryCache[model.id]?.bounds.center ?? model.mesh.bounds.center)
    drawAxisGizmo(root,pivot:pivot,mode:state.gizmoMode,prefix:"gizmo",model:model.id,context:state.editingContextID,active:gizmoDrag?.axis)
  }
  func drawAxisGizmo(_ root: SCNNode,pivot: V3,mode: TransformGizmoMode,prefix: String,model: UUID,context: UUID,active: Int?) {
    let projected = projectPoint(worldPoint(pivot))
    let a = unprojectPoint(projected)
    let b = unprojectPoint(SCNVector3(projected.x + 75, projected.y, projected.z))
    let span = max(8, min(150, Double(simd_length(SIMD3<Float>(Float(b.x-a.x),Float(b.y-a.y),Float(b.z-a.z))))))
    let colors: [NSColor] = [.systemRed,.systemGreen,.systemBlue]
    for axis in 0..<3 {
      var direction = V3.zero; direction[axis] = 1
      let name = "\(prefix):\(mode.rawValue):\(axis):\(model):\(context)"
      func add(_ mesh: Mesh) {
        let node = SCNNode(geometry: geometry(mesh,color: colors[axis]))
        node.name = name; node.renderingOrder = 100
        if active == axis { node.geometry?.materials.forEach { $0.emission.contents = NSColor(white: 0.5,alpha: 1) } }
        node.geometry?.materials.forEach { $0.readsFromDepthBuffer = false; $0.writesToDepthBuffer = false; $0.lightingModel = .constant }
        root.addChildNode(node)
      }
      if mode == .move {
        add(.rod(from: pivot + direction * span * 0.16, to: pivot + direction * span, r0: span * 0.035,r1: span * 0.035,sides: 12))
        add(.rod(from: pivot + direction * span * 0.8, to: pivot + direction * span * 1.12,r0: span * 0.085,r1: 0,sides: 16))
      } else {
        var u = V3.zero; u[(axis+1)%3] = 1
        var v = V3.zero; v[(axis+2)%3] = 1
        for step in 0..<72 {
          let t = Double(step) * .pi / 36, next = Double(step+1) * .pi / 36
          add(.rod(from: pivot + (u*cos(t)+v*sin(t))*span*0.8,
            to: pivot + (u*cos(next)+v*sin(next))*span*0.8,r0: span*0.03,r1: span*0.03,sides: 6))
        }
      }
      let label = SCNText(string: ["X","Y","Z"][axis], extrusionDepth: 0)
      label.font = .systemFont(ofSize: span * 0.15, weight: .bold)
      label.materials = [material(colors[axis],emission: true)]
      let node = SCNNode(geometry: label)
      let p = pivot + direction * span * 1.2
      node.position = SCNVector3(p.x,p.y,p.z)
      node.constraints = [SCNBillboardConstraint()]
      node.renderingOrder = 101
      label.materials.forEach { $0.readsFromDepthBuffer = false; $0.writesToDepthBuffer = false }
      root.addChildNode(node)
    }
  }
  func beginGizmoDrag(_ event: NSEvent) -> Bool {
    guard let state, !state.busy,!state.modelResizeMode,state.showTransformGizmo,[.select,.move].contains(state.tool),state.editingPreview == nil, let model = state.model else { return false }
    let hits = hitTest(convert(event.locationInWindow,from:nil), options: [.searchMode:SCNHitTestSearchMode.all.rawValue])
    for hit in hits {
      let fields = (hit.node.name ?? "").split(separator: ":")
      guard fields.count == 5, fields[0] == "gizmo",
        fields[1] == Substring(state.gizmoMode.rawValue), let axis = Int(fields[2]), (0..<3).contains(axis),
        fields[3] == Substring(model.id.uuidString), fields[4] == Substring(state.editingContextID.uuidString) else { continue }
      let pivot = model.transform.apply(modelGeometryCache[model.id]?.bounds.center ?? model.mesh.bounds.center)
      var direction = V3.zero; direction[axis] = 1
      let normal = state.gizmoMode == .rotate ? direction : viewingDirection - direction * simd_dot(viewingDirection,direction)
      guard simd_length(normal) > 1e-5, let p = editingPlanePoint(event,point:pivot,normal:unit(normal)) else { return true }
      let vector = p-pivot
      guard state.gizmoMode != .rotate || simd_length(vector) > 1e-5 else { return true }
      defaultCameraController.stopInertia()
      gizmoDrag = TransformGizmoDrag(model:model.id,context:state.editingContextID,mode:state.gizmoMode,axis:axis,
        transform:model.transform,pivot:pivot,planeNormal:unit(normal),start:p,previous:unit(vector))
      return true
    }
    return false
  }
  func continueGizmoDrag(_ event: NSEvent) {
    guard let state, var drag = gizmoDrag else { return }
    guard state.selected == drag.model, state.editingContextID == drag.context, state.gizmoMode == drag.mode,
      let p = editingPlanePoint(event,point:drag.pivot,normal:drag.planeNormal) else { gizmoDrag = nil; suppressToolUntilMouseUp = true; return }
    var transform = drag.transform
    if drag.mode == .move {
      transform.position[drag.axis] += (p-drag.start)[drag.axis]
    } else {
      let offset = p-drag.pivot
      guard simd_length(offset) > 1e-5 else { return }
      let next = unit(offset)
      var axis = V3.zero; axis[drag.axis] = 1
      drag.angle += atan2(simd_dot(simd_cross(drag.previous,next),axis),simd_dot(drag.previous,next))
      drag.previous = next
      transform = drag.transform.rotatedAround(drag.pivot,axis:drag.axis,radians:drag.angle)
    }
    guard transform != state.model?.transform else { return }
    if state.applyGizmoTransform(transform,model:drag.model,context:drag.context,start:!drag.checkpointed) {
      drag.checkpointed = true
      let name = ["X","Y","Z"][drag.axis]
      state.transformDragLabel = drag.mode == .move
        ? String(format:"Move %@ · %.2f mm",name,transform.position[drag.axis]-drag.transform.position[drag.axis])
        : String(format:"Rotate %@ · %.1f°",name,drag.angle * 180 / .pi)
      gizmoDrag = drag
    } else { gizmoDrag = nil; suppressToolUntilMouseUp = true }
  }
}
