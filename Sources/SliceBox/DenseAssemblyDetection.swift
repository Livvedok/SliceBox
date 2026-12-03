// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension NativeSolid {
  func simplified(tolerance:Double)throws ->NativeSolid {
    try withExtendedLifetime(self){try NativeSolid(pb_simplify(handle,tolerance))}
  }
}
extension AssemblyDetector {
  // Proposal search and provisional joinery use a bounded detail proxy. Exact
  // cutting still consumes the untouched original and audits every result.
  static func dense(_ raw:Mesh,limit:Int,options:AssemblyDetectionOptions,flag:CancellationFlag)throws ->AssemblyPlan {
    let start=Date(),source=try NativeSolid(raw),extent=length(raw.bounds.size)
    var proxy=try source.mesh(),tolerance=max(0.0002,extent*0.0001)
    for attempt in 0..<5 {
      if flag.cancelled{throw CancellationError()}
      proxy=try source.simplified(tolerance:tolerance).mesh()
      if proxy.triangles.count<=45_000 || attempt==4{break}
      tolerance*=2
    }
    // Do not recurse if a highly detailed surface cannot meet the target.
    if CommandLine.arguments.contains("--assembly-test"){print("Detection proxy: \(raw.triangles.count) → \(proxy.triangles.count) faces, tolerance \(tolerance) mm, \(Date().timeIntervalSince(start)) s");fflush(stdout)}
    var plan=try detect(proxy,limit:limit,options:options,flag:flag,allowProxy:false)
    if flag.cancelled{throw CancellationError()}
    plan.sourceFaces=raw.triangles.count;plan.sourceHash=AssemblyPlan.fingerprint(raw)
    let originalTree=BVH(raw.triangles)
    var parts=[AssemblyPart]()
    for var part in plan.parts {
      if flag.cancelled{throw CancellationError()}
      if part.kind == .plane {
        let section=try PlaneSection.build(mesh:raw,tree:originalTree,point:part.planePoint,normal:part.planeNormal,flag:flag)
        guard let region=section.region(at:part.regionSeed) ?? section.region(at:part.partSeed) else{continue}
        part.regionSeed=region.interior
      }
      part.keys=[];part.keysStale=true
      part.warning="Detected on a detail proxy. Preview validates the cut and fits pins on the original model."
      parts.append(part)
    }
    let retained=Set(parts.map(\.label)),proxyTree=BVH(proxy.triangles)
    var labelByCenter=[VertexKey:Int]()
    for (i,t) in proxy.triangles.enumerated(){labelByCenter[VertexKey(t.center)]=plan.labels[i] ?? 0}
    plan.labels=[:]
    for (i,t) in raw.triangles.enumerated() {
      if i%512==0,flag.cancelled{throw CancellationError()}
      if let (near,_)=proxyTree.nearestTriangle(t.center,limit:pow(tolerance*4,2)),let label=labelByCenter[VertexKey(near.center)],label>0,retained.contains(label){plan.labels[i]=label}
    }
    plan.parts=parts
    try plan.validate(mesh:raw)
    if CommandLine.arguments.contains("--assembly-test"){print("Dense detection complete: \(parts.count) proposals, \(Date().timeIntervalSince(start)) s; original geometry preserved");fflush(stdout)}
    return plan
  }
}
