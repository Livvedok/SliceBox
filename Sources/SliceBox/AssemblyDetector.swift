// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyDetector {
  // STL carries geometry only. Find narrow branches and disconnected solids;
  // labels identify editable proposals rather than anatomical classifications.
  static func detect(_ raw:Mesh,limit:Int=12,options:AssemblyDetectionOptions=AssemblyDetectionOptions(),flag:CancellationFlag,allowProxy:Bool=true)throws ->AssemblyPlan {
    guard options.valid else{throw SliceBoxError.message("Detection sensitivity must be 0–100% and the part limit 1–12.")}
    if flag.cancelled{throw CancellationError()}
    if allowProxy,raw.triangles.count>100_000 {return try dense(raw,limit:limit,options:options,flag:flag)}
    let source=try NativeSolid(raw),mesh=try source.mesh(),tree=BVH(mesh.triangles)
    var plan=AssemblyPlan(sourceFaces:raw.triangles.count,sourceHash:AssemblyPlan.fingerprint(raw))
    plan.detectionOptions=options
    var proposals=[(AssemblyPart,NativeSolid,Double)]()
    let shells=mesh.connectedSolids.sorted{$0.volume>$1.volume}
    if shells.count>1 {
      for shell in shells.dropFirst().prefix(limit) {
        var part=AssemblyPart(name:"Part",label:1);part.kind = .shell;part.pins=false
        part.partSeed=AssemblyGeometry.interior(shell);part.center=shell.bounds.center;part.size=max(shell.bounds.size,V3(repeating:0.1))
        proposals.append((part,try NativeSolid(shell),shell.volume))
      }
    }
    var candidates=[AssemblyDetectionCandidate]()
    if options.selectedMethod == .boxes {
      let fit=try AssemblyBoxFitting.fit(mesh:mesh,tree:tree,options:options,flag:flag)
      plan.detectionBoxes=fit.leaves.map(\.box);plan.boxFitReport=fit.report
      candidates=try AssemblyBoxConnections.candidates(fit:fit,mesh:mesh,tree:tree,options:options,flag:flag)
      if CommandLine.arguments.contains("--assembly-test"){print("Fitted boxes: \(fit.report), bridge seams: \(candidates.count)");fflush(stdout)}
    }else{
    let fine=try AssemblyDetectionSampling.candidates(mesh:mesh,tree:tree,options:options,flag:flag)
    candidates=fine
    if options.sensitivity>0.35 {
      let base=try AssemblyDetectionSampling.candidates(mesh:mesh,tree:tree,options:AssemblyDetectionOptions(sensitivity:0.2,maximumParts:options.maximumParts),flag:flag)
      // Reserve broad searches as sensitivity rises; fine creases must not
      // crowd all major assembly boundaries out of the candidate budget.
      let reserved=Array(base.prefix(36)),detail=Array(fine.prefix(options.trials*4))
      candidates=[]
      for i in 0..<max(reserved.count,detail.count) {
        if reserved.indices.contains(i){candidates.append(reserved[i])}
        for j in (i*2)..<(i*2+2) where detail.indices.contains(j){candidates.append(detail[j])}
      }
    }
    }
    var tried=[AssemblyDetectionCandidate](),rejected=[String:Int](),foundBoxRegions=Set<String>()
    for candidate in candidates {
      if tried.count>=options.trials {break}
      if flag.cancelled {throw CancellationError()}
      let boxKey=candidate.boxes.map(String.init).joined(separator:",")
      if !boxKey.isEmpty,foundBoxRegions.contains(boxKey){continue}
      if options.selectedMethod == .sections,tried.contains(where:{abs(simd_dot($0.normal,candidate.normal))>0.9 && length($0.region.interior-candidate.region.interior)<max(0.5,candidate.region.radius*0.55)}) {continue}
      let c=options.selectedMethod == .boxes ? candidate:try AssemblyDetectionSampling.refine(candidate,mesh:mesh,tree:tree,flag:flag)
      tried.append(c)
      var part=AssemblyPart(name:"Part",label:1)
      part.planePoint=c.point;part.planeNormal=c.normal;part.regionSeed=c.region.interior;part.wholePlane=false
      part.detectionBoxIDs=c.boxes.isEmpty ? nil:c.boxes
      do {
        let o=try AssemblyGeometry.planeOptions(mesh:mesh,part:part,modelID:UUID(),flag:flag)
        let a:NativeSolid,b:NativeSolid
        if c.whole {a=try source.plane(c.normal,simd_dot(c.point,c.normal),positive:true);b=try source.plane(c.normal,simd_dot(c.point,c.normal),positive:false)}
        else {
          var model=EditorModel(name:"Part",mesh:mesh);model.id=o.cutRegionModel!
          let pair=try ModelEditing.localPlaneCut(source:source,model:model,point:c.point,normal:c.normal,options:o,flag:flag)
          a=pair.positive;b=pair.negative
        }
        let detached=a.volume<b.volume ? a:b
        let fraction=detached.volume/source.volume
        guard fraction>options.minimumVolumeFraction,fraction<0.4 else {rejected["volume",default:0]+=1;continue}
        let dm=try detached.mesh()
        guard dm.connectedSolids.count==1 else {rejected["disconnected",default:0]+=1;continue}
        var seed:V3?
        if !c.expectedSamples.isEmpty {
          let tree=BVH(dm.triangles)
          seed=c.expectedSamples.filter{tree.contains($0)}.max{abs(simd_dot($0-c.point,c.normal))<abs(simd_dot($1-c.point,c.normal))}
          guard seed != nil else{rejected["outside box support",default:0]+=1;continue}
        }
        let score=detached.volume/pow(c.region.area,1.5)
        guard score>0.25 else {rejected["short",default:0]+=1;continue}
        if let expected=c.expectedVolume {
          guard detached.volume>expected*0.02,detached.volume<expected*3 else{
            if CommandLine.arguments.contains("--assembly-test"){print("Rejected box seam: expected \(expected), actual \(detached.volume), point \(c.region.interior), normal \(c.normal)");fflush(stdout)}
            rejected["outside fitted region",default:0]+=1;continue
          }
        }
        part.partSeed=seed ?? AssemblyGeometry.interior(dm,awayFrom:(c.point,c.normal));part.center=dm.bounds.center;part.size=max(dm.bounds.size,V3(repeating:0.1))
        part.pinWidth=max(0.8,min(4,sqrt(c.region.area/Double.pi)*0.5));part.pinLength=max(0.6,min(5,part.pinWidth*1.5))
        proposals.append((part,detached,options.selectedMethod == .boxes ? c.score:c.neck*3+log1p(score)))
        if !boxKey.isEmpty{foundBoxRegions.insert(boxKey)}
      }catch {if flag.cancelled {throw CancellationError()};rejected[error.localizedDescription,default:0]+=1}
    }
    proposals.sort{$0.2>$1.2}
    if CommandLine.arguments.contains("--assembly-test"){print("Assembly candidates: \(candidates.count), tried: \(tried.count), proposals: \(proposals.count), rejected: \(rejected)");fflush(stdout)}
    var chosen=[NativeSolid]()
    for (var part,solid,_) in proposals {
      if plan.parts.count>=min(24,min(options.maximumParts,limit)*2) {break}
      if flag.cancelled {throw CancellationError()}
      var overlaps=false
      for (index,other) in chosen.enumerated() {
        let shared=try solid.boolean(other,2).volume,small=min(solid.volume,other.volume),large=max(solid.volume,other.volume)
        // Keep well-contained details as separate earlier cuts, but reject
        // near-duplicates and crossing cuts that don't describe a hierarchy.
        let previous=plan.parts[index]
        let sameNeck=abs(simd_dot(part.planeNormal,previous.planeNormal))>0.9 && length(part.regionSeed-previous.regionSeed)<min(part.pinWidth,previous.pinWidth)*6
        if shared>small*0.05 && (!(shared>small*0.95 && small/large<0.6) || sameNeck) {overlaps=true;break}
      }
      if overlaps {continue}
      part.label=plan.parts.count+1;part.name="Part \(part.label)"
      plan.parts.append(part);chosen.append(solid)
    }
    // Validate the actual ordered, keyed assembly, not just independent cuts
    // on the original solid. Earlier sockets can invalidate a later seam.
    let ordered=zip(plan.parts,chosen).sorted{a,b in
      options.selectedMethod == .boxes && options.sensitivity<0.8 ? a.1.volume>b.1.volume:a.1.volume<b.1.volume
    }
    var remaining=source,accepted=[AssemblyPart](),acceptedMeshes=[Mesh]()
    for (var part,solid) in ordered {
      if accepted.count>=min(options.maximumParts,limit){break}
      if flag.cancelled {throw CancellationError()}
      do {
        let current=try remaining.mesh(),inside=BVH(current.triangles)
        if !inside.contains(part.partSeed) {
          let detail=try solid.mesh(),tree=BVH(detail.triangles)
          var seed:V3?
          for t in detail.triangles.sorted(by:{$0.area>$1.area}).prefix(256) {
            let p=t.center-t.normal*0.02
            if inside.contains(p),tree.contains(p){seed=p;break}
          }
          guard let seed else{continue};part.partSeed=seed
        }
        if part.kind == .plane {
          let section=try PlaneSection.build(mesh:current,point:part.planePoint,normal:part.planeNormal,flag:flag)
          if section.region(at:part.regionSeed)==nil {
            let originalPart=BVH(try solid.mesh().triangles)
            let nearby=section.regions.filter{length($0.interior-part.regionSeed)<max(0.2,part.pinWidth*4) && originalPart.containsOrTouches($0.interior)}
              .min{length($0.interior-part.regionSeed)<length($1.interior-part.regionSeed)}
            if let region=nearby ?? section.region(at:part.partSeed){part.regionSeed=region.interior}
          }
        }
        let pair=try AssemblyGeometry.pair(source:remaining,mesh:current,part:part,plan:plan,original:raw,flag:flag)
        guard pair.0.volume>source.volume*options.minimumVolumeFraction,pair.0.volume<=solid.volume+max(0.1,solid.volume*0.001) else{continue}
        let bodyCount=current.connectedSolids.count
        guard try pair.0.mesh().connectedSolids.count==1,try pair.1.mesh().connectedSolids.count<=bodyCount else{rejected["sequence: disconnected material",default:0]+=1;continue}
        if part.pins {
          do{part=try AssemblyJoinery.prepare(pair.0.mesh(),pair.1.mesh(),part:part,flag:flag)}
          catch{if flag.cancelled{throw CancellationError()};part.keys=[]}
          if part.keys.isEmpty {part.pins=false;part.warning="Small detail retained with a plain seam; no safe pin fits. Enlarge the seam or adjust pins manually."}
        }
        var detached=pair.0,body=pair.1,fitted=part
        do {(detached,body,fitted)=try AssemblyJoinery.apply(pair.0,pair.1,part:part,flag:flag)}
        catch {
          if flag.cancelled{throw CancellationError()}
          part.pins=false;part.keys=[];part.warning="Detail retained with a plain seam because pins could not be validated here. Adjust the joint before enabling pins."
          detached=pair.0;body=pair.1;fitted=part
        }
        if try detached.mesh().connectedSolids.count != 1 || body.mesh().connectedSolids.count>bodyCount {
          part.pins=false;part.keys=[];part.warning="Pins would leave loose fragments at this seam. Plain cut proposed; adjust the joint before enabling pins."
          detached=pair.0;body=pair.1;fitted=part
        }
        try MeshAudit.checked(detached.mesh());try MeshAudit.checked(body.mesh())
        var valid=fitted;valid.name="Part \(accepted.count+1)";accepted.append(valid);acceptedMeshes.append(try pair.0.mesh());remaining=body
      }catch {if flag.cancelled {throw CancellationError()};rejected["sequence: "+error.localizedDescription,default:0]+=1}
    }
    let trees=acceptedMeshes.map{BVH($0.triangles)}
    for (i,t) in raw.triangles.enumerated() {
      if i%512==0,flag.cancelled {throw CancellationError()}
      for (j,tree) in trees.enumerated() where tree.containsOrTouches(t.center-t.normal*0.001) {
        plan.labels[i]=accepted[j].label;break
      }
    }
    plan.parts=accepted
    if CommandLine.arguments.contains("--assembly-test"){print("Validated assembly proposals: \(accepted.count), rejection details: \(rejected)");fflush(stdout)}
    try plan.validate(mesh:raw)
    return plan
  }
}
