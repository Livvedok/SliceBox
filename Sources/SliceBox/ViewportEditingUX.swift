// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

extension ModelSceneView {
  func refreshEditingGuides() {
    guard let s = state, let world = scene?.rootNode.childNode(withName: "world",recursively: false) else { return }
    hoveredHandle?.geometry?.materials.forEach { $0.emission.contents = NSColor.black }
    hoveredHandle = nil
    world.childNode(withName: "editing-guides",recursively: false)?.removeFromParentNode()
    let guides = SCNNode(); guides.name = "editing-guides"; world.addChildNode(guides)
    for model in s.project.models {
      let node = world.childNode(withName: "model:\(model.id)",recursively: false)
      let consumed = s.workflow == .edit && s.editingPreview?.consumed.contains(model.id) == true
      node?.isHidden = consumed && s.editingPreviewMode != .compare
      node?.opacity = consumed ? 0.12 : 1
    }
    rebuildEditing(guides,s)
    rebuildTransformGizmo(guides,s)
    if let event = lastHoverEvent { updateEditingHover(event) }
  }
  func outline(_ bounds: Bounds,root: SCNNode,color: NSColor) {
    let lo = bounds.min - V3(repeating: 0.4), hi = bounds.max + V3(repeating: 0.4)
    let corners = [V3(lo.x,lo.y,lo.z),V3(hi.x,lo.y,lo.z),V3(hi.x,hi.y,lo.z),V3(lo.x,hi.y,lo.z),V3(lo.x,lo.y,hi.z),V3(hi.x,lo.y,hi.z),V3(hi.x,hi.y,hi.z),V3(lo.x,hi.y,hi.z)]
    let edges = [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
    let points = edges.flatMap { [corners[$0.0],corners[$0.1]] }
    root.addChildNode(lineNode(points,color:color))
  }
  func lineNode(_ points: [V3],color: NSColor) -> SCNNode {
    let source = SCNGeometrySource(vertices: points.map { SCNVector3($0.x,$0.y,$0.z) })
    let geometry = SCNGeometry(sources:[source],elements:[SCNGeometryElement(indices:points.indices.map { Int32($0) },primitiveType:.line)])
    geometry.materials = [material(color,emission:true)]
    return SCNNode(geometry:geometry)
  }
  func focusSelection(allPreview: Bool = false) {
    guard let s = state, let camera = pointOfView else { return }
    cameraPanOffset = .zero
    let boxes: [Bounds]
    if let preview = s.editingPreview {
      let indices: [Int]
      if !allPreview,let i = s.selectedPreviewPart,preview.meshes.indices.contains(i) { indices = [i] }
      else { indices = Array(preview.meshes.indices) }
      boxes = indices.map { i in
        let offset = s.previewOffset(i), bounds = s.editingPreviewBounds[i]
        return Bounds([bounds.min+offset,bounds.max+offset])
      }
    } else { boxes = s.selectedModels.map { $0.world.bounds } }
    guard !boxes.isEmpty else { setupCamera(); return }
    let bounds = Bounds(boxes.flatMap { [$0.min,$0.max] })
    let target = worldPoint(bounds.center)
    let orientation=camera.simdOrientation
    let back=simd_act(orientation,SIMD3<Float>(0,0,1))
    let distance=max(10,length(bounds.size)*1.65)
    defaultCameraController.stopInertia()
    camera.simdPosition=SIMD3(Float(target.x),Float(target.y),Float(target.z))+back*Float(distance)
    camera.simdOrientation=orientation
    camera.camera?.orthographicScale = max(2,length(bounds.size)*0.65)
    defaultCameraController.target = target
    defaultCameraController.pointOfView = camera
    camera.simdOrientation=orientation
    refreshEditingGuides();updatePivotGuide()
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
    let area = NSTrackingArea(rect:bounds,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
    addTrackingArea(area); hoverTrackingArea = area
  }
  override func mouseMoved(with event: NSEvent) { lastHoverEvent = event; updateEditingHover(event) }
  override func mouseExited(with event: NSEvent) {
    lastHoverEvent = nil; clearEditingHover(); NSCursor.arrow.set()
  }
  func clearEditingHover() {
    hoveredHandle?.geometry?.materials.forEach { $0.emission.contents = NSColor.black }
    hoveredHandle = nil
    scene?.rootNode.childNode(withName:"world",recursively:false)?.childNode(withName:"hover-feedback",recursively:false)?.removeFromParentNode()
  }
  func updateEditingHover(_ event: NSEvent) {
    clearEditingHover()
    guard let s = state, s.workflow == .edit, !s.busy,
      let world = scene?.rootNode.childNode(withName:"world",recursively:false) else { return }
    if spacePressed || leftShift(event.modifierFlags) { NSCursor.openHand.set(); return }
    if s.editingTool == .freeCut,s.tool == .editSketch,s.editingPreview==nil,let model=s.model,let last=s.editOptions.path.last,
      (s.editOptions.path.count<3 || length(last-s.editOptions.path[0])>0.001),let p=editingPlanePoint(event,point:s.editOptions.point,normal:viewingDirection) {
      let overlay=SCNNode();overlay.name="hover-feedback";world.addChildNode(overlay)
      drawFreeCutCurtain(overlay,model:model,options:s.editOptions,path:[last,p],draft:true)
    }
    let hits = hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue,.backFaceCulling:false])
    if let handle = hits.first(where: { ($0.node.name ?? "").hasPrefix("model-resize:") || ($0.node.name ?? "").hasPrefix("cutter-resize:") || ($0.node.name ?? "").hasPrefix("gizmo:") || ($0.node.name ?? "").hasPrefix("assembly-gizmo:") || ($0.node.name ?? "").hasPrefix("plane-gizmo:") || ($0.node.name ?? "").hasPrefix("edit-anchor:") || ($0.node.name ?? "").hasPrefix("edit-key:") || $0.node.name == "cut-origin" })?.node {
      hoveredHandle = handle
      handle.geometry?.materials.forEach { $0.emission.contents = NSColor(white:0.6,alpha:1) }
      NSCursor.openHand.set(); return
    }
    if s.editingPreview != nil { NSCursor.pointingHand.set(); return }
    if s.tool == .editCutRegion || (s.editingTool == .cut && s.editOptions.cutScope == "One area" && s.tool == .select && cutRegionUnderPointer(event,surfaceFallback:false) != nil) {
      if s.tool == .editCutRegion { NSCursor.crosshair.set() } else { NSCursor.pointingHand.set() }
      if let region=cutRegionUnderPointer(event,surfaceFallback:s.tool == .editCutRegion) {
        let overlay=SCNNode();overlay.name="hover-feedback";world.addChildNode(overlay)
        drawContour(region,root:overlay,color:.white,name:"cut-region-hover",labels:false)
      }
      return
    }
    if [.editPaint,.editPick,.editAlign,.editSketch].contains(s.tool) { NSCursor.crosshair.set() } else { NSCursor.arrow.set() }
    guard let hit = hits.first(where: { ($0.node.name ?? "").hasPrefix("model:") }),
      let text = hit.node.name?.split(separator:":").last, let id = UUID(uuidString:String(text)),
      let model = displayedModels[id] else { return }
    let faceMap=modelGeometryCache[id]?.sourceFaces
    let faceIndex=faceMap?.indices.contains(hit.faceIndex)==true ? faceMap![hit.faceIndex]:hit.faceIndex
    guard model.mesh.triangles.indices.contains(faceIndex) else{return}
    let overlay = SCNNode(); overlay.name = "hover-feedback"; world.addChildNode(overlay)
    if s.tool == .select { return }
    let localTriangle = model.mesh.triangles[faceIndex]
    let triangle = Triangle(a:model.transform.apply(localTriangle.a),b:model.transform.apply(localTriangle.b),c:model.transform.apply(localTriangle.c))
    let n = triangle.normal
    let t = Triangle(a:triangle.a+n*0.06,b:triangle.b+n*0.06,c:triangle.c+n*0.06)
    let face = SCNNode(geometry:geometry(Mesh(triangles:[t]),color:.systemTeal)); face.opacity = 0.35
    if s.editingTool != .assembly {overlay.addChildNode(face)}
    if s.tool == .editPaint {
      let worldP = hit.worldCoordinates
      let p = V3(Double(worldP.x),-Double(worldP.z),Double(worldP.y))+n*0.08
      let (u,v,_) = ModelEditing.basis(n), radius = max(0.1,s.editOptions.brushRadius)
      let points = (0..<48).flatMap { i -> [V3] in
        let a = Double(i)*2 * .pi/48, b = Double(i+1)*2 * .pi/48
        return [p+(u*cos(a)+v*sin(a))*radius,p+(u*cos(b)+v*sin(b))*radius]
      }
      let ring = lineNode(points,color:s.editingTool == .assembly ? (s.assemblyBrushErase ? .white:EditingVisuals.result((s.assemblyPart?.label ?? 1)-1)):EditingVisuals.part(s.editOptions.brushColor))
      ring.renderingOrder = 120; ring.geometry?.materials.forEach { $0.readsFromDepthBuffer = false }
      overlay.addChildNode(ring)
    }
  }
  func selectPreviewPart(_ event: NSEvent) {
    guard let s = state, let preview = s.editingPreview else { return }
    let hits = hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue])
    let index = hits.compactMap { hit -> Int? in
      let fields = (hit.node.name ?? "").split(separator:":")
      guard fields.count == 2, fields[0] == "editing-preview", let i = Int(fields[1]), preview.meshes.indices.contains(i) else { return nil }
      return i
    }.first
    s.selectedPreviewPart = index
  }
}
