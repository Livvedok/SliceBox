// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblySensitivityTests {
  static func fixture()throws ->Mesh {
    try ModelEditing.fuse([
      .box(size:V3(20,16,32),center:V3(0,0,16)),
      .rod(from:V3(8,0,22),to:V3(18,0,22),r0:3,r1:1.3,sides:24),
      .rod(from:V3(17.8,0,22),to:V3(21.5,0,22),r0:1.2,r1:1.2,sides:24),
      .box(size:V3(7,6,6),center:V3(24,0,22)),
      .rod(from:V3(0,0,31),to:V3(0,0,36.5),r0:0.65,r1:0.65,sides:24),
      .box(size:V3(2.5,2.5,3),center:V3(0,0,37.5))
    ])
  }
  static func geometry(_ run:EditingFixTests.Runner)throws {
    let mesh=try fixture(),flag=CancellationFlag()
    let coarse=AssemblyDetectionOptions(sensitivity:0,maximumParts:8),fine=AssemblyDetectionOptions(sensitivity:1,maximumParts:8)
    try EngineTests.check(fine.minimumVolumeFraction<coarse.minimumVolumeFraction/30 && fine.trials>coarse.trials && fine.slices>coarse.slices,"Sensitivity changes actual detail thresholds and search resolution")
    let low=try AssemblyDetector.detect(mesh,options:coarse,flag:flag),high=try AssemblyDetector.detect(mesh,options:fine,flag:flag)
    var model=EditorModel(name:"Necks and small detail",mesh:mesh);model.assemblyPlan=high
    let result=try run(.assembly,EditOptions(),[model])
    let smallest=result.meshes.dropLast().map(\.volume).min() ?? mesh.volume
    print("Sensitivity fixture: coarse \(low.parts.count), fine \(high.parts.count), smallest fraction \(smallest/mesh.volume)")
    print("Fixture seams: \(high.parts.map{($0.regionSeed,$0.planeNormal)})")
    try EngineTests.check(smallest/mesh.volume<0.002,"Fine detection retains details below the old fixed volume cutoff")
    try EngineTests.check(high.parts.count>low.parts.count,"Higher sensitivity reveals additional details on the controlled fixture")
    try EngineTests.check(high.parts.contains{abs($0.planeNormal.x)>0.85 && $0.regionSeed.x>17 && $0.regionSeed.x<22.5},"A natural narrow wrist is preferred over an arbitrary larger cross-section")
    try EngineTests.check(high.detectionOptions==fine,"Detection settings are saved with the resulting plan")
    let source=try NativeSolid(Mesh.box(size:V3(10,10,10)))
    var tiny=AssemblyPart(name:"Narrow joint",label:1);tiny.pinWidth=0.4;tiny.pinLength=1
    let layout=try AssemblyJoinery.prepare(source.plane(V3(0,0,1),0,positive:true).mesh(),source.plane(V3(0,0,1),0,positive:false).mesh(),part:tiny,flag:flag)
    try EngineTests.check(layout.keys.isEmpty && !layout.warning.isEmpty,"Unusable pin envelope trials return a warning rather than losing the detected region")
    var limited=fine;limited.maximumParts=1
    let one=try AssemblyDetector.detect(mesh,options:limited,flag:flag)
    try EngineTests.check(one.parts.count<=1,"The requested assembly part limit is respected")
    var invalid=fine;invalid.sensitivity = .nan
    try EngineTests.rejects("Non-finite detection sensitivity"){_ = try AssemblyDetector.detect(mesh,options:invalid,flag:flag)}
    print("PASS: sensitivity thresholds, fine detail, natural wrist seams, persisted settings and bounded part counts")
  }
  @MainActor static func stateChecks()throws {
    let s=AppState();var model=EditorModel(name:"Saved detector settings",mesh:.box(size:V3(20,20,20)))
    var plan=AssemblyPlan(sourceFaces:12,sourceHash:AssemblyPlan.fingerprint(model.mesh));plan.detectionOptions=AssemblyDetectionOptions(sensitivity:0.9,maximumParts:6);model.assemblyPlan=plan
    s.project.models=[model];s.selected=model.id;s.chooseEditingTool(.assembly)
    try EngineTests.check(s.assemblyDetectionOptions==plan.detectionOptions,"Selecting a saved model restores its sensitivity")
    let before=s.model!.assemblyPlan;s.assemblyDetectionOptions.sensitivity=0.1
    try EngineTests.check(s.model!.assemblyPlan==before && s.model!.mesh.triangles.count==12,"Adjusting sensitivity alone does not regenerate cuts or alter geometry")
    let roundtrip=try JSONDecoder().decode(ProjectFile.self,from:JSONEncoder().encode(s.project));try AppState.validate(roundtrip)
    try EngineTests.check(roundtrip.models[0].assemblyPlan?.detectionOptions==plan.detectionOptions,"Saved projects preserve detector settings")
  }
}
