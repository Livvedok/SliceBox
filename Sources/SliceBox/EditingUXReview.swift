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
    window.orderOut(nil)
    print("PASS: thirty native SwiftUI/SceneKit review states rendered")
  }
}
