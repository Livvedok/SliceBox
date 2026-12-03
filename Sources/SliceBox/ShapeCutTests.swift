// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum ShapeCutTests {
  static func fixture(_ parts:[AssemblyPart])->EditorModel {
    var model=EditorModel(name:"Shape cut fixture",mesh:.box(size:V3(40,40,40)))
    var plan=AssemblyPlan(sourceFaces:model.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(model.mesh));plan.parts=parts;model.assemblyPlan=plan
    return model
  }
  static func part(_ kind:AssemblyCutKind,_ label:Int=1,center:V3 = .zero,size:V3=V3(20,20,20),pins:Bool=true)->AssemblyPart {
    var p=AssemblyPart(name:"Cutter \(label)",label:label);p.kind=kind;p.center=center;p.size=size;p.pins=pins;p.pinWidth=1.5;p.pinLength=2;p.autoSize=false;return p
  }
  static func geometry(_ run:(EditorModel)throws ->EditingResult)throws {
    for kind in [AssemblyCutKind.box,.ellipsoid,.cylinder] {
      let model=fixture([part(kind)])
      let output=try run(model)
      try EngineTests.check(output.meshes.count==2,"\(kind.rawValue) creates a keyed part and a closed body")
      let layout=try ShapeCutLayout(model:model,flag:CancellationFlag()),placements=try layout.pins(flag:CancellationFlag()).0
      try EngineTests.check(!placements.isEmpty,"Keys fit the actual curved or planar shape interface")
      for pin in placements {
        let male=try NativeSolid(ModelEditing.connector(at:pin.key.point,normal:pin.key.normal,options:pin.options,clearance:0))
        let a=try NativeSolid(output.meshes[pin.a]).boolean(male,2).volume,b=try NativeSolid(output.meshes[pin.b]).boolean(male,2).volume
        try EngineTests.check(abs(a-male.volume)<0.001 && b<0.001,"Every key has one complete male and one mating socket")
      }
      var plain=model;plain.assemblyPlan!.parts[0].pins=false
      let noKeys=try run(plain)
      try EngineTests.check(abs(noKeys.meshes.reduce(0){$0+$1.volume}-64000)<0.01,"Shape cutting preserves original material before adding clearance")
    }
    let a=part(.box,center:V3(20,0,0),size:V3(40,80,80))
    let b=part(.box,2,center:V3(0,20,0),size:V3(80,40,80))
    var model=fixture([a,b]);let crossed=try run(model)
    let crossPins=try ShapeCutLayout(model:model,flag:CancellationFlag()).pins(flag:CancellationFlag()).0
    try EngineTests.check(crossPins.count==4 && Set(crossPins.map{"\($0.a)/\($0.b)"}).count==4,"Crossing cutters key every retained mating interface")
    try EngineTests.check(crossed.meshes.count==4,"Overlapping volume cutters partition the full plan into four keyed solids")
    var sphere=part(.ellipsoid,2,center:V3(-6,0,0),size:V3(24,18,22));sphere.rotation=V3(15,20,30)
    model=fixture([a,sphere]);_ = try run(model)
    var plane=part(.plane,3);plane.wholePlane=true;plane.planeNormal=V3(0,1,0);plane.planePoint = .zero
    model=fixture([part(.ellipsoid),plane]);_ = try run(model)
    model.transform=Transform(position:V3(12,25,5),rotation:V3(17,31,9),scale:1.3);_ = try run(model)
    var dense=fixture([part(.cylinder,center:V3(14,0,0),size:V3(20,26,30))])
    for _ in 0..<6 {dense.mesh=HighPolyEditingTests.subdivide(dense.mesh)}
    dense.assemblyPlan!.sourceFaces=dense.mesh.triangles.count;dense.assemblyPlan!.sourceHash=AssemblyPlan.fingerprint(dense.mesh)
    _ = try run(dense)
    var manual=fixture([part(.ellipsoid)])
    let fitted=try ShapeCutLayout(model:manual,flag:CancellationFlag()).refreshed(manual.assemblyPlan!.parts[0].id,flag:CancellationFlag())
    manual.assemblyPlan!.parts[0]=fitted;manual.assemblyPlan!.parts[0].automaticPins=false;_ = try run(manual)
    manual.assemblyPlan!.parts[0].keys[0].point = .zero
    try EngineTests.rejects("An off-interface manual shape key is rejected"){_ = try ShapeCutEngine.run(model:manual,options:EditOptions(),flag:CancellationFlag())}
    let outside=fixture([part(.box,center:V3(100,0,0),pins:false)])
    try EngineTests.rejects("A cutter outside the source cannot silently pass"){_ = try ShapeCutEngine.run(model:outside,options:EditOptions(),flag:CancellationFlag())}
    let cancelled=CancellationFlag();cancelled.cancel()
    try EngineTests.rejects("Cancelled shape cut"){_ = try ShapeCutEngine.run(model:model,options:EditOptions(),flag:cancelled)}
    print("PASS: keyed box/sphere/cylinder cuts, curved interfaces, overlapping and mixed plane plans, source volume, transforms, manual keys and cancellation")
  }
  @MainActor static func interactions()throws {
    let state=AppState(),model=fixture([part(.box)])
    state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.shapeCut)
    let id=state.assemblyPart!.id,old=state.assemblyPart!.size
    state.cutterKeepProportions=true;state.resizeCutter(id,axis:0,value:30)
    try EngineTests.check(state.assemblyPart?.size==V3(30,30,30),"Linked numeric resizing scales every dimension")
    state.undo();state.selected=model.id;state.assemblySelectedPart=id
    state.cutterKeepProportions=false;state.resizeCutter(id,axis:1,value:32)
    try EngineTests.check(state.assemblyPart?.size==V3(old.x,32,old.z),"Independent resizing changes only the requested axis")
    let before=state.assemblyPart!.size;state.resizeCutter(id,axis:0,value:0)
    try EngineTests.check(state.assemblyPart!.size==before,"Invalid cutter sizes preserve the original")
    state.refreshAssemblyPins();let start=Date()
    while state.busy && Date().timeIntervalSince(start)<20{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    try EngineTests.check(!state.busy && state.error==nil && state.assemblyPart?.keys.isEmpty==false,"Actual refresh fits shape keys against the complete plan")
    let view=ModelSceneView(frame:NSRect(x:0,y:0,width:800,height:600));view.state=state;view.scene=SCNScene()
    let camera=SCNNode();camera.camera=SCNCamera();view.scene!.rootNode.addChildNode(camera);view.pointOfView=camera;view.setupCamera()
    var orientation=camera.simdOrientation
    let position=camera.simdPosition,pivot=view.orbitPivot(),options=state.editOptions,geometry=state.model!.transform
    view.panCamera(dx:40,dy:20)
    let movedPivot=view.orbitPivot(),moved=camera.simdPosition
    try EngineTests.check(length(movedPivot-pivot)>0 && camera.simdOrientation==orientation && moved != position,"Panning translates the pivot and camera without rotation")
    let sceneDelta=view.worldPoint(movedPivot-pivot)
    try EngineTests.check(simd_length((moved-position)-SIMD3<Float>(Float(sceneDelta.x),Float(sceneDelta.y),Float(sceneDelta.z)))<0.0001,"Pan preserves camera-to-pivot offset")
    view.zoomCamera(0.1);view.updateOrbitPivot()
    try EngineTests.check(view.orbitPivot()==movedPivot,"Zoom and view updates retain the manually moved pivot")
    view.orbitCamera(dx:12,dy:4);orientation=camera.simdOrientation
    try EngineTests.check(view.orbitPivot()==movedPivot,"Orbit retains the manually moved pivot")
    let space=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!
    view.keyDown(with:space)
    try EngineTests.check(view.spacePressed,"Space activates camera pan override")
    let wheel=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:10,wheel2:20,wheel3:0)!
    let p=camera.simdPosition;view.scrollWheel(with:NSEvent(cgEvent:wheel)!)
    try EngineTests.check(camera.simdPosition != p && camera.simdOrientation==orientation,"Space plus two-axis trackpad scrolling pans instead of zooming")
    let release=NSEvent.keyEvent(with:.keyUp,location:.zero,modifierFlags:[],timestamp:1,windowNumber:0,context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!
    view.keyUp(with:release);try EngineTests.check(!view.spacePressed,"Releasing Space restores normal input")
    let middle=CGEvent(mouseEventSource:nil,mouseType:.otherMouseDown,mouseCursorPosition:CGPoint(x:400,y:300),mouseButton:.center)!
    view.otherMouseDown(with:NSEvent(cgEvent:middle)!)
    try EngineTests.check(view.cameraPanGesture,"Middle mouse starts panning without invoking a tool")
    let middleDrag=CGEvent(mouseEventSource:nil,mouseType:.otherMouseDragged,mouseCursorPosition:CGPoint(x:425,y:315),mouseButton:.center)!
    middleDrag.setDoubleValueField(.mouseEventDeltaX,value:25);middleDrag.setDoubleValueField(.mouseEventDeltaY,value:15)
    let beforeMiddle=camera.simdPosition;view.otherMouseDragged(with:NSEvent(cgEvent:middleDrag)!)
    try EngineTests.check(camera.simdPosition != beforeMiddle,"Actual middle-drag routing moves camera and pivot")
    let middleUp=CGEvent(mouseEventSource:nil,mouseType:.otherMouseUp,mouseCursorPosition:.zero,mouseButton:.center)!
    view.otherMouseUp(with:NSEvent(cgEvent:middleUp)!)
    try EngineTests.check(!view.cameraPanGesture,"Middle release stops panning")
    view.focusSelection();try EngineTests.check(view.cameraPanOffset == .zero,"Frame selection resets the custom pivot")
    try EngineTests.check(state.editOptions==options && state.model!.transform==geometry,"Panning does not edit the cutter, model or options")
    print("PASS: linked/independent size controls, invalid-size protection, full-plan refresh, camera pan/zoom/Space routing and pivot reset")
  }
}
