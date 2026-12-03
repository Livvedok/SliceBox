// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import simd

enum LargeModelRegressionTests {
  static func geometry(_ run:EditingFixTests.Runner)throws {
    var model=EditorModel(name:"Closed path highlights",mesh:.box(size:V3(20,20,20),center:V3(0,0,10)));model.transform.position = .zero
    var o=EditOptions();o.point=V3(0,0,10);o.normal=V3(0,1,0)
    o.path=[V3(-4,0,6),V3(4,0,6),V3(4,0,14),V3(-4,0,14),V3(-4,0,6)]
    let mask=try ModelEditing.freeCutMask(model:model,options:o,flag:CancellationFlag())
    let surface=try CutSurfaceAreas.build(source:NativeSolid(model.mesh),cutter:mask,flag:CancellationFlag())
    try EngineTests.check(surface.areas.count==1 && abs(surface.areas[0].area-640)<0.01,"Closing the path highlights its complete 640 mm² cutting wall")
    let curtain=ModelEditing.freeCutCurtain(model:model,options:o,path:o.path)
    try EngineTests.check(curtain.triangles.count==8 && curtain.triangles.allSatisfy{$0.area>0},"All four closed-path segments retain a visible cutting curtain")
    let draft=ModelEditing.freeCutCurtain(model:model,options:o,path:[o.path[0],V3(3,0,8)])
    try EngineTests.check(draft.triangles.count==2,"The first anchor and pointer already form a visible draft plane")
    o.surfaceAreas=[surface.areas[0].reference(count:1)]
    let cut=try run(.freeCut,o,[model])
    try EngineTests.check(cut.meshes.count==2 && abs(cut.meshes.reduce(0){$0+$1.volume}-8000)<0.01,"Closed scoped path splits exact geometry without sampled-volume errors")
    o.path.append(o.path[0]);_=try run(.freeCut,o,[model])
    model.transform.scale=30;o.path=o.path.map{model.transform.apply($0)};o.point=model.transform.apply(o.point);o.surfaceAreas=nil
    _=try run(.freeCut,o,[model])
    print("PASS: closed-path cut surfaces, draft/closed curtains, repeated close and large bounds without sampling limits")
  }
  @MainActor static func diagnosticsIfRequested() {
    if let i=CommandLine.arguments.firstIndex(of:"--large-import-test"),i+1<CommandLine.arguments.count {
      do {
        let start=Date(),url=URL(fileURLWithPath:CommandLine.arguments[i+1])
        let cancelled=CancellationFlag();cancelled.cancel()
        try EngineTests.rejects("Cancelled import preserves the document"){_ = try STL.read(url,flag:cancelled)}
        let mesh=try STL.read(url,center:false)
        try EngineTests.check(mesh.triangles.count>2_000_000,"A model above the retired face limit imports")
        print("PASS: imported \(mesh.triangles.count) triangles / \((try url.resourceValues(forKeys:[.fileSizeKey])).fileSize ?? 0) bytes in \(Date().timeIntervalSince(start)) s; volume \(mesh.volume)");exit(0)
      }catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
    }
    guard let i=CommandLine.arguments.firstIndex(of:"--dense-detection-ui-test"),i+1<CommandLine.arguments.count else{return}
    do {
      let mesh=try STL.read(URL(fileURLWithPath:CommandLine.arguments[i+1]),center:false),state=AppState()
      let model=EditorModel(name:"Dense detection fixture",mesh:mesh);state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.assembly)
      var beats=0,last=Date(),maximumGap=0.0
      let timer=Timer.scheduledTimer(withTimeInterval:0.01,repeats:true){_ in let now=Date();maximumGap=max(maximumGap,now.timeIntervalSince(last));last=now;beats+=1}
      let start=Date();state.detectAssemblyParts()
      while state.busy && Date().timeIntervalSince(start)<180 {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
      timer.invalidate()
      try EngineTests.check(!state.busy && state.error==nil && !(state.model?.assemblyPlan?.parts.isEmpty ?? true),"Dense model detection completes with proposals")
      try EngineTests.check(beats>100 && maximumGap<1,"Detection leaves the main event loop responsive")
      try EngineTests.check(state.model?.mesh.triangles.count==mesh.triangles.count && state.model?.assemblyPlan?.sourceHash==AssemblyPlan.fingerprint(mesh),"Detection preserves every original source triangle")
      state.detectAssemblyParts();state.cancelFlag.cancel()
      let cancel=Date();while state.busy && Date().timeIntervalSince(cancel)<15 {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
      try EngineTests.check(!state.busy,"Dense detection acknowledges cancellation")
      print("PASS: \(mesh.triangles.count) faces, \(Date().timeIntervalSince(start)) s including cancellation, \(beats) UI heartbeats, maximum gap \(maximumGap) s");exit(0)
    }catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
  }
}
