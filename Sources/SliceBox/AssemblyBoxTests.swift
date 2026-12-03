// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyBoxTests {
  static func geometry(_ run:EditingFixTests.Runner)throws {
    let flag=CancellationFlag(),transform=Transform(position:V3(30,-20,11),rotation:V3(18,37,28),scale:1)
    let corners=(0..<8).map{i in transform.apply(V3(i&1==0 ? -4:4,i&2==0 ? -1.5:1.5,i&4==0 ? -10:10))}
    let box=AssemblyFittedBox.fit(corners,cell:0)
    try EngineTests.check(abs(box.volume-480)<0.001,"Oriented fitting recovers a rotated box without empty-space inflation")
    let mesh=try AssemblySensitivityTests.fixture(),tree=BVH(mesh.triangles)
    let fit=try AssemblyBoxFitting.fit(mesh:mesh,tree:tree,options:AssemblyDetectionOptions(),flag:flag)
    let assigned=fit.leaves.flatMap(\.indices)
    try EngineTests.check(assigned.count==fit.grid.ids.count && Set(assigned).count==assigned.count,"Fitted regions cover the whole sampled solid exactly once")
    try EngineTests.check(fit.report.iterations>0 && fit.report.fittedBoxVolume<fit.report.initialBoxVolume*0.8,"Iterative splitting tightens primitive coverage of an articulated model")
    for leaf in fit.leaves {
      for i in leaf.indices {let p=fit.grid.points[i]-leaf.box.center
        try EngineTests.check((0..<3).allSatisfy{abs(simd_dot(p,leaf.box.axes[$0]))<=leaf.box.size[$0]/2+1e-7},"Every fitted box encloses its assigned region")
      }
    }
    var dense=mesh
    for _ in 0..<2 {dense=HighPolyEditingTests.subdivide(dense)}
    let temporary=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("slicebox-box-density-"+UUID().uuidString+".stl")
    defer{try? FileManager.default.removeItem(at:temporary)}
    try STL.write(dense,to:temporary);dense=try STL.read(temporary,center:false)
    let a=try AssemblySolidGrid.build(mesh:mesh,tree:tree,resolution:64,flag:flag)
    let b=try AssemblySolidGrid.build(mesh:dense,tree:BVH(dense.triangles),resolution:64,flag:flag)
    let mismatch=Set(a.ids).symmetricDifference(Set(b.ids)).count
    try EngineTests.check(Double(mismatch)<Double(a.ids.count)*0.005,"Solid sampling remains stable under subdivision and STL float precision")
    let lobes=try ModelEditing.fuse([
      .box(size:V3(20,12,12),center:V3(-12,0,0)),
      .rod(from:V3(-3,0,0),to:V3(9,0,0),r0:1.5,r1:1.5,sides:32),
      .box(size:V3(8,8,8),center:V3(12,0,0))])
    let rotated=lobes.transformed(by:transform)
    var model=EditorModel(name:"Rotated narrow connector",mesh:rotated)
    model.assemblyPlan=try AssemblyDetector.detect(rotated,limit:2,flag:flag)
    try EngineTests.check(!model.assemblyPlan!.parts.isEmpty,"Box connections identify a narrow joint in a rotated model")
    _ = try run(.assembly,EditOptions(),[model])
    let json=try JSONEncoder().encode(model),restored=try JSONDecoder().decode(EditorModel.self,from:json)
    try restored.assemblyPlan!.validate(mesh:rotated)
    try EngineTests.check(restored.assemblyPlan?.detectionBoxes==model.assemblyPlan?.detectionBoxes,"Fitted boxes and editable part associations survive saving")
    let cancelled=CancellationFlag();cancelled.cancel()
    try EngineTests.rejects("Cancelled solid box fitting"){_ = try AssemblyBoxFitting.fit(mesh:mesh,tree:tree,options:AssemblyDetectionOptions(),flag:cancelled)}
    print("PASS: oriented boxes, complete solid coverage, iterative tightening, subdivision stability, rotated necks, persistence and cancellation")
  }
}
