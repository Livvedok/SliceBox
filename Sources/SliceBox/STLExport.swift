// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation

enum STLExport {
  static func fileName(_ name: String,index: Int) -> String {
    let clean=name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || " -_".unicodeScalars.contains($0) ? String($0):"_" }.joined()
    return String(format:"%03d-",index+1)+String(clean.prefix(100))+(clean.isEmpty ? "Part":"")+".stl"
  }
  static func parts(meshes: [Mesh],names: [String],to directory: URL,flag: CancellationFlag) throws {
    guard !meshes.isEmpty else { throw SliceBoxError.message("There are no parts to export.") }
    let manager=FileManager.default
    let stage=directory.appendingPathComponent(".slicebox-"+UUID().uuidString,isDirectory:true)
    try manager.createDirectory(at:stage,withIntermediateDirectories:false)
    defer { try? manager.removeItem(at:stage) }
    var files=[String]()
    for (i,mesh) in meshes.enumerated() {
      if flag.cancelled { throw CancellationError() }
      let name=fileName(names.indices.contains(i) ? names[i]:"Part",index:i)
      guard !manager.fileExists(atPath:directory.appendingPathComponent(name).path) else { throw SliceBoxError.message("\(name) already exists. Choose an empty folder to keep existing files.") }
      let valid=try NativeSolid(mesh).mesh();try MeshAudit.checked(valid)
      try STL.write(valid,to:stage.appendingPathComponent(name));files.append(name)
    }
    if flag.cancelled { throw CancellationError() }
    var created=[URL]()
    do {
      for name in files {
        let target=directory.appendingPathComponent(name)
        try manager.moveItem(at:stage.appendingPathComponent(name),to:target);created.append(target)
      }
    } catch { for url in created { try? manager.removeItem(at:url) };throw error }
  }
}
extension AppState {
  func exportParts(selectedOnly: Bool=false,preview: Bool=false) {
    guard !busy else { return }
    let models=selectedOnly ? selectedModels:project.models
    let meshes=preview ? editingPreview?.meshes ?? []:models.map(\.world)
    let names=preview ? editingPreview?.names ?? []:models.map(\.name)
    guard !meshes.isEmpty else { return }
    let panel=NSOpenPanel();panel.title="Export each part as an STL";panel.message="Choose an empty output folder. Each part keeps its model coordinates."
    panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
    guard panel.runModal() == .OK,let directory=panel.url else { return }
    let flag=begin("Validating and exporting \(meshes.count) STL parts")
    Task {
      do {
        try await Task.detached(priority:.userInitiated) { try STLExport.parts(meshes:meshes,names:names,to:directory,flag:flag) }.value
        status="Exported \(meshes.count) validated STL files.";end()
      } catch { end(error) }
    }
  }
}
