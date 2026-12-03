// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI

struct MeshRepairControls: View {
  @EnvironmentObject var state:AppState
  func value<T>(_ key:WritableKeyPath<EditOptions,T>)->Binding<T>{Binding(get:{state.editOptions[keyPath:key]},set:{state.editOptions[keyPath:key]=$0})}
  var body:some View {
    VStack(alignment:.leading,spacing:12){
      if let report=state.editingPreview?.repairReport {summary(report)}
      else if state.repairAnalysisPreparing {HStack{ProgressView().controlSize(.small);Text("Inspecting mesh…").font(.system(size:11))}}
      else if let audit=state.repairAnalysis?.audit {
        VStack(alignment:.leading,spacing:6){
          Label(audit.valid ? "Closed, manifold topology":"Mesh issues detected",systemImage:audit.valid ? "checkmark.shield":"exclamationmark.triangle").foregroundStyle(audit.valid ? Palette.mint:.orange)
          counts(audit)
          Text("Orange: open edges · Magenta: junctions · Red: winding").font(.system(size:9)).foregroundStyle(Palette.muted)
        }.padding(10).background(Palette.field).clipShape(RoundedRectangle(cornerRadius:7))
      }
      Picker("Repair mode",selection:value(\.repairMode)){
        Text("Preserve detail").tag("Preserve detail");Text("Rebuild solid").tag("Rebuild solid")
      }.pickerStyle(.segmented).labelsHidden()
      if state.editOptions.repairMode == "Preserve detail" {
        Toggle("Close holes",isOn:value(\.repairCloseHoles)).font(.system(size:11))
        NumberEntry(label:"Seam welding tolerance",value:value(\.repairWeld),unit:"mm")
        if state.editOptions.repairCloseHoles {NumberEntry(label:"Maximum hole size",value:value(\.repairMaxHole),unit:"mm")}
        Text("Removes duplicate/degenerate faces, stitches nearby seam vertices, fixes winding and caps boundary loops. Existing cavities are retained. Complex branching damage may need Rebuild solid.").font(.system(size:10)).foregroundStyle(Palette.muted)
      } else {
        NumberEntry(label:"Rebuild resolution",value:value(\.repairResolution),unit:"mm")
        NumberEntry(label:"Bridge gap width",value:value(\.repairGapWidth),unit:"mm")
        Text("Reconstructs a closed solid from the surfaces. Smaller spacing keeps more detail; larger gaps can be bridged. This may smooth details, merge nearby parts or close intended openings. Compare the preview before applying.").font(.system(size:10)).foregroundStyle(.orange)
      }

    }
  }
  func summary(_ report:MeshRepairReport)->some View {
    VStack(alignment:.leading,spacing:8){
        Divider()
        Text("VALIDATED REPAIR").font(.system(size:10,weight:.semibold)).foregroundStyle(Palette.mint)
        Text("\(report.models) model(s) · \(report.after.triangles.formatted()) result faces").font(.system(size:11))
        HStack{Text("Before → After");Spacer()}.font(.system(size:10,weight:.semibold))
        transition("Open edges",report.before.boundaryEdges,report.after.boundaryEdges)
        transition("Non-manifold edges",report.before.nonManifoldEdges,report.after.nonManifoldEdges)
        transition("Non-manifold vertices",report.before.nonManifoldVertices,report.after.nonManifoldVertices)
        transition("Inconsistent edges",report.before.inconsistentEdges,report.after.inconsistentEdges)
        transition("Duplicate / degenerate faces",report.before.duplicateFaces+report.before.degenerateFaces,report.after.duplicateFaces+report.after.degenerateFaces)
        if report.mode == "Preserve detail" {Text("\(report.closedLoops) boundary loops capped · \(report.weldedVertices) vertices welded · \(report.windingChanges) winding adjustments").font(.system(size:10)).foregroundStyle(Palette.muted)}
        Text("Closed and manifold at STL precision").font(.system(size:10)).foregroundStyle(Palette.mint)
    }
  }
  func counts(_ a:MeshAudit)->some View {Text("\(a.boundaryEdges) open edges · \(a.nonManifoldEdges) non-manifold edges\n\(a.nonManifoldVertices) non-manifold vertices · \(a.inconsistentEdges) inconsistent edges\n\(a.duplicateFaces) duplicate · \(a.degenerateFaces) degenerate faces").font(.system(size:10)).foregroundStyle(Palette.muted)}
  func transition(_ title:String,_ before:Int,_ after:Int)->some View {HStack{Text(title);Spacer();Text("\(before) → \(after)").monospacedDigit().foregroundStyle(Palette.mint)}.font(.system(size:10))}
}
