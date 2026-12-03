// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct MeshRepairReport: Sendable {
  var before:MeshAudit,after:MeshAudit
  var models=0,closedLoops=0,weldedVertices=0,removedFaces=0,windingChanges=0
  var mode:String
  var summary:String {mode == "Rebuild solid" ? "\(models) model(s) rebuilt as validated closed solids":"\(models) model(s) repaired · \(closedLoops) boundary loops closed · \(removedFaces) redundant faces removed"}
}
extension MeshAudit {
  static func total(_ audits:[MeshAudit])->MeshAudit {
    var result=MeshAudit(Mesh(triangles:[]))
    for a in audits {
      result.triangles+=a.triangles;result.boundaryEdges+=a.boundaryEdges;result.nonManifoldEdges+=a.nonManifoldEdges
      result.inconsistentEdges+=a.inconsistentEdges;result.nonManifoldVertices+=a.nonManifoldVertices
      result.degenerateFaces+=a.degenerateFaces;result.duplicateFaces+=a.duplicateFaces;result.nonFiniteVertices+=a.nonFiniteVertices
    };return result
  }
}
enum MeshRepair {
  static func preserved(_ mesh:Mesh,options:EditOptions,flag:CancellationFlag)throws -> (Mesh,RepairTopology) {
    var topology=try RepairTopology(mesh,options:options,flag:flag)
    try topology.cap(options:options,flag:flag)
    try topology.orientShells(flag:flag)
    if flag.cancelled {throw CancellationError()}
    do {
      let repaired=try NativeSolid(topology.mesh.preparedSolids()).mesh()
      try MeshAudit.checked(repaired)
      return (repaired,topology)
    } catch {
      throw SliceBoxError.message("Detail-preserving repair could not resolve every junction. Try Rebuild solid with a suitable resolution. \(error.localizedDescription)")
    }
  }
  static func rebuild(_ mesh:Mesh,options:EditOptions,flag:CancellationFlag)throws -> Mesh {
    let step=options.repairResolution,radius=options.repairGapWidth/2
    // Normalize closed components first when possible, so overlapping shells
    // become a union rather than a parity cancellation in the sampled field.
    let clean=try RepairTopology(mesh,options:options,flag:flag)
    let base:Mesh
    do {base=try preserved(clean.mesh,options:options,flag:flag).0}
    catch is CancellationError {throw CancellationError()}
    catch {base=clean.mesh}
    let tree=BVH(base.triangles),bounds=ModelEditing.padded(base.bounds,radius+step*3)
    let directions=[unit(V3(1,0.137,0.071)),unit(V3(0.083,1,0.193)),unit(V3(0.173,0.097,1))].flatMap{[$0,-$0]}
    func inside(_ p:V3)->Bool {
      guard tree.bounds.contains(p) else {return false}
      var votes=0
      for (i,n) in directions.enumerated(){
        var hits=[Double]();tree.allHits(p,n,into:&hits);hits.sort()
        var last = -Double.infinity,count=0
        for hit in hits where hit-last>1e-6 {count+=1;last=hit}
        if count%2==1 {votes+=1}
        if votes>=4 {return true};if votes+directions.count-i-1<4 {return false}
      };return false
    }
    var solid=try ModelEditing.field(bounds:bounds,step:step,flag:flag){p in
      let d=sqrt(tree.nearestSquared(p));return (inside(p) ? d:-d)+radius
    }
    guard solid.triangleCount>0,solid.volume>1e-8 else {throw SliceBoxError.message("The surfaces do not define a recoverable solid at this resolution. Use a finer resolution or repair a smaller gap first.")}
    if radius>0 {
      let dilated=try solid.mesh(),field=MeshField(dilated)
      solid=try ModelEditing.field(bounds:ModelEditing.padded(dilated.bounds,step*3),step:step,flag:flag){field.value($0)-radius}
    }
    guard solid.triangleCount>0,solid.volume>1e-8 else {throw SliceBoxError.message("The chosen gap width removes the reconstructed solid. Reduce it or use a finer resolution.")}
    let result=try solid.mesh();try MeshAudit.checked(result);return result
  }
  static func run(models:[EditorModel],options:EditOptions,flag:CancellationFlag)throws -> EditingResult {
    guard !models.isEmpty,options.finite,(0...2).contains(options.repairWeld),["Preserve detail","Rebuild solid"].contains(options.repairMode) else {throw SliceBoxError.message("Repair settings are outside their supported ranges.")}
    if options.repairMode == "Preserve detail",options.repairCloseHoles,!(0.01...10000).contains(options.repairMaxHole) {throw SliceBoxError.message("Maximum hole size must be 0.01–10,000 mm.")}
    if options.repairMode == "Rebuild solid",(!(0.1...3).contains(options.repairResolution) || !(0...6).contains(options.repairGapWidth)) {throw SliceBoxError.message("Rebuild resolution must be 0.1–3 mm and bridge width 0–6 mm.")}
    var outputs=[Mesh](),names=[String](),before=[MeshAudit](),after=[MeshAudit]()
    var holes=0,welded=0,removed=0,flipped=0
    for model in models {
      if flag.cancelled {throw CancellationError()}
      let mesh=model.world;before.append(MeshAudit(mesh))
      let output:Mesh
      if options.repairMode == "Preserve detail" {
        let (fixed,topology)=try preserved(mesh,options:options,flag:flag);output=fixed
        holes+=topology.holes;welded+=topology.welded;removed+=topology.removed;flipped+=topology.flipped
      } else {output=try rebuild(mesh,options:options,flag:flag)}
      try MeshAudit.checked(output);after.append(MeshAudit(output));outputs.append(output);names.append(model.name+" repaired")
    }
    if flag.cancelled {throw CancellationError()}
    let report=MeshRepairReport(before:.total(before),after:.total(after),models:models.count,closedLoops:holes,weldedVertices:welded,removedFaces:removed,windingChanges:flipped,mode:options.repairMode)
    return EditingResult(meshes:outputs,names:names,consumed:options.keepOriginal ? []:Set(models.map(\.id)),note:report.summary,repairReport:report)
  }
}
