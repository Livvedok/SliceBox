import AppKit
import SceneKit
// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI

struct ModelViewport: NSViewRepresentable {
  @ObservedObject var state: AppState
  func makeNSView(context: Context) -> ModelSceneView {
    let view = ModelSceneView(frame: .zero)
    view.state = state
    view.scene = SCNScene()
    view.antialiasingMode = .multisampling4X
    view.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.068, blue: 0.08, alpha: 1)
    view.allowsCameraControl = false
    view.autoenablesDefaultLighting = false
    view.defaultCameraController.interactionMode = .orbitTurntable
    view.defaultCameraController.inertiaEnabled = true
    let camera = SCNNode()
    camera.name = "camera"
    camera.camera = SCNCamera()
    camera.camera?.zNear = 0.1
    camera.camera?.zFar = 3000
    camera.camera?.fieldOfView = 43
    view.scene!.rootNode.addChildNode(camera)
    view.pointOfView = camera
    let ambient = SCNNode()
    ambient.light = SCNLight()
    ambient.light!.type = .ambient
    ambient.light!.intensity = 200
    ambient.light!.color = NSColor(calibratedWhite: 0.8, alpha: 1)
    view.scene!.rootNode.addChildNode(ambient)
    for (position, intensity) in [
      (SCNVector3(100, 250, 150), CGFloat(650)), (SCNVector3(-160, 100, -80), CGFloat(300)),
    ] {
      let node = SCNNode()
      node.light = SCNLight()
      node.light!.type = .omni
      node.light!.intensity = intensity
      node.position = position
      view.scene!.rootNode.addChildNode(node)
    }
    let world = SCNNode()
    world.name = "world"
    world.eulerAngles.x = -.pi / 2
    view.scene!.rootNode.addChildNode(world)
    view.setupCamera()
    view.rebuild()
    state.previewSnapshot = { [weak view] in view?.snapshot() }
    return view
  }
  func updateNSView(_ view: ModelSceneView, context: Context) {
    view.state = state
    let key =
      "\(state.sceneRevision)-\(state.selected?.uuidString ?? "")-\(state.workflow)-\(state.editingTool)"
    if view.renderKey != key {
      view.rebuild()
      view.renderKey = key
      view.guideRevision = state.editingGuideRevision
    }
    if view.lastCamera != "\(state.camera)-\(state.cameraRevision)" {
      view.setupCamera()
      view.lastCamera = "\(state.camera)-\(state.cameraRevision)"
    }
    if view.guideRevision != state.editingGuideRevision {
      view.refreshEditingGuides()
      view.guideRevision = state.editingGuideRevision
    }
    if view.focusRevision != state.focusSelectionRevision {
      view.focusSelection(); view.focusRevision = state.focusSelectionRevision
    }
    view.updateOrbitPivot()
    view.refreshCameraControl()
  }
}

