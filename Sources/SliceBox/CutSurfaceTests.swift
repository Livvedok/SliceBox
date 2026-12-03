// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import simd

enum CutSurfaceTests {
  static func geometry(_ run:EditingFixTests.Runner)throws {
    var model=EditorModel(name:"Scoped shape figure",mesh:try LocalPlaneCutTests.figure());model.transform.position = .zero
    for kind in [AssemblyCutKind.box,.ellipsoid,.cylinder] {
      var part=ShapeCutTests.part(kind,center:V3(0,0,-10),size:V3(80,80,44),pins:false)
      if kind == .ellipsoid {part.center=V3(0,0,-60);part.size=V3(180,180,150)}
      let surface=try CutSurfaceAreas.build(source:NativeSolid(model.mesh),cutter:NativeSolid(AssemblyGeometry.cutter(part)),flag:CancellationFlag())
      try EngineTests.check(surface.areas.count==3,"\(kind.rawValue) highlights three distinct figure intersections")
      let right=surface.areas.max{$0.seed.x<$1.seed.x}!,left=surface.areas.min{$0.seed.x<$1.seed.x}!
      part.surfaceAreas=[right.reference(count:3)]
      model.assemblyPlan=AssemblyPlan(sourceFaces:model.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(model.mesh),parts:[part])
      let one=try run(.shapeCut,EditOptions(),[model])
      try EngineTests.check(one.meshes.count==2,"A selected shape area detaches only one branch")
      let rest=one.meshes.max{$0.volume<$1.volume}!,tree=BVH(rest.triangles)
      try EngineTests.check(tree.contains(V3(-12,0,8)) && tree.contains(V3(-12,0,20)) && tree.contains(V3(0,0,8)) && tree.contains(V3(0,0,20)),"Unselected arm and torso stay in the same solid")
      try EngineTests.check(abs(one.meshes.reduce(0){$0+$1.volume}-model.mesh.volume)<0.01,"Scoped cut preserves all original material")
      part.surfaceAreas=[right.reference(count:3),left.reference(count:3)]
      model.assemblyPlan!.parts=[part]
      let two=try run(.shapeCut,EditOptions(),[model]);try EngineTests.check(two.meshes.count==3,"Several selected shape areas detach together")
      part.pins=true;part.pinWidth=1.2;part.pinLength=2;model.assemblyPlan!.parts=[part]
      let keyed=try run(.shapeCut,EditOptions(),[model]);try EngineTests.check(keyed.assemblyReport?.joints.first?.pins==2,"Scoped shape keys fit both selected interfaces")
    }
    var options=EditOptions();options.point=V3(0,0,12);options.normal=V3(0,1,0);options.path=[V3(-20,0,12),V3(20,0,12)]
    let mask=try ModelEditing.freeCutMask(model:model,options:options,flag:CancellationFlag())
    let surface=try CutSurfaceAreas.build(source:NativeSolid(model.mesh),cutter:mask,flag:CancellationFlag())
    try EngineTests.check(surface.areas.count==3,"An unfinished open free-cut path already has three live cut highlights")
    let right=surface.areas.max{$0.seed.x<$1.seed.x}!,left=surface.areas.min{$0.seed.x<$1.seed.x}!
    options.surfaceAreas=[right.reference(count:3)]
    let one=try run(.freeCut,options,[model]);try EngineTests.check(one.meshes.count==2,"Scoped free cut preserves unselected connections")
    options.surfaceAreas=[right.reference(count:3),left.reference(count:3)]
    let two=try run(.freeCut,options,[model]);try EngineTests.check(two.meshes.count==3,"Free cut supports multiple chosen areas")
    options.connectors=true;options.connectorWidth=1.2;options.connectorHeight=2;options.connectorCount=1
    _=try run(.freeCut,options,[model])
    options.connectorFlip=true;_=try run(.freeCut,options,[model])
    options.connectorFlip=false;options.keys=try ModelEditing.scopedFreeCutKeys(model:model,options:options,flag:CancellationFlag())
    try EngineTests.check(options.keys.count==2,"Free-cut refresh fits keys only to the chosen areas")
    options.keyOverrides[0]=ConnectorSettings(height:1.5,width:1.0,top:0.8,tolerance:0.08,flip:true)
    _=try run(.freeCut,options,[model])
    var transformed=model;transformed.transform=Transform(position:V3(25,12,5),rotation:V3(0,0,20),scale:1.7)
    var moved=options;moved.keys=[];moved.keyOverrides=[:];moved.point=transformed.transform.apply(options.point);moved.normal=unit(transformed.transform.matrix*options.normal);moved.path=options.path.map(transformed.transform.apply)
    _=try run(.freeCut,moved,[transformed])
    var dense=model;for _ in 0..<4 {dense.mesh=HighPolyEditingTests.subdivide(dense.mesh)}
    dense.assemblyPlan!.sourceFaces=dense.mesh.triangles.count;dense.assemblyPlan!.sourceHash=AssemblyPlan.fingerprint(dense.mesh)
    _=try run(.shapeCut,EditOptions(),[dense])
    var invalid=right.reference(count:3);invalid.count=2;options.surfaceAreas=[invalid]
    try EngineTests.rejects("A stale free-cut area cannot silently cut a different part"){_ = try ModelEditing.run(tool:.freeCut,models:[model],options:options,flag:CancellationFlag())}
    let flag=CancellationFlag();flag.cancel()
    try EngineTests.rejects("Cancelled surface analysis"){_ = try CutSurfaceAreas.build(source:NativeSolid(model.mesh),cutter:mask,flag:flag)}
    let data=try JSONEncoder().encode(model),roundtrip=try JSONDecoder().decode(EditorModel.self,from:data)
    try EngineTests.check(roundtrip.assemblyPlan?.parts.first?.surfaceAreas==model.assemblyPlan?.parts.first?.surfaceAreas,"Saved shape-area references survive project coding")
    print("PASS: live shape/free interfaces, single/multiple scoped regions, protected material, fitted keys, stale picks, cancellation and saved scopes")
  }
  @MainActor static func stateChecks()throws {
    let state=AppState();var model=EditorModel(name:"Clear plan fixture",mesh:try LocalPlaneCutTests.figure());model.transform.position = .zero
    state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.cut)
    state.cutPlanes=[CutPlaneStep(options:state.editOptions),CutPlaneStep(options:state.editOptions)]
    state.clearCutPlanes();try EngineTests.check(state.cutPlanSnapshots.isEmpty && state.cutPlanCleared,"Clear all removes even the implicit first plane")
    state.addCutPlane();try EngineTests.check(state.cutPlanSnapshots.count==1 && !state.cutPlanCleared,"A cleared plan can start with a new plane")
    state.chooseEditingTool(.shapeCut);state.addAssemblyPart(.box);state.addAssemblyPart(.ellipsoid)
    state.clearShapeCutters();try EngineTests.check(state.model?.assemblyPlan?.parts.isEmpty==true && state.assemblySelectedPart==nil,"Clear all removes every shape cutter")
    state.undo();try EngineTests.check(state.model?.assemblyPlan?.parts.count==2,"Clearing shapes is one undoable action")
    print("PASS: empty-plane restart and undoable clear-all shape plan")
  }
}
