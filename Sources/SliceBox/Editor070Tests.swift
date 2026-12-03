// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum Editor070Tests {
  static func geometry(_ run: (EditorModel,[CutPlaneStep]) throws -> EditingResult) throws {
    try MultiPlaneKeyTests.geometry(run)
    var model=EditorModel(name:"Multi-plane box",mesh:.box(size:V3(20,20,20),center:V3(0,0,10)));model.transform.position = .zero
    var a=EditOptions();a.point=V3(0,0,10)
    var b=a;b.normal=V3(1,0,0)
    var c=a;c.normal=V3(0,1,0)
    let two=try run(model,[CutPlaneStep(options:a),CutPlaneStep(options:b)])
    try EngineTests.check(two.meshes.count==4 && abs(two.meshes.reduce(0){$0+$1.volume}-8000)<0.01,"Two perpendicular planes make four closed parts with preserved volume")
    let three=try run(model,[a,b,c].map {CutPlaneStep(options:$0)})
    try EngineTests.check(three.meshes.count==8,"Three planes produce eight independent pieces")
    var figure=EditorModel(name:"Two selected wrists",mesh:try LocalPlaneCutTests.figure());figure.transform.position = .zero
    let (right,_)=try LocalPlaneCutTests.options(model:figure,point:V3(0,0,12),normal:V3(0,0,1),target:V3(12,0,12))
    let (left,_)=try LocalPlaneCutTests.options(model:figure,point:V3(0,0,16),normal:V3(0,0,1),target:V3(-12,0,16))
    let local=try run(figure,[CutPlaneStep(options:right),CutPlaneStep(options:left)])
    try EngineTests.check(local.meshes.count==3 && abs(local.meshes.reduce(0){$0+$1.volume}-figure.mesh.volume)<0.01,"Two individually scoped planes detach only the selected wrists")
    let torsoProbe=Mesh.box(size:V3(6,6,8),center:V3(0,0,14))
    let body=local.meshes.max { $0.volume<$1.volume }!
    let torsoVolume=try NativeSolid(body).boolean(NativeSolid(torsoProbe),2).volume
    try EngineTests.check(abs(torsoVolume-torsoProbe.volume)<0.01,"Unselected torso remains joined across both planes")
    var keyed=a;keyed.connectors=true;keyed.connectorWidth=2;keyed.connectorHeight=2;keyed.connectorCount=1
    _=try run(model,[CutPlaneStep(options:keyed),CutPlaneStep(options:b)])
    model.transform.position=V3(30,20,5);model.transform.rotation=V3(10,20,30)
    a.point=model.transform.apply(V3(0,0,10));a.normal=unit(model.transform.matrix*V3(0,0,1))
    b.point=a.point;b.normal=unit(model.transform.matrix*V3(1,0,0))
    let moved=try run(model,[CutPlaneStep(options:a),CutPlaneStep(options:b)])
    try EngineTests.check(moved.meshes.count==4 && abs(moved.meshes.reduce(0){$0+$1.volume}-8000)<0.01,"Multi-plane cuts respect transformed model coordinates")
    let cancelled=CancellationFlag();cancelled.cancel()
    try EngineTests.rejects("Cancelled cut sequence") { _=try ModelEditing.runCutPlan(model:figure,steps:[CutPlaneStep(options:right),CutPlaneStep(options:left)],flag:cancelled) }
    var invalid=left;invalid.cutRegionSeedLocal=nil
    try EngineTests.rejects("Invalid second plane") { _=try ModelEditing.runCutPlan(model:figure,steps:[CutPlaneStep(options:right),CutPlaneStep(options:invalid)],flag:CancellationFlag()) }
    print("PASS: multi-plane partitions, scoped wrists, protected torso, keys, transforms and cancelled/invalid sequences")
  }
  @MainActor static func stateChecks() throws {
    let state=AppState();var model=EditorModel(name:"Editor state",mesh:try LocalPlaneCutTests.figure());model.transform.position = .zero
    state.project.models=[model];state.selected=model.id;state.activateEditing();state.chooseEditingTool(.cut)
    state.cutContourSource=CutContourSource(model:model,mesh:try NativeSolid(model.world).mesh())
    state.editOptions.point=V3(0,0,12);state.updateCutContour()
    state.selectCutRegion(state.cutSection!.region(at:V3(12,0,12))!)
    let first=state.editOptions;state.addCutPlane()
    try EngineTests.check(state.cutPlanes.count==2 && state.activeCutPlane==1,"Adding a plane keeps the first scoped area")
    try EngineTests.check(state.tool == .select && !state.showTransformGizmo,"A new plane exposes plane handles before the user picks its area")
    state.selectCutPlane(0)
    try EngineTests.check(state.editOptions==first,"Switching plane restores its complete settings")
    state.selectCutPlane(1);state.editOptions.point=V3(0,0,16)
    state.selectCutRegion(state.cutSection!.region(at:V3(-12,0,16))!)
    let result=try ModelEditing.runCutPlan(model:model,steps:state.cutPlanSnapshots,flag:CancellationFlag())
    state.commitEditing(result);try EngineTests.check(state.project.models.count==3,"A complete sequence commits all parts together")
    state.undo();try EngineTests.check(state.project.models.count==1 && state.project.models[0].id==model.id,"One Undo restores the original after multiple planes")
    state.redo();try EngineTests.check(state.project.models.count==3,"One Redo restores the complete cut sequence")
    state.undo();state.selected=model.id;state.chooseEditingTool(.cut)
    let view=ModelSceneView(frame:NSRect(x:0,y:0,width:800,height:600));view.state=state;view.scene=SCNScene()
    let world=SCNNode();world.name="world";world.eulerAngles.x = -.pi/2;view.scene!.rootNode.addChildNode(world)
    let camera=SCNNode();camera.camera=SCNCamera();view.scene!.rootNode.addChildNode(camera);view.pointOfView=camera
    view.setupCamera();view.rebuild();view.orbitCamera(dx:30,dy:15)
    let orientation=camera.simdOrientation,position=camera.simdPosition
    state.editingPreview=result;state.editingPreviewMode = .separated;state.previewSeparation=20
    view.refreshEditingGuides();view.updateOrbitPivot()
    func sameRotation(_ a:simd_quatf,_ b:simd_quatf)->Bool {min(simd_length(a.vector-b.vector),simd_length(a.vector+b.vector))<0.000001}
    try EngineTests.check(sameRotation(camera.simdOrientation,orientation) && simd_length(camera.simdPosition-position)<0.00001,"Separate preview preserves camera orientation and position")
    view.focusSelection(allPreview:true)
    try EngineTests.check(sameRotation(camera.simdOrientation,orientation),"Explicit focus preserves camera roll and viewing direction")
    for preset in CameraPreset.allCases {
      state.camera=preset;view.setupCamera()
      let transform=camera.simdTransform
      let presetOrientation=camera.simdOrientation
      for mode in EditingPreviewMode.allCases {
        state.editingPreviewMode=mode;view.refreshEditingGuides();view.updateOrbitPivot()
        try EngineTests.check(simd_length(camera.simdTransform.columns.3-transform.columns.3)<0.00001 && sameRotation(camera.simdOrientation,presetOrientation),"Every preview mode preserves every camera preset")
      }
    }
    state.camera = .perspective;view.setupCamera()
    state.selectedPreviewPart=1;view.updateOrbitPivot()
    let pivot=view.worldPoint(view.orbitPivot())
    let target=view.defaultCameraController.target
    try EngineTests.check(target.x==pivot.x && target.y==pivot.y && target.z==pivot.z,"Orbit locks to the selected preview part")
    state.editingPreview=nil;state.tool = .editSketch
    let before=camera.simdPosition
    let wheel=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:3,wheel2:0,wheel3:0)!
    view.scrollWheel(with:NSEvent(cgEvent:wheel)!)
    try EngineTests.check(camera.simdPosition != before && state.tool == .editSketch,"Unmodified mouse wheel zooms while an editing tool is active")
    for _ in 0..<100 {view.orbitCamera(dx:8,dy:100)}
    let up=simd_act(camera.simdOrientation,SIMD3<Float>(0,1,0))
    try EngineTests.check(up.y>0,"Orbit pitch clamp prevents upside-down camera views")
    let dir=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("slicebox-export-"+UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
    try STLExport.parts(meshes:result.meshes,names:["../../hand","torso","hand"],to:dir,flag:CancellationFlag())
    let files=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
    try EngineTests.check(files.count==3 && files.allSatisfy{$0.pathExtension=="stl"},"Batch STL export writes one safe filename per part")
    for file in files {try MeshAudit.checked(STL.read(file,center:false))}
    try EngineTests.rejects("Batch export cannot overwrite existing files") { try STLExport.parts(meshes:result.meshes,names:["../../hand","torso","hand"],to:dir,flag:CancellationFlag()) }
    let failed=dir.appendingPathComponent("failed",isDirectory:true)
    try FileManager.default.createDirectory(at:failed,withIntermediateDirectories:false)
    let open=Mesh(triangles:Array(result.meshes[0].triangles.dropFirst()))
    try EngineTests.rejects("An invalid later STL cannot partially publish a batch") {try STLExport.parts(meshes:[result.meshes[0],open],names:["valid","invalid"],to:failed,flag:CancellationFlag())}
    let leftovers=try FileManager.default.contentsOfDirectory(atPath:failed.path)
    try EngineTests.check(leftovers.isEmpty,"Failed batch removes temporary files and publishes no partial results")
    let encoded=try JSONEncoder().encode(state.project)
    let dictionary=try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
    try EngineTests.check(Set(dictionary.keys)==["models","version"],"Saved editor projects contain only model data and schema version")
    var legacy=dictionary;legacy["version"]=1;legacy["printer"]=["name":"retired"]
    let restored=try JSONDecoder().decode(ProjectFile.self,from:JSONSerialization.data(withJSONObject:legacy))
    try AppState.validate(restored)
    try EngineTests.check(restored.models.count==state.project.models.count,"Legacy model projects ignore retired settings")
    print("PASS: editable plane stack, atomic Undo/Redo, stable preview camera, locked orbit, wheel zoom and separate STL export")
  }
}
