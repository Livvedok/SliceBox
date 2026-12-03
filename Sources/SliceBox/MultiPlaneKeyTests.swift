// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import simd

enum MultiPlaneKeyTests {
  static func loopPlan()throws ->(EditorModel,[CutPlaneStep]) {
    let model=EditorModel(name:"Limb connected at both ends",mesh:try LocalPlaneCutTests.figure(bridgeBelow:true))
    let (a,_)=try LocalPlaneCutTests.options(model:model,point:V3(0,0,12),normal:V3(0,0,1),target:V3(12,0,12))
    let (b,_)=try LocalPlaneCutTests.options(model:model,point:V3(0,0,20),normal:V3(0,0,1),target:V3(12,0,20))
    return(model,[a,b].map{o in var p=o;p.connectors=true;p.connectorWidth=1.2;p.connectorHeight=2;p.connectorCount=1;return CutPlaneStep(options:p)})
  }
  static func geometry(_ run:(EditorModel,[CutPlaneStep])throws ->EditingResult)throws {
    let flag=CancellationFlag();var (model,steps)=try loopPlan()
    try EngineTests.rejects("A single cut cannot detach the bridged limb"){
      _ = try ModelEditing.localPlaneCut(source:NativeSolid(model.world),model:model,point:steps[0].options.point,normal:steps[0].options.normal,options:steps[0].options,flag:flag)
    }
    _ = try run(model,steps.map{step in var p=step;p.options.connectors=false;return p})
    let automatic=try run(model,steps)
    try EngineTests.check(automatic.meshes.count==2,"Two jointly separating contours receive pins without independently detaching the limb")
    for i in steps.indices {
      steps[i].options.keys=try ModelEditing.cutPlanKeys(model:model,steps:steps,plane:i,flag:flag)
      try EngineTests.check(steps[i].options.keys.count==1,"Refresh keys uses the full sequence for each active plane")
    }
    let manual=try run(model,steps),middle=manual.meshes.min{$0.volume<$1.volume}!,body=manual.meshes.max{$0.volume<$1.volume}!
    let probe=try NativeSolid(Mesh.box(size:V3(6,6,12),center:V3(0,0,16)))
    let protectedVolume=try NativeSolid(body).boolean(probe,2).volume
    try EngineTests.check(abs(protectedVolume-probe.volume)<0.01,"Both scoped keyed cuts preserve the unselected torso")
    let top=steps[1].options,key=top.keys[0]
    let male=try NativeSolid(ModelEditing.connector(at:key,normal:top.normal,options:top,clearance:0))
    let root=try NativeSolid(middle).boolean(male,2).volume,socket=try NativeSolid(body).boolean(male,2).volume
    try EngineTests.check(abs(root-male.volume)<0.001 && socket<0.001,"The upper key is rooted in the detached part with a matching socket in its mate")
    steps[1].options.keyOverrides[0]=ConnectorSettings(height:1.5,width:1,top:0.8,tolerance:0.05,flip:true,shape:ConnectorKind.square.rawValue,rotation:30)
    _ = try run(model,steps)
    var invalid=steps;invalid[0].options.keys=[V3(0,0,12)]
    try EngineTests.rejects("A manual multi-plane key cannot enter a protected contour"){_ = try ModelEditing.runCutPlan(model:model,steps:invalid,flag:flag)}
    let cube=EditorModel(name:"Intersecting keyed planes",mesh:.box(size:V3(20,20,20)))
    var a=EditOptions();a.point = .zero;a.connectors=true;a.connectorWidth=3;a.connectorHeight=3;a.connectorCount=2
    var b=a;b.normal=V3(1,0,0)
    var crossing=[CutPlaneStep(options:a),CutPlaneStep(options:b)]
    let layout=try CutPlanJoinery(model:cube,steps:crossing,flag:flag),pins=try layout.plannedPins(flag:flag)
    try EngineTests.check(pins.count==4 && pins.allSatisfy{$0.joint.negative != $0.joint.positive},"Intersecting planes place keys on retained part-pair interfaces")
    let crossResult=try run(cube,crossing)
    try EngineTests.check(crossResult.meshes.count==4,"Pins on intersecting planes preserve all four output pieces")
    var near=a;near.connectorCount=1;near.point=V3(0,0,-1)
    var nearTop=near;nearTop.point.z=1
    let nearby=[CutPlaneStep(options:near),CutPlaneStep(options:nearTop)]
    let nearLayout=try CutPlanJoinery(model:cube,steps:nearby,flag:flag),nearPins=try nearLayout.plannedPins(flag:flag)
    try EngineTests.check(nearPins.count==2 && length(nearPins[0].joint.point-nearPins[1].joint.point)>3,"Nearby planes refit overlapping sockets instead of imposing the same-plane spacing")
    _ = try run(cube,nearby)
    crossing[0].options.keys=[.zero]
    try EngineTests.rejects("A key cannot span a third part at a plane intersection"){_ = try ModelEditing.runCutPlan(model:cube,steps:crossing,flag:flag)}
    crossing[0].options.keys=[];crossing[0].options.connectors=false;crossing[0].options.keepSide="Positive";crossing[1].options.connectorCount=1
    let retained=try run(cube,crossing)
    try EngineTests.check(retained.meshes.count==2 && retained.meshes.reduce(0){$0+$1.volume}<4000,"Keep-side filtering precedes pin placement on the retained joint")
    crossing[0].options.keepOriginal=true
    let copy=try run(cube,crossing)
    try EngineTests.check(copy.meshes.count==3 && abs(copy.meshes[0].volume-8000)<0.01,"Keeping an original adds one untouched copy after keyed partitioning")
    model.transform=Transform(position:V3(30,20,5),rotation:V3(10,20,30),scale:1.2)
    let transformed=try [12.0,20.0].map{z ->CutPlaneStep in
      var (o,_)=try LocalPlaneCutTests.options(model:model,point:model.transform.apply(V3(0,0,z)),normal:unit(model.transform.matrix*V3(0,0,1)),target:model.transform.apply(V3(12,0,z)))
      o.connectors=true;o.connectorWidth=1.2;o.connectorHeight=2;o.connectorCount=1;return CutPlaneStep(options:o)
    }
    _ = try run(model,transformed)
    var dense=model
    for _ in 0..<4 {dense.mesh=HighPolyEditingTests.subdivide(dense.mesh)}
    _ = try run(dense,transformed)
    let cancelled=CancellationFlag();cancelled.cancel()
    try EngineTests.rejects("Cancelled multi-plane pin generation"){_ = try ModelEditing.cutPlanKeys(model:cube,steps:crossing,plane:1,flag:cancelled)}
    print("PASS: joint-dependent keyed cuts, active-plane refresh, protected contours, per-key overrides, intersecting planes, keep-side filtering, transforms and cancellation")
  }
  @MainActor static func stateChecks()throws {
    let (model,steps)=try loopPlan(),state=AppState()
    state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.cut);state.cutPlanes=steps;state.activeCutPlane=0;state.editOptions=steps[0].options
    state.refreshConnectors()
    let start=Date()
    while state.busy && Date().timeIntervalSince(start)<20{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    try EngineTests.check(!state.busy && state.error==nil && !state.editOptions.keys.isEmpty,"The actual Refresh keys action handles a nonseparating active contour in a complete plan")
    let first=state.editOptions.keys;state.selectCutPlane(1);state.refreshConnectors()
    let next=Date()
    while state.busy && Date().timeIntervalSince(next)<20{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    try EngineTests.check(!state.busy && state.error==nil && !state.editOptions.keys.isEmpty && state.cutPlanSnapshots[0].options.keys==first,"Refreshing a second plane preserves the first plane's keys")
    let result=try ModelEditing.runCutPlan(model:model,steps:state.cutPlanSnapshots,flag:CancellationFlag())
    state.commitEditing(result);state.undo()
    try EngineTests.check(state.project.models.count==1 && state.model?.id==model.id,"A keyed multi-plane operation remains one atomic undoable edit")
  }
}
