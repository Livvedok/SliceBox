// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import simd
import SwiftUI
import SceneKit

@MainActor enum HighPolyEditingTests {
  static func runIfRequested() {
    guard let i=CommandLine.arguments.firstIndex(of:"--highpoly-test"),i+1<CommandLine.arguments.count else { return }
    do { try run(path:CommandLine.arguments[i+1]);exit(0) }
    catch { fputs("High-poly test failed: \(error)\n",stderr);exit(1) }
  }
  static func run(path: String) throws {
    let args=CommandLine.arguments
    let output: URL
    if let i=args.firstIndex(of:"--highpoly-output"),i+1<args.count { output=URL(fileURLWithPath:args[i+1]) }
    else { output=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("dist/test-results/highpoly/app") }
    try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    var records=[[String:Any]]()
    func measure(_ name: String,_ action: () throws -> [String:Any]) throws {
      let start=Date()
      var record: [String:Any]=["stage":name]
      do { record.merge(try action()) { _,b in b };record["passed"]=true }
      catch { record["passed"]=false;record["error"]=error.localizedDescription }
      record["seconds"]=Date().timeIntervalSince(start);records.append(record)
      let data=try JSONSerialization.data(withJSONObject:records,options:[.prettyPrinted,.sortedKeys])
      try data.write(to:output.appendingPathComponent("timings.json"),options:.atomic)
      print(String(data:try JSONSerialization.data(withJSONObject:record,options:.sortedKeys),encoding:.utf8)!);fflush(stdout)
    }
    var mesh=Mesh(triangles:[])
    try measure("import") { mesh=try STL.read(URL(fileURLWithPath:path));return ["triangles":mesh.triangles.count] }
    guard !mesh.triangles.isEmpty else { throw SliceBoxError.message("Cannot load benchmark model") }
    try measure("input-audit") {
      let audit=MeshAudit(mesh)
      return ["valid":audit.valid,"nonManifoldVertices":audit.nonManifoldVertices,"duplicateFaces":audit.duplicateFaces,"boundaryEdges":audit.boundaryEdges]
    }
    var model=EditorModel(name:"High-poly fixture",mesh:mesh);model.transform.position = .zero
    let b=mesh.bounds
    var sourceMesh=mesh
    try measure("normalize") {
      sourceMesh=try NativeSolid(mesh).mesh();try MeshAudit.checked(sourceMesh)
      let drift=abs(sourceMesh.volume-mesh.volume)/max(1,mesh.volume)
      guard drift<0.0001 else { throw SliceBoxError.message("Topology repair changed model volume beyond the regression bound") }
      return ["triangles":sourceMesh.triangles.count,"relativeVolumeChange":drift]
    }
    var source: CutContourSource?
    try measure("contour-source") { source=CutContourSource(model:model,mesh:sourceMesh);return [:] }
    if let source {
      try measure("live-contours-20") {
        var times=[Double](),areas=0
        for step in 0..<20 {
          let p=V3(b.center.x,b.center.y,b.min.z+b.size.z*(0.25+Double(step)*0.025))
          let start=Date();let section=try PlaneSection.build(mesh:source.mesh,tree:source.tree,point:p,normal:V3(0,0,1))
          times.append(Date().timeIntervalSince(start));areas += section.regions.count
        }
        return ["maximumStepSeconds":times.max()!,"meanStepSeconds":times.reduce(0,+)/Double(times.count),"totalRegions":areas]
      }
    }
    var base=EditOptions();base.point=b.center;base.normal=V3(0,0,1);base.planeSize=length(b.size)*2;base.precision=1.5
    var cases=[(String,ModelEditTool,EditOptions,[EditorModel])] ()
    for fraction in [0.25,0.5,0.7] {
      var o=base;o.point.z=b.min.z+b.size.z*fraction
      cases.append(("plane-\(fraction)",.cut,o,[model]))
    }
    for axis in 0..<2 { var o=base;o.normal = .zero;o.normal[axis]=1;cases.append(("plane-axis-\(axis)",.cut,o,[model])) }
    if let region=try PlaneSection.build(mesh:sourceMesh,point:b.center,normal:V3(0,0,1)).regions.min(by: { $0.area<$1.area }) {
      let (options,_)=try LocalPlaneCutTests.options(model:model,point:b.center,normal:V3(0,0,1),target:region.interior)
      cases.append(("local-area-cut",.cut,options,[model]))
    }
    var extra=EditorModel(name:"Boolean probe",mesh:.box(size:b.size*0.25,center:b.center));extra.transform.position = .zero
    for tool in ModelEditTool.allCases where tool != .cut {
      var o=base;var models=[model]
      switch tool {
      case .assembly,.shapeCut:
        var p=AssemblyPart(name:"Part 1",label:1);p.kind = .box;p.pins=false;p.center=b.center+V3(b.size.x*0.3,0,0);p.size=b.size*0.8
        var plan=AssemblyPlan(sourceFaces:model.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(model.mesh));plan.parts=[p]
        var assembly=model;assembly.assemblyPlan=plan;models=[assembly]
      case .copy:o.count=2
      case .align,.combine:var other=model;other.id=UUID();other.transform.position.x=b.size.x+10;models.append(other)
      case .boolean:models.append(extra);o.booleanMode="Difference"
      case .drill:o.point=b.center;o.diameter=5;o.penetrating=true
      case .label:o.point=V3(b.center.x,b.center.y,b.max.z-0.5);o.labelDepth=2;o.labelWidth=10
      case .freeCut:o.normal=V3(0,1,0);o.path=[b.center-V3(b.size.x,0,0),b.center+V3(b.size.x,0,0)]
      case .part:model.editColors=try ModelEditing.segment(model.world,count:3,flag:CancellationFlag());models=[model]
      default:break
      }
      cases.append((tool.rawValue,tool,o,models))
    }
    var hollowed: Mesh?
    for (index,item) in cases.enumerated() {
      let (name,tool,o,models)=item
      try measure(name) {
        var targets=models
        if tool == .fill,let hollowed { var target=model;target.mesh=hollowed;targets=[target] }
        let result=try ModelEditing.run(tool:tool,models:targets,options:o,flag:CancellationFlag())
        if tool == .hollow { hollowed=result.meshes.first }
        for (i,mesh) in result.meshes.enumerated() { try STL.write(mesh,to:output.appendingPathComponent("case-\(index)-\(i).stl")) }
        return ["objects":result.meshes.count,"triangles":result.meshes.reduce(0) { $0+$1.triangles.count }]
      }
    }
    try measure("multi-plane-scoped-cut") {
      var steps=[CutPlaneStep](),sections=[(PlaneSection,Int)]()
      for dz in [0.0,5.0] {
        let point=b.center+V3(0,0,dz)
        let section=try PlaneSection.build(mesh:sourceMesh,point:point,normal:V3(0,0,1))
        guard let area=section.regions.min(by:{$0.area<$1.area}) else {throw SliceBoxError.message("Missing benchmark cut contour")}
        let (o,_)=try LocalPlaneCutTests.options(model:model,point:point,normal:V3(0,0,1),target:area.interior)
        steps.append(CutPlaneStep(options:o));sections.append((section,area.index))
      }
      let result=try ModelEditing.runCutPlan(model:model,steps:steps,flag:CancellationFlag())
      let trees=result.meshes.map{BVH($0.triangles)}
      for (section,selected) in sections {for area in section.regions where area.index != selected {
        guard trees.contains(where:{$0.contains(area.interior+section.normal*0.02) && $0.contains(area.interior-section.normal*0.02)}) else {throw SliceBoxError.message("A protected contour was split by the multi-plane operation")}
      }}
      for (i,mesh) in result.meshes.enumerated(){try STL.write(mesh,to:output.appendingPathComponent("sequence-\(i).stl"))}
      return ["planes":steps.count,"objects":result.meshes.count,"protectedContoursIntact":true]
    }
    try measure("background-pin-placement") {
      let state=AppState();state.project.models=[model];state.selected=model.id;state.activateEditing();state.chooseEditingTool(.cut)
      state.editOptions.point=b.center;state.editOptions.connectorWidth=2;state.editOptions.connectorHeight=2
      let start=Date();state.refreshConnectors();let entry=Date().timeIntervalSince(start)
      guard state.busy else { throw SliceBoxError.message("Dense pin placement did not use the background path") }
      var ticks=0,worst=0.0
      while state.busy && Date().timeIntervalSince(start)<60 {
        let tick=Date();RunLoop.current.run(until:Date().addingTimeInterval(0.01));worst=max(worst,Date().timeIntervalSince(tick));ticks+=1
      }
      guard !state.busy,state.error==nil,!state.editOptions.keys.isEmpty,entry<0.1,worst<0.25 else { state.cancelFlag.cancel();throw SliceBoxError.message("Pin placement blocked the UI, failed, or timed out: \(state.error ?? state.status)") }
      return ["entrySeconds":entry,"worstMainLoopTickSeconds":worst,"mainLoopTicks":ticks,"pins":state.editOptions.keys.count]
    }
    if args.contains("--highpoly-review") {
      try measure("native-viewport") { try review(model:model,source:source,output:output) }
    }
    try measure("cancel-background-pins") {
      let state=AppState();state.project.models=[model];state.selected=model.id;state.activateEditing();state.chooseEditingTool(.cut)
      let original=state.editOptions
      state.refreshConnectors();state.cancelFlag.cancel()
      let start=Date()
      while state.busy && Date().timeIntervalSince(start)<10 { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
      guard !state.busy,state.editOptions==original,state.error==nil else { throw SliceBoxError.message("Cancelled pins changed settings or failed to stop") }
      return ["originalPreserved":true]
    }
    guard records.allSatisfy({ $0["passed"] as? Bool == true }) else { throw SliceBoxError.message("One or more high-poly checks failed; see timings.json") }
  }
  nonisolated static func subdivide(_ mesh: Mesh) -> Mesh {
    Mesh(triangles:mesh.triangles.flatMap { t -> [Triangle] in
      let ab=(t.a+t.b)/2,bc=(t.b+t.c)/2,ca=(t.c+t.a)/2
      return [Triangle(a:t.a,b:ab,c:ca),Triangle(a:ab,b:t.b,c:bc),Triangle(a:ca,b:bc,c:t.c),Triangle(a:ab,b:bc,c:ca)]
    })
  }
  nonisolated static func geometry(_ run: EditingFixTests.Runner) throws {
    let face=Triangle(a:.zero,b:V3(1,0,0),c:V3(0,1,0))
    for count in 13...31 {
      let tree=BVH(Array(repeating:face,count:count))
      try EngineTests.check(tree.hit(V3(0.2,0.2,1),V3(0,0,-1),limit:2) != nil,"Spatial BVH terminates with identical centroids at every leaf boundary")
    }
    let first=Mesh.box(size:V3(10,10,10),center:V3(5,5,5)),second=Mesh.box(size:V3(10,10,10),center:V3(-5,-5,-5))
    let tangent=Mesh(triangles:first.triangles+second.triangles)
    try EngineTests.check(!MeshAudit(tangent).valid,"Touching fans are detected before repair")
    let separated=try NativeSolid(tangent).mesh()
    try MeshAudit.checked(separated)
    let originals=tangent.triangles.flatMap(\.vertices)
    try EngineTests.check(separated.triangles.flatMap(\.vertices).allSatisfy { p in originals.contains { length($0-p)<0.000801 } },"Export fan separation stays within its submicron bound")
    var model=EditorModel(name:"Point-touching shells",mesh:tangent);model.transform.position = .zero
    _ = try run(.mirror,EditOptions(),[model])
    var dense=Mesh.box(size:V3(20,20,20),center:V3(0,0,10))
    for _ in 0..<7 { dense=subdivide(dense) }
    var high=EditorModel(name:"196608 triangle fixture",mesh:dense);high.transform.position = .zero
    var options=EditOptions();options.point=V3(0,0,10)
    let result=try run(.cut,options,[high])
    try EngineTests.check(result.meshes.count==2 && abs(result.meshes.reduce(0) { $0+$1.volume }-dense.volume)<0.01,"High-density cuts preserve volume")
    print("PASS: bounded coincident-fan repair, dense-model cuts and BVH partition termination")
  }
  static func review(model: EditorModel,source: CutContourSource?,output: URL) throws -> [String:Any] {
    let state=AppState();state.project.models=[model];state.selected=model.id;state.cutContourSource=source
    state.activateEditing();state.chooseEditingTool(.cut)
    state.editOptions.point=model.mesh.bounds.center
    let host=NSHostingView(rootView:ContentView().environmentObject(state).preferredColorScheme(.dark))
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1440,height:900),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false;window.contentView=host;window.orderFront(nil)
    defer { window.orderOut(nil) }
    func settle() { host.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date().addingTimeInterval(0.03));host.layoutSubtreeIfNeeded() }
    func viewport(_ node: NSView) -> ModelSceneView? {
      if let v=node as? ModelSceneView { return v }
      for child in node.subviews { if let v=viewport(child) { return v } };return nil
    }
    settle();guard let view=viewport(host) else { throw SliceBoxError.message("Missing high-poly viewport") }
    view.focusSelection();settle()
    var timings=[Double]()
    for i in 0..<12 {
      let start=Date();var point=model.mesh.bounds.center;point.z+=Double(i)*0.1
      state.setCutPlane(point:point,normal:V3(0,0,1),context:state.editingContextID,modelID:model.id)
      settle();timings.append(Date().timeIntervalSince(start))
    }
    guard let png=view.snapshot().tiffRepresentation,let bitmap=NSBitmapImageRep(data:png),let image=bitmap.representation(using:.png,properties:[:]) else { throw SliceBoxError.message("Cannot capture high-poly viewport") }
    try image.write(to:output.appendingPathComponent("highpoly-live-contour.png"))
    return ["planeMoves":timings.count,"worstFrameSeconds":timings.max()!,"meanFrameSeconds":timings.reduce(0,+)/Double(timings.count),"sceneTriangles":model.mesh.triangles.count]
  }
}
