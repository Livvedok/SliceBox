// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import AppKit
import simd

enum AssemblyTests {
  @MainActor static func runIfRequested() {
    guard let i=CommandLine.arguments.firstIndex(of:"--assembly-test"),i+1<CommandLine.arguments.count else{return}
    do {
      let url=URL(fileURLWithPath:CommandLine.arguments[i+1])
      let mesh=try CommandLine.arguments.contains("--assembly-fixture") ? AssemblySensitivityTests.fixture():STL.read(url,center:false)
      var settings=AssemblyDetectionOptions()
      if let j=CommandLine.arguments.firstIndex(of:"--assembly-sensitivity"),j+1<CommandLine.arguments.count,let value=Double(CommandLine.arguments[j+1]){settings.sensitivity=value}
      if CommandLine.arguments.contains("--assembly-legacy"){settings.method = .sections}
      let start=Date()
      let plan:AssemblyPlan
      if let j=CommandLine.arguments.firstIndex(of:"--assembly-apply-plan"),j+1<CommandLine.arguments.count {
        plan=try JSONDecoder().decode(AssemblyPlan.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[j+1])))
        try plan.validate(mesh:mesh)
      }else{plan=try AssemblyDetector.detect(mesh,options:settings,flag:CancellationFlag())}
      let detected=Date().timeIntervalSince(start)
      print("Assembly detection: \(mesh.triangles.count) faces, \(plan.parts.count) parts, \(detected) seconds");fflush(stdout)
      let folder:URL
      if let j=CommandLine.arguments.firstIndex(of:"--assembly-output"),j+1<CommandLine.arguments.count {folder=URL(fileURLWithPath:CommandLine.arguments[j+1])}
      else{folder=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("dist/test-results/assembly-highpoly")}
      try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
      var model=EditorModel(name:url.lastPathComponent,mesh:mesh);model.assemblyPlan=plan
      try JSONEncoder().encode(plan).write(to:folder.appendingPathComponent("plan.json"))
      if CommandLine.arguments.contains("--assembly-fit-only") {
        try JSONSerialization.data(withJSONObject:["sourceTriangles":mesh.triangles.count,"detectedParts":plan.parts.count,"detectionSeconds":detected,"originalPreserved":plan.sourceHash==AssemblyPlan.fingerprint(mesh)],options:[.prettyPrinted,.sortedKeys]).write(to:folder.appendingPathComponent("report.json"))
        try AssemblyDetectionReview.capture(model:model,result:EditingResult(meshes:[mesh],names:[model.name],consumed:[]),output:folder);exit(0)
      }
      guard !plan.parts.isEmpty else{throw SliceBoxError.message("No branches detected")}
      let apply=Date(),result=try AssemblyEngine.run(model:model,options:EditOptions(),flag:CancellationFlag()),elapsed=Date().timeIntervalSince(apply)
      for (i,m) in result.meshes.enumerated(){try STL.write(m,to:folder.appendingPathComponent("part-\(i+1).stl"))}
      try JSONEncoder().encode(plan).write(to:folder.appendingPathComponent("plan.json"))
      var data:[String:Any]=["sourceTriangles":mesh.triangles.count,"method":settings.selectedMethod.rawValue,"sensitivity":settings.sensitivity,"minimumVolumeFraction":settings.minimumVolumeFraction,"detectedParts":plan.parts.count,"detectionSeconds":detected,"applySeconds":elapsed,"outputs":result.meshes.count,"pins":result.assemblyReport!.joints.reduce(0){$0+$1.pins},"partVolumeFractions":Array(result.meshes.dropLast()).map{$0.volume/mesh.volume}.sorted(),"obliqueCuts":plan.parts.filter{simd_reduce_max(abs($0.planeNormal))<0.999}.count,"passed":true]
      if let report=plan.boxFitReport{data["boxFitting"]=try JSONSerialization.jsonObject(with:JSONEncoder().encode(report))}
      try JSONSerialization.data(withJSONObject:data,options:[.prettyPrinted,.sortedKeys]).write(to:folder.appendingPathComponent("report.json"))
      if CommandLine.arguments.contains("--assembly-review"){try AssemblyDetectionReview.capture(model:model,result:result,output:folder)}
      print("PASS: \(result.note), apply \(elapsed) seconds");exit(0)
    }catch{fputs("Assembly benchmark failed: \(error)\n",stderr);exit(1)}
  }
  static func geometry(_ run:EditingFixTests.Runner)throws {
    let flag=CancellationFlag(),cube=Mesh.box(size:V3(20,20,20))
    try MeshAudit.checked(AssemblyGeometry.sphere)
    var model=EditorModel(name:"Assembly fixture",mesh:cube)
    var plan=AssemblyPlan(sourceFaces:cube.triangles.count,sourceHash:AssemblyPlan.fingerprint(cube))
    var part=AssemblyPart(name:"Part 1",label:1);part.pins=false
    for kind in [AssemblyCutKind.box,.ellipsoid,.cylinder] {
      part.kind=kind;part.center=V3(9,0,0);part.size=V3(12,12,28);plan.parts=[part];model.assemblyPlan=plan
      let result=try run(.assembly,EditOptions(),[model])
      try EngineTests.check(result.meshes.count==2 && abs(result.meshes.reduce(0){$0+$1.volume}-cube.volume)<0.02,"Shaped assembly cutters produce paired volume-preserving pieces")
    }
    part.kind = .plane;part.wholePlane=true;part.planePoint = .zero;part.partSeed=V3(0,0,5);part.pins=true
    part.pinWidth=2;part.pinLength=3;plan.parts=[part];model.assemblyPlan=plan
    let keyed=try run(.assembly,EditOptions(),[model])
    try EngineTests.check(keyed.assemblyReport?.joints.first?.pins==1,"Automatic assembly pins fit and are built into the result")
    try EngineTests.check(keyed.meshes[0].bounds.min.z<0 && keyed.meshes[1].volume<4000,"Pin crosses the seam and the other side has a socket")
    let fixture=try LocalPlaneCutTests.figure()
    var detected=try AssemblyDetector.detect(fixture,limit:4,flag:flag)
    print("Detected \(detected.parts.count) assembly parts");fflush(stdout)
    try EngineTests.check(detected.parts.count>=2,"Branch detector proposes distinct assembly regions")
    try EngineTests.check(detected.parts.enumerated().allSatisfy{$0.element.name=="Part \($0.offset+1)"},"Detection uses neutral part labels")
    // Exercise the exact detected sequence with auto-fit enabled, not a manual substitute.
    model=EditorModel(name:"Detected figure",mesh:fixture);model.assemblyPlan=detected
    let assembled=try run(.assembly,EditOptions(),[model])
    try EngineTests.check(assembled.meshes.count>2,"Detected proposals can be applied together")
    let encoded=try JSONEncoder().encode(model),restored=try JSONDecoder().decode(EditorModel.self,from:encoded)
    try restored.assemblyPlan!.validate(mesh:fixture)
    try EngineTests.check(restored.assemblyPlan==detected,"Unapplied assembly regions, cuts and pins survive saving")
    detected.sourceHash="stale";model.assemblyPlan=detected
    do{_ = try AssemblyEngine.run(model:model,options:EditOptions(),flag:flag);throw SliceBoxError.message("Stale plan unexpectedly applied")}
    catch let error as SliceBoxError {try EngineTests.check(error.localizedDescription.contains("does not match"),"Stale source is rejected")}
    let top=cube.triangles.first{$0.normal.z>0.9}!
    var painted=AssemblyPlan(sourceFaces:cube.triangles.count,sourceHash:AssemblyPlan.fingerprint(cube))
    part=AssemblyPart(name:"Part 1",label:1);part.kind = .paint;part.pins=false;painted.parts=[part]
    painted.strokes=[AssemblyStroke(point:V3(0,0,10),normal:V3(0,0,1),radius:7,label:1)]
    let grid=AssemblyPaintGrid(painted.strokes)
    try EngineTests.check(grid.sample(V3(0,0,10),normal:top.normal,base:0).0==1 && grid.sample(V3(0,0,-10),normal:-top.normal,base:0).0==0,"Surface paint stays on the brushed side")
    let (display,mapping,colors)=AssemblyPaint.display(mesh:cube,plan:painted,selected:part.id,radius:7)
    try EngineTests.check(display.triangles.count>cube.triangles.count && mapping.allSatisfy{cube.triangles.indices.contains($0)} && colors.count==display.triangles.count*3,"Coarse faces receive continuous surface paint with original-face picking")
    var eraser=painted;eraser.strokes.append(AssemblyStroke(point:V3(0,0,10),normal:V3(0,0,1),radius:2,label:0))
    try EngineTests.check(AssemblyPaintGrid(eraser.strokes).sample(V3(0,0,10),normal:top.normal,base:0).0==0,"Latest brush strokes can erase without facet selection")
    model=EditorModel(name:"Painted assembly",mesh:cube);model.assemblyPlan=painted
    var o=EditOptions();o.precision=1
    let curved=try run(.assembly,o,[model])
    try EngineTests.check(abs(curved.meshes.reduce(0){$0+$1.volume}-cube.volume)<0.05,"Painted curved seams preserve exterior volume")
    let cancelled=CancellationFlag();cancelled.cancel()
    do{_ = try AssemblyDetector.detect(cube,flag:cancelled);throw SliceBoxError.message("Detection ignored cancellation")}
    catch is CancellationError {}
    print("PASS: neutral part detection, sequential keyed assembly, shaped and continuous painted boundaries, persistence and cancellation")
  }
  @MainActor static func stateChecks()throws {
    let s=AppState(),model=EditorModel(name:"State assembly",mesh:.box(size:V3(20,20,20)))
    s.project.models=[model];s.selected=model.id;s.chooseEditingTool(.assembly);s.addAssemblyPart(.box)
    let part=s.assemblyPart!,context=s.editingContextID
    s.setAssemblyPart(part.id,modelID:model.id,context:context){$0.center.x=9;$0.pins=false}
    let result=try AssemblyEngine.run(model:s.model!,options:s.editOptions,flag:CancellationFlag())
    s.commitEditing(result);s.undo()
    try EngineTests.check(s.model?.id==model.id && s.model?.assemblyPlan?.parts.count==1,"Assembly Apply and Undo preserve the editable plan")
    let before=s.model?.assemblyPlan
    s.setAssemblyPart(part.id,modelID:model.id,context:context){$0.center.x=999}
    try EngineTests.check(s.model?.assemblyPlan==before,"Stale assembly bindings cannot edit a later session")
  }
}
