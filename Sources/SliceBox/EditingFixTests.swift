// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

enum EditingFixTests {
  typealias Runner = (ModelEditTool,EditOptions,[EditorModel]) throws -> EditingResult
  static func geometry(_ run: Runner) throws {
    let cube = Mesh.box(size:V3(20,20,20),center:V3(0,0,10))
    var painted = EditorModel(name:"Straight color seam",mesh:cube)
    painted.transform.position = .zero; painted.editColors = [2:1,3:1]
    var options = EditOptions()
    options.connectors = true; options.connectorWidth = 200 // must not leak into color joinery
    let plain = try run(.part,options,[painted])
    try EngineTests.check(plain.meshes.count == 2,"Plain color cut ignores plane-cut pin settings")
    var caps = 0
    for mesh in plain.meshes { for t in mesh.triangles where abs(t.normal.z)>0.9999 && t.center.z>0.001 && t.center.z<19.999 {
      caps += 1
      try EngineTests.check(t.vertices.allSatisfy { abs($0.z-14)<0.0001 },"Color-cut interfaces are exact planes with no cone or saw teeth")
    } }
    try EngineTests.check(caps>=4,"Both plain color pieces have planar caps")
    options.precision = 2
    let coarse = try run(.part,options,[painted])
    try EngineTests.check(abs(coarse.meshes.reduce(0) { $0+$1.volume }-cube.volume)<0.01,"Flat cut is independent of voxel spacing")
    var sixRegions = painted
    sixRegions.editColors = Dictionary(uniqueKeysWithValues:cube.triangles.indices.map { ($0,$0/2) })
    options.connectors = false
    let six = try run(.part,options,[sixRegions])
    try EngineTests.check(six.meshes.count == 6 && abs(six.meshes.reduce(0) { $0+$1.volume }-cube.volume)<0.01,"Multi-region flat cells preserve volume without voxel teeth")
    options.connectorWidth = 3; options.connectorHeight = 3; options.connectorCount = 2
    options.partConnectors = true
    _ = try run(.part,options,[painted])
    var model = painted; model.editColors = nil
    for kind in ConnectorKind.allCases {
      options = EditOptions(); options.point = V3(0,0,10); options.connectors = true
      options.connectorType = kind.rawValue; options.connectorCount = 1; options.keys = [options.point]
      _ = try run(.cut,options,[model])
    }
    options = EditOptions(); options.point = V3(0,0,10); options.connectorCount = 1
    let offCenter = Mesh.box(size:V3(6,6,20),center:V3(5,5,10))
    let offKeys = ModelEditing.generatedKeys(mesh:offCenter,options:options)
    try EngineTests.check(!offKeys.isEmpty && length(offKeys[0]-V3(5,5,10))<1,"Adaptive pin placement finds an off-grid cut with ample room")
    var narrow = EditorModel(name:"Off-grid keyed cut",mesh:offCenter); narrow.transform.position = .zero
    options.connectors = true; _ = try run(.cut,options,[narrow])
    let outer = try NativeSolid(.rod(from:.zero,to:V3(0,0,20),r0:10,r1:10,sides:48))
    let hole = try NativeSolid(.rod(from:V3(0,0,-1),to:V3(0,0,21),r0:5,r1:5,sides:48))
    let annulus = try outer.boolean(hole,1).mesh()
    options.connectorWidth = 3; options.connectorHeight = 3; options.connectorCount = 2
    let ringKeys = ModelEditing.generatedKeys(mesh:annulus,options:options)
    try EngineTests.check(ringKeys.count == 2,"Adaptive pin placement finds two pins in an annular cross-section")
    var ring = EditorModel(name:"Ring keyed cut",mesh:annulus); ring.transform.position = .zero
    _ = try run(.cut,options,[ring])
    let thin = Mesh.box(size:V3(20,20,2),center:V3(0,0,10))
    options.connectorHeight = 4
    try EngineTests.check(ModelEditing.generatedKeys(mesh:thin,options:options).isEmpty,"Pin fitting rejects insufficient embed depth despite ample surface area")
    let left = Mesh.box(size:V3(6,6,20),center:V3(-8,0,10)),right = Mesh.box(size:V3(6,6,20),center:V3(8,0,10))
    let islands = try ModelEditing.fuse([left,right])
    options.connectorWidth = 4
    try EngineTests.check(ModelEditing.generatedKeys(mesh:islands,options:options).count == 2,"Pin placement handles disconnected cut islands")
    var islandModel = EditorModel(name:"Disconnected keyed cut",mesh:islands); islandModel.transform.position = .zero
    _ = try run(.cut,options,[islandModel])
    options.connectorByAngle = true; options.connectorAngle = 10; options.connectorTop = -1
    options.connectorType = ConnectorKind.round.rawValue
    try MeshAudit.checked(ModelEditing.connector(at:.zero,normal:V3(0,0,1),options:options,clearance:0))
    print("PASS: exact flat color caps, isolated plain/keyed joinery, all seven pin types and off-grid/annular/disconnected placement")
  }
  @MainActor static func stateChecks() throws {
    let state = AppState()
    var model = EditorModel(name:"Plane target",mesh:.box(size:V3(20,20,20),center:V3(0,0,10)))
    model.transform.position = .zero; state.project.models = [model]; state.selected = model.id
    state.activateEditing(); state.chooseEditingTool(.cut)
    let original = state.model!.transform, context = state.editingContextID
    state.editOptions.keys = [state.editOptions.point+V3(2,0,0)]
    try EngineTests.check(state.setCutPlane(point:V3(3,0,10),normal:V3(1,0,0),context:context,modelID:model.id),"Plane axis edits accept a live target")
    try EngineTests.check(state.model!.transform == original && !state.canUndo,"Plane handles do not move the model or change project geometry")
    try EngineTests.check(abs(simd_dot(state.editOptions.keys[0]-state.editOptions.point,state.editOptions.normal))<0.00001,"Keys follow the plane when translated or rotated")
    let view = ModelSceneView(frame:NSRect(x:0,y:0,width:800,height:600)); view.state = state; view.scene = SCNScene()
    let root = SCNNode(); root.name = "world"; root.eulerAngles.x = -.pi/2; view.scene!.rootNode.addChildNode(root)
    let camera = SCNNode(); camera.camera = SCNCamera(); view.scene!.rootNode.addChildNode(camera); view.pointOfView = camera
    view.setupCamera(); view.rebuild()
    for axis in 0..<3 { try EngineTests.check(root.childNode(withName:"plane-gizmo:move:\(axis):\(model.id):\(context)",recursively:true) != nil,"Plane translation handles render all axes") }
    state.planeGizmoMode = .rotate; view.refreshEditingGuides()
    for axis in 0..<3 { try EngineTests.check(root.childNode(withName:"plane-gizmo:rotate:\(axis):\(model.id):\(context)",recursively:true) != nil,"Plane rotation handles render all axes") }
    state.chooseEditingTool(.part)
    try EngineTests.check(!state.setCutPlane(point:.zero,normal:V3(0,0,1),context:context,modelID:model.id),"Stale plane gestures cannot modify another tool")
    let parts = [Mesh.box(size:V3(20,20,40),center:V3(0,0,20)),Mesh.box(size:V3(6,6,4),center:V3(0,0,26)),Mesh.box(size:V3(5,5,4),center:V3(0,0,34))]
    state.editingPreview = EditingResult(meshes:parts,names:["Body","Part 2","Part 3"],consumed:[model.id])
    state.editingPreviewMode = .separated; state.previewSeparationAxis = .z; state.previewSeparation = 12
    let offsets = state.previewOffsets()
    let intervals = parts.indices.map { (parts[$0].bounds.min.z+offsets[$0].z,parts[$0].bounds.max.z+offsets[$0].z) }.sorted { $0.0<$1.0 }
    for i in 1..<intervals.count { try EngineTests.check(intervals[i].0-intervals[i-1].1>=11.999,"Separated nested parts have a real gap, rather than moving together") }
    state.previewSeparationTarget = .selected; state.selectedPreviewPart = 1
    state.setSelectedPreviewGap(12)
    let selected = state.previewOffsets()
    try EngineTests.check(selected[0] == .zero && selected[2] == .zero && length(selected[1])>0,"Selected-only separation leaves every other part in place")
    try EngineTests.check(state.project.models[0].transform == original && state.editingPreview!.meshes[1].bounds.min == parts[1].bounds.min,"Separation changes display offsets only")
    state.selectedPreviewPart = 2; state.setSelectedPreviewGap(8)
    try EngineTests.check(state.previewOffset(1) == selected[1],"Separating another part preserves the first part's independent offset")
    state.reassemblePreview()
    try EngineTests.check(state.previewOffsets().allSatisfy { $0 == .zero },"Zero spacing restores the assembled preview")
    print("PASS: independent plane handles, stale-gesture rejection, pins following planes and collision-free / selected-only preview separation")
  }
}