@MainActor final class ModelSceneView: SCNView {
  weak var state: AppState?
  var cameraPointerGesture = false
  var cameraPanGesture=false,spacePressed=false,lastScrollWasPan=false
  var cameraPanOffset=V3.zero
  var cameraPivotSelection=""
  var suppressToolUntilMouseUp = false
  var gizmoDrag: TransformGizmoDrag?
  var planeGizmoDrag: PlaneGizmoDrag?
  var assemblyGizmoDrag:AssemblyGizmoDrag?
  var cutterResizeDrag:CutterResizeDrag?
  var modelResizeDrag:ModelResizeDrag?
  var guideRevision = -1
  var lastSeparationKey: PreviewLayoutKey?
  var lastPreviewMode = EditingPreviewMode.result
  var focusRevision = 0
  var hoverTrackingArea: NSTrackingArea?
  var lastHoverEvent: NSEvent?
  var hoveredHandle: SCNNode?
  var displayedModels = [UUID: EditorModel]()
  var displayedBounds = [UUID: Bounds]()
  var modelGeometryCache = [UUID: ModelDisplayCache]()
  var previewGeometryID: UUID?
  var previewGeometries = [SCNGeometry]()
  var renderKey = ""
  var lastCamera = ""
  var dragID: UUID?
  var dragPoint: V3?
  var dragHeight = 0.0
  var firstDrag = true
  var painted = Set<String>()
  var editingDrag: EditingPointReference?
  var cutSketchStart: V3?
  var editDragOrigin: V3?
  var editDragNormal = V3(0,0,1)
  var movingCutOrigin = false
  var cutOriginContext: (UUID,UUID)?
  var viewingDirection: V3 {
    let a=unprojectPoint(SCNVector3(bounds.midX,bounds.midY,0)), b=unprojectPoint(SCNVector3(bounds.midX,bounds.midY,1))
    return unit(V3(Double(b.x-a.x),-Double(b.z-a.z),Double(b.y-a.y)))
  }
  func editingPlanePoint(_ event:NSEvent,point:V3,normal:V3)->V3? {
    let pt=convert(event.locationInWindow,from:nil)
    let a=unprojectPoint(SCNVector3(pt.x,pt.y,0)),b=unprojectPoint(SCNVector3(pt.x,pt.y,1))
    let origin=V3(Double(a.x),-Double(a.z),Double(a.y)),direction=V3(Double(b.x-a.x),-Double(b.z-a.z),Double(b.y-a.y))
    let denominator=simd_dot(direction,normal)
    if abs(denominator)<1e-9{return nil}
    return origin+direction*(simd_dot(point-origin,normal)/denominator)
  }
  override var acceptsFirstResponder: Bool { true }
  func setupCamera() {
    guard let s = state, let c = pointOfView else { return }
    cameraPanOffset = .zero
    let pivot=orbitPivot(),target=worldPoint(pivot)
    let boxes=s.project.models.map { $0.mesh.transformedBounds($0.transform) }
    let span=max(30,boxes.isEmpty ? 100:length(Bounds(boxes.flatMap { [$0.min,$0.max] }).size))
    c.camera?.usesOrthographicProjection=s.camera != .perspective
    c.camera?.orthographicScale=span*0.62
    let t=V3(Double(target.x),Double(target.y),Double(target.z))
    var offset: V3
    switch s.camera {
    case .perspective:offset=V3(0.8,0.8,1.05)*span
    case .top:offset=V3(0,span*2,0.001)
    case .bottom:offset=V3(0,-span*2,0.001)
    case .front:offset=V3(0,0,span*2)
    case .right:offset=V3(span*2,0,0)
    }
    let p=t+offset;c.position=SCNVector3(p.x,p.y,p.z)
    let up: SCNVector3=s.camera == .top ? SCNVector3(0,0,-1):s.camera == .bottom ? SCNVector3(0,0,1):SCNVector3(0,1,0)
    c.look(at:target,up:up,localFront:SCNVector3(0,0,-1))
    defaultCameraController.target=target
  }
  func material(_ color: NSColor, emission: Bool = false) -> SCNMaterial {
    let m = SCNMaterial()
    m.diffuse.contents = color
    m.roughness.contents = 0.72
    m.metalness.contents = 0
    m.lightingModel = .lambert
    m.specular.contents = NSColor.black
    m.isDoubleSided = true
    if emission { m.emission.contents = color }
    return m
  }
  func geometry(_ mesh: Mesh, color: NSColor, faceColors: [NSColor]? = nil,vertexColors:[NSColor]?=nil) -> SCNGeometry {
    var vertices = [SCNVector3]()
    var normals = [SCNVector3]()
    var colors = [Float]()
    var indices = [Int32]()
    vertices.reserveCapacity(mesh.triangles.count*3);normals.reserveCapacity(mesh.triangles.count*3)
    indices.reserveCapacity(mesh.triangles.count*3)
    if faceColors != nil || vertexColors != nil { colors.reserveCapacity(mesh.triangles.count*12) }
    for (i, t) in mesh.triangles.enumerated() {
      let n = t.normal
      for (j,v) in t.vertices.enumerated() {
        let c=(vertexColors?[i*3+j] ?? faceColors?[i])?.usingColorSpace(.deviceRGB)
        indices.append(Int32(vertices.count))
        vertices.append(SCNVector3(v.x, v.y, v.z))
        normals.append(SCNVector3(n.x, n.y, n.z))
        if let c { colors += [Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1] }
      }
    }
    let data = colors.withUnsafeBytes { Data($0) }
    let source = SCNGeometrySource(
      data: data, semantic: .color, vectorCount: vertices.count, usesFloatComponents: true,
      componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
    var sources=[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)]
    if faceColors != nil || vertexColors != nil { sources.append(source) }
    let g = SCNGeometry(sources:sources,elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
    g.materials = [material(faceColors == nil && vertexColors == nil ? color:.white)]
    return g
  }
  func rebuild() {
    guard let s = state, let root = scene?.rootNode.childNode(withName: "world", recursively: false)
    else { return }
    clearEditingHover()
    displayedModels = [:]; displayedBounds = [:]
    modelGeometryCache = modelGeometryCache.filter { id,_ in s.project.models.contains { $0.id == id } }
    root.childNodes.forEach { $0.removeFromParentNode() }
    let boxes=s.project.models.map { $0.mesh.transformedBounds($0.transform) }
    let size=boxes.isEmpty ? V3(120,120,0):Bounds(boxes.flatMap { [$0.min,$0.max] }).size
    let p=(width:min(1000,max(120,size.x*1.5)),depth:min(1000,max(120,size.y*1.5)))
    var lines = [SCNVector3]()
    var indices = [Int32]()
    func line(_ a: V3, _ b: V3) {
      indices += [Int32(lines.count), Int32(lines.count + 1)]
      lines += [SCNVector3(a.x, a.y, a.z), SCNVector3(b.x, b.y, b.z)]
    }
    for x in stride(from: ceil(-p.width / 20) * 10, through: p.width / 2, by: 10) {
      line(V3(x, -p.depth / 2, 0.02), V3(x, p.depth / 2, 0.02))
    }
    for y in stride(from: ceil(-p.depth / 20) * 10, through: p.depth / 2, by: 10) {
      line(V3(-p.width / 2, y, 0.02), V3(p.width / 2, y, 0.02))
    }
    let grid = SCNGeometry(
      sources: [SCNGeometrySource(vertices: lines)],
      elements: [SCNGeometryElement(indices: indices, primitiveType: .line)])
    grid.materials = [material(NSColor(calibratedWhite: 0.24, alpha: 1), emission: true)]
    root.addChildNode(SCNNode(geometry: grid))
    let corners = [
      V3(-p.width / 2, -p.depth / 2, 0), V3(p.width / 2, -p.depth / 2, 0),
      V3(p.width / 2, p.depth / 2, 0), V3(-p.width / 2, p.depth / 2, 0),
    ]
    for i in 0..<4 {
      let a = corners[i]
      let b = corners[(i + 1) % 4]
      let mesh = Mesh.rod(from: a, to: b, r0: 0.22, r1: 0.22, sides: 4)
      let node = SCNNode(
        geometry: geometry(
          mesh, color: NSColor(calibratedRed: 0.3, green: 0.65, blue: 0.57, alpha: 1)))
      root.addChildNode(node)
    }
    for (axis, color, label) in [
      (V3(24, 0, 0), NSColor.systemRed, "X"), (V3(0, 24, 0), NSColor.systemGreen, "Y"),
      (V3(0, 0, 24), NSColor.systemBlue, "Z"),
    ] {
      let base = V3(-p.width / 2 - 8, -p.depth / 2 - 8, 0)
      let node = SCNNode(
        geometry: geometry(.rod(from: base, to: base + axis, r0: 0.35, r1: 0.35), color: color))
      root.addChildNode(node)
      let text = SCNText(string: label, extrusionDepth: 0)
      text.font = NSFont.systemFont(ofSize: 5, weight: .medium)
      text.materials = [material(color, emission: true)]
      let t = SCNNode(geometry: text)
      let v = base + axis
      t.position = SCNVector3(v.x, v.y, v.z)
      root.addChildNode(t)
    }
    for model in s.project.models {
      let node = SCNNode(geometry:cachedModelGeometry(model,state:s))
      applyDisplayTransform(model,to:node)
      if s.editingPreview != nil {node.opacity=0.12}
      node.name = "model:\(model.id.uuidString)"
      root.addChildNode(node)
    }
    refreshEditingGuides()
  }
  func rebuildEditing(_ root:SCNNode,_ s:AppState) {
    guard s.workflow == .edit,let model=s.model else{return}
    if let preview=s.editingPreview {
      if previewGeometryID != s.editingPreviewID {
        previewGeometries = preview.meshes.enumerated().map { geometry($0.element,color:EditingVisuals.result($0.offset)) }
        previewGeometryID = s.editingPreviewID
      }
      for i in preview.meshes.indices {
        guard previewGeometries.indices.contains(i) else { continue }
        let node = SCNNode(geometry:previewGeometries[i]); node.name="editing-preview:\(i)"
        let offset = s.previewOffset(i); node.position=SCNVector3(offset.x,offset.y,offset.z)
        node.opacity = 1
        let inspected = s.selectedPreviewPart == nil || s.selectedPreviewPart == i
        node.geometry?.materials.forEach { $0.multiply.contents = NSColor(calibratedWhite:inspected ? 1 : 0.4,alpha:1) }
        root.addChildNode(node)

      }
      return
    }
    previewGeometryID = nil; previewGeometries = []
    rebuildCutSurfaceAreas(root)
    if [.assembly,.shapeCut].contains(s.editingTool) {rebuildAssemblyGuides(root,s);return}
    if s.editingTool == .repair,let analysis=s.repairAnalysis,s.repairAnalysisSignature?.matches(model)==true {
      for (segments,color) in [(analysis.open,NSColor.systemOrange),(analysis.junctions,NSColor.systemPurple),(analysis.winding,NSColor.systemRed)] where !segments.isEmpty {
        let node=lineNode(segments.flatMap{[$0.0,$0.1]},color:color);node.renderingOrder=95
        node.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(node)
      }
      if !analysis.vertices.isEmpty {
        let size=max(0.15,length((displayedBounds[model.id] ?? model.mesh.bounds).size)*0.002)
        let points=analysis.vertices.flatMap{p in [p-V3(size,0,0),p+V3(size,0,0),p-V3(0,size,0),p+V3(0,size,0),p-V3(0,0,size),p+V3(0,0,size)]}
        let node=lineNode(points,color:.systemPurple);node.renderingOrder=96;node.geometry?.materials.forEach{$0.readsFromDepthBuffer=false};root.addChildNode(node)
      }
    }
    let o=s.editOptions
    let bounds = displayedBounds[model.id] ?? model.world.bounds
    guard o.finite else{return}
    func marker(_ p:V3,_ title:String,_ name:String,color:NSColor) {
      let sphere=SCNNode(geometry:SCNSphere(radius:1.0));sphere.position=SCNVector3(p.x,p.y,p.z);sphere.geometry?.materials=[material(color,emission:true)];sphere.name=name;sphere.renderingOrder=90;sphere.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(sphere)
      let text=SCNText(string:title,extrusionDepth:0.05);text.font=NSFont.systemFont(ofSize:1.8,weight:.bold);text.materials=[material(color,emission:true)]
      let label=SCNNode(geometry:text);label.position=SCNVector3(p.x+1,p.y,p.z+1);label.constraints=[SCNBillboardConstraint()];label.renderingOrder=90;text.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(label)
    }
    if s.editingTool == .cut,!s.cutPlanCleared {
      let (p,n)=ModelEditing.plane(for:model,options:o),(u,v,_)=ModelEditing.basis(n),d=o.planeSize/2
      rebuildCutContours(root)
      let points=[p-u*d-v*d,p+u*d-v*d,p+u*d+v*d,p-u*d+v*d]
      let plane=Mesh(triangles:[Triangle(a:points[0],b:points[1],c:points[2]),Triangle(a:points[0],b:points[2],c:points[3])])
      let covers=boxCorners(bounds).allSatisfy{abs(simd_dot($0-p,u))<=d && abs(simd_dot($0-p,v))<=d}
      let distances=boxCorners(bounds).map{simd_dot($0-p,n)}
      let crosses=(distances.min() ?? 0)<0 && (distances.max() ?? 0)>0
      let node=SCNNode(geometry:geometry(plane,color:covers && crosses ? .systemCyan:.systemRed));node.opacity=0.08;root.addChildNode(node)
      let color: NSColor = covers && crosses ? .systemCyan : .systemOrange
      let edgePoints = (0..<4).flatMap { [points[$0],points[($0+1)%4]] }
      root.addChildNode(lineNode(edgePoints,color:color))
      root.addChildNode(SCNNode(geometry:geometry(.rod(from:p,to:p+n*max(5,length(bounds.size)*0.15),r0:0.25,r1:0.05,sides:8),color:.systemCyan)))
      if !s.showTransformGizmo {
        marker(p,"Plane","cut-origin",color:.systemCyan)
        if [.select,.move].contains(s.tool) {
          drawAxisGizmo(root,pivot:p,mode:s.planeGizmoMode,prefix:"plane-gizmo",model:model.id,context:s.editingContextID,active:planeGizmoDrag?.axis)
        }
      }
    }
    if s.editingTool == .freeCut {
      drawFreeCutCurtain(root,model:model,options:o,path:o.path)
      for (i,p) in o.path.enumerated(){marker(p,"\(i+1)","edit-anchor:\(i):\(o.pathGeneration):\(s.editingContextID)",color:o.selectedAnchor == i ? .white : .systemCyan)}
      for (a,b) in zip(o.path,o.path.dropFirst()) {root.addChildNode(SCNNode(geometry:geometry(.rod(from:a,to:b,r0:0.15,r1:0.15,sides:6),color:.systemCyan)))}
    }
    if [.cut,.freeCut].contains(s.editingTool),o.connectors {
      for (i,p) in o.keys.enumerated() {
        let name = "edit-key:\(i):\(o.keyGeneration):\(s.editingContextID)"
        var dimensions = o
        if let custom = o.keyOverrides[i] {
          dimensions.connectorType=custom.shape; dimensions.connectorHeight=custom.height; dimensions.connectorWidth=custom.width
          dimensions.connectorTop=custom.top; dimensions.connectorFlip=custom.flip; dimensions.rotate=custom.rotation; dimensions.connectorByAngle=custom.byAngle; dimensions.connectorAngle=custom.angle
        }
        let n = s.editingTool == .cut ? ModelEditing.plane(for:model,options:o).1 : ModelEditing.freeCutNormal(at:p,options:o)
        if let shape = try? ModelEditing.connector(at:p,normal:dimensions.connectorFlip ? -n:n,options:dimensions,clearance:0) {
          let guide = SCNNode(geometry:geometry(shape,color:.systemPurple)); guide.name=name; guide.opacity=0.35; guide.renderingOrder=85
          guide.geometry?.materials.forEach { $0.readsFromDepthBuffer=false; $0.writesToDepthBuffer=false }
          root.addChildNode(guide)
        }
        marker(p,"K\(i+1)",name,color:o.selectedAnchor == i ? .white:.systemPurple)
      }
    }
    if s.editingTool == .drill {
      let depth=o.penetrating && !o.limitedDepth ? length(bounds.size)+1:o.depth
      let shape=ModelEditing.orient(.rod(from:V3(0,0,-depth),to:V3(0,0,1),r0:o.diameter/2,r1:o.diameter/2,sides:max(3,min(128,o.edges))),point:o.point,normal:o.normal,rotation:o.rotate)
      let node=SCNNode(geometry:geometry(shape,color:.systemOrange));node.opacity=0.35;root.addChildNode(node)
      marker(o.point,"Hole","drill-origin",color:.systemOrange)
    }
  }

  func pick(_ event:NSEvent)->(UUID,Int,V3)? {
    let hits=hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue,.backFaceCulling:false])
    for hit in hits {
      guard let name=hit.node.name,name.hasPrefix("model:"),let id=UUID(uuidString:String(name.dropFirst(6))) else {continue}
      let p=hit.worldCoordinates
      let map=modelGeometryCache[id]?.sourceFaces
      let face=map?.indices.contains(hit.faceIndex)==true ? map![hit.faceIndex]:hit.faceIndex
      return (id,face,V3(Double(p.x),-Double(p.z),Double(p.y)))
    };return nil
  }
  override func mouseDown(with event: NSEvent) {
    guard let s = state, !s.busy else { return }
    window?.makeFirstResponder(self)
    if spacePressed {cancelToolGesture();cameraPanGesture=true;return}
    if leftShift(event.modifierFlags) {
      cancelToolGesture()
      cameraPointerGesture = true
      return
    }
    cameraPointerGesture = false
    suppressToolUntilMouseUp = false
    if s.workflow == .edit, s.editingPreview != nil {
      selectPreviewPart(event);updateOrbitPivot();cameraPointerGesture=true;return
    }
    if s.workflow == .edit,s.editingTool == .cut,s.editOptions.cutScope == "One area" {
      if s.tool == .editCutRegion {
        if let region=cutRegionUnderPointer(event,surfaceFallback:true) { s.selectCutRegion(region) }
        else { s.status="Click a closed cut contour or its intersected model area." }
        return
      }
    }
    if beginModelResize(event) {return}
    if beginCutterResize(event) {return}
    if beginAssemblyGizmoDrag(event) {return}
    if beginPlaneGizmoDrag(event) { return }
    if selectCutSurfaceArea(event) {return}
    if selectCutter(event) {return}
    if beginGizmoDrag(event) { NSCursor.closedHand.set(); return }
    painted = []
    s.paintStrokeActive=false
    s.assemblyLastPaintPoint=nil
    if s.workflow == .edit {
      let pt=convert(event.locationInWindow,from:nil)
      let hits=hitTest(pt,options:[.searchMode:SCNHitTestSearchMode.all.rawValue])
      for hit in hits {
        let name=hit.node.name ?? ""
        if name=="cut-origin" {
          guard let model=s.model else { return }
          let (point,_) = ModelEditing.plane(for:model,options:s.editOptions)
          movingCutOrigin=true;cutOriginContext=(model.id,s.editingContextID);editDragOrigin=point;editDragNormal=viewingDirection;return
        }
        let parts=name.split(separator:":")
        if parts.count==4,(parts[0]=="edit-anchor" || parts[0]=="edit-key"),let index=Int(parts[1]) {
          let key=parts[0]=="edit-key"
          guard let reference=s.editingPointReference(isKey:key,index:index),
            String(parts[2]) == reference.generation.uuidString,
            String(parts[3]) == reference.context.uuidString,
            let point=s.editingPoint(reference,selectedOnly:false) else { continue }
          editingDrag=reference;s.editOptions.selectedAnchor=index
          editDragOrigin=point;editDragNormal=viewingDirection
          return
        }
      }
      if s.editingTool == .cut,s.editOptions.cutScope == "One area",s.tool == .select,
        let region=cutRegionUnderPointer(event,surfaceFallback:false) { s.selectCutRegion(region);return }
      if s.tool == .editSketch {
        let point=pick(event)?.2 ?? editingPlanePoint(event,point:s.editOptions.point,normal:viewingDirection)
        if let point {
          if s.editingTool == .freeCut {s.addCutPoint(point,viewDirection:viewingDirection);editingDrag=s.editingPointReference(isKey:false,index:s.editOptions.path.count-1);editDragOrigin=point;editDragNormal=viewingDirection}
          else {cutSketchStart=point}
        }
        return
      }
      if [.editPick,.editPaint,.editAlign].contains(s.tool),let (id,face,p)=pick(event) {
        if s.tool != .editAlign, id != s.selected { s.selectModel(id) }
        s.editingPick(id:id,face:face,point:p,viewDirection:viewingDirection)
        painted.insert("\(id):\(face)");return
      }
    }
    if let (id, _, p) = pick(event) {
      if s.selected != id {s.selectModel(id,extend:event.modifierFlags.contains(.command))}
      if s.tool == .select {
        var selectedPart=false
        if [.assembly,.shapeCut].contains(s.editingTool),let (_,face,_)=pick(event){selectedPart=s.selectAssemblySurfacePart(id:id,face:face,point:p)}
        s.showTransformGizmo = !selectedPart
      }
      if s.tool == .move {
        dragID = id
        dragPoint = p
        dragHeight = p.z
        firstDrag = true
        return
      }
    }
    if s.tool == .select { updateOrbitPivot();cameraPointerGesture=true }
  }
  func planePoint(_ event: NSEvent) -> V3? {
    let pt = convert(event.locationInWindow, from: nil)
    let a = unprojectPoint(SCNVector3(pt.x, pt.y, 0))
    let b = unprojectPoint(SCNVector3(pt.x, pt.y, 1))
    let d = V3(Double(b.x - a.x), Double(b.y - a.y), Double(b.z - a.z))
    if abs(d.y) < 1e-8 { return nil }
    let k = (dragHeight - Double(a.y)) / d.y
    return V3(Double(a.x) + d.x * k, -Double(a.z) - d.z * k, dragHeight)
  }
  override func mouseDragged(with event: NSEvent) {
    if cameraPanGesture || spacePressed {panCamera(dx:event.deltaX,dy:event.deltaY);return}
    if modelResizeDrag != nil {continueModelResize(event);return}
    if cutterResizeDrag != nil {continueCutterResize(event);return}
    guard let s = state, !s.busy else { return }
    if leftShift(event.modifierFlags) {
      if !cameraPointerGesture { cancelToolGesture(); cameraPointerGesture = true }
      orbitCamera(dx: event.deltaX, dy: event.deltaY)
      return
    }
    if cameraPointerGesture { orbitCamera(dx:event.deltaX,dy:event.deltaY);return }
    if suppressToolUntilMouseUp { return }
    if s.editingPreview != nil { orbitCamera(dx:event.deltaX,dy:event.deltaY);return }
    if assemblyGizmoDrag != nil {continueAssemblyGizmoDrag(event);return}
    if planeGizmoDrag != nil { continuePlaneGizmoDrag(event); return }
    if gizmoDrag != nil { continueGizmoDrag(event); return }
    if s.tool == .editCutRegion { return }
    if s.workflow == .edit {
      if let reference=editingDrag,let origin=editDragOrigin,let p=editingPlanePoint(event,point:origin,normal:editDragNormal) {
        guard s.editingPoint(reference) != nil else { editingDrag=nil;return }
        var target=p
        if reference.isKey {
          if s.editingTool == .freeCut {target=ModelEditing.projectFreeCutKey(p,options:s.editOptions)}
          else if let model=s.model {let (_,n)=ModelEditing.plane(for:model,options:s.editOptions);target=p-n*simd_dot(p-origin,n)}
        }
        s.setEditingPoint(target,reference:reference)
        return
      }
      if movingCutOrigin,let origin=editDragOrigin,let p=editingPlanePoint(event,point:origin,normal:editDragNormal),let context=cutOriginContext,let model=s.model {
        let (_,normal)=ModelEditing.plane(for:model,options:s.editOptions)
        s.setCutPlane(point:p,normal:normal,context:context.1,modelID:context.0);return
      }
      if let start=cutSketchStart,let p=editingPlanePoint(event,point:start,normal:viewingDirection){s.sketchCut(from:start,to:p,viewDirection:viewingDirection);return}
      if s.tool == .editPaint,let(id,face,p)=pick(event),id==s.selected {
        let key="\(id):\(face)";if s.editingTool == .assembly || !painted.contains(key){painted.insert(key);s.editingPick(id:id,face:face,point:p,viewDirection:viewingDirection)};return
      }
    }
    if s.tool == .move, let id = dragID, let old = dragPoint, let p = planePoint(event) {
      s.dragModel(id, dx: p.x - old.x, dy: p.y - old.y, start: firstDrag)
      firstDrag = false
      dragPoint = p
      return
    }
    if s.tool == .select { super.mouseDragged(with: event) }
  }
  override func mouseUp(with event: NSEvent) {
    if cameraPanGesture || cameraPointerGesture || suppressToolUntilMouseUp || gizmoDrag != nil || planeGizmoDrag != nil || assemblyGizmoDrag != nil || cutterResizeDrag != nil || modelResizeDrag != nil {
      cancelToolGesture()
      cameraPointerGesture = false;cameraPanGesture=false
      suppressToolUntilMouseUp = false
      if state?.tool == .select || state?.editingPreview != nil { super.mouseUp(with: event) }
      return
    }
    state?.paintStrokeActive=false
    state?.assemblyLastPaintPoint=nil
    editingDrag=nil;cutSketchStart=nil;editDragOrigin=nil;movingCutOrigin=false
    dragID = nil
    dragPoint = nil
    firstDrag = true
    if state?.tool == .select || state?.editingPreview != nil { super.mouseUp(with: event) }
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 49 {
      spacePressed=true;suppressToolUntilMouseUp=true;cancelToolGesture();NSCursor.openHand.set();return
    }
    if event.keyCode == 53 {
      if state?.editingPreview != nil { state?.discardEditingPreview() }
      else { cancelToolGesture(); state?.setEditingInteraction(.select) }
      NSCursor.arrow.set()
    } else if event.charactersIgnoringModifiers?.lowercased() == "f", !event.modifierFlags.contains(.command) {
      focusSelection()
    } else if event.keyCode == 51, state?.editingPreview == nil { state?.deleteSelected() }
    else { super.keyDown(with:event) }
  }
}
