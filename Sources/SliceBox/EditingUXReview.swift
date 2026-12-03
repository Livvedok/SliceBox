// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import SwiftUI

@MainActor enum EditingUXReview {
  static func runIfRequested() {
    guard CommandLine.arguments.contains("--ux-review") else { return }
    do { try capture(); exit(0) } catch { fputs("UX review failed: \(error)\n",stderr); exit(1) }
  }
  static func capture() throws {
    let directory = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("dist/test-results/ux-review")
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let state = AppState()
    let mesh = try ModelEditing.fuse([
      .box(size:V3(34,26,8),center:V3(0,0,4)),
      .rod(from:V3(0,0,6),to:V3(0,0,40),r0:13,r1:10,sides:48)
    ])
    var model = EditorModel(name:"Enclosure.stl",mesh:mesh); model.transform.position = .zero
    state.project.models = [model]; state.selected = model.id; state.activateEditing(); state.chooseEditingTool(.cut)
    let host = NSHostingView(rootView:ContentView().environmentObject(state).preferredColorScheme(.dark))
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1440,height:900),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false; window.contentView = host
    window.title = "SliceBox UX review"; window.orderFront(nil)
    func settle() { host.layoutSubtreeIfNeeded(); RunLoop.current.run(until:Date().addingTimeInterval(0.3)); host.layoutSubtreeIfNeeded() }
    func viewport(_ view: NSView) -> ModelSceneView? {
      if let view = view as? ModelSceneView { return view }
      for child in view.subviews { if let result = viewport(child) { return result } }
      return nil
    }
    func save(_ name: String) throws {
      settle()
      let sceneView = viewport(host)
      var standIn: NSImageView?
      let wasHidden = sceneView?.isHidden ?? false
      if let view = sceneView, let parent = view.superview {
        let image = NSImageView(frame:view.frame)
        image.image = view.snapshot(); image.imageScaling = .scaleAxesIndependently
        parent.addSubview(image,positioned:.above,relativeTo:view)
        view.isHidden = true; standIn = image
      }
      defer { sceneView?.isHidden = wasHidden; standIn?.removeFromSuperview() }
      guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw SliceBoxError.message("Cannot capture the app's own content view") }
      host.cacheDisplay(in:host.bounds,to:bitmap)
      guard let png = bitmap.representation(using:.png,properties:[:]) else { throw SliceBoxError.message("Cannot encode review image") }
      try png.write(to:directory.appendingPathComponent(name+".png"))
      print("Rendered \(name)")
    }
    settle(); viewport(host)?.focusSelection(); try save("01-cut")
    state.editingPreview = try ModelEditing.run(tool:.cut,models:state.selectedModels,options:state.editOptions,flag:CancellationFlag())
    try save("02-result")
    state.editingPreviewMode = .compare; try save("03-compare")
    state.editingPreviewMode = .separated; state.selectedPreviewPart = 0; settle(); viewport(host)?.focusSelection(allPreview: true); try save("04-separated")
    state.chooseEditingTool(.part)
    state.project.models[0].editColors = try ModelEditing.segment(model.world,count:3,flag:CancellationFlag())
    state.sceneRevision += 1; try save("05-paint")
    window.setContentSize(NSSize(width:1120,height:730)); settle(); viewport(host)?.focusSelection(); try save("06-compact")
    window.setContentSize(NSSize(width:1440,height:900))
    state.chooseEditingTool(.cut); state.planeGizmoMode = .rotate
    settle(); viewport(host)?.focusSelection(); try save("07-plane-rotation")
    state.planeGizmoMode = .move; state.editOptions.connectors = true; state.refreshConnectors()
    try save("08-key-guides")
    state.editingPreview = try ModelEditing.run(tool:.cut,models:state.selectedModels,options:state.editOptions,flag:CancellationFlag())
    state.editingPreviewMode = .separated; state.previewSeparationTarget = .selected
    state.selectedPreviewPart = 0; state.setSelectedPreviewGap(12)
    state.selectedPreviewPart = 1; state.setSelectedPreviewGap(8)
    settle(); viewport(host)?.focusSelection(allPreview:true); try save("09-independent-parts")
    var figure=EditorModel(name:"Figure — local cut",mesh:try LocalPlaneCutTests.figure());figure.transform.position = .zero
    state.project.models=[figure];state.selected=figure.id;state.extraSelection=[]
    state.chooseEditingTool(.cut);state.editOptions.connectors=false
    state.editOptions.point=V3(0,0,12);state.editOptions.normal=V3(0,0,1)
    state.editOptions.cutScope="One area"
    for _ in 0..<10 { settle(); if state.cutSection != nil { break } }
    guard let section=state.cutSection,let region=section.region(at:V3(12,0,12)) else { throw SliceBoxError.message("Local-cut review contour missing") }
    state.selectCutRegion(region,sectionID:section.id);state.tool = .select
    settle();viewport(host)?.focusSelection();try save("10-hand-only-contour")
    _=state.setCutPlane(point:V3(0,0,13),normal:V3(0,0,1),context:state.editingContextID,modelID:figure.id)
    try save("11-moved-contour")
    state.editingPreview=try ModelEditing.run(tool:.cut,models:state.selectedModels,options:state.editOptions,flag:CancellationFlag())
    state.editingPreviewMode = .separated;state.previewSeparationTarget = .all;state.previewSeparation=8
    settle();viewport(host)?.focusSelection(allPreview:true);try save("12-local-cut-result")
    state.chooseEditingTool(.cut);state.editOptions.point=V3(0,0,12);state.updateCutContour()
    guard let right=state.cutSection?.region(at:V3(12,0,12)) else {throw SliceBoxError.message("Missing first sequence contour")}
    state.selectCutRegion(right);state.addCutPlane();state.editOptions.point=V3(0,0,16)
    guard let left=state.cutSection?.region(at:V3(-12,0,16)) else {throw SliceBoxError.message("Missing second sequence contour")}
    state.selectCutRegion(left);settle();viewport(host)?.focusSelection();try save("13-multi-plane-areas")
    state.editingPreview=try ModelEditing.runCutPlan(model:figure,steps:state.cutPlanSnapshots,flag:CancellationFlag())
    state.editingPreviewMode = .separated;state.previewSeparation=10
    settle();viewport(host)?.focusSelection(allPreview:true);try save("14-multi-plane-parts")
    state.camera = .top;settle();try save("15-top-view-separated")
    state.editingPreview=nil;state.project.models=[];state.selected=nil;state.cutPlanes=[];state.camera = .perspective
    try save("16-empty-editor")
    let broken=EditorModel(name:"Open mesh — missing lid",mesh:MeshRepairTests.openBox())
    state.project.models=[broken];state.selected=broken.id;state.activateEditing();state.chooseEditingTool(.repair)
    for _ in 0..<10 {settle();if state.repairAnalysis != nil {break}}
    viewport(host)?.focusSelection();try save("17-repair-diagnostics")
    state.editingPreview=try ModelEditing.run(tool:.repair,models:[broken],options:state.editOptions,flag:CancellationFlag())
    try save("18-repair-result")
    state.editOptions.repairMode="Rebuild solid";state.editOptions.repairResolution=0.5
    state.editingPreview=try ModelEditing.run(tool:.repair,models:[broken],options:state.editOptions,flag:CancellationFlag())
    try save("19-rebuild-result")
    state.editingPreview=nil;state.project.models=[figure];state.selected=figure.id;state.chooseEditingTool(.assembly)
    let plan=try AssemblyDetector.detect(figure.mesh,limit:4,flag:CancellationFlag())
    state.project.models[0].assemblyPlan=plan;state.assemblySelectedPart=plan.parts.first?.id;state.changed()
    settle();viewport(host)?.focusSelection();try save("20-assembly-proposals")
    state.planeGizmoMode = .rotate;try save("21-assembly-rotation")
    state.editingPreview=try AssemblyEngine.run(model:state.model!,options:state.editOptions,flag:CancellationFlag())
    state.editingPreviewMode = .separated;state.previewSeparation=8;try save("22-assembly-pins-result")
    state.editingPreview=nil;state.addAssemblyPart(.ellipsoid)
    if let p=state.assemblyPart {state.setAssemblyPart(p.id,modelID:figure.id,context:state.editingContextID){$0.center=V3(12,0,7);$0.size=V3(9,9,14)}}
    state.planeGizmoMode = .move;try save("23-assembly-shaped-cut")
    state.addAssemblyPart(.paint)
    state.editOptions.brushRadius=5
    if let face=figure.mesh.triangles.firstIndex(where:{$0.normal.z>0.9 && $0.center.z>29}) {
      state.assemblySurfacePick(id:figure.id,face:face,point:figure.mesh.triangles[face].center)
    }
    try save("24-assembly-paint")
    state.editingPreview=nil;state.assemblyDetectionOptions.sensitivity=0.95;try save("25-fine-detection-settings")
    state.assemblyDetectionOptions.sensitivity=0.2;try save("26-coarse-detection-settings")
    state.project.models=[figure];state.selected=figure.id;state.chooseEditingTool(.assembly)
    state.project.models[0].assemblyPlan=try AssemblyDetector.detect(figure.mesh,flag:CancellationFlag())
    state.assemblySelectedPart=nil;state.assemblyShowDetectionBoxes=true;state.changed();try save("27-fitted-boxes")
    state.assemblyShowDetectionBoxes=false;try save("28-fitted-boxes-hidden")
    let (loop,planes)=try MultiPlaneKeyTests.loopPlan()
    state.project.models=[loop];state.selected=loop.id;state.chooseEditingTool(.cut)
    state.cutPlanes=planes;state.activeCutPlane=0;state.editOptions=planes[0].options
    for i in planes.indices {
      state.selectCutPlane(i);state.refreshConnectors()
      let start=Date()
      while state.busy && Date().timeIntervalSince(start)<20 {settle()}
      if let error=state.error {throw SliceBoxError.message(error)}
    }
    settle();viewport(host)?.focusSelection();try save("29-joint-dependent-pin-guides")
    state.editingPreview=try ModelEditing.runCutPlan(model:loop,steps:state.cutPlanSnapshots,flag:CancellationFlag())
    state.editingPreviewMode = .separated;state.previewSeparation=12
    settle();viewport(host)?.focusSelection(allPreview:true);try save("30-joint-dependent-keyed-parts")
    let box=ShapeCutTests.part(.box,center:V3(20,0,0),size:V3(40,60,60))
    var sphere=ShapeCutTests.part(.ellipsoid,2,center:V3(-6,0,0),size:V3(24,18,22));sphere.rotation=V3(15,20,30)
    var shaped=ShapeCutTests.fixture([box,sphere]);shaped.name="Shape cutters.stl"
    state.editingPreview=nil;state.project.models=[shaped];state.selected=shaped.id;state.chooseEditingTool(.shapeCut)
    state.assemblySelectedPart=sphere.id;state.cutterHandleMode = .resize;state.cutterKeepProportions=false
    settle();viewport(host)?.focusSelection();try save("31-shape-cut-resize-handles")
    guard let view=viewport(host),let world=view.scene?.rootNode.childNode(withName:"world",recursively:false),
      let guides=world.childNode(withName:"editing-guides",recursively:false) ?? world.childNode(withName:"edit-guides",recursively:false) else {
      throw SliceBoxError.message("Missing shape-cut guide root")
    }
    let nodes=guides.childNodes.filter{($0.name ?? "").hasPrefix("cutter-resize:0:1:")}
    guard let handle=nodes.first else{throw SliceBoxError.message("Missing resize face handle")}
    let point=handle.position,screen=view.projectPoint(view.worldPoint(V3(Double(point.x),Double(point.y),Double(point.z))))
    let local=NSPoint(x:CGFloat(screen.x),y:CGFloat(screen.y)),location=view.convert(local,to:nil)
    func mouse(_ type:NSEvent.EventType,_ p:NSPoint,_ modifiers:NSEvent.ModifierFlags=[])->NSEvent {
      NSEvent.mouseEvent(with:type,location:p,modifierFlags:modifiers,timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:type == .leftMouseUp ? 0:1)!
    }
    let beforeSize=state.assemblyPart!.size
    view.mouseDown(with:mouse(.leftMouseDown,location))
    try EngineTests.check(view.cutterResizeDrag != nil,"Native viewport picks the visible face resize handle")
    view.mouseDragged(with:mouse(.leftMouseDragged,NSPoint(x:location.x+18,y:location.y)))
    view.mouseUp(with:mouse(.leftMouseUp,NSPoint(x:location.x+18,y:location.y)))
    let afterSize=state.assemblyPart!.size
    try EngineTests.check(abs(afterSize.x-beforeSize.x)>0.01 && afterSize.y==beforeSize.y && afterSize.z==beforeSize.z,"Dragging the native X face handle resizes only X when unlinked")
    state.undo();state.selected=shaped.id;state.assemblySelectedPart=sphere.id;state.cutterHandleMode = .resize;settle()
    try EngineTests.check(state.assemblyPart?.size==beforeSize,"One Undo restores an entire native cutter resize drag")
    // Test the actual Shift modifier path while a native resize is in flight.
    view.refreshEditingGuides()
    guard let fresh=view.scene?.rootNode.childNode(withName:"cutter-resize:0:1:\(shaped.id):\(state.editingContextID):\(sphere.id)",recursively:true) else{throw SliceBoxError.message("Missing resized face handle")}
    let q=fresh.position,projected=view.projectPoint(view.worldPoint(V3(Double(q.x),Double(q.y),Double(q.z))))
    let origin=view.convert(NSPoint(x:CGFloat(projected.x),y:CGFloat(projected.y)),to:nil),shift=NSEvent.ModifierFlags(rawValue:0x20002)
    view.mouseDown(with:mouse(.leftMouseDown,origin))
    let flags=NSEvent.keyEvent(with:.flagsChanged,location:origin,modifierFlags:shift,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:56)!
    view.flagsChanged(with:flags)
    try EngineTests.check(view.cutterResizeDrag != nil,"Holding Shift during a resize keeps the active handle instead of starting orbit")
    view.mouseDragged(with:mouse(.leftMouseDragged,NSPoint(x:origin.x+18,y:origin.y),shift))
    view.mouseUp(with:mouse(.leftMouseUp,NSPoint(x:origin.x+18,y:origin.y),shift))
    let uniform=state.assemblyPart!.size/beforeSize
    try EngineTests.check(abs(uniform.x-1)>0.001 && abs(uniform.x-uniform.y)<0.000001 && abs(uniform.x-uniform.z)<0.000001,"Shift plus the native face drag resizes proportionally")
    state.undo();state.selected=shaped.id;state.assemblySelectedPart=sphere.id;state.cutterHandleMode = .resize;settle()
    // Corner handles remain uniform even while independent-axis mode is active.
    view.refreshEditingGuides()
    let centerPoint=view.projectPoint(view.worldPoint(state.model!.transform.apply(state.assemblyPart!.center)))
    var corner:SCNNode?,greatest:Float = -1
    view.scene!.rootNode.enumerateChildNodes {node,_ in
      if (node.name ?? "").hasPrefix("cutter-resize:3:") {
        let p=node.position,q=view.projectPoint(view.worldPoint(V3(Double(p.x),Double(p.y),Double(p.z))))
        let d=(q.x-centerPoint.x)*(q.x-centerPoint.x)+(q.y-centerPoint.y)*(q.y-centerPoint.y)
        if Float(d)>greatest {greatest=Float(d);corner=node}
      }
    }
    guard let corner else{throw SliceBoxError.message("Missing uniform resize corner")}
    let cp=corner.position,cq=view.projectPoint(view.worldPoint(V3(Double(cp.x),Double(cp.y),Double(cp.z))))
    let cLocal=NSPoint(x:CGFloat(cq.x),y:CGFloat(cq.y)),cOrigin=view.convert(cLocal,to:nil)
    let radial=SIMD2<Double>(Double(cq.x-centerPoint.x),Double(cq.y-centerPoint.y)),direction=simd_normalize(radial)*18
    let cEnd=NSPoint(x:cOrigin.x+CGFloat(direction.x),y:cOrigin.y+CGFloat(direction.y))
    view.mouseDown(with:mouse(.leftMouseDown,cOrigin))
    try EngineTests.check(view.cutterResizeDrag?.axis==3,"Native viewport picks a uniform corner handle")
    view.mouseDragged(with:mouse(.leftMouseDragged,cEnd));view.mouseUp(with:mouse(.leftMouseUp,cEnd))
    let cornerScale=state.assemblyPart!.size/beforeSize
    try EngineTests.check(cornerScale.x>1 && abs(cornerScale.x-cornerScale.y)<0.000001 && abs(cornerScale.x-cornerScale.z)<0.000001,"Dragging a white corner uniformly scales every dimension")
    state.undo();state.selected=shaped.id;state.assemblySelectedPart=sphere.id;state.cutterHandleMode = .resize;settle()
    state.cutterKeepProportions=true;state.resizeCutter(sphere.id,axis:1,value:14)
    settle();try save("32-shaped-cutter-linked-dimensions")
    for p in state.model!.assemblyPlan!.parts {state.assemblySelectedPart=p.id;state.refreshAssemblyPins();let start=Date();while state.busy && Date().timeIntervalSince(start)<20 {settle()};if let error=state.error {throw SliceBoxError.message(error)}}
    state.editingPreview=try ShapeCutEngine.run(model:state.model!,options:state.editOptions,flag:CancellationFlag())
    state.editingPreviewMode = .separated;state.previewSeparation=12
    settle();view.focusSelection(allPreview:true);try save("33-shape-plan-keyed-results")
    let orientation=view.pointOfView!.simdOrientation
    view.panCamera(dx:65,dy:25);view.zoomCamera(0.1);view.updateOrbitPivot()
    try EngineTests.check(view.pointOfView!.simdOrientation==orientation && length(view.cameraPanOffset)>0,"Native view preserves pan pivot and orientation through zoom")
    try save("34-panned-camera-pivot")
    var resizeModel=EditorModel(name:"Selected model.stl",mesh:.box(size:V3(26,18,36),center:V3(4,0,18)))
    resizeModel.transform=Transform(position:V3(12,9,0),rotation:V3(15,22,10),scale:1.1)
    state.editingPreview=nil;state.project.models=[resizeModel];state.selected=resizeModel.id;state.chooseEditingTool(.mirror)
    state.selectViewportObject(.model);state.selectViewportMode(.resize)
    settle();view.focusSelection();try save("35-viewport-model-resize-no-box")
    let modelPivot=view.projectPoint(view.worldPoint(resizeModel.transform.apply(resizeModel.mesh.bounds.center)))
    var modelHandle:SCNNode?,modelDistance:Float = -1
    view.scene!.rootNode.enumerateChildNodes{node,_ in
      if (node.name ?? "").hasPrefix("model-resize:") {
        let p=node.position,q=view.projectPoint(view.worldPoint(V3(Double(p.x),Double(p.y),Double(p.z))))
        let distance=Float((q.x-modelPivot.x)*(q.x-modelPivot.x)+(q.y-modelPivot.y)*(q.y-modelPivot.y))
        if distance>modelDistance {modelDistance=distance;modelHandle=node}
      }
    }
    guard let modelHandle else{throw SliceBoxError.message("Missing viewport model resize grip")}
    let m=modelHandle.position,mq=view.projectPoint(view.worldPoint(V3(Double(m.x),Double(m.y),Double(m.z))))
    let mOrigin=view.convert(NSPoint(x:CGFloat(mq.x),y:CGFloat(mq.y)),to:nil),mDirection=simd_normalize(SIMD2(Double(mq.x-modelPivot.x),Double(mq.y-modelPivot.y)))*18
    let mEnd=NSPoint(x:mOrigin.x+CGFloat(mDirection.x),y:mOrigin.y+CGFloat(mDirection.y))
    view.mouseDown(with:mouse(.leftMouseDown,mOrigin))
    try EngineTests.check(view.modelResizeDrag != nil,"The viewport's Resize control activates model grips")
    view.mouseDragged(with:mouse(.leftMouseDragged,mEnd));view.mouseUp(with:mouse(.leftMouseUp,mEnd))
    try EngineTests.check(state.model!.transform.scale>resizeModel.transform.scale,"Dragging the native model grip resizes the selected model")
    try EngineTests.check(length(state.model!.transform.apply(resizeModel.mesh.bounds.center)-resizeModel.transform.apply(resizeModel.mesh.bounds.center))<0.00001,"Model resizing preserves its center")
    try MeshAudit.checked(state.model!.world)
    state.undo();try EngineTests.check(state.model?.transform==resizeModel.transform,"One Undo restores the native model resize")
    try BeginnerUXTests.run()
    var scoped=EditorModel(name:"Choose cut areas.stl",mesh:try LocalPlaneCutTests.figure());scoped.transform.position = .zero
    let scopedCutter=ShapeCutTests.part(.box,center:V3(0,0,-10),size:V3(80,80,44),pins:false)
    scoped.assemblyPlan=AssemblyPlan(sourceFaces:scoped.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(scoped.mesh),parts:[scopedCutter])
    state.project.models=[scoped];state.selected=scoped.id;state.chooseEditingTool(.shapeCut);state.assemblySelectedPart=scopedCutter.id;state.cutterHandleMode = .move
    func waitSurface()throws {
      let start=Date();while state.cutSurfacePreparing && Date().timeIntervalSince(start)<20{settle()}
      guard state.cutSurfacePreview?.surface.areas.count==3 else{throw SliceBoxError.message("Missing live surface areas: \(state.cutSurfaceError ?? "no result")")}
    }
    try waitSurface();view.focusSelection();try save("40-shape-live-cut-areas")
    state.setSurfaceAreaReferences([]);settle();try waitSurface()
    let surfacePreview=state.cutSurfacePreview!,rightArea=surfacePreview.surface.areas.max{$0.seed.x<$1.seed.x}!
    // Exercise actual SceneKit picking on a numbered interface, then a second area.
    view.refreshEditingGuides()
    let cutScreen=view.projectPoint(view.worldPoint(scoped.transform.apply(rightArea.seed))),cutPointer=view.convert(NSPoint(x:CGFloat(cutScreen.x),y:CGFloat(cutScreen.y)),to:nil)
    try EngineTests.check(view.selectCutSurfaceArea(mouse(.leftMouseDown,cutPointer)),"Native viewport picks an actual cut surface")
    try EngineTests.check(state.surfaceAreaReferences?.count==1 && state.cutSurfacePreview?.id==surfacePreview.id,"Picking an area preserves cached live highlight identity")
    let leftArea=surfacePreview.surface.areas.min{$0.seed.x<$1.seed.x}!
    state.toggleSurfaceArea(leftArea.index,previewID:surfacePreview.id);try save("41-shape-two-selected-areas")
    state.chooseEditingTool(.freeCut);state.editOptions.point=V3(0,0,12);state.editOptions.normal=V3(0,1,0);state.editOptions.path=[V3(-20,0,12),V3(20,0,12)]
    try waitSurface();try save("42-open-free-path-live-areas")
    let free=state.cutSurfacePreview!,freeRight=free.surface.areas.max{$0.seed.x<$1.seed.x}!
    state.setSurfaceAreaReferences([freeRight.reference(count:3)]);try save("43-free-cut-selected-area")
    state.chooseEditingTool(.cut);state.cutPlanes=[CutPlaneStep(options:state.editOptions),CutPlaneStep(options:state.editOptions)];state.clearCutPlanes();try save("44-empty-plane-plan")
    state.project.models=[scoped];state.selected=scoped.id;state.chooseEditingTool(.freeCut)
    state.editOptions.point=V3(0,0,16);state.editOptions.normal=V3(0,1,0)
    state.editOptions.path=[V3(-4,0,8),V3(4,0,8),V3(4,0,20),V3(-4,0,20),V3(-4,0,8)]
    let wait=Date();while state.cutSurfacePreparing && Date().timeIntervalSince(wait)<15{settle()}
    try EngineTests.check(state.cutSurfacePreview?.surface.areas.isEmpty==false,"Closed path keeps highlighted cut areas")
    view.focusSelection();try save("45-closed-free-path-curtain-and-areas")
    try EngineTests.check(view.scene?.rootNode.childNode(withName:"free-cut-curtain",recursively:true) != nil,"Closed path keeps a cutting plane in the viewport")
    state.editOptions.path=[V3(-4,0,8)];settle()
    let draftPoint=view.projectPoint(view.worldPoint(V3(4,0,18))),pointer=view.convert(NSPoint(x:CGFloat(draftPoint.x),y:CGFloat(draftPoint.y)),to:nil)
    view.mouseMoved(with:mouse(.mouseMoved,pointer))
    try EngineTests.check(view.scene?.rootNode.childNode(withName:"hover-feedback",recursively:true)?.childNode(withName:"free-cut-curtain",recursively:true) != nil,"Moving the pointer after the first anchor shows a draft plane")
    try save("46-draft-free-path-plane")
    try CutSurfaceTests.stateChecks()
    window.orderOut(nil)
    // Render both endpoints of every operation's animation, not only its title.
    let allGuides=ModelEditTool.allCases.map(OperationGuide.tool)
    for batch in 0..<2 {for phase in [0.0,1.0] {
      let group=Array(allGuides.dropFirst(batch*8).prefix(8))
      let gallery=VStack(spacing:12){ForEach(0..<2,id:\.self){row in HStack(alignment:.top,spacing:12){ForEach(Array(group.dropFirst(row*4).prefix(4))){guide in AnimatedOperationCard(guide:guide,progressOverride:phase)}}}}
        .padding(18).frame(width:1240,height:730,alignment:.top).background(Palette.background)
      let guideHost=NSHostingView(rootView:gallery),guideWindow=NSWindow(contentRect:NSRect(x:0,y:0,width:1240,height:730),styleMask:[.titled],backing:.buffered,defer:false)
      guideWindow.isReleasedWhenClosed=false;guideWindow.contentView=guideHost;guideWindow.orderFront(nil)
      guideHost.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date().addingTimeInterval(0.25))
      guard let bitmap=guideHost.bitmapImageRepForCachingDisplay(in:guideHost.bounds) else{throw SliceBoxError.message("Cannot capture operation guide gallery")}
      guideHost.cacheDisplay(in:guideHost.bounds,to:bitmap)
      guard let png=bitmap.representation(using:.png,properties:[:]) else{throw SliceBoxError.message("Cannot encode operation guide gallery")}
      let name="\(36+batch*2+Int(phase))-operation-guides-\(batch+1)-\(phase==0 ? "before":"after")"
      try png.write(to:directory.appendingPathComponent(name+".png"));print("Rendered \(name)");guideWindow.orderOut(nil)
    }}
    print("PASS: forty-six native review states, live surface picking and multi-area highlights, all operation animation endpoints, contextual controls and cutter/model resize interactions verified")
  }
}
