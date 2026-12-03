// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import CoreText
import Foundation
import ImageIO
import simd

#if canImport(PrintboxMesh)
  import PrintboxMesh
#endif

enum ModelEditTool: String, CaseIterable, Identifiable {
  case hollow = "Hollow"
  case drill = "Drill"
  case copy = "Copy"
  case mirror = "Mirror"
  case split = "Split"
  case cut = "Plane cut"
  case shapeCut = "Shape cut"
  case freeCut = "Free cut"
  case boolean = "Boolean"
  case label = "Label"
  case combine = "Combine models"
  case align = "Align"
  case fill = "Fill cavity"
  case part = "Part by color"
  case repair = "Repair mesh"
  case assembly = "Assembly builder"
  var id: String { rawValue }
}
struct ConnectorSettings: Equatable, Sendable {
  var height: Double, width: Double, top: Double, tolerance: Double, flip: Bool
  var shape = "Hexagonal frustum", rotation = 0.0, angle = 80.0, byAngle = false
}
struct EditOptions: Equatable, Sendable {
  var repairMode="Preserve detail",repairWeld=0.001,repairMaxHole=50.0,repairResolution=0.6,repairGapWidth=0.0
  var repairCloseHoles=true
  var wall = 2.0, precision = 0.6
  var hollowMode = "Inner", infill = "None", infillSpacing = 5.0, infillWidth = 0.8
  var mainCavity = true
  var diameter = 4.0, depth = 8.0, edges = 32, holeAngle = 90.0, rotate = 0.0
  var penetrating = true, limitedDepth = false, retainPlug = false, screenDirection = false
  var point = V3.zero, normal = V3(0, 0, 1)
  var count = 2, columns = 2, rows = 1, copyZ = false, modelOnly = true
  var intervalX = 4.0, intervalY = 4.0, intervalZ = 4.0
  var frame = false, frameThickness = 1.5, frameMargin = 2.0
  var axis = 0, keepOriginal = false, booleanMode = "Union"
  var cutScope = "Whole model"
  var cutRegionModel: UUID?
  var cutRegionSeedLocal: V3?
  var cutRegionAreaLocal = 0.0,cutRegionRadiusLocal = 0.0
  var cutRegionContourCount = 0,cutRegionHoleCount = 0
  var planeRotation = V3.zero
  var keyOverrides = [Int: ConnectorSettings]()
  var planeSize = 250.0, coordinateSystem = "World", keepSide = "Both"
  var colorBoundaryMode = "Flat"
  var partConnectors = false
  var connectors = false, connectorType = "Round pin", connectorHeight = 4.0
  var connectorWidth = 4.0, connectorTop = 3.0, connectorAngle = 80.0
  var connectorByAngle = false, tolerance = 0.1, connectorSpacing = 10.0, connectorCount = 2
  var connectorFlip = false
  // Coordinate edits retain identity; structural edits invalidate retained UI callbacks.
  var keyGeneration = UUID(), pathGeneration = UUID()
  var keys = [V3]() { didSet {
    if keys.count != oldValue.count { keyGeneration = UUID() }
    if keys.count < oldValue.count { keyOverrides = [:] }
  } }
  var path = [V3]() { didSet {
    if path.count != oldValue.count { pathGeneration = UUID() }
  } }
  var selectedAnchor = -1
  var text = "SliceBox", font = "Sans", labelType = "Text", labelMode = "Emboss"
  var labelWidth = 18.0, labelDepth = 0.8, flip = false, imagePath = ""
  var black = 0.0, white = 1.0, gamma = 1.0
  var alignX = "Center", alignY = "Center", alignZ = "None"
  var segmentation = "Medium"
  var cavities = Set<Int>(), brushColor = 1, brushRadius = 3.0, paintShell = false
  var finite: Bool {
    [
      wall, precision, infillSpacing, infillWidth, diameter, depth, holeAngle, rotate, intervalX,
      intervalY, intervalZ, frameThickness, frameMargin, planeSize, connectorHeight, connectorWidth,
      connectorTop, connectorAngle, tolerance, connectorSpacing, labelWidth, labelDepth, black,
      white, gamma, brushRadius,cutRegionAreaLocal,cutRegionRadiusLocal,repairWeld,repairMaxHole,repairResolution,repairGapWidth,
    ].allSatisfy { $0.isFinite && abs($0) < 1e6 }
      && ([point, normal, planeRotation] + keys + path + (cutRegionSeedLocal.map { [$0] } ?? [])).allSatisfy {
        $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_reduce_max(abs($0)) < 1e6
      }
  }
}
struct EditingResult: Sendable {
  var meshes: [Mesh]
  var names: [String]
  var consumed: Set<UUID>
  var note = ""
  var repairReport: MeshRepairReport? = nil
  var assemblyReport:AssemblyReport? = nil
}

