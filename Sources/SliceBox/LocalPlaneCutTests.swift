// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum LocalPlaneCutTests {
  static func figure(bridgeBelow: Bool = false) throws -> Mesh {
    var meshes: [Mesh] = [.box(size:V3(12,10,30),center:V3(0,0,15)),
      .box(size:V3(4,4,24),center:V3(12,0,16)),.box(size:V3(4,4,24),center:V3(-12,0,16)),
      .box(size:V3(12,4,4),center:V3(6,0,26)),.box(size:V3(12,4,4),center:V3(-6,0,26))]
    if bridgeBelow { meshes.append(.box(size:V3(16,4,4),center:V3(6,0,6))) }
    return try ModelEditing.fuse(meshes)
  }
  static func options(model: EditorModel,point: V3,normal: V3,target: V3) throws -> (EditOptions,PlaneSection) {
    let mesh=try NativeSolid(model.world).mesh()
    let section=try PlaneSection.build(mesh:mesh,point:point,normal:normal)
    guard let region=section.region(at:target) else { throw SliceBoxError.message("Missing local-cut test contour") }
    var options=EditOptions()
    options.point=point;options.normal=normal;options.cutScope="One area";options.cutRegionModel=model.id
    options.cutRegionSeedLocal=simd_inverse(model.transform.matrix)*(region.interior-model.transform.position)
    options.cutRegionAreaLocal=region.area/pow(abs(model.transform.scale),2)
    options.cutRegionRadiusLocal=region.radius/abs(model.transform.scale)
    options.cutRegionContourCount=section.regions.count;options.cutRegionHoleCount=region.holes.count
    return (options,section)
  }
  static func geometry(_ run: EditingFixTests.Runner) throws {
    let mesh=try figure()
    var model=EditorModel(name:"Connected figure",mesh:mesh);model.transform.position = .zero
    let (hand,section)=try options(model:model,point:V3(0,0,12),normal:V3(0,0,1),target:V3(12,0,12))
    try EngineTests.check(section.regions.count==3 && !section.ambiguous,"A connected figure has three independent cut contours")
    var whole=hand;whole.cutScope="Whole model"
    let global=try run(.cut,whole,[model])
    let globalCaps=global.meshes.flatMap(\.triangles).filter { abs($0.center.z-12)<0.0001 && abs($0.normal.z)>0.9999 }.reduce(0) { $0+$1.area }
    try EngineTests.check(abs(globalCaps-304)<0.01,"Whole-model mode retains the original three-area plane cut")
    let result=try run(.cut,hand,[model])
    try EngineTests.check(result.meshes.count==2,"One-area cut creates the selected piece and intact remainder")
    let detached=result.meshes.min { $0.volume<$1.volume }!,rest=result.meshes.max { $0.volume<$1.volume }!
    try EngineTests.check(abs(detached.volume-128)<0.01 && abs(result.meshes.reduce(0) { $0+$1.volume }-mesh.volume)<0.01,"Only the chosen wrist is detached and source volume is preserved")
    let probe=Mesh.box(size:V3(6,6,4),center:V3(0,0,12))
    let left=Mesh.box(size:V3(2,2,4),center:V3(-12,0,12))
    for test in [probe,left] {
      let volume=try NativeSolid(rest).boolean(NativeSolid(test),2).mesh().volume
      try EngineTests.check(abs(volume-test.volume)<0.01,"Torso and opposite hand remain joined across the same plane")
    }
    let capArea=result.meshes.flatMap(\.triangles).filter { abs($0.center.z-12)<0.0001 && abs($0.normal.z)>0.9999 }.reduce(0) { $0+$1.area }
    try EngineTests.check(abs(capArea-32)<0.01,"New caps appear only at the selected hand, with no torso or opposite-hand caps")
    var other=EditorModel(name:"Unrelated selected model",mesh:.box(size:V3(8,8,20),center:V3(50,0,10)));other.transform.position = .zero
    let multi=try run(.cut,hand,[model,other])
    try EngineTests.check(multi.consumed==[model.id],"Scoped cuts leave other selected models untouched")
    let (torso,_)=try options(model:model,point:hand.point,normal:hand.normal,target:V3(0,0,12))
    let torsoResult=try run(.cut,torso,[model])
    let torsoCaps=torsoResult.meshes.flatMap(\.triangles).filter { abs($0.center.z-12)<0.0001 && abs($0.normal.z)>0.9999 }.reduce(0) { $0+$1.area }
    try EngineTests.check(abs(torsoCaps-240)<0.01,"Selecting the torso preserves both arm crossings")
    var keyed=hand;keyed.connectors=true;keyed.connectorWidth=1.2;keyed.connectorHeight=2;keyed.connectorCount=1
    _ = try run(.cut,keyed,[model])
    keyed.keys=[V3(0,0,12)]
    do {
      _=try ModelEditing.run(tool:.cut,models:[model],options:keyed,flag:CancellationFlag())
      throw SliceBoxError.message("Protected torso accepted a local-cut pin")
    } catch let error as SliceBoxError {
      try EngineTests.check(error.localizedDescription.contains("outside"),"Manual pins cannot alter protected cut areas")
    }
    var moved=model;moved.transform.position=V3(20,10,6);moved.transform.rotation=V3(15,20,35);moved.transform.scale=1.2
    let point=moved.transform.apply(hand.point),normal=unit(moved.transform.matrix*hand.normal)
    let (movedOptions,movedSection)=try options(model:moved,point:point,normal:normal,target:moved.transform.apply(V3(12,0,12)))
    try EngineTests.check(movedSection.regions.count==3,"Contours remain distinct for rotated and scaled figures")
    let movedResult=try run(.cut,movedOptions,[moved])
    try EngineTests.check(abs(movedResult.meshes.min { $0.volume<$1.volume }!.volume-128*pow(1.2,3))<0.02,"Local cuts respect model transforms")
    let tube=try NativeSolid(.rod(from:V3(18,0,0),to:V3(18,0,28),r0:4,r1:4,sides:48))
      .boolean(NativeSolid(.rod(from:V3(18,0,-1),to:V3(18,0,29),r0:2,r1:2,sides:48)),1).mesh()
    let ringFigure=try ModelEditing.fuse([.box(size:V3(12,10,30),center:V3(0,0,15)),tube,.box(size:V3(18,4,4),center:V3(9,0,26))])
    var ring=EditorModel(name:"Hollow target limb",mesh:ringFigure);ring.transform.position = .zero
    let (ringOptions,ringSection)=try options(model:ring,point:hand.point,normal:hand.normal,target:V3(21,0,12))
    try EngineTests.check(ringSection.selected(options:ringOptions,model:ring)?.holes.count==1,"Nested contour loops describe a hollow limb as one cut area")
    let hollow=try run(.cut,ringOptions,[ring])
    let void=try NativeSolid(.rod(from:V3(18,0,1),to:V3(18,0,11),r0:1,r1:1,sides:24))
    for piece in hollow.meshes {
      let volume=try NativeSolid(piece).boolean(void,2).mesh().volume
      try EngineTests.check(volume<0.001,"Scoped caps preserve the hollow channel")
    }
    var merged=hand;merged.point.z=25
    let mergedSection=try PlaneSection.build(mesh:mesh,point:merged.point,normal:merged.normal)
    try EngineTests.check(mergedSection.selected(options:merged,model:model)==nil,"A merging contour invalidates the selection instead of widening the cut")
    var loopModel=EditorModel(name:"Reconnected limb",mesh:try figure(bridgeBelow:true));loopModel.transform.position = .zero
    let (loopOptions,_)=try options(model:loopModel,point:hand.point,normal:hand.normal,target:V3(12,0,12))
    do {
      _=try ModelEditing.run(tool:.cut,models:[loopModel],options:loopOptions,flag:CancellationFlag())
      throw SliceBoxError.message("Nonseparating contour was accepted")
    } catch let error as SliceBoxError {
      try EngineTests.check(error.localizedDescription.contains("reconnects"),"Nonseparating local cuts are rejected without touching protected regions")
    }
    let flag=CancellationFlag();flag.cancel()
    do { _=try PlaneSection.build(mesh:mesh,point:hand.point,normal:hand.normal,flag:flag);throw SliceBoxError.message("Cancelled contour was accepted") }
    catch is CancellationError { }
    print("PASS: local hand/torso cuts, intact protected regions, scoped pins, transformed targets, hollow contours, topology-change safety and cancellation")
  }
  @MainActor static func stateChecks() throws {
    let state=AppState()
    var model=EditorModel(name:"Contour state",mesh:try figure());model.transform.position = .zero
    state.project.models=[model];state.selected=model.id;state.activateEditing();state.chooseEditingTool(.cut)
    state.editOptions.point=V3(0,0,12)
    let section=try PlaneSection.build(mesh:model.world,point:state.editOptions.point,normal:V3(0,0,1))
    let scene=state.sceneRevision,options=state.editOptionsRevision,context=state.editingContextID,selection=state.selectedIDs
    state.cutSection=section
    try EngineTests.check(state.editingRequestIsCurrent(scene:scene,options:options,context:context,selection:selection),"Live contour updates do not invalidate a pending geometry preview")
    state.selectCutRegion(section.region(at:V3(12,0,12))!)
    try EngineTests.check(state.editOptions.cutScope=="One area" && state.selectedCutRegion != nil,"Picking a contour enables one-area mode")
    let original=state.model!.transform
    state.setCutPlane(point:V3(0,0,13),normal:V3(0,0,1),context:state.editingContextID,modelID:model.id)
    state.cutSection=try PlaneSection.build(mesh:model.world,point:state.editOptions.point,normal:state.editOptions.normal)
    try EngineTests.check(state.selectedCutRegion != nil && state.model!.transform==original,"Selection follows a nearby plane move without moving the figure")
    state.editOptions.point.z=25
    state.cutSection=try PlaneSection.build(mesh:model.world,point:state.editOptions.point,normal:state.editOptions.normal)
    try EngineTests.check(state.selectedCutRegion==nil && state.editingReadiness != nil,"Merged areas require a new pick before preview")
    let unchanged=state.editOptions
    state.selectCutRegion(section.regions[0],sectionID:section.id)
    try EngineTests.check(state.editOptions==unchanged,"Stale contour buttons cannot select an area from a previous plane position")
    print("PASS: local scope readiness, stable nearby contour selection and visual-only contour revision handling")
  }
}
