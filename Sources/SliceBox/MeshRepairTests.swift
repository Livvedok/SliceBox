// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum MeshRepairTests {
  static func openBox()->Mesh {
    let cube=Mesh.box(size:V3(10,10,10),center:V3(0,0,5))
    return Mesh(triangles:cube.triangles.enumerated().filter{![2,3].contains($0.offset)}.map(\.element))
  }
  static func geometry(_ run:EditingFixTests.Runner)throws {
    let cube=Mesh.box(size:V3(10,10,10),center:V3(0,0,5))
    func repaired(_ mesh:Mesh,_ options:EditOptions=EditOptions())throws -> EditingResult {
      var model=EditorModel(name:"Repair fixture",mesh:mesh);model.transform.position = .zero
      return try run(.repair,options,[model])
    }
    let cap=try repaired(openBox())
    try EngineTests.check(abs(cap.meshes[0].volume-1000)<0.01 && cap.repairReport?.closedLoops==1,"Missing flat face is capped without changing the model volume")
    _=try repaired(Mesh(triangles:Array(cube.triangles.dropFirst())))
    var seam=cube;seam.triangles[0].a.x+=0.0005
    let stitched=try repaired(seam)
    try EngineTests.check((stitched.repairReport?.weldedVertices ?? 0)>0 && abs(stitched.meshes[0].volume-1000)<0.1,"Near-coincident boundary vertices stitch within tolerance")
    var wound=cube
    for i in [0,4,7] {let t=wound.triangles[i];wound.triangles[i]=Triangle(a:t.a,b:t.c,c:t.b)}
    let oriented=try repaired(wound)
    try EngineTests.check((oriented.repairReport?.windingChanges ?? 0)>0 && ModelEditing.signedVolume(oriented.meshes[0])>0,"Inconsistent faces are consistently oriented outward")
    let dirty=Mesh(triangles:cube.triangles+[cube.triangles[0],Triangle(a:.zero,b:.zero,c:V3(1,0,0))])
    let cleaned=try repaired(dirty)
    try EngineTests.check(cleaned.repairReport?.removedFaces==2,"Duplicate and degenerate faces are removed")
    let inverted=Mesh(triangles:cube.triangles.map{Triangle(a:$0.a,b:$0.c,c:$0.b)})
    let outward=try repaired(inverted)
    try EngineTests.check(ModelEditing.signedVolume(outward.meshes[0])>0,"A completely inverted shell is oriented outward")
    let tangent=Mesh(triangles:cube.triangles+cube.map{$0+V3(10,10,10)}.triangles)
    let contact=try repaired(tangent)
    try EngineTests.check(contact.repairReport!.before.nonManifoldVertices>0 && contact.repairReport!.after.valid,"Point-contact non-manifold fans are repaired")
    let outer=try NativeSolid(Mesh.box(size:V3(20,20,20),center:V3(0,0,10)))
    let channel=try NativeSolid(Mesh.box(size:V3(12,12,24),center:V3(0,0,10)))
    let tube=try outer.boolean(channel,1).mesh()
    let missingRing=Mesh(triangles:tube.triangles.filter{!(abs($0.center.z-20)<0.0001 && $0.normal.z>0.999)})
    let annular=try repaired(missingRing)
    let probe=try NativeSolid(Mesh.box(size:V3(4,4,24),center:V3(0,0,10)))
    let air=try NativeSolid(annular.meshes[0]).boolean(probe,2).volume
    try EngineTests.check(annular.repairReport!.closedLoops==2 && air<0.00001,"Nested hole loops are capped as an annulus without filling the channel")
    let cavity=try outer.boolean(NativeSolid(Mesh.box(size:V3(12,12,12),center:V3(0,0,10))),1).mesh()
    let hollow=try repaired(cavity)
    try EngineTests.check(abs(hollow.meshes[0].volume-6272)<0.01,"Closed enclosed cavities remain hollow during repair")
    let inverseCavity=Mesh(triangles:cavity.triangles.map{Triangle(a:$0.a,b:$0.c,c:$0.b)})
    let restoredCavity=try repaired(inverseCavity)
    try EngineTests.check(abs(restoredCavity.meshes[0].volume-6272)<0.01,"A globally inverted hollow solid retains its cavity")
    let nested=Mesh(triangles:Mesh.box(size:V3(20,20,20),center:V3(0,0,10)).triangles+Mesh.box(size:V3(12,12,12),center:V3(0,0,10)).triangles)
    let nestedUnion=try repaired(nested)
    try EngineTests.check(abs(nestedUnion.meshes[0].volume-8000)<0.01,"Nested outward solids do not become invented cavities")
    let face=cube.triangles[0],fin=Triangle(a:face.a,b:face.b,c:V3(0,0,-3))
    let branching=Mesh(triangles:cube.triangles+[fin])
    var rebuild=EditOptions();rebuild.repairMode="Rebuild solid";rebuild.repairResolution=0.5
    let rebuilt=try repaired(branching,rebuild)
    try EngineTests.check(rebuilt.meshes[0].volume>800 && rebuilt.meshes[0].volume<1200,"Solid rebuild resolves a branching non-manifold fin")
    var close=rebuild;close.repairGapWidth=1.6;close.repairResolution=0.4
    let pair=Mesh(triangles:Mesh.box(size:V3(5,5,5),center:V3(-3,0,2.5)).triangles+Mesh.box(size:V3(5,5,5),center:V3(3,0,2.5)).triangles)
    let bridge=try repaired(pair,close)
    try EngineTests.check(BVH(bridge.meshes[0].triangles).contains(V3(0,0,2.5)),"Explicit gap closing bridges the configured slot")
    rebuild.repairMaxHole=1
    let large=try repaired(openBox(),rebuild)
    try EngineTests.check(large.meshes[0].volume>800,"Rebuild closes an open surface that exceeds the exact cap limit")
    var limit=EditOptions();limit.repairMaxHole=1
    func attempt(_ mesh:Mesh,_ options:EditOptions)throws {_=try ModelEditing.run(tool:.repair,models:[EditorModel(name:"Rejected repair",mesh:mesh)],options:options,flag:CancellationFlag())}
    try EngineTests.rejects("Preserve detail respects the cap size limit") {try attempt(openBox(),limit)}
    limit=EditOptions();limit.repairCloseHoles=false
    try EngineTests.rejects("Unclosed holes cannot be applied") {try attempt(openBox(),limit)}
    try EngineTests.rejects("Branching damage requires explicit rebuild") {try attempt(branching,EditOptions())}
    let cancelled=CancellationFlag();cancelled.cancel()
    try EngineTests.rejects("Cancelled repair") {_=try MeshRepair.run(models:[EditorModel(name:"Cancelled",mesh:cube)],options:EditOptions(),flag:cancelled)}
    print("PASS: hole caps, seam stitching, winding, duplicate/degenerate removal, manifold fans, annular holes, cavities, solid rebuild and gap bridging")
  }
  @MainActor static func stateChecks()throws {
    let state=AppState(),a=EditorModel(name:"Open box",mesh:openBox()),b=EditorModel(name:"Second open box",mesh:openBox().map{$0+V3(20,0,0)})
    state.project.models=[a,b];state.selected=a.id;state.extraSelection=[b.id];state.activateEditing();state.chooseEditingTool(.repair)
    let original=state.project.models.map(\.id)
    state.runEditing(apply:false)
    let start=Date()
    while state.busy && Date().timeIntervalSince(start)<15 {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    try EngineTests.check(!state.busy && state.error==nil && state.editingPreview?.repairReport?.models==2,"Repair previews every selected model in the background")
    try EngineTests.check(state.project.models.map(\.id)==original,"Repair preview preserves all original models")
    let report=state.editingPreview!.repairReport!
    try EngineTests.check(report.before.boundaryEdges>0 && report.after.valid,"Preview reports before/after repair topology")
    state.runEditing(apply:true);try EngineTests.check(state.project.models.count==2 && state.project.models.map(\.id) != original,"Apply atomically replaces selected meshes")
    state.undo();try EngineTests.check(state.project.models.map(\.id)==original,"One Undo restores the original damaged meshes")
    let analysis=try RepairAnalysis.build(a.world,flag:CancellationFlag())
    try EngineTests.check(analysis.audit.boundaryEdges>0 && !analysis.open.isEmpty,"Open edges have visible diagnostic geometry")
    state.selected=b.id;state.chooseEditingTool(.cut)
    RunLoop.current.run(until:Date().addingTimeInterval(0.05))
    try EngineTests.check(!state.repairAnalysisPreparing,"Repair analysis cancels when the tool changes")
    print("PASS: background repair analysis, selected-model repair, validated before/after report and atomic repair Undo")
  }
}