final class NativeSolid {
  let handle: UnsafeMutableRawPointer
  init(_ pointer: UnsafeMutableRawPointer?) throws {
    guard let pointer else { throw SliceBoxError.message(String(cString: pb_error())) }
    handle = pointer
  }
  convenience init(_ mesh: Mesh) throws {
    if (mesh.shellGroups?.count ?? 0) > 1 {
      let solids = try mesh.connectedSolids.map(NativeSolid.init)
      let pointers = solids.map { Optional($0.handle) }
      let pointer = withExtendedLifetime(solids) {
        pointers.withUnsafeBufferPointer { pb_union($0.baseAddress, Int32(solids.count)) }
      }
      try self.init(pointer)
      return
    }
    var coordinates=[Double](repeating:0,count:mesh.triangles.count*9)
    for (i,t) in mesh.triangles.enumerated() {
      for (j,p) in [t.a,t.b,t.c].enumerated() { let k=i*9+j*3;coordinates[k]=p.x;coordinates[k+1]=p.y;coordinates[k+2]=p.z }
    }
    try self.init(
      coordinates.withUnsafeBufferPointer { pb_mesh($0.baseAddress, Int32(mesh.triangles.count)) })
  }
  deinit { pb_free(handle) }
  var triangleCount: Int { withExtendedLifetime(self) { Int(pb_triangle_count(handle)) } }
  var volume: Double { withExtendedLifetime(self) { pb_volume(handle) } }
  func mesh() throws -> Mesh {
    defer { withExtendedLifetime(self) {} }
    let n = triangleCount
    guard n <= 2_000_000 else {
      throw SliceBoxError.message(
        "Editing result exceeds two million triangles. Use a coarser precision.")
    }
    var values = [Double](repeating: 0, count: n * 9)
    guard n == 0 || Int(pb_triangles(handle, &values, Int32(values.count))) == values.count else {
      throw SliceBoxError.message("Could not read edited geometry. \(String(cString:pb_error()))")
    }
    return Mesh(
      triangles: stride(from: 0, to: values.count, by: 9).map { i in
        Triangle(
          a: V3(values[i], values[i + 1], values[i + 2]),
          b: V3(values[i + 3], values[i + 4], values[i + 5]),
          c: V3(values[i + 6], values[i + 7], values[i + 8]))
      }
    ).preparedSolids()
  }
  func boolean(_ other: NativeSolid, _ mode: Int) throws -> NativeSolid {
    try withExtendedLifetime((self, other)) {
      try NativeSolid(pb_boolean(handle, other.handle, Int32(mode)))
    }
  }
  func plane(_ normal: V3, _ offset: Double, positive: Bool) throws -> NativeSolid {
    try withExtendedLifetime(self) {
      try NativeSolid(pb_plane(handle, normal.x, normal.y, normal.z, offset, positive ? 1 : 0))
    }
  }
  func split(_ cutter: NativeSolid) throws -> (NativeSolid, NativeSolid) {
    var outside: UnsafeMutableRawPointer?
    let inside = withExtendedLifetime((self, cutter)) { pb_split(handle, cutter.handle, &outside) }
    guard let inside, let outside else {
      if let inside { pb_free(inside) }
      if let outside { pb_free(outside) }
      throw SliceBoxError.message(String(cString: pb_error()))
    }
    return (try NativeSolid(inside), try NativeSolid(outside))
  }
  func parts() throws -> [NativeSolid] {
    defer { withExtendedLifetime(self) {} }
    let count=Int(pb_part_count(handle))
    var handles=[UnsafeMutableRawPointer?](repeating:nil,count:count)
    guard pb_parts(handle,&handles,Int32(count))==count else {
      for handle in handles { if let handle { pb_free(handle) } }
      throw SliceBoxError.message(String(cString:pb_error()))
    }
    return try handles.map { try NativeSolid($0) }
  }
  static func extrude(_ paths: [[SIMD2<Double>]], depth: Double) throws -> NativeSolid {
    let xy = paths.flatMap { $0.flatMap { [$0.x, $0.y] } }
    let sizes = paths.map { Int32($0.count) }
    return try xy.withUnsafeBufferPointer { x in
      try sizes.withUnsafeBufferPointer { s in
        try NativeSolid(pb_extrude(x.baseAddress, s.baseAddress, Int32(paths.count), depth))
      }
    }
  }
}

// Exact triangle distance with a median BVH; used only for explicitly precision-
// controlled offset and segmentation operations. Booleans and planar cuts are direct.
extension Triangle {
  func distanceSquared(_ p: V3) -> Double {
    let ab = b - a
    let ac = c - a
    let ap = p - a
    let d1 = simd_dot(ab, ap)
    let d2 = simd_dot(ac, ap)
    if d1 <= 0 && d2 <= 0 { return simd_length_squared(ap) }
    let bp = p - b
    let d3 = simd_dot(ab, bp)
    let d4 = simd_dot(ac, bp)
    if d3 >= 0 && d4 <= d3 { return simd_length_squared(bp) }
    let vc = d1 * d4 - d3 * d2
    if vc <= 0 && d1 >= 0 && d3 <= 0 { return simd_length_squared(p - (a + ab * (d1 / (d1 - d3)))) }
    let cp = p - c
    let d5 = simd_dot(ab, cp)
    let d6 = simd_dot(ac, cp)
    if d6 >= 0 && d5 <= d6 { return simd_length_squared(cp) }
    let vb = d5 * d2 - d1 * d6
    if vb <= 0 && d2 >= 0 && d6 <= 0 { return simd_length_squared(p - (a + ac * (d2 / (d2 - d6)))) }
    let va = d3 * d6 - d5 * d4
    if va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0 {
      return simd_length_squared(p - (b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))))
    }
    let denominator = va + vb + vc
    if abs(denominator) < 1e-20 {
      return min(simd_length_squared(ap), simd_length_squared(bp), simd_length_squared(cp))
    }
    return simd_length_squared(p - (a + ab * (vb / denominator) + ac * (vc / denominator)))
  }
}
extension Bounds {
  func distanceSquared(_ p: V3) -> Double {
    simd_length_squared(simd_max(simd_max(min - p, p - max), V3.zero))
  }
}
extension BVH {
  func nearestSquared(_ p: V3, limit: Double = .infinity) -> Double {
    if bounds.distanceSquared(p) > limit { return limit }
    var best = limit
    for t in triangles { best = min(best, t.distanceSquared(p)) }
    let children = [left, right].compactMap { $0 }.sorted {
      $0.bounds.distanceSquared(p) < $1.bounds.distanceSquared(p)
    }
    for child in children { best = child.nearestSquared(p, limit: best) }
    return best
  }
}
final class MeshField: @unchecked Sendable {
  let bvh: BVH
  let components: [BVH]
  init(_ mesh: Mesh) {
    bvh = BVH(mesh.triangles)
    components = mesh.connectedSolids.map { BVH($0.triangles) }
  }
  func value(_ p: V3) -> Double {
    components.map { b in
      let d = sqrt(b.nearestSquared(p))
      return b.contains(p) ? d : -d
    }.max() ?? 0
  }
}
private final class FieldContext {
  let fn: (V3) -> Double
  let flag: CancellationFlag
  init(_ fn: @escaping (V3) -> Double, _ flag: CancellationFlag) {
    self.fn = fn
    self.flag = flag
  }
}

