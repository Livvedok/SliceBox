// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import ImageIO

enum EditingTests {
  @MainActor static func stateChecks() throws {
    try retainedBindingChecks()
    let state = AppState()
    var model = EditorModel(
      name: "Undo source", mesh: .box(size: V3(20, 20, 20), center: V3(0, 0, 10)))
    model.transform.position = .zero
    state.project.models = [model]
    state.selected = model.id
    state.editingTool = .cut
    var options = EditOptions()
    options.point = V3(0, 0, 10)
    let result = try ModelEditing.run(
      tool: .cut, models: [model], options: options, flag: CancellationFlag())
    state.editOptions.keys = [V3(1,2,3)]
    state.editOptions.selectedAnchor = 0
    let retained = state.editingCoordinateBinding(isKey: true, index: 0, axis: 0)
    state.editingPreview = result
    state.commitEditing(result)
    try EngineTests.check(
      state.project.models.count == 2 && state.editingPreview == nil && state.canUndo,
      "Applying a cut commits two models and clears the pending preview")
    for item in state.project.models { try MeshAudit.checked(item.world) }
    state.undo()
    try EngineTests.check(
      state.project.models.count == 1 && state.project.models[0].id == model.id
        && state.model != nil, "Undo restores the original model and a valid selection")
    let beforeStaleWrite = state.editOptions
    _ = retained.wrappedValue
    retained.wrappedValue = 999
    try EngineTests.check(state.editOptions == beforeStaleWrite, "Undo cannot revive a field from before cut commit")
    state.redo()
    try EngineTests.check(
      state.project.models.count == 2 && state.model != nil,
      "Redo restores manifold cut objects and selection")
    let restored = try JSONDecoder().decode(
      ProjectFile.self, from: JSONEncoder().encode(state.project))
    for item in restored.models { try MeshAudit.checked(item.world) }
    for _ in 0..<20 {
      state.undo()
      let repeated = try ModelEditing.run(tool: .cut, models: state.selectedModels,
        options: options, flag: CancellationFlag())
      state.commitEditing(repeated)
      for item in state.project.models { try MeshAudit.checked(item.world) }
    }
    print("PASS: 20 repeated cut/apply/undo cycles, redo, retained binding after commit/undo and saved-project topology")
  }
  @MainActor static func retainedBindingChecks() throws {
    let state = AppState()
    let model = EditorModel(name: "Binding fixture", mesh: .box(size: V3(20,20,20), center: .zero))
    state.project.models = [model]
    state.selected = model.id
    let defaults = ConnectorSettings(height: 4, width: 4, top: 3, tolerance: 0.1, flip: false)
    // Exercise the actual bindings used by the inspector after their views vanish.
    for iteration in 0..<1000 {
      let key = (iteration / 8) % 2 == 0
      state.chooseEditingTool(key ? .cut : .freeCut)
      state.editOptions.keys = [V3(1,2,3), V3(4,5,6)]
      state.editOptions.path = [V3(1,2,3), V3(4,5,6)]
      state.editOptions.selectedAnchor = 0
      let coordinate = state.editingCoordinateBinding(isKey: key, index: 0, axis: 0)
      let reference = state.editingPointReference(isKey: key, index: 0)
      let override = state.connectorBinding(\.height, reference: reference, defaults: defaults)
      coordinate.wrappedValue = 7
      try EngineTests.check(state.editingPoint(reference)?.x == 7, "Live point binding edits its target")
      switch iteration % 8 {
      case 0: state.editOptions.selectedAnchor = -1
      case 1: state.editOptions.keys = []; state.editOptions.path = []
      case 2: state.chooseEditingTool(.hollow)
      case 3:
        state.editOptions.keys.remove(at: 0); state.editOptions.path.remove(at: 0)
      case 4:
        state.editOptions.keyGeneration = UUID(); state.editOptions.pathGeneration = UUID()
        state.editOptions.keys = [V3(8,8,8), V3(9,9,9)]
        state.editOptions.path = [V3(8,8,8), V3(9,9,9)]
      case 5: state.selected = UUID()
      case 6: state.editOptions.selectedAnchor = 1
      default: state.editingContextID = UUID()
      }
      let unchanged = state.editOptions
      _ = coordinate.wrappedValue
      coordinate.wrappedValue = 999
      _ = override.wrappedValue
      override.wrappedValue = 999
      state.setEditingPoint(V3(999,999,999), reference: reference)
      try EngineTests.check(state.editOptions == unchanged, "Stale field and drag callbacks cannot change another point")
      state.selected = model.id
    }
    state.chooseEditingTool(.cut)
    state.editOptions.point = .zero
    state.editOptions.connectorCount = 1
    state.editOptions.connectorWidth = 3
    state.editOptions.connectorTop = 2
    state.refreshConnectors()
    try EngineTests.check(!state.editOptions.keys.isEmpty, "Connector refresh fixture generates a key")
    state.editOptions.selectedAnchor = 0
    let oldKey = state.editingCoordinateBinding(isKey: true, index: 0, axis: 0)
    let oldReference = state.editingPointReference(isKey: true, index: 0)
    let oldCount = state.editOptions.keys.count
    state.refreshConnectors()
    try EngineTests.check(state.editOptions.keys.count == oldCount, "Same-count key refresh fixture")
    let refreshed = state.editOptions
    _ = oldKey.wrappedValue
    oldKey.wrappedValue = 999
    try EngineTests.check(state.editOptions == refreshed && state.editingPoint(oldReference) == nil,
      "Refreshing the same number of keys invalidates old fields and drag targets")
    state.editOptions.keyOverrides[0] = defaults
    state.editOptions.keys.append(V3(0,0,0))
    try EngineTests.check(state.editOptions.keyOverrides[0] == defaults,
      "Adding a key preserves existing connector dimensions")
    let invalid = state.editingCoordinateBinding(isKey: false, index: -1, axis: 0)
    _ = invalid.wrappedValue
    invalid.wrappedValue = 1
    print("PASS: 1000 retained cut-field / connector / drag binding transitions, including selectedAnchor = -1")
  }
  static func run() throws {
    let cube = Mesh.box(size: V3(20, 20, 20), center: V3(0, 0, 10))
    var primary = EditorModel(name: "Editing cube", mesh: cube)
    primary.transform.position = .zero
    var second = EditorModel(name: "Operand", mesh: cube.map { $0 + V3(10, 0, 0) })
    second.transform.position = .zero
    let flag = CancellationFlag()
    let auditDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("dist/test-results/editing-topology")
    try FileManager.default.createDirectory(at: auditDirectory, withIntermediateDirectories: true)
    var auditRecords = [[String: Any]]()
    var caseIndex = 0
    func run(_ tool: ModelEditTool, _ options: EditOptions, _ models: [EditorModel]? = nil,steps:[CutPlaneStep]?=nil) throws
      -> EditingResult
    {
      caseIndex += 1
      let result: EditingResult
      if let steps { result=try ModelEditing.runCutPlan(model:(models ?? [primary])[0],steps:steps,flag:flag) }
      else { result = try ModelEditing.run(tool:tool,models:models ?? [primary],options:options,flag:flag) }
      for (object, mesh) in result.meshes.enumerated() {
        let audit = MeshAudit(mesh)
        try EngineTests.check(audit.valid, "\(tool.rawValue) produces valid manifold topology")
        let file = auditDirectory.appendingPathComponent("case-\(caseIndex)-object-\(object+1).stl")
        try STL.write(mesh, to: file)
        let restored = try STL.read(file, center: false)
        let stlAudit = MeshAudit(restored)
        try EngineTests.check(
          stlAudit.valid, "\(tool.rawValue) remains manifold after STL export/import")
        let encoder = JSONEncoder()
        auditRecords.append([
          "case": caseIndex, "tool": tool.rawValue, "object": object + 1,
          "file": file.lastPathComponent,
          "mode": [
            "hollow": options.hollowMode, "infill": options.infill, "boolean": options.booleanMode,
            "connectors": String(options.connectors), "shape": options.connectorType,
            "label": options.labelType, "labelMode": options.labelMode,
          ],
          "mesh": try JSONSerialization.jsonObject(with: encoder.encode(audit)),
          "stlRoundTrip": try JSONSerialization.jsonObject(with: encoder.encode(stlAudit)),
        ])
        try JSONSerialization.data(
          withJSONObject: [
            "casesCompleted": caseIndex, "objectsChecked": auditRecords.count,
            "results": auditRecords,
          ], options: [.prettyPrinted, .sortedKeys]
        ).write(to: auditDirectory.appendingPathComponent("report.json"), options: .atomic)
      }
      print(
        "Editing \(tool.rawValue): \(result.meshes.count) manifold result(s), including STL round-trip"
      )
      fflush(stdout)
      return result
    }
    var o = EditOptions()
    o.point = V3(0, 0, 10)
    o.precision = 1
    for (mode, volume) in [("Union", 12000.0), ("Difference", 4000.0), ("Intersection", 4000.0)] {
      o.booleanMode = mode
      let r = try run(.boolean, o, [primary, second])
      try EngineTests.check(abs(r.meshes[0].volume - volume) < 0.01, "Boolean \(mode) exact volume")
    }
    let cut = try run(.cut, o)
    try EngineTests.check(
      cut.meshes.count == 2 && abs(cut.meshes.reduce(0) { $0 + $1.volume } - 8000) < 0.01,
      "Plane cut preserves volume and caps both halves")
    o.connectors = true
    o.connectorCount = 1
    o.connectorWidth = 3
    o.connectorTop = 2
    let keys = try run(.cut, o)
    try EngineTests.check(keys.meshes.count == 2, "Keys and sockets are actual cut geometry")
    o.connectors = false
    o.path = [V3(-10, 0, 8), V3(0, 0, 12), V3(10, 0, 8)]
    o.normal = V3(0, 1, 0)
    let free = try run(.freeCut, o)
    try EngineTests.check(
      abs(free.meshes.reduce(0) { $0 + $1.volume } - 8000) < 0.1,
      "Free-cut parts partition the original solid")
    o = EditOptions()
    o.precision = 1
    o.wall = 2
    let hollow = try run(.hollow, o)
    try EngineTests.check(
      hollow.meshes[0].volume < 7000 && hollow.meshes[0].volume > 3000,
      "Hollow removes actual interior material")
    var hollowModel = primary
    hollowModel.mesh = hollow.meshes[0]
    let fill = try run(.fill, o, [hollowModel])
    try EngineTests.check(
      abs(fill.meshes[0].volume - 8000) < 0.1, "Fill cavity restores solid volume")
    for mode in ["Outer", "Bottom through"] {
      o.hollowMode = mode
      _ = try run(.hollow, o)
    }
    o.hollowMode = "Inner"
    for mode in ["Grid", "Hive", "Scaffold"] {
      o.infill = mode
      _ = try run(.hollow, o)
    }
    o = EditOptions()
    o.point = V3(0, 0, 20)
    o.retainPlug = true
    let drill = try run(.drill, o)
    try EngineTests.check(
      drill.meshes.count == 2 && abs(drill.meshes.reduce(0) { $0 + $1.volume } - 8000) < 0.1,
      "Drilled hole and retained plug partition the original")
    o.penetrating = false
    o.depth = 3
    _ = try run(.drill, o)
    o = EditOptions()
    o.columns = 2
    o.rows = 2
    o.count = 4
    let copy = try run(.copy, o)
    try EngineTests.check(copy.meshes.count == 4, "Copy array count")
    _ = try run(.mirror, o)
    var disconnected = primary
    disconnected.mesh = Mesh(triangles: cube.triangles + cube.map { $0 + V3(30, 0, 0) }.triangles)
    let split = try run(.split, o, [disconnected])
    try EngineTests.check(split.meshes.count == 2, "Split disconnected components")
    _ = try run(.combine, o, [primary, second])
    _ = try run(.align, o, [primary, second])
    o.point = V3(0, 0, 20)
    o.text = "O"
    o.labelWidth = 8
    let label = try run(.label, o)
    try EngineTests.check(
      label.meshes[0].volume > 8000, "Embossed text adds real geometry with glyph holes")
    o.labelMode = "Engrave"
    let engrave = try run(.label, o)
    try EngineTests.check(engrave.meshes[0].volume < 8000, "Engraved text removes real geometry")
    var painted = primary
    painted.editColors = [0: 1, 1: 1]
    o = EditOptions()
    o.precision = 1
    let parts = try run(.part, o, [painted])
    try EngineTests.check(
      parts.meshes.count == 2 && abs(parts.meshes.reduce(0) { $0 + $1.volume } - 8000) < 0.1,
      "Painted parts partition source volume")
    o = EditOptions()
    o.point = V3(0, 0, 10)
    o.connectors = true
    o.keys = [o.point]
    o.keyOverrides = [
      0: ConnectorSettings(height: 3, width: 4, top: 3, tolerance: 0.12, flip: true)
    ]
    _ = try run(.cut, o)
    o = EditOptions()
    o.point = V3(0, 0, 10)
    o.normal = V3(0, 1, 0)
    o.precision = 1
    o.path = [V3(-4, 0, 6), V3(4, 0, 6), V3(4, 0, 14), V3(-4, 0, 14), V3(-4, 0, 6)]
    let closed = try run(.freeCut, o)
    try EngineTests.check(
      abs(closed.meshes.reduce(0) { $0 + $1.volume } - 8000) < 0.1,
      "Closed-path free cut conserves solid volume")
    o = EditOptions()
    o.copyZ = true
    o.count = 3
    o.columns = 1
    o.rows = 1
    o.frame = true
    let stacked = try run(.copy, o)
    try EngineTests.check(
      stacked.meshes.count == 4 && stacked.meshes.last!.bounds.min.z >= -0.001,
      "Z arrays include a closed protective frame rooted on the plate")
    o = EditOptions()
    o.frame = true
    _ = try run(.combine, o, [primary, second])
    let segmentation = try ModelEditing.segment(cube, count: 3, flag: flag)
    try EngineTests.check(
      Set(segmentation.values).count >= 2 && segmentation.count == cube.triangles.count,
      "Automatic geometric color segmentation assigns every face")
    o = EditOptions()
    o.precision = 1
    o.partConnectors = true
    o.connectorCount = 1
    o.connectorWidth = 2
    o.connectorTop = 1.5
    o.connectorHeight = 2
    _ = try run(.part, o, [painted])
    o = EditOptions()
    o.labelType = "Image"
    o.labelWidth = 8
    o.point = V3(0, 0, 20)
    var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
    for i in 0..<16 { pixels[i * 4 + 3] = 255 }
    for channel in 0..<3 { pixels[(1 * 4 + 1) * 4 + channel] = 255 }
    let imageURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("dist/test-results/label-image.png")
    try pixels.withUnsafeMutableBytes { bytes in
      let context = CGContext(
        data: bytes.baseAddress, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      let destination = CGImageDestinationCreateWithURL(
        imageURL as CFURL, "public.png" as CFString, 1, nil)!
      CGImageDestinationAddImage(destination, context.makeImage()!, nil)
      try EngineTests.check(CGImageDestinationFinalize(destination), "Image label fixture encoded")
    }
    o.imagePath = imageURL.path
    _ = try run(.label, o)
    o.labelMode = "Engrave"
    o.flip = true
    o.gamma = 0.8
    o.black = 0.1
    o.white = 0.9
    _ = try run(.label, o)
    o = EditOptions()
    let single = try run(.mirror, o, [primary, second])
    try EngineTests.check(
      single.consumed == [primary.id], "A primary-only edit does not delete other selected models")
    for axis in 0..<3 {
      o = EditOptions()
      o.axis = axis
      _ = try run(.mirror, o)
    }
    for shape in ["Quadrangular frustum", "Hexagonal frustum", "Interlocking dovetail"] {
      o = EditOptions()
      o.point = V3(0, 0, 10)
      o.keys = [o.point]
      o.connectors = true
      o.connectorCount = 1
      o.connectorWidth = 3
      o.connectorTop = 2
      o.connectorType = shape
      _ = try run(.cut, o)
    }
    o = EditOptions()
    o.coordinateSystem = "Local"
    o.point = V3(0, 0, 10)
    o.planeRotation = V3(20, 15, 0)
    var moved = primary
    moved.transform.position = V3(30, 10, 6)
    moved.transform.rotation = V3(0, 0, 35)
    _ = try run(.cut, o, [moved])
    var auto = primary
    auto.editColors = segmentation
    o = EditOptions()
    o.precision = 1
    _ = try run(.part, o, [auto])
    // Shared painted edges and multi-color junctions expose distance plateaus.
    for pattern in 0..<6 {
      var colorFixture = primary
      colorFixture.name = "Color junction \(pattern)"
      colorFixture.editColors = Dictionary(uniqueKeysWithValues: cube.triangles.indices.map { index in
        (index, pattern == 0 ? index / 2 : pattern == 1 ? index % 3 : pattern == 2 ? index % 2 :
          pattern == 3 ? (index * 7 + 3) % 5 : pattern == 4 ? (index == 0 ? 1 : 0) : index % 4)
      })
      o = EditOptions(); o.colorBoundaryMode = "Follow paint"; o.precision = pattern % 2 == 0 ? 0.6 : 0.8
      print("Checking color junction fixture \(pattern)")
      let colored = try run(.part, o, [colorFixture])
      try EngineTests.check(abs(colored.meshes.reduce(0) { $0 + $1.volume } - cube.volume) < 0.1,
        "Multi-color junction pieces conserve source volume")
    }
    var transformedPaint = primary
    transformedPaint.editColors = Dictionary(uniqueKeysWithValues: cube.triangles.indices.map { ($0, $0 / 2) })
    transformedPaint.transform.position = V3(23,17,8)
    transformedPaint.transform.rotation = V3(15,0,35)
    o = EditOptions(); o.colorBoundaryMode = "Follow paint"; o.precision = 0.8
    _ = try run(.part, o, [transformedPaint])
    var curvedPaint = EditorModel(name: "Curved color regions",
      mesh: .rod(from: V3(0,0,0), to: V3(0,0,18), r0: 8, r1: 6, sides: 16))
    curvedPaint.transform.position = .zero
    curvedPaint.editColors = try ModelEditing.segment(curvedPaint.world, count: 3, flag: flag)
    _ = try run(.part, o, [curvedPaint])
    var overlappingPaint = EditorModel(name: "Overlapping authored shells", mesh: Fixtures.bridge())
    overlappingPaint.transform.position = .zero
    overlappingPaint.editColors = try ModelEditing.segment(overlappingPaint.world, count: 3, flag: flag)
    let overlappingParts = try run(.part, o, [overlappingPaint])
    let fusedVolume = try ModelEditing.fuse(overlappingPaint.solids).volume
    try EngineTests.check(abs(overlappingParts.meshes.reduce(0) { $0 + $1.volume } - fusedVolume) < 0.1,
      "Color splitting preserves fused volume for overlapping authored shells")
    try EditingFixTests.geometry { tool,options,models in try run(tool,options,models) }
    try LocalPlaneCutTests.geometry { tool,options,models in try run(tool,options,models) }
    try HighPolyEditingTests.geometry { tool,options,models in try run(tool,options,models) }
    try MeshRepairTests.geometry {tool,options,models in try run(tool,options,models)}
    try AssemblyTests.geometry {tool,options,models in try run(tool,options,models)}
    try AssemblySensitivityTests.geometry {tool,options,models in try run(tool,options,models)}
    try AssemblyBoxTests.geometry {tool,options,models in try run(tool,options,models)}
    try Editor070Tests.geometry { model,steps in try run(.cut,steps[0].options,[model],steps:steps) }
    try LargeModelRegressionTests.geometry{tool,options,models in try run(tool,options,models)}
    try CutSurfaceTests.geometry{tool,options,models in try run(tool,options,models)}
    try ShapeCutTests.geometry {model in try run(.shapeCut,EditOptions(),[model])}
    let open = Mesh(triangles: Array(cube.triangles.dropFirst()))
    var inconsistent = cube
    let face = inconsistent.triangles[0]
    inconsistent.triangles[0] = Triangle(a: face.a, b: face.c, c: face.b)
    try EngineTests.check(MeshAudit(open).boundaryEdges > 0, "Audit rejects open boundaries")
    try EngineTests.check(
      MeshAudit(inconsistent).inconsistentEdges > 0, "Audit rejects inconsistent edge direction")
    let duplicate = Mesh(triangles: cube.triangles + [cube.triangles[0]])
    try EngineTests.check(
      MeshAudit(duplicate).duplicateFaces > 0 && MeshAudit(duplicate).nonManifoldEdges > 0,
      "Audit rejects duplicate and non-manifold faces")
    var spacedExample = primary
    spacedExample.transform.position = V3(0, 0, 6)
    o = EditOptions()
    o.count = 2
    o.columns = 2
    _ = try run(.copy, o, [spacedExample])
    _ = try run(.combine, o, [spacedExample, second])
    var bridge = primary
    bridge.mesh = Fixtures.bridge()
    o = EditOptions()
    o.point = bridge.world.bounds.center
    _ = try run(.cut, o, [bridge])
    o.wall = 1
    o.precision = 1
    _ = try run(.hollow, o, [bridge])
    o = EditOptions()
    o.point = V3(0, 0, 20)
    o.limitedDepth = true
    o.depth = 5
    o.holeAngle = 75
    o.edges = 6
    o.rotate = 30
    _ = try run(.drill, o)
    o = EditOptions()
    o.point = V3(0, 0, 20)
    o.text = "B8"
    o.labelWidth = 8
    o.flip = true
    for font in ["Sans", "Serif", "Mono"] {
      o.font = font
      _ = try run(.label, o)
    }
    var twoCavities = primary
    let cavities = [
      Mesh.box(size: V3(4, 4, 4), center: V3(-5, 0, 10)),
      Mesh.box(size: V3(4, 4, 4), center: V3(5, 0, 10)),
    ]
    twoCavities.mesh = Mesh(
      triangles: cube.triangles
        + cavities.flatMap { $0.triangles.map { Triangle(a: $0.a, b: $0.c, c: $0.b) } }
    ).preparedSolids()
    o = EditOptions()
    o.cavities = [0]
    let selectedFill = try run(.fill, o, [twoCavities])
    try EngineTests.check(
      abs(selectedFill.meshes[0].volume - 7936) < 0.1,
      "Selected cavity fill leaves the other void intact")
    let pointTouch = Mesh(triangles: cube.triangles + cube.map { $0 + V3(20, 20, 20) }.triangles)
    try EngineTests.check(
      MeshAudit(pointTouch).nonManifoldVertices > 0,
      "Audit rejects bow-tie vertices even when every edge has two faces")
    var touching = primary
    touching.mesh = cube.map { $0 + V3(20, 20, 20) }
    o = EditOptions()
    o.booleanMode = "Union"
    try EngineTests.rejects("Point-only Boolean union") {
      _ = try ModelEditing.run(tool: .boolean, models: [primary, touching], options: o, flag: flag)
    }
    let cancelled = CancellationFlag()
    cancelled.cancel()
    try EngineTests.rejects("Cancelled edit") {
      _ = try ModelEditing.run(tool: .hollow, models: [primary], options: o, flag: cancelled)
    }
    try EngineTests.rejects("Excessive offset resolution") {
      _ = try ModelEditing.field(
        bounds: Bounds([V3.zero, V3(repeating: 500)]), step: 0.1, flag: flag
      ) { _ in 1 }
    }
    let out = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
      "dist/test-results/edited-label.stl")
    try STL.write(label.meshes[0], to: out)
    let restored = try STL.read(out, center: false)
    try EngineTests.check(
      abs(restored.volume - label.meshes[0].volume) < 0.1, "Edited STL export/import round trip")
    try JSONSerialization.data(
      withJSONObject: [
        "passed": true, "casesCompleted": caseIndex, "objectsChecked": auditRecords.count,
        "allToolsCovered": Set(auditRecords.compactMap { $0["tool"] as? String }).count,
        "negativeFixtures": [
          "open boundary", "reversed face winding", "duplicate face",
          "point-only non-manifold vertex union", "cancelled editing", "excessive sampling budget",
        ], "results": auditRecords,
      ], options: [.prettyPrinted, .sortedKeys]
    ).write(to: auditDirectory.appendingPathComponent("report.json"), options: .atomic)
    print(
      "PASS: model editing kernel and feature regressions (\(caseIndex) cases, \(auditRecords.count) STL-audited objects)"
    )
  }
}
