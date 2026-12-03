// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

struct ModelResizeDrag {
  let model:UUID,context:UUID,transform:Transform,pivot:V3,start:NSPoint,center:NSPoint
  var checkpointed=false
}
extension Transform {
  func scaled(around pivot:V3,factor:Double)->Transform? {
    guard factor.isFinite,factor>0 else{return nil}
    var next=self;next.scale=scale*factor;next.position=pivot+(position-pivot)*factor
    guard (0.001...1000).contains(next.scale),AssemblyPlan.finite(next.position) else{return nil}
    return next
  }
}
extension ModelSceneView {
  func drawModelResize(_ root:SCNNode,_ s:AppState,model:EditorModel) {
    let bounds=modelGeometryCache[model.id]?.bounds ?? model.mesh.bounds,pivot=model.transform.apply(bounds.center)
    let screen=projectPoint(worldPoint(pivot)),a=unprojectPoint(screen),b=unprojectPoint(SCNVector3(screen.x+6,screen.y,screen.z))
    let radius=max(0.15,Double(simd_length(SIMD3<Float>(Float(b.x-a.x),Float(b.y-a.y),Float(b.z-a.z))))*0.65)
    for p in boxCorners(bounds).map(model.transform.apply) {
      let node=SCNNode(geometry:SCNSphere(radius:radius));node.position=SCNVector3(p.x,p.y,p.z)
      node.name="model-resize:\(model.id):\(s.editingContextID)";node.geometry?.materials=[material(.white,emission:true)]
      node.renderingOrder=110;node.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(node)
    }
  }
  func beginModelResize(_ event:NSEvent)->Bool {
    guard let s=state,!s.busy,s.modelResizeMode,s.showTransformGizmo,s.editingPreview==nil,let model=s.model else{return false}
    let screen=convert(event.locationInWindow,from:nil)
    for hit in hitTest(screen,options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
      guard hit.node.name=="model-resize:\(model.id):\(s.editingContextID)" else{continue}
      let pivot=model.transform.apply(modelGeometryCache[model.id]?.bounds.center ?? model.mesh.bounds.center),p=projectPoint(worldPoint(pivot))
      modelResizeDrag=ModelResizeDrag(model:model.id,context:s.editingContextID,transform:model.transform,pivot:pivot,start:screen,center:NSPoint(x:CGFloat(p.x),y:CGFloat(p.y)))
      defaultCameraController.stopInertia();NSCursor.closedHand.set();return true
    };return false
  }
  func continueModelResize(_ event:NSEvent) {
    guard let s=state,var drag=modelResizeDrag,s.modelResizeMode,s.showTransformGizmo,s.selected==drag.model,s.editingContextID==drag.context,s.editingPreview==nil else{modelResizeDrag=nil;return}
    let p=convert(event.locationInWindow,from:nil),v=SIMD2(Double(drag.start.x-drag.center.x),Double(drag.start.y-drag.center.y))
    let delta=SIMD2(Double(p.x-drag.start.x),Double(p.y-drag.start.y)),factor=max(0.001,1+simd_dot(delta,v)/max(400,simd_length_squared(v)))
    guard let next=drag.transform.scaled(around:drag.pivot,factor:factor) else{return}
    guard next != s.model?.transform else{return}
    if s.applyGizmoTransform(next,model:drag.model,context:drag.context,start:!drag.checkpointed) {
      drag.checkpointed=true;modelResizeDrag=drag;s.transformDragLabel=String(format:"Model size · %.1f%%",factor*100)
    }
  }
}