enum ModelEditing {
  static func field(
    bounds: Bounds, step: Double, flag: CancellationFlag, _ fn: @escaping (V3) -> Double
  ) throws -> NativeSolid {
    guard step.isFinite, step >= 0.1, step <= 3, bounds.size.x > 0, bounds.size.y > 0,
      bounds.size.z > 0
    else { throw SliceBoxError.message("Precision must be 0.1–3 mm and bounds must be finite.") }
    let size = bounds.size / V3(repeating: step)
    guard (ceil(size.x) + 2) * (ceil(size.y) + 2) * (ceil(size.z) + 2) <= 4_000_000 else {
      throw SliceBoxError.message(
        "This precision would exceed four million samples. Increase precision spacing before previewing."
      )
    }
    let context = FieldContext(fn, flag)
    let box = [bounds.min.x, bounds.min.y, bounds.min.z, bounds.max.x, bounds.max.y, bounds.max.z]
    let pointer = withExtendedLifetime(context) {
      box.withUnsafeBufferPointer { b in
        pb_levelset(
          { x, y, z, c in
            Unmanaged<FieldContext>.fromOpaque(c!).takeUnretainedValue().fn(V3(x, y, z))
          }, Unmanaged.passUnretained(context).toOpaque(), b.baseAddress, step,
          { c in Unmanaged<FieldContext>.fromOpaque(c!).takeUnretainedValue().flag.cancelled ? 1 : 0
          })
      }
    }
    if flag.cancelled {
      if let pointer { pb_free(pointer) }
      throw CancellationError()
    }
    return try NativeSolid(pointer)
  }
  static func padded(_ b: Bounds, _ amount: Double) -> Bounds {
    Bounds([b.min - V3(repeating: amount), b.max + V3(repeating: amount)])
  }
  static func basis(_ n: V3) -> (V3, V3, V3) {
    let n = unit(n)
    let u = unit(simd_cross(abs(n.z) > 0.9 ? V3(0, 1, 0) : V3(0, 0, 1), n))
    return (u, simd_cross(n, u), n)
  }
  static func orient(_ mesh: Mesh, point: V3, normal: V3, rotation: Double = 0) -> Mesh {
    let (u, v, n) = basis(normal)
    let r = rotation * Double.pi / 180
    return mesh.map { p in
      point + u * (p.x * cos(r) - p.y * sin(r)) + v * (p.x * sin(r) + p.y * cos(r)) + n * p.z
    }
  }
  static func signedVolume(_ mesh: Mesh) -> Double {
    mesh.triangles.reduce(0) { $0 + simd_dot($1.a, simd_cross($1.b, $1.c)) / 6 }
  }
  static func shells(_ mesh: Mesh) -> [(Mesh, [Int])] {
    var lookup = [VertexKey: [Int]]()
    for (i, t) in mesh.triangles.enumerated() {
      for v in t.vertices { lookup[VertexKey(v), default: []].append(i) }
    }
    var seen = Set<Int>()
    var result = [(Mesh, [Int])]()
    for start in mesh.triangles.indices where !seen.contains(start) {
      var ids = [Int]()
      var stack = [start]
      seen.insert(start)
      while let i = stack.popLast() {
        ids.append(i)
        for v in mesh.triangles[i].vertices {
          for j in lookup[VertexKey(v)] ?? [] where seen.insert(j).inserted { stack.append(j) }
        }
      }
      result.append((Mesh(triangles: ids.map { mesh.triangles[$0] }), ids))
    }
    return result
  }
  static func cavityMeshes(_ mesh: Mesh) -> [(Mesh, [Int])] {
    shells(mesh).filter { signedVolume($0.0) < 0 }
  }
  static func fuse(_ meshes: [Mesh]) throws -> Mesh {
    let solids = try meshes.filter { !$0.triangles.isEmpty }.map(NativeSolid.init)
    guard !solids.isEmpty else { throw SliceBoxError.message("No solid geometry to combine.") }
    let pointers = solids.map { Optional($0.handle) }
    return try withExtendedLifetime(solids) {
      try pointers.withUnsafeBufferPointer {
        try NativeSolid(pb_union($0.baseAddress, Int32(solids.count))).mesh()
      }
    }
  }
  static func run(
    tool: ModelEditTool, models: [EditorModel], options o: EditOptions, flag: CancellationFlag
  ) throws -> EditingResult {
    guard let primary = models.first else { throw SliceBoxError.message("Select a model first.") }
    guard o.finite, length(o.normal) > 1e-8, o.planeSize > 0 else {
      throw SliceBoxError.message(
        "Editing values must be finite; plane size and direction must be nonzero.")
    }
    let mesh = primary.world
    if tool == .repair {return try MeshRepair.run(models:models,options:o,flag:flag)}
    if tool == .shapeCut {return try ShapeCutEngine.run(model:primary,options:o,flag:flag)}
    if tool == .assembly {return try AssemblyEngine.run(model:primary,options:o,flag:flag)}
    let b = mesh.bounds
    guard !flag.cancelled else { throw CancellationError() }
    var outputs = [Mesh]()
    var names = [String]()
    var consumed = Set([primary.id])
    func add(_ m: Mesh, _ name: String) {
      if !m.triangles.isEmpty {
        outputs.append(m)
        names.append(name)
      }
    }
    switch tool {
    case .repair: break // Handled before normal solid construction.
    case .assembly,.shapeCut: break
    case .mirror:
      guard (0...2).contains(o.axis) else { throw SliceBoxError.message("Choose a mirror axis.") }
      let center = b.center
      let mirrored = mesh.map { p in
        var p = p
        p[o.axis] = 2 * center[o.axis] - p[o.axis]
        return p
      }
      add(
        Mesh(triangles: mirrored.triangles.map { Triangle(a: $0.a, b: $0.c, c: $0.b) })
          .preparedSolids(), primary.name + " mirrored")
    case .split:
      for (i, m) in mesh.preparedSolids().connectedSolids.enumerated() {
        add(m, primary.name + " shell \(i+1)")
      }
    case .align:
      consumed = Set(models.map(\.id))
      let reference = b
      for model in models {
        let m = model.world
        let bb = m.bounds
        var delta = V3.zero
        for (axis, mode) in [o.alignX, o.alignY, o.alignZ].enumerated() {
          if mode == "Min" { delta[axis] = reference.min[axis] - bb.min[axis] }
          if mode == "Center" { delta[axis] = reference.center[axis] - bb.center[axis] }
          if mode == "Max" { delta[axis] = reference.max[axis] - bb.max[axis] }
        }
        add(try fuse(model.solids).map { $0 + delta }.preparedSolids(), model.name)
      }
    case .copy:
      guard (1...200).contains(o.count), (1...30).contains(o.columns), (1...30).contains(o.rows),
        o.intervalX >= 0, o.intervalY >= 0, o.intervalZ >= 0
      else {
        throw SliceBoxError.message(
          "Use 1–200 copies, positive array counts and nonnegative spacing.")
      }
      let source = try fuse(primary.solids)
      let size = o.modelOnly ? mesh.bounds.size : source.bounds.size
      for i in 0..<o.count {
        let x = i % o.columns
        let y = (i / o.columns) % o.rows
        let z = i / (o.columns * o.rows)
        guard o.copyZ || z == 0 else {
          throw SliceBoxError.message(
            "X × Y array is too small for the total. Increase array counts or enable Z copying.")
        }
        let delta = V3(
          Double(x) * (size.x + o.intervalX), Double(y) * (size.y + o.intervalY),
          Double(z) * (size.z + o.intervalZ))
        add(source.map { $0 + delta }, primary.name + " copy \(i+1)")
      }
      if o.frame,
        let cage = try frame(for: outputs, thickness: o.frameThickness, margin: o.frameMargin)
      {
        add(cage, "Protective frame")
      }
    case .boolean:
      consumed = Set(models.map(\.id))
      guard models.count >= 2 else {
        throw SliceBoxError.message(
          "Select at least two models; the primary model is the first operand.")
      }
      var solid = try NativeSolid(mesh)
      var unionBounds=b
      for model in models.dropFirst() {
        if flag.cancelled { throw CancellationError() }
        if o.booleanMode == "Union" {
          let a=unionBounds,b=model.mesh.transformedBounds(model.transform)
          let overlap=simd_min(a.max,b.max)-simd_max(a.min,b.min)
          if simd_reduce_min(overlap)>=0,(0..<3).filter({ overlap[$0]<1e-8 }).count>=2 {
            throw SliceBoxError.message("A Boolean union cannot join models only at an edge or point. Move them into a real overlap or keep them separate.")
          }
          unionBounds=Bounds([simd_min(a.min,b.min),simd_max(a.max,b.max)])
        }
        solid = try solid.boolean(
          NativeSolid(model.world),
          o.booleanMode == "Union" ? 0 : o.booleanMode == "Difference" ? 1 : 2)
      }
      add(try solid.mesh(), o.booleanMode + " result")
    case .combine:
      consumed = Set(models.map(\.id))
      guard models.count >= 2 else {
        throw SliceBoxError.message("Select at least two models to combine.")
      }
      var solids = models.flatMap(\.solids)
      if o.frame,
        let cage = try frame(for: solids, thickness: o.frameThickness, margin: o.frameMargin)
      {
        solids.append(cage)
      }
      add(try fuse(solids), "Combined models")
    case .hollow:
      guard o.wall >= 0.2, o.wall <= 20, o.infillSpacing > o.infillWidth * 2, o.infillWidth > 0
      else { throw SliceBoxError.message("Check wall thickness and infill spacing/width.") }
      let source = try NativeSolid(mesh)
      let sdf = MeshField(mesh)
      let bounds = padded(b, max(o.precision * 2, o.wall + o.precision))
      if o.hollowMode == "Outer" {
        add(
          try field(bounds: bounds, step: o.precision, flag: flag) { sdf.value($0) - o.wall }
            .mesh(), primary.name + " peeled")
      } else {
        var cavity = try field(bounds: bounds, step: o.precision, flag: flag) { p in
          if o.hollowMode == "Bottom through", p.z < b.min.z + o.wall + o.precision {
            var q = p
            q.z = b.min.z + o.wall + o.precision
            return min(sdf.value(q) - o.wall, p.z - (b.min.z - o.precision))
          }
          return sdf.value(p) - o.wall
        }
        if o.mainCavity {
          if let largest = try cavity.parts().max(by: { try $0.mesh().volume < $1.mesh().volume }) {
            cavity = largest
          }
        }
        guard cavity.triangleCount > 0 else {
          throw SliceBoxError.message(
            "Wall thickness leaves no cavity. Reduce thickness or use finer precision.")
        }
        var result = try source.boolean(cavity, 1)
        if o.infill != "None" {
          func periodic(_ v: Double) -> Double {
            abs(v - o.infillSpacing * (v / o.infillSpacing).rounded())
          }
          let infill: NativeSolid
          if o.infill == "Hive" {
            infill = try hive(bounds: b, spacing: o.infillSpacing, width: o.infillWidth)
          } else {
            infill = try field(bounds: bounds, step: o.precision, flag: flag) { p in
              let r = o.infillWidth / 2
              var pattern = 0.0
              if o.infill == "Grid" {
                let x = periodic(p.x)
                let y = periodic(p.y)
                let z = periodic(p.z)
                pattern = r - min(hypot(x, y), hypot(x, z), hypot(y, z))
              } else if o.infill == "Scaffold" {
                pattern =
                  r - hypot(periodic((p.x + p.z) / sqrt(2)), periodic((p.y - p.z) / sqrt(2)))
              } else {
                // Periodic hexagonal cells, extruded through the cavity.
                let w = o.infillSpacing
                let h = w * sqrt(3) / 2
                let row = (p.y / h).rounded()
                let cx =
                  w
                  * ((p.x / w - (Int(row) % 2 == 0 ? 0 : 0.5)).rounded()
                    + (Int(row) % 2 == 0 ? 0 : 0.5))
                let dx = abs(p.x - cx)
                let dy = abs(p.y - row * h)
                let hex = max(dx * sqrt(3) / 2 + dy / 2, dy)
                pattern = r - abs(hex - h / 2)
              }
              return min(sdf.value(p), pattern)
            }
          }
          result = try result.boolean(source.boolean(infill, 2), 0)
        }
        add(try result.mesh(), primary.name + " hollow")
      }
    case .drill:
      guard o.diameter >= 0.2, o.depth > 0, (3...128).contains(o.edges), o.holeAngle >= 10,
        o.holeAngle <= 90
      else {
        throw SliceBoxError.message(
          "Check hole diameter, depth, edge count and wall angle (10–90°).")
      }
      let n = unit(o.normal)
      let extent = length(b.size) + 2
      let depth = o.penetrating && !o.limitedDepth ? extent : o.depth
      let radius = o.diameter / 2
      let taper = depth / tan(o.holeAngle * Double.pi / 180)
      let rBottom = max(0.01, radius - taper)
      let cutter = Mesh.rod(
        from: V3(0, 0, -depth), to: V3(0, 0, 0.5), r0: rBottom, r1: radius, sides: o.edges)
      let shape = try NativeSolid(orient(cutter, point: o.point, normal: n, rotation: o.rotate))
      let source = try NativeSolid(mesh)
      let plug = try source.boolean(shape, 2)
      guard plug.triangleCount > 0 else {
        throw SliceBoxError.message(
          "The hole does not intersect the model. Click a model surface to place it.")
      }
      add(try source.boolean(shape, 1).mesh(), primary.name + " drilled")
      if o.retainPlug { add(try plug.mesh(), primary.name + " plug") }
    case .cut, .freeCut:
      let targets = tool == .cut && o.cutScope == "One area" ? [primary] : models
      consumed = Set(targets.map(\.id))
      for model in targets {
        let source = try NativeSolid(model.world)
        let (point, normal) = plane(for: model, options: o)
        var a: NativeSolid
        var bPart: NativeSolid
        var localPartition: LocalPlanePartition?
        if tool == .cut,o.cutScope == "One area" {
          let local=try localPlaneCut(source:source,model:model,point:point,normal:normal,options:o,flag:flag)
          a=local.positive;bPart=local.negative;localPartition=local
        } else if tool == .cut {
          let (u, v, _) = basis(normal)
          let covers = model.world.triangles.flatMap(\.vertices).allSatisfy {
            abs(simd_dot($0 - point, u)) <= o.planeSize / 2
              && abs(simd_dot($0 - point, v)) <= o.planeSize / 2
          }
          guard covers else {
            throw SliceBoxError.message(
              "The cut plane is too small to cover the model. Increase its size before applying.")
          }
          a = try source.plane(normal, simd_dot(point, normal), positive: true)
          bPart = try source.plane(normal, simd_dot(point, normal), positive: false)
        } else {
          guard o.path.count >= 2 else {
            throw SliceBoxError.message("Draw at least two free-cut anchors across the model.")
          }
          let (u, v, _) = basis(normal)
          let path = o.path.map { SIMD2(simd_dot($0 - point, u), simd_dot($0 - point, v)) }
          guard zip(path, path.dropFirst()).allSatisfy({ simd_length($1 - $0) > 0.01 }) else {
            throw SliceBoxError.message("Free-cut anchors must be distinct.")
          }
          let closed = simd_length(path.last! - path[0]) < 0.001 && path.count >= 4
          var extended = path
          if !closed {
            extended[0] -= simd_normalize(path[1] - path[0]) * 10000
            extended[extended.count - 1] +=
              simd_normalize(path.last! - path[path.count - 2]) * 10000
          }
          let mask = try field(
            bounds: padded(model.world.bounds, o.precision * 2), step: o.precision, flag: flag
          ) { p in
            let q = SIMD2(simd_dot(p - point, u), simd_dot(p - point, v))
            var nearest = Double.infinity
            var sign = 1.0
            for i in 0..<extended.count - 1 {
              let d = extended[i + 1] - extended[i]
              let r = q - extended[i]
              let t = max(0, min(1, simd_dot(r, d) / simd_dot(d, d)))
              let dist = simd_length(r - d * t)
              if dist < nearest {
                nearest = dist
                sign = d.x * r.y - d.y * r.x >= 0 ? 1 : -1
              }
            }
            if closed {
              var inside = false
              for i in 0..<path.count - 1 {
                let a = path[i]
                let b = path[i + 1]
                if (a.y > q.y) != (b.y > q.y), q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x {
                  inside.toggle()
                }
              }
              sign = inside ? 1 : -1
            }
            return nearest * sign
          }
          (a,bPart) = try source.split(mask)
        }
        guard a.triangleCount > 0, bPart.triangleCount > 0 else {
          throw SliceBoxError.message(
            "The cutting surface does not split the model into two nonempty parts.")
        }
        if o.connectors {
          var placement = o
          placement.point = point
          placement.normal = normal
          placement.planeRotation = .zero
          var keys: [V3]
          if let local=localPartition {
            if o.keys.isEmpty {
              keys=try local.generatedPins(options:placement)
            } else {
              guard o.keys.allSatisfy({ local.pinIsInRegion($0) }) else {
                throw SliceBoxError.message("A pin lies outside the selected cut area. Refresh the pins or move them inside its highlighted contour.")
              }
              keys=o.keys
            }
          } else { keys=o.keys.isEmpty ? generatedKeys(mesh:model.world,options:placement) : o.keys }
          guard !keys.isEmpty else {
            throw SliceBoxError.message(
              "No connectors fit the cut. Reduce their size or place them manually.")
          }
          let material = MeshField(model.world)
          for (keyIndex, originalKey) in keys.enumerated() {
            let key = tool == .cut ? originalKey-normal*simd_dot(originalKey-point,normal) : originalKey
            var o = o
            if let custom = o.keyOverrides[keyIndex] {
              o.connectorHeight = custom.height
              o.connectorWidth = custom.width
              o.connectorTop = custom.top
              o.tolerance = custom.tolerance
              o.connectorFlip = custom.flip
              o.connectorType = custom.shape
              o.rotate = custom.rotation
              o.connectorAngle = custom.angle
              o.connectorByAngle = custom.byAngle
            }
            let keyNormal = tool == .cut ? normal : freeCutNormal(at: key, options: o)
            let direction = o.connectorFlip ? -keyNormal : keyNormal
            let samples = try keySamples(normal:direction,options:o)
            if let local=localPartition,!local.allowsPin(key,normal:keyNormal,samples:samples) {
              throw SliceBoxError.message("Pin \(keyIndex+1) extends outside the selected cut contour. Reduce its size or refresh its position.")
            }
            guard samples.allSatisfy({ sample in material.components.contains { $0.contains(key+sample) } }) else {
              throw SliceBoxError.message("Pin \(keyIndex+1) extends beyond the model. Reduce its width or length, or refresh its position.")
            }
            let male = try NativeSolid(
              connector(at: key, normal: direction, options: o, clearance: 0))
            let socket = try NativeSolid(
              connector(at: key, normal: direction, options: o, clearance: o.tolerance))
            let ma = o.connectorFlip ? a : bPart
            let other = o.connectorFlip ? bPart : a
            guard try ma.boolean(male, 2).triangleCount > 0,
              try other.boolean(male, 2).triangleCount > 0
            else {
              throw SliceBoxError.message(
                "A connector misses one cut side. Move it inside the cut surface.")
            }
            if o.connectorFlip {
              a = try a.boolean(male, 0)
              bPart = try bPart.boolean(socket, 1)
            } else {
              bPart = try bPart.boolean(male, 0)
              a = try a.boolean(socket, 1)
            }
          }
        }
        if o.keepSide != "Negative" { add(try a.mesh(), model.name + " A") }
        if o.keepSide != "Positive" { add(try bPart.mesh(), model.name + " B") }
      }
    case .label:
      let relief = try label(options: o)
      let source = try NativeSolid(mesh)
      add(
        try source.boolean(NativeSolid(relief), o.labelMode == "Emboss" ? 0 : 1).mesh(),
        primary.name + " labeled")
    case .fill:
      let cavities = cavityMeshes(mesh)
      guard !cavities.isEmpty else {
        throw SliceBoxError.message(
          "No enclosed cavity shells were found. Open drainage holes are not enclosed cavities.")
      }
      var source = try NativeSolid(mesh)
      for (i, item) in cavities.enumerated() where o.cavities.isEmpty || o.cavities.contains(i) {
        let solid = Mesh(triangles: item.0.triangles.map { Triangle(a: $0.a, b: $0.c, c: $0.b) })
        source = try source.boolean(NativeSolid(solid), 0)
      }
      add(try source.mesh(), primary.name + " filled")
    case .part:
      let paint = primary.editColors ?? [:]
      let groups = Set(mesh.triangles.indices.map { paint[$0] ?? 0 })
      guard groups.count >= 2 else {
        throw SliceBoxError.message(
          "Paint at least two surface regions (unpainted is a separate region), then preview the parts."
        )
      }
      let partition = o.colorBoundaryMode == "Flat"
        ? try flatColorParts(mesh,paint:paint,flag:flag)
        : try colorParts(mesh,paint:paint,step:o.precision,flag:flag)
      for (part, group) in partition {
        add(part, primary.name + " color \(group)")
      }
      if o.partConnectors { outputs = try connectParts(outputs, options: o) }
    }
    guard !flag.cancelled else { throw CancellationError() }
    guard !outputs.isEmpty else {
      throw SliceBoxError.message("The operation produced no geometry. Your originals were kept.")
    }
    for i in outputs.indices {
      if flag.cancelled { throw CancellationError() }
      // Imported STL may have coincident disconnected vertex fans. Normalize
      // only failed results; valid exact geometry is retained unchanged.
      do { try MeshAudit.checked(outputs[i]) }
      catch {
        guard outputs[i].triangles.allSatisfy({ t in t.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite } }) else { throw error }
        outputs[i]=try NativeSolid(outputs[i]).mesh()
        try MeshAudit.checked(outputs[i])
      }
    }
    if o.keepOriginal { consumed = [] }
    return EditingResult(meshes: outputs, names: names, consumed: consumed)
  }
  static func colorParts(_ mesh: Mesh, paint: [Int: Int], step: Double, flag: CancellationFlag)
    throws -> [(Mesh, Int)]
  {
    let groups = Set(mesh.triangles.indices.map { paint[$0] ?? 0 }).sorted()
    guard groups.count >= 2 else {
      throw SliceBoxError.message("Paint at least two surface regions before splitting by color.")
    }
    let fields = groups.map { group in
      BVH(mesh.triangles.enumerated().filter { (paint[$0.offset] ?? 0) == group }.map(\.element))
    }
    let source = try NativeSolid(mesh)
    let sourceVolume = try source.mesh().volume
    let bounds = padded(mesh.bounds, step * 2)
    var lastFailure: Error?
    // Try exact nearest-region boundaries first. At shared edges the distances
    // can tie over a volume, so retry with bounded, deterministic label offsets.
    // Only validated complete partitions may leave this function.
    for bias in [0.0, step * 0.1, -step * 0.1, step * 0.2, step * 0.3, -step * 0.2] {
      do {
        var remaining = source
        var pieces = [(Mesh, Int)]()
        func appendPrintable(_ solid: NativeSolid, group: Int) throws {
          let output = try solid.mesh()
          do {
            try MeshAudit.checked(output)
            pieces.append((output, group))
          } catch {
            // Indexed manifold components can touch geometrically at a point
            // or edge. STL welding joins those islands into a non-manifold fan.
            // Emit independent printable objects rather than welding them.
            let islands = try solid.parts()
            guard islands.count > 1 else { throw error }
            for island in islands {
              let printable = try island.mesh()
              try MeshAudit.checked(printable)
              pieces.append((printable, group))
            }
          }
        }
        for i in groups.indices.dropLast() {
          if flag.cancelled { throw CancellationError() }
          let mask = try field(bounds: bounds, step: step, flag: flag) { p in
            let own = sqrt(fields[i].nearestSquared(p)) + Double(i) * bias
            // Removed colors must not recut an already computed boundary.
            let other = ((i+1)..<groups.count).map {
              sqrt(fields[$0].nearestSquared(p)) + Double($0) * bias
            }.min()!
            return other - own
          }
          let (part, rest) = try remaining.split(mask)
          try appendPrintable(part, group: groups[i])
          remaining = rest
        }
        try appendPrintable(remaining, group: groups.last!)
        let volume = pieces.reduce(0) { $0 + $1.0.volume }
        guard abs(volume - sourceVolume) < max(0.1, sourceVolume * 0.00001) else {
          throw SliceBoxError.message("Color partition did not preserve the source volume.")
        }
        return pieces
      } catch {
        if flag.cancelled { throw CancellationError() }
        if CommandLine.arguments.contains("--self-test") {
          print("Color junction recovery at offset \(bias): \(error)")
        }
        lastFailure = error
      }
    }
    throw lastFailure ?? SliceBoxError.message("Could not construct closed color regions. Your original was kept.")
  }
  static func hive(bounds b: Bounds, spacing: Double, width: Double) throws -> NativeSolid {
    let r = spacing / sqrt(3)
    let inner = r - width / sqrt(3)
    let pad = r * 3
    guard inner > 0.1 else { throw SliceBoxError.message("Hive wall width leaves no open cells.") }
    let lo = SIMD2(b.min.x - pad, b.min.y - pad)
    let hi = SIMD2(b.max.x + pad, b.max.y + pad)
    var paths = [[lo, SIMD2(hi.x, lo.y), hi, SIMD2(lo.x, hi.y)]]
    let dx = 1.5 * r
    let dy = sqrt(3) * r
    for column in Int(floor(lo.x / dx))...Int(ceil(hi.x / dx)) {
      for row in Int(floor(lo.y / dy))...Int(ceil(hi.y / dy)) {
        let center = SIMD2(Double(column) * dx, (Double(row) + (column % 2 == 0 ? 0 : 0.5)) * dy)
        guard center.x - inner > lo.x, center.x + inner < hi.x, center.y - inner > lo.y,
          center.y + inner < hi.y
        else { continue }
        paths.append(
          (0..<6).map { i in
            let a = -Double(i) * Double.pi / 3
            return center + SIMD2(cos(a), sin(a)) * inner
          })
      }
    }
    let mesh = try NativeSolid.extrude(paths, depth: b.size.z + 2).mesh().map {
      $0 + V3(0, 0, b.min.z - 1)
    }
    return try NativeSolid(mesh)
  }
  static func segment(_ mesh: Mesh, count: Int, flag: CancellationFlag) throws -> [Int: Int] {
    let b = mesh.bounds
    let size = simd_max(b.size, V3(repeating: 0.001))
    struct Feature {
      var p: V3
      var n: V3
    }
    func feature(_ index: Int) -> Feature {
      let t = mesh.triangles[index]
      return Feature(p: (t.center - b.center) / size, n: t.normal)
    }
    func distance(_ a: Feature, _ b: Feature) -> Double {
      simd_length_squared(a.p - b.p) + simd_length_squared(a.n - b.n) * 0.65
    }
    let samples = Array(
      stride(from: 0, to: mesh.triangles.count, by: max(1, mesh.triangles.count / 25000)))
    guard let first = samples.first else { return [:] }
    var centers = [feature(first)]
    for _ in 1..<max(2, min(10, count)) {
      let seed = samples.max { i, j in
        (centers.map { distance(feature(i), $0) }.min() ?? 0)
          < (centers.map { distance(feature(j), $0) }.min() ?? 0)
      }!
      centers.append(feature(seed))
    }
    for _ in 0..<8 {
      var positions = [V3](repeating: .zero, count: centers.count)
      var normals = positions
      var weights = [Double](repeating: 0, count: centers.count)
      for i in samples {
        if flag.cancelled { throw CancellationError() }
        let f = feature(i)
        let group = centers.indices.min { distance(f, centers[$0]) < distance(f, centers[$1]) }!
        let w = max(1e-6, mesh.triangles[i].area)
        positions[group] += f.p * w
        normals[group] += f.n * w
        weights[group] += w
      }
      for i in centers.indices where weights[i] > 0 {
        centers[i] = Feature(p: positions[i] / weights[i], n: unit(normals[i]))
      }
    }
    var groups = [Int: Int]()
    for i in mesh.triangles.indices {
      if i % 1000 == 0, flag.cancelled { throw CancellationError() }
      let f = feature(i)
      groups[i] = centers.indices.min { distance(f, centers[$0]) < distance(f, centers[$1]) }!
    }
    return groups
  }
  static func connectParts(_ meshes: [Mesh], options o: EditOptions) throws -> [Mesh] {
    var solids = try meshes.map(NativeSolid.init)
    var placed = [V3]()
    for i in meshes.indices {
      for j in meshes.indices where j > i {
        let candidates = boundaryKeys(meshes[i],meshes[j],options:o,excluding:placed)
        for candidate in candidates {
          let p = candidate.point, n = candidate.normal
          let direction = o.connectorFlip ? -n : n
          let male = try NativeSolid(connector(at: p, normal: direction, options: o, clearance: 0))
          let socket = try NativeSolid(
            connector(at: p, normal: direction, options: o, clearance: o.tolerance))
          if o.connectorFlip {
            solids[j] = try solids[j].boolean(male, 0)
            solids[i] = try solids[i].boolean(socket, 1)
          } else {
            solids[i] = try solids[i].boolean(male, 0)
            solids[j] = try solids[j].boolean(socket, 1)
          }
          placed.append(p)
        }
      }
    }
    guard !placed.isEmpty else {
      throw SliceBoxError.message(
        "No keys fit the painted boundaries. Reduce key size/spacing or disable connectors.")
    }
    return try solids.map { try $0.mesh() }
  }
  static func plane(for model: EditorModel, options o: EditOptions) -> (V3, V3) {
    var rotation = Transform()
    rotation.rotation = o.planeRotation
    let normal = rotation.matrix * o.normal
    if o.coordinateSystem == "Local" {
      return (model.transform.apply(o.point), unit(model.transform.matrix * normal))
    }
    return (o.point, unit(normal))
  }
  static func projectFreeCutKey(_ p: V3, options o: EditOptions) -> V3 {
    let (u, v, n) = basis(o.normal)
    let q = SIMD2(simd_dot(p - o.point, u), simd_dot(p - o.point, v))
    var best = Double.infinity
    var projected = q
    for (a, b) in zip(o.path, o.path.dropFirst()) {
      let start = SIMD2(simd_dot(a - o.point, u), simd_dot(a - o.point, v))
      let end = SIMD2(simd_dot(b - o.point, u), simd_dot(b - o.point, v))
      let d = end - start
      let point = start + d * max(0, min(1, simd_dot(q - start, d) / max(1e-12, simd_dot(d, d))))
      let distance = simd_length_squared(point - q)
      if distance < best {
        best = distance
        projected = point
      }
    }
    return o.point + u * projected.x + v * projected.y + n * simd_dot(p - o.point, n)
  }
  static func freeCutNormal(at p: V3, options o: EditOptions) -> V3 {
    let (u, v, _) = basis(o.normal)
    var best = Double.infinity
    var result = u
    for (a, b) in zip(o.path, o.path.dropFirst()) {
      let delta = b - a
      let dist = length(
        p - (a + delta * max(0, min(1, simd_dot(p - a, delta) / max(1e-9, simd_dot(delta, delta)))))
      )
      if dist < best {
        best = dist
        let d = b - a
        result = unit(u * (-simd_dot(d, v)) + v * simd_dot(d, u))
      }
    }
    return result
  }
  static func generatedKeys(mesh: Mesh, options o: EditOptions) -> [V3] {
    adaptiveKeys(mesh:mesh,options:o)
  }

  static func connector(at point: V3, normal: V3, options o: EditOptions, clearance: Double) throws
    -> Mesh
  {
    let kind = ConnectorKind.resolve(o.connectorType)
    guard o.finite,o.connectorHeight>0.5,o.connectorWidth>0.5,abs(clearance)<o.connectorWidth/3,
      (!kind.tapered || o.connectorTop>0.2),(!kind.usesAngle || (o.connectorAngle>=10 && o.connectorAngle<=90))
    else { throw SliceBoxError.message("Connector dimensions/tolerance are invalid.") }
    let h = o.connectorHeight
    let top = kind.tapered
      ? (kind.usesAngle && o.connectorByAngle ? o.connectorWidth-2*h/tan(o.connectorAngle * .pi/180) : o.connectorTop)
      : o.connectorWidth
    guard top>0.2 else { throw SliceBoxError.message("The connector angle leaves no top face.") }
    let sides = kind == .round || kind == .taperedRound ? 48 : kind == .hex || kind == .hexagonal ? 6 : 4
    let r0 = o.connectorWidth/2+clearance
    let r1 = (kind.tapered ? top : o.connectorWidth)/2+clearance
    let shape: Mesh
    if kind == .dovetail {
      let a = o.connectorWidth/2+clearance, b = top/2+clearance
      shape = try NativeSolid.extrude([[SIMD2(-a,-a),SIMD2(a,-a),SIMD2(b,a),SIMD2(-b,a)]],depth:h+2*clearance).mesh().map { $0-V3(0,0,h/2+clearance) }
    } else {
      shape = .rod(from:V3(0,0,-h/2-clearance),to:V3(0,0,h/2+clearance),r0:r0,r1:r1,sides:sides)
    }
    return orient(shape,point:point,normal:normal,rotation:o.rotate)
  }

  static func frame(for meshes: [Mesh], thickness: Double, margin: Double) throws -> Mesh? {
    guard thickness >= 0.5, margin >= 0 else {
      throw SliceBoxError.message(
        "Protective frame thickness must be at least 0.5 mm; margin cannot be negative.")
    }
    guard !meshes.isEmpty else { return nil }
    let b = Bounds(
      meshes.flatMap { $0.bounds.min == $0.bounds.max ? [] : [$0.bounds.min, $0.bounds.max] })
    let lo = V3(b.min.x - margin, b.min.y - margin, thickness / 2)
    let hi = b.max + V3(margin, margin, thickness)
    let corners = [
      V3(lo.x, lo.y, lo.z), V3(hi.x, lo.y, lo.z), V3(hi.x, hi.y, lo.z), V3(lo.x, hi.y, lo.z),
      V3(lo.x, lo.y, hi.z), V3(hi.x, lo.y, hi.z), V3(hi.x, hi.y, hi.z), V3(lo.x, hi.y, hi.z),
    ]
    var solid: NativeSolid?
    for (a, b) in [
      (0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4), (0, 4), (1, 5), (2, 6),
      (3, 7),
    ] {
      let next = try NativeSolid(
        Mesh.rod(from: corners[a], to: corners[b], r0: thickness / 2, r1: thickness / 2, sides: 8))
      solid = try solid.map { try $0.boolean(next, 0) } ?? next
    }
    // Per-level open shelves meet the vertical cage, supporting Z arrays without
    // sealing a resin-trapping box. Struts overlap model bases by a small amount.
    let levels = Array(Set(meshes.map { ($0.bounds.min.z * 1000).rounded() / 1000 })).sorted()
    for z in levels {
      let height = max(thickness / 2, z - thickness / 4)
      let ring = [
        V3(lo.x, lo.y, height), V3(hi.x, lo.y, height), V3(hi.x, hi.y, height),
        V3(lo.x, hi.y, height),
      ]
      var rods = [(V3, V3)]()
      for i in 0..<4 { rods.append((ring[i], ring[(i + 1) % 4])) }
      for mesh in meshes where abs(mesh.bounds.min.z - z) < 0.001 {
        let c = mesh.bounds.center
        rods.append((V3(lo.x, c.y, height), V3(hi.x, c.y, height)))
        rods.append((V3(c.x, lo.y, height), V3(c.x, hi.y, height)))
      }
      for (a, b) in rods {
        let next = try NativeSolid(
          Mesh.rod(from: a, to: b, r0: thickness / 2, r1: thickness / 2, sides: 8))
        solid = try solid.map { try $0.boolean(next, 0) } ?? next
      }
    }
    return try solid?.mesh()
  }

  static func label(options o: EditOptions) throws -> Mesh {
    guard o.labelWidth > 0, o.labelDepth >= 0.1, o.white > o.black, o.gamma > 0 else {
      throw SliceBoxError.message("Check label size, depth, black/white levels and gamma.")
    }
    var paths = [[SIMD2<Double>]]()
    if o.labelType == "Text" {
      guard !o.text.isEmpty, o.text.count <= 200 else {
        throw SliceBoxError.message("Enter 1–200 label characters.")
      }
      let font = CTFontCreateWithName(
        (o.font == "Serif" ? "Times-Bold" : o.font == "Mono" ? "Menlo-Bold" : "Helvetica-Bold")
          as CFString, 32, nil)
      let attributed = NSAttributedString(
        string: o.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
      let line = CTLineCreateWithAttributedString(attributed)
      for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        for i in 0..<count {
          if let path = CTFontCreatePathForGlyph(font, glyphs[i], nil) {
            paths += flatten(path, offset: positions[i])
          }
        }
      }
    } else {
      guard
        let imageSource = CGImageSourceCreateWithURL(
          URL(fileURLWithPath: o.imagePath) as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
      else { throw SliceBoxError.message("Choose a readable image label first.") }
      let width = min(96, image.width)
      let height = max(1, Int(Double(image.height) * Double(width) / Double(image.width)))
      guard height <= 192 else {
        throw SliceBoxError.message("Use an image label with an aspect ratio no taller than 2:1.")
      }
      var pixels = [UInt8](repeating: 0, count: width * height * 4)
      let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
        guard
          let context = CGContext(
            data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
      }
      guard rendered else { throw SliceBoxError.message("Could not decode the image label.") }
      for y in 0..<height {
        var start: Int?
        for x in 0...width {
          var lit = false
          if x < width {
            let i = (y * width + x) * 4
            let alpha = Double(pixels[i + 3]) / 255
            let luminance =
              (0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722
                * Double(pixels[i + 2])) / (255 * max(alpha, 0.001))
            let level = pow(
              max(0, min(1, (luminance - o.black) / (o.white - o.black))), 1 / o.gamma)
            lit = alpha > 0.5 && level < 0.5
          }
          if lit && start == nil { start = x }
          if !lit, let begin = start {
            paths.append([
              SIMD2(Double(begin), Double(height - y - 1)),
              SIMD2(Double(x), Double(height - y - 1)), SIMD2(Double(x), Double(height - y)),
              SIMD2(Double(begin), Double(height - y)),
            ])
            start = nil
          }
        }
      }
    }
    guard !paths.isEmpty else {
      throw SliceBoxError.message("The label has no visible contours at these levels.")
    }
    let xs = paths.flatMap { $0.map(\.x) }
    let ys = paths.flatMap { $0.map(\.y) }
    let lo = SIMD2(xs.min()!, ys.min()!)
    let hi = SIMD2(xs.max()!, ys.max()!)
    let scale = o.labelWidth / max(0.001, hi.x - lo.x)
    paths = paths.map { $0.map { ($0 - (lo + hi) / 2) * scale } }
    var shape = try NativeSolid.extrude(paths, depth: o.labelDepth).mesh()
    if o.flip {
      shape = Mesh(
        triangles: shape.triangles.map { t in
          func mirror(_ p: V3) -> V3 { V3(-p.x, p.y, p.z) }
          return Triangle(a: mirror(t.a), b: mirror(t.c), c: mirror(t.b))
        })
    }
    shape = shape.map { p in p + V3(0, 0, o.labelMode == "Emboss" ? -0.1 : -o.labelDepth + 0.05) }
    return orient(shape, point: o.point, normal: o.normal, rotation: o.rotate)
  }
  static func flatten(_ path: CGPath, offset: CGPoint) -> [[SIMD2<Double>]] {
    var paths = [[SIMD2<Double>]]()
    var current = [SIMD2<Double>]()
    var last = SIMD2<Double>.zero
    func point(_ p: CGPoint) -> SIMD2<Double> {
      SIMD2(Double(p.x + offset.x), Double(p.y + offset.y))
    }
    path.applyWithBlock { pointer in
      let element = pointer.pointee
      switch element.type {
      case .moveToPoint:
        if current.count >= 3 { paths.append(current) }
        current = [point(element.points[0])]
        last = current[0]
      case .addLineToPoint:
        last = point(element.points[0])
        current.append(last)
      case .addQuadCurveToPoint:
        let a = last
        let b = point(element.points[0])
        let c = point(element.points[1])
        for i in 1...12 {
          let t = Double(i) / 12
          current.append(a * (1 - t) * (1 - t) + b * 2 * (1 - t) * t + c * t * t)
        }
        last = c
      case .addCurveToPoint:
        let a = last
        let b = point(element.points[0])
        let c = point(element.points[1])
        let d = point(element.points[2])
        for i in 1...16 {
          let t = Double(i) / 16
          current.append(
            a * pow(1 - t, 3) + b * 3 * pow(1 - t, 2) * t + c * 3 * (1 - t) * t * t + d * pow(t, 3))
        }
        last = d
      case .closeSubpath:
        if current.count >= 3 { paths.append(current) }
        current = []
      @unknown default: break
      }
    }
    if current.count >= 3 { paths.append(current) }
    return paths
  }
}
