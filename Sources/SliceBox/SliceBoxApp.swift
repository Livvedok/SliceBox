import AppKit
// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI

@MainActor final class SliceBoxAppDelegate: NSObject, NSApplicationDelegate {
  weak var state: AppState?
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    state?.cancelFlag.cancel()
    state?.cutContourFlag.cancel()
    state?.cutSurfaceFlag.cancel()
    return .terminateNow
  }
}

@main struct SliceBoxApp: App {
  @NSApplicationDelegateAdaptor(SliceBoxAppDelegate.self) private var delegate
  @StateObject private var state = AppState()
  init() {
    LargeModelRegressionTests.diagnosticsIfRequested()
    if CommandLine.arguments.contains("--cut-surface-test") {
      do {
        try CutSurfaceTests.geometry{tool,options,models in
          let result=try ModelEditing.run(tool:tool,models:models,options:options,flag:CancellationFlag());for mesh in result.meshes {try MeshAudit.checked(mesh)};return result
        }
        try CutSurfaceTests.stateChecks();exit(0)
      }catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
    }
    if CommandLine.arguments.contains("--beginner-ux-test") {
      do{try BeginnerUXTests.run();exit(0)}catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
    }
    if CommandLine.arguments.contains("--shape-cut-test") {
      do {
        try ShapeCutTests.geometry {model in
          let result=try ShapeCutEngine.run(model:model,options:EditOptions(),flag:CancellationFlag());for mesh in result.meshes {try MeshAudit.checked(mesh)};return result}
        try ShapeCutTests.interactions();exit(0)
      }catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
    }
    if CommandLine.arguments.contains("--multi-plane-key-test") {
      do {
        try MultiPlaneKeyTests.geometry { model,steps in
          let result=try ModelEditing.runCutPlan(model:model,steps:steps,flag:CancellationFlag())
          for mesh in result.meshes {try MeshAudit.checked(mesh)}
          return result
        }
        try MultiPlaneKeyTests.stateChecks();exit(0)
      } catch {fputs("FAIL: \(error)\n",stderr);exit(1)}
    }
    AssemblyTests.runIfRequested()
    HighPolyEditingTests.runIfRequested()
    EditingUXReview.runIfRequested()
    if CommandLine.arguments.contains("--self-test") {
      do {
        try EditingTests.run()
        try EditingTests.stateChecks()
        try ViewportInteractionTests.run()
        try EditingUXTests.run()
        try EditingFixTests.stateChecks()
        try LocalPlaneCutTests.stateChecks()
        try Editor070Tests.stateChecks()
        try MultiPlaneKeyTests.stateChecks()
        try ShapeCutTests.interactions()
        try BeginnerUXTests.run()
        try CutSurfaceTests.stateChecks()
        try MeshRepairTests.stateChecks()
        try AssemblyTests.stateChecks()
        try AssemblySensitivityTests.stateChecks()
        exit(0)
      } catch {
        fputs("FAIL: \(error)\n", stderr)
        exit(1)
      }
    }
    if CommandLine.arguments.contains("--smoke-demo") {
      UserDefaults.standard.set(true, forKey: "PrintboxSmokeDemo")
    }
  }
  var body: some Scene {
    WindowGroup("SliceBox") {
      ContentView().environmentObject(state).frame(minWidth: 1120, minHeight: 730)
        .preferredColorScheme(.dark)
        .onAppear {
          delegate.state = state
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          if let index=CommandLine.arguments.firstIndex(of:"--editing-demo-tool"),index+1<CommandLine.arguments.count,let tool=ModelEditTool(rawValue:CommandLine.arguments[index+1]) {
            state.loadDemo();state.activateEditing();state.chooseEditingTool(tool)
          }
          if UserDefaults.standard.bool(forKey: "PrintboxSmokeDemo") {
            UserDefaults.standard.removeObject(forKey: "PrintboxSmokeDemo")
            state.loadDemo()
          }
        }
    }
    .defaultSize(width: 1440, height: 900)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Import STL…", action: state.importSTL).keyboardShortcut("i")
        Button("Open Project…", action: state.openProject).keyboardShortcut("o")
        Divider()
        Button("Save Project", action: { state.saveProject() }).keyboardShortcut("s")
        Button("Save Project As…", action: { state.saveProject(asNew: true) }).keyboardShortcut(
          "s", modifiers: [.command, .shift])
        Divider()
        Button("Export parts as STLs…") { state.exportParts() }.keyboardShortcut("e")
        Button("Export preview parts as STLs…") { state.exportParts(preview:true) }.disabled(state.editingPreview == nil)
        Button("Export selected as one STL…",action:state.exportSelectedSTL)
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Undo", action: state.undo).keyboardShortcut("z").disabled(!state.canUndo)
        Button("Redo", action: state.redo).keyboardShortcut("z", modifiers: [.command, .shift])
          .disabled(!state.canRedo)
      }
      CommandGroup(replacing: .appInfo) { Button("About SliceBox") { state.showAbout = true } }
    }
  }
}
