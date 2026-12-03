// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

struct AssemblyGizmoDrag {
  var gesture:PlaneGizmoDrag
  let part:AssemblyPart,transform:Transform
  var axis:Int {gesture.axis}
}

extension ModelSceneView {
  func beginAssemblyGizmoDrag(_ event:NSEvent)->Bool {
    guard let s=state,[.assembly,.shapeCut].contains(s.editingTool),s.editingPreview==nil,!s.showTransformGizmo,
      [.select,.move].contains(s.tool),let model=s.model,let part=s.assemblyPart,(!s.cutterResizeMode || part.kind == .plane) else{return false}
    for hit in hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
      let fields=(hit.node.name ?? "").split(separator:":")
      guard fields.count==5,fields[0]=="assembly-gizmo",fields[1]==Substring(s.planeGizmoMode.rawValue),let axis=Int(fields[2]),(0..<3).contains(axis),fields[3]==Substring(model.id.uuidString),fields[4]==Substring(s.editingContextID.uuidString) else{continue}
      let point=model.transform.apply(part.kind == .plane ? part.planePoint:part.center)
      var direction=V3.zero;direction[axis]=1
      let normal=s.planeGizmoMode == .rotate ? direction:viewingDirection-direction*simd_dot(viewingDirection,direction)
      guard length(normal)>1e-5,let p=editingPlanePoint(event,point:point,normal:unit(normal)) else{return true}
      s.checkpoint()
      assemblyGizmoDrag=AssemblyGizmoDrag(gesture:PlaneGizmoDrag(model:model.id,context:s.editingContextID,axis:axis,mode:s.planeGizmoMode,point:point,normal:unit(model.transform.matrix*part.planeNormal),dragNormal:unit(normal),start:p,previous:unit(p-point)),part:part,transform:model.transform)
      defaultCameraController.stopInertia();return true
    };return false
  }
  func continueAssemblyGizmoDrag(_ event:NSEvent) {
    guard let s=state,var drag=assemblyGizmoDrag,[.assembly,.shapeCut].contains(s.editingTool),s.selected==drag.gesture.model,s.editingContextID==drag.gesture.context,s.assemblySelectedPart==drag.part.id,
      let p=editingPlanePoint(event,point:drag.gesture.point,normal:drag.gesture.dragNormal) else{assemblyGizmoDrag=nil;return}
    var g=drag.gesture,point=g.point,direction=V3.zero;direction[g.axis]=1
    let inverse=simd_inverse(drag.transform.matrix)
    var updated=drag.part
    if g.mode == .move {
      point[g.axis]+=(p-g.start)[g.axis]
      let delta=inverse*(point-g.point)
      if updated.kind == .plane {updated.planePoint+=delta;updated.regionSeed+=delta}
      else {updated.center+=delta}
    }else {
      guard length(p-point)>1e-6 else{return}
      let next=unit(p-point)
      g.angle+=atan2(simd_dot(simd_cross(g.previous,next),direction),simd_dot(g.previous,next));g.previous=next
      let turn=simd_double3x3(simd_quatd(angle:g.angle,axis:direction))
      if updated.kind == .plane {
        updated.planeNormal=unit(inverse*turn*(drag.transform.matrix*drag.part.planeNormal))
        updated.regionSeed=updated.planePoint+inverse*turn*(drag.transform.matrix*(drag.part.regionSeed-drag.part.planePoint))
      }else {
        let m=inverse*turn*drag.transform.matrix*drag.part.shapeTransform.matrix
        let y=asin(max(-1,min(1,-m.columns.0.z)))
        let x=abs(cos(y))>1e-8 ? atan2(m.columns.1.z,m.columns.2.z):0
        let z=abs(cos(y))>1e-8 ? atan2(m.columns.0.y,m.columns.0.x):atan2(-m.columns.1.x,m.columns.1.y)
        updated.rotation=V3(x,y,z)*180/Double.pi
      }
    }
    updated.keysStale=true
    s.mutateAssembly(modelID:g.model,partID:updated.id,context:g.context,checkpoint:false){plan in if let i=plan.parts.firstIndex(where:{$0.id==updated.id}){plan.parts[i]=updated}}
    s.transformDragLabel=g.mode == .move ? String(format:"Cut · %.2f mm",length(point-g.point)):String(format:"Cut · %.1f°",g.angle*180/Double.pi)
    drag.gesture=g;assemblyGizmoDrag=drag
  }
  func rebuildAssemblyGuides(_ root:SCNNode,_ s:AppState) {
    guard let model=s.model else{return}
    if s.editingTool == .assembly,s.assemblyShowDetectionBoxes,let boxes=model.assemblyPlan?.detectionBoxes {
      let selected=Set(s.assemblyPart?.detectionBoxIDs ?? [])
      for (i,box) in boxes.enumerated() {
        let p=box.corners.map(model.transform.apply)
        let edges=(0..<8).flatMap{a in [1,2,4].compactMap{bit -> [V3]? in a&bit==0 ? [p[a],p[a|bit]]:nil}}.flatMap{$0}
        let node=lineNode(edges,color:selected.contains(i) ? .systemYellow:.systemCyan)
        node.opacity=selected.contains(i) ? 0.85:0.22;node.name="assembly-fit-box:\(i)";root.addChildNode(node)
      }
    }
    if s.editingTool == .shapeCut,let plan=model.assemblyPlan {
      for other in plan.parts where other.id != s.assemblySelectedPart && other.enabled {
        let color=EditingVisuals.result(other.label-1),wire:SCNNode
        if [.box,.ellipsoid,.cylinder].contains(other.kind) {
          let mesh=AssemblyGeometry.cutter(other).transformed(by:model.transform)
          wire=SCNNode(geometry:geometry(mesh,color:color));wire.geometry?.firstMaterial?.fillMode = .lines
        }else if other.kind == .plane {
          let point=model.transform.apply(other.planePoint),normal=unit(model.transform.matrix*other.planeNormal)
          let (u,v,_)=ModelEditing.basis(normal),d=max(10,length(model.mesh.bounds.size)*abs(model.transform.scale)*0.6)
          let p=[point-u*d-v*d,point+u*d-v*d,point+u*d+v*d,point-u*d+v*d]
          wire=lineNode((0..<4).flatMap{[p[$0],p[($0+1)%4]]},color:color)
        }else{continue}
        wire.name="shape-cutter:\(other.id)";wire.opacity=0.3;wire.renderingOrder=79
        wire.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(wire)
      }
    }
    guard let part=s.assemblyPart else{return}
    let transform=model.transform,color=EditingVisuals.result(part.label-1)
    if part.kind == .plane {
      let point=transform.apply(part.planePoint),normal=unit(transform.matrix*part.planeNormal)
      let (u,v,_)=ModelEditing.basis(normal),d=max(10,length(model.mesh.bounds.size)*abs(transform.scale)*0.6)
      let p=[point-u*d-v*d,point+u*d-v*d,point+u*d+v*d,point-u*d+v*d]
      let mesh=Mesh(triangles:[Triangle(a:p[0],b:p[1],c:p[2]),Triangle(a:p[0],b:p[2],c:p[3])])
      let node=SCNNode(geometry:geometry(mesh,color:color));node.opacity=0.08;root.addChildNode(node)
      root.addChildNode(lineNode((0..<4).flatMap{[p[$0],p[($0+1)%4]]},color:color))
      if let section=s.assemblySection {
        let selected=section.region(at:part.regionSeed)?.index
        for r in section.regions {
          let segments=([r.outer]+r.holes).flatMap{loop in loop.indices.flatMap{[transform.apply(loop[$0]),transform.apply(loop[($0+1)%loop.count])]}}
          let active=part.wholePlane || selected==r.index
          let guide=lineNode(segments,color:active ? .systemYellow:.gray);guide.renderingOrder=100
          guide.geometry?.materials.forEach{$0.readsFromDepthBuffer=false};root.addChildNode(guide)
        }
      }
    }else if [.box,.ellipsoid,.cylinder].contains(part.kind) {
      let mesh=AssemblyGeometry.cutter(part).transformed(by:transform)
      let node=SCNNode(geometry:geometry(mesh,color:color));node.opacity=0.18;node.name="shape-cutter:\(part.id)";node.renderingOrder=80;node.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(node)
      let wire=SCNNode(geometry:geometry(mesh,color:color));wire.geometry?.firstMaterial?.fillMode = .lines;wire.opacity=0.3;wire.renderingOrder=81;wire.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(wire)
    }
    if part.pins {
      for key in part.keys {
        if let mesh=try? ModelEditing.connector(at:key.point,normal:key.normal,options:part.keyOptions(),clearance:0) {
          let guide=SCNNode(geometry:geometry(mesh.transformed(by:transform),color:part.keysStale ? .systemOrange:.systemPurple))
          guide.opacity=0.6;guide.renderingOrder=105;guide.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(guide)
        }
      }
    }
    if [.plane,.box,.ellipsoid,.cylinder].contains(part.kind),[.select,.move].contains(s.tool),!s.showTransformGizmo {
      if s.cutterResizeMode && part.kind != .plane {drawCutterResize(root,model:model,part:part)}
      else {drawAxisGizmo(root,pivot:transform.apply(part.kind == .plane ? part.planePoint:part.center),mode:s.planeGizmoMode,prefix:"assembly-gizmo",model:model.id,context:s.editingContextID,active:assemblyGizmoDrag?.axis)}
    }
  }
}
