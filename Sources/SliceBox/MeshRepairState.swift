// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct RepairAnalysis: Sendable {
  let audit:MeshAudit
  let open:[(V3,V3)],junctions:[(V3,V3)],winding:[(V3,V3)]
  let vertices:[V3]
  static func build(_ mesh:Mesh,flag:CancellationFlag)throws -> RepairAnalysis {
    let audit=MeshAudit(mesh)
    if flag.cancelled {throw CancellationError()}
    if audit.nonFiniteVertices>0 {return RepairAnalysis(audit:audit,open:[],junctions:[],winding:[],vertices:[])}
    var points=[V3](),lookup=[VertexKey:Int](),edges=[EdgeKey:(Int,Int,Int,Int)](),incident=[[Int]]()
    for (i,t) in mesh.triangles.enumerated(){
      if i%512==0,flag.cancelled {throw CancellationError()}
      var ids=[Int]()
      for p in t.vertices {let key=VertexKey(p);if let id=lookup[key]{ids.append(id)}else{lookup[key]=points.count;ids.append(points.count);points.append(p);incident.append([])}}
      for id in ids {incident[id].append(i)}
      for j in 0..<3 {let a=ids[j],b=ids[(j+1)%3],key=EdgeKey(a,b),old=edges[key] ?? (0,0,-1,-1);edges[key]=(old.0+1,old.1+(a<b ? 1:-1),old.0==0 ? i:old.2,old.0==1 ? i:old.3)}
    }
    var open=[(V3,V3)](),junctions=[(V3,V3)](),winding=[(V3,V3)]()
    var neighbors=Array(repeating:[Int](),count:mesh.triangles.count)
    for (key,value) in edges {
      let pair=(points[key.a],points[key.b])
      if value.0==1,open.count<5000 {open.append(pair)}
      if value.0>2,junctions.count<5000 {junctions.append(pair)}
      if value.0==2,value.1 != 0,winding.count<5000 {winding.append(pair)}
      if value.0==2 {neighbors[value.2].append(value.3);neighbors[value.3].append(value.2)}
    }
    var vertices=[V3]()
    for (id,faces) in incident.enumerated(){
      if id%512==0,flag.cancelled {throw CancellationError()}
      var remaining=Set(faces);guard let first=remaining.popFirst() else {continue};var stack=[first]
      while let face=stack.popLast(){for other in neighbors[face] where remaining.remove(other) != nil {stack.append(other)}}
      if !remaining.isEmpty,vertices.count<500 {vertices.append(points[id])}
    }
    return RepairAnalysis(audit:audit,open:open,junctions:junctions,winding:winding,vertices:vertices)
  }
}
extension AppState {
  func updateRepairAnalysis(){
    guard editingTool == .repair,let model else {
      repairAnalysisFlag.cancel();repairAnalysisTask?.cancel();repairAnalysisPending=nil
      if repairAnalysisPreparing {repairAnalysisPreparing=false};return
    }
    if let signature=repairAnalysisSignature,signature.matches(model),repairAnalysis != nil {return}
    if let pending=repairAnalysisPending,pending.matches(model) {return}
    repairAnalysisFlag.cancel();repairAnalysisTask?.cancel()
    let flag=CancellationFlag(),signature=CutSourceSignature(model)
    repairAnalysisFlag=flag;repairAnalysisPending=signature;repairAnalysisPreparing=true;repairAnalysis=nil
    repairAnalysisTask=Task {
      do {
        let result=try await Task.detached(priority:.userInitiated){try RepairAnalysis.build(model.world,flag:flag)}.value
        guard !flag.cancelled,let current=self.model,signature.matches(current),editingTool == .repair else {return}
        repairAnalysis=result;repairAnalysisSignature=signature;repairAnalysisPending=nil;repairAnalysisPreparing=false
      } catch {
        guard !flag.cancelled else {return};repairAnalysisPending=nil;repairAnalysisPreparing=false
      }
    }
  }
}
