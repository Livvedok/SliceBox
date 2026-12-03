// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

struct PlaneGizmoDrag {
  let model: UUID, context: UUID
  let axis: Int, mode: TransformGizmoMode
  let point: V3, normal: V3, dragNormal: V3, start: V3
  var previous: V3
  var angle = 0.0
}
extension AppState {
  @discardableResult func setCutPlane(point: V3,normal: V3,context: UUID,modelID: UUID) -> Bool {
    guard !busy,editingTool == .cut,selected == modelID,editingContextID == context,let model,
      [point,normal].allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),length(normal)>1e-8 else { return false }
    let (oldPoint,oldNormal) = ModelEditing.plane(for:model,options:editOptions)
    let n = unit(normal)
    let rotation: simd_quatd
    if simd_dot(oldNormal,n)<(-0.999999) { rotation = simd_quatd(angle:.pi,axis:ModelEditing.basis(oldNormal).0) }
    else { rotation = simd_quatd(from:oldNormal,to:n) }
    var options = editOptions
    options.coordinateSystem = "World"; options.planeRotation = .zero
    options.point = point; options.normal = n
    options.keys = options.keys.map { point+simd_act(rotation,$0-oldPoint) }
    editOptions = options
    return true
  }
}
extension ModelSceneView {
  func beginPlaneGizmoDrag(_ event: NSEvent) -> Bool {
    guard let s = state,s.workflow == .edit,[.select,.move].contains(s.tool),s.editingTool == .cut,s.editingPreview == nil,!s.showTransformGizmo,let model = s.model else { return false }
    let hits = hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue])
    for hit in hits {
      let fields = (hit.node.name ?? "").split(separator:":")
      guard fields.count == 5,fields[0] == "plane-gizmo",fields[1] == Substring(s.planeGizmoMode.rawValue),
        let axis = Int(fields[2]),(0..<3).contains(axis),fields[3] == Substring(model.id.uuidString),fields[4] == Substring(s.editingContextID.uuidString) else { continue }
      let (point,normal) = ModelEditing.plane(for:model,options:s.editOptions)
      var direction = V3.zero; direction[axis] = 1
      let dragNormal = s.planeGizmoMode == .rotate ? direction : viewingDirection-direction*simd_dot(viewingDirection,direction)
      guard length(dragNormal)>1e-5,let p = editingPlanePoint(event,point:point,normal:unit(dragNormal)) else { return true }
      let offset = p-point
      guard s.planeGizmoMode != .rotate || length(offset)>1e-5 else { return true }
      planeGizmoDrag = PlaneGizmoDrag(model:model.id,context:s.editingContextID,axis:axis,mode:s.planeGizmoMode,
        point:point,normal:normal,dragNormal:unit(dragNormal),start:p,previous:unit(offset))
      defaultCameraController.stopInertia(); NSCursor.closedHand.set()
      return true
    }
    return false
  }
  func continuePlaneGizmoDrag(_ event: NSEvent) {
    guard let s = state,var drag = planeGizmoDrag,
      s.selected == drag.model,s.editingContextID == drag.context,s.editingTool == .cut,
      let p = editingPlanePoint(event,point:drag.point,normal:drag.dragNormal) else { planeGizmoDrag=nil;return }
    var point = drag.point,normal = drag.normal,direction = V3.zero
    direction[drag.axis] = 1
    if drag.mode == .move { point[drag.axis] += (p-drag.start)[drag.axis] }
    else {
      guard length(p-point)>1e-5 else { return }
      let next = unit(p-point)
      drag.angle += atan2(simd_dot(simd_cross(drag.previous,next),direction),simd_dot(drag.previous,next))
      drag.previous = next
      normal = simd_act(simd_quatd(angle:drag.angle,axis:direction),drag.normal)
    }
    if s.setCutPlane(point:point,normal:normal,context:drag.context,modelID:drag.model) {
      let axis = ["X","Y","Z"][drag.axis]
      s.transformDragLabel = drag.mode == .move
        ? String(format:"Plane %@ · %.2f mm",axis,point[drag.axis]-drag.point[drag.axis])
        : String(format:"Plane %@ · %.1f°",axis,drag.angle*180 / .pi)
      planeGizmoDrag = drag
    }
  }
}
