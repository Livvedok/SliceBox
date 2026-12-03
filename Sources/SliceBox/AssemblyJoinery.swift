// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyJoinery {
  static func candidates(_ a:Mesh,_ b:Mesh,part:AssemblyPart,flag:CancellationFlag)throws ->[AssemblyKey] {
    let ta=BVH(a.triangles),tb=BVH(b.triangles),o=part.keyOptions()
    let samples=try ModelEditing.keySamples(normal:V3(0,0,1),options:o)
    let maxRadius=samples.map{length($0)}.max() ?? part.pinWidth
    var faces=[Triangle]()
    for (i,t) in a.triangles.enumerated(){
      if i%512==0,flag.cancelled{throw CancellationError()}
      if t.area>1e-8,tb.nearestSquared(t.center,limit:0.000004)<0.000004 {faces.append(t)}
    }
    faces.sort{$0.area>$1.area}
    // Curved interfaces have many different face normals. Test actual local
    // surface frames instead of requiring one large coplanar triangle patch.
    var keys=[AssemblyKey]()
    let distance=max(part.pinSpacing,part.pinWidth*1.7)
    for t in faces.prefix(1500) {
      if flag.cancelled {throw CancellationError()}
      let n=t.normal,p=t.center
      guard !keys.contains(where:{length($0.point-p)<distance}),ta.contains(p-n*0.05),tb.contains(p+n*0.05) else {continue}
      let aligned=try ModelEditing.keySamples(normal:n,options:o)
      guard aligned.allSatisfy({v in let q=p+v;return ta.containsOrTouches(q) || tb.containsOrTouches(q)}) else {continue}
      if maxRadius<=0 {continue}
      keys.append(AssemblyKey(point:p,normal:n));if keys.count>=part.pinCount {break}
    }
    if keys.isEmpty {
      let found=ModelEditing.boundaryKeys(a,b,options:o,excluding:[])
      keys=found.prefix(part.pinCount).map{AssemblyKey(point:$0.point,normal:$0.normal)}
    }
    return keys
  }
  static func prepare(_ a:Mesh,_ b:Mesh,part:AssemblyPart,flag:CancellationFlag)throws ->AssemblyPart {
    var result=part;result.keys=[];result.keysStale=false;result.warning=""
    if !part.pins || part.kind == .shell {return result}
    let scales=part.autoSize ? [1.0,0.75,0.5]:[1.0]
    for scale in scales {
      result.pinWidth=max(0.4,part.pinWidth*scale);result.pinLength=max(0.6,part.pinLength*scale)
      // The fit envelope includes the socket tolerance and an extra margin.
      // Do not let an invalid trial size discard an otherwise useful seam.
      if result.pinWidth<=max(0.5,3*(abs(result.pinClearance)+0.15)) {continue}
      result.keys=try candidates(a,b,part:result,flag:flag)
      if !result.keys.isEmpty {break}
    }
    if result.keys.isEmpty {result.warning="No safe key fits. Reduce size, move the seam, or disable pins."}
    return result
  }
  static func apply(_ a:NativeSolid,_ b:NativeSolid,part:AssemblyPart,flag:CancellationFlag)throws ->(NativeSolid,NativeSolid,AssemblyPart) {
    if !part.pins || part.kind == .shell {return(a,b,part)}
    let ma=try a.mesh(),mb=try b.mesh()
    let effective=part.automaticPins ? try prepare(ma,mb,part:part,flag:flag):part
    guard !effective.keys.isEmpty else {throw SliceBoxError.message("\(part.name): no key pins fit this joint. Refresh pins, reduce their size, or disable pins.")}
    let ta=BVH(ma.triangles),tb=BVH(mb.triangles)
    var detached=a,body=b
    for (i,key) in effective.keys.enumerated() {
      if flag.cancelled{throw CancellationError()}
      let n=unit(key.normal),samples=try ModelEditing.keySamples(normal:n,options:effective.keyOptions())
      guard samples.allSatisfy({q in ta.containsOrTouches(key.point+q) || tb.containsOrTouches(key.point+q)}) else {throw SliceBoxError.message("\(part.name): pin \(i+1) extends outside the available material.")}
      let male=try NativeSolid(ModelEditing.connector(at:key.point,normal:n,options:effective.keyOptions(),clearance:0))
      let socket=try NativeSolid(ModelEditing.connector(at:key.point,normal:n,options:effective.keyOptions(),clearance:effective.pinClearance))
      guard try detached.boolean(male,2).volume>male.volume*0.1,try body.boolean(male,2).volume>male.volume*0.1 else {throw SliceBoxError.message("\(part.name): pin \(i+1) is not rooted in both sides of the cut.")}
      detached=try detached.boolean(male,0);body=try body.boolean(socket,1)
    }
    try MeshAudit.checked(detached.mesh());try MeshAudit.checked(body.mesh())
    return(detached,body,effective)
  }
}
enum AssemblyEngine {
  static func run(model:EditorModel,options:EditOptions,flag:CancellationFlag)throws ->EditingResult {
    guard let plan=model.assemblyPlan else {throw SliceBoxError.message("Detect parts or add a manual assembly region first.")}
    try plan.validate(mesh:model.mesh)
    let parts=plan.parts.filter(\.enabled)
    guard !parts.isEmpty,parts.count<=12 else {throw SliceBoxError.message("Enable 1–12 assembly cuts.")}
    let source=try NativeSolid(model.mesh)
    var remaining=source,outputs=[Mesh](),names=[String](),reports=[AssemblyJointReport]()
    for part in parts {
      if flag.cancelled{throw CancellationError()}
      do {
        let current=try remaining.mesh()
        var (detached,body)=try AssemblyGeometry.pair(source:remaining,mesh:current,part:part,plan:plan,original:model.mesh,step:options.precision,flag:flag)
        let total=detached.volume+body.volume
        guard abs(total-remaining.volume)<max(0.1,remaining.volume*0.00001) else {throw SliceBoxError.message("The cut did not preserve the original material.")}
        var fitted=part
        (detached,body,fitted)=try AssemblyJoinery.apply(detached,body,part:part,flag:flag)
        let pieces=try detached.mesh().connectedSolids
        for (i,piece) in pieces.enumerated(){outputs.append(piece.transformed(by:model.transform));names.append(part.name+(pieces.count>1 ? " \(i+1)":""))}
        reports.append(AssemblyJointReport(name:part.name,kind:part.kind.rawValue,pins:part.pins ? fitted.keys.count:0,width:fitted.pinWidth,length:fitted.pinLength))
        remaining=body
      }catch {if error is CancellationError {throw error};throw SliceBoxError.message("\(part.name): \(error.localizedDescription)")}
    }
    for (i,piece) in try remaining.mesh().connectedSolids.enumerated(){outputs.append(piece.transformed(by:model.transform));names.append(model.name+" body \(i+1)")}
    for mesh in outputs {if flag.cancelled{throw CancellationError()};try MeshAudit.checked(mesh)}
    let report=AssemblyReport(joints:reports,pieces:outputs.count)
    return EditingResult(meshes:outputs,names:names,consumed:options.keepOriginal ? []:[model.id],note:report.summary,assemblyReport:report)
  }
}
