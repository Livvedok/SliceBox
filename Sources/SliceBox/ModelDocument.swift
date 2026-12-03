// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

struct EditorModel: Codable, Identifiable, Sendable {
  var id=UUID()
  var name: String
  var mesh: Mesh
  var transform=Transform(position:.zero)
  var editColors: [Int:Int]? = nil
  var assemblyPlan:AssemblyPlan? = nil
  var world: Mesh { mesh.transformed(by:transform) }
  var solids: [Mesh] { world.connectedSolids }
}
struct ProjectFile: Codable, Sendable {
  var version=2
  var models=[EditorModel]()
}
