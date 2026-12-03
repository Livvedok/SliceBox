// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

struct CutterResizeDrag {
  let model:UUID,context:UUID,part:AssemblyPart,transform:Transform
  let axis:Int,sign:Double,direction:V3,planePoint:V3,planeNormal:V3,start:V3
  let screenStart:NSPoint,screenCenter:NSPoint,linked:Bool
  var checkpointed=false
}
extension ModelSceneView {
  func beginCutterResize(_ event:NSEvent)->Bool {
    guard let s=state,[.assembly,.shapeCut].contains(s.editingTool),s.cutterResizeMode,s.editingPreview==nil,!s.showTransformGizmo,
      [.select,.move].contains(s.tool),let model=s.model,let part=s.assemblyPart,[.box,.ellipsoid,.cylinder].contains(part.kind) else{return false}
    let screen=convert(event.locationInWindow,from:nil)
    for hit in hitTest(screen,options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
      let f=(hit.node.name ?? "").split(separator:":")
      guard f.count==6,f[0]=="cutter-resize",let axis=Int(f[1]),(0...3).contains(axis),let sign=Double(f[2]),f[3]==Substring(model.id.uuidString),f[4]==Substring(s.editingContextID.uuidString),f[5]==Substring(part.id.uuidString) else{continue}
      let center=model.transform.apply(part.center),rotation=part.shapeTransform.matrix
      var direction=V3.zero
      if axis<3 {direction=unit(model.transform.matrix*rotation[axis])*sign}else{direction=unit(viewingDirection)}
      let normal=axis==3 ? viewingDirection:viewingDirection-direction*simd_dot(viewingDirection,direction)
      guard length(normal)>1e-6,let start=editingPlanePoint(event,point:center,normal:unit(normal)) else{return true}
      let projected=projectPoint(worldPoint(center))
      cutterResizeDrag=CutterResizeDrag(model:model.id,context:s.editingContextID,part:part,transform:model.transform,axis:axis,sign:sign,direction:direction,planePoint:center,planeNormal:unit(normal),start:start,screenStart:screen,screenCenter:NSPoint(x:CGFloat(projected.x),y:CGFloat(projected.y)),linked:s.cutterKeepProportions || event.modifierFlags.contains(.shift))
      defaultCameraController.stopInertia();NSCursor.closedHand.set();return true
    };return false
  }
  func continueCutterResize(_ event:NSEvent) {
    guard let s=state,var drag=cutterResizeDrag,!s.busy,[.assembly,.shapeCut].contains(s.editingTool),s.editingPreview==nil,s.selected==drag.model,s.editingContextID==drag.context,s.assemblySelectedPart==drag.part.id else{cutterResizeDrag=nil;return}
    let next:V3?
    if drag.axis==3 {
      let p=convert(event.locationInWindow,from:nil),v=SIMD2<Double>(Double(drag.screenStart.x-drag.screenCenter.x),Double(drag.screenStart.y-drag.screenCenter.y))
      let delta=SIMD2<Double>(Double(p.x-drag.screenStart.x),Double(p.y-drag.screenStart.y))
      let factor=max(0.001,1+simd_dot(delta,v)/max(400,simd_length_squared(v)))
      next=AppState.cutterSize(drag.part.size,axis:0,value:drag.part.size.x*factor,linked:true)
    }else if let p=editingPlanePoint(event,point:drag.planePoint,normal:drag.planeNormal) {
      let delta=simd_dot(p-drag.start,drag.direction)*2/abs(drag.transform.scale)
      next=AppState.cutterSize(drag.part.size,axis:drag.axis,value:drag.part.size[drag.axis]+delta,linked:drag.linked || event.modifierFlags.contains(.shift))
    }else{return}
    guard let size=next,let current=s.assemblyPart,current.size != size else{return}
    s.mutateAssembly(modelID:drag.model,partID:drag.part.id,context:drag.context,checkpoint:!drag.checkpointed){plan in
      if let i=plan.parts.firstIndex(where:{$0.id==drag.part.id}) {plan.parts[i].size=size;plan.parts[i].keysStale=true}
    }
    drag.checkpointed=true;cutterResizeDrag=drag
    let world=size*abs(drag.transform.scale)
    s.transformDragLabel=String(format:"Size · %.2f × %.2f × %.2f mm",world.x,world.y,world.z)
  }
  func selectCutter(_ event:NSEvent)->Bool {
    guard let s=state,s.editingTool == .shapeCut,s.editingPreview==nil,[.select,.move].contains(s.tool),let plan=s.model?.assemblyPlan else{return false}
    for hit in hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
      let f=(hit.node.name ?? "").split(separator:":")
      guard f.count==2,f[0]=="shape-cutter",let id=UUID(uuidString:String(f[1])),plan.parts.contains(where:{$0.id==id}) else{continue}
      s.assemblySelectedPart=id;s.showTransformGizmo=false;return true
    };return false
  }
  func drawCutterResize(_ root:SCNNode,model:EditorModel,part:AssemblyPart) {
    guard let s=state else{return}
    let transform=part.shapeTransform,half=part.size/2
    func world(_ p:V3)->V3 {model.transform.apply(transform.apply(p))}
    let corners=boxCorners(Bounds([-half,half])).map(world)
    let edges=[(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
    let wire=lineNode(edges.flatMap{[corners[$0.0],corners[$0.1]]},color:.white);wire.opacity=0.7;wire.renderingOrder=108;wire.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(wire)
    let center=model.transform.apply(part.center),projected=projectPoint(worldPoint(center))
    let a=unprojectPoint(projected),b=unprojectPoint(SCNVector3(projected.x+7,projected.y,projected.z))
    let radius=max(0.2,Double(simd_length(SIMD3<Float>(Float(b.x-a.x),Float(b.y-a.y),Float(b.z-a.z))))*0.65)
    func handle(_ p:V3,axis:Int,sign:Int,color:NSColor) {
      let node=SCNNode(geometry:SCNBox(width:radius*2,height:radius*2,length:radius*2,chamferRadius:radius*0.15))
      node.position=SCNVector3(p.x,p.y,p.z);node.name="cutter-resize:\(axis):\(sign):\(model.id):\(s.editingContextID):\(part.id)"
      node.geometry?.materials=[material(color,emission:true)];node.renderingOrder=110
      node.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(node)
    }
    for axis in 0..<3 {for sign in [-1,1] {var p=V3.zero;p[axis]=half[axis]*Double(sign);handle(world(p),axis:axis,sign:sign,color:[NSColor.systemRed,.systemGreen,.systemBlue][axis])}}
    for p in corners {handle(p,axis:3,sign:1,color:.white)}
  }
}
