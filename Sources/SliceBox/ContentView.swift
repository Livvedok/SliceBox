// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SwiftUI

enum Palette {
  static let background=Color(red:0.065,green:0.077,blue:0.09)
  static let panel=Color(red:0.09,green:0.105,blue:0.12)
  static let field=Color(red:0.13,green:0.15,blue:0.17)
  static let mint=Color(red:0.66,green:0.88,blue:0.76)
  static let muted=Color(red:0.54,green:0.59,blue:0.62)
}
struct ContentView: View {
  @EnvironmentObject var state: AppState
  var body: some View {
    VStack(spacing:0) {
      HStack(spacing:14) {
        Image(systemName:"cube.transparent.fill").font(.system(size:26)).foregroundStyle(Palette.mint)
        VStack(alignment:.leading,spacing:2) {
          Text("SliceBox").font(.system(size:24,weight:.semibold,design:.rounded))
          Text("MODEL EDITOR").font(.system(size:9,weight:.medium,design:.monospaced)).foregroundStyle(Palette.muted)
        }
        Spacer()
        ViewThatFits(in:.horizontal){EditingWorkflowSteps();Color.clear.frame(width:0,height:0)}.frame(maxWidth:360).layoutPriority(-1)
        Spacer()
        Button(action:state.importSTL) { Label("Add model",systemImage:"plus") }.buttonStyle(QuietButton()).animatedHelp(.action(.importModel))
        Menu {
          Button("All models · separate STL files…") { state.exportParts() }
          Button("Selected models · separate STL files…") { state.exportParts(selectedOnly:true) }.disabled(state.selectedModels.isEmpty)
          if state.editingPreview != nil { Button("Preview parts · separate STL files…") { state.exportParts(preview:true) } }
          Divider()
          Button("Selected models · one combined STL…",action:state.exportSelectedSTL).disabled(state.selectedModels.isEmpty)
        } label: { Label("Export STLs",systemImage:"square.and.arrow.up") }.menuStyle(.borderlessButton).fixedSize().padding(10).background(Palette.mint.opacity(0.16)).clipShape(RoundedRectangle(cornerRadius:7))
          .disabled(state.busy || state.project.models.isEmpty).animatedHelp(.action(.export))
      }.padding(.horizontal,20).frame(height:74)
      Divider()
      HStack(spacing:0) {
        library.frame(width:200)
        Divider()
        workspace
        Divider()
        ModelEditingInspector().frame(width:340)
      }
      Divider()
      HStack {
        Circle().fill(state.busy ? .orange:Palette.mint).frame(width:5,height:5)
        Text(state.status).lineLimit(2)
        Spacer()
        Text("mm · LOCAL").font(.system(size:10,design:.monospaced)).foregroundStyle(Palette.muted)
      }.font(.system(size:11)).padding(.horizontal,18).frame(height:40)
    }.background(Palette.background).tint(Palette.mint)
      .sheet(isPresented:$state.showAbout) { AboutSheet() }
      .alert("SliceBox",isPresented:Binding(get:{state.error != nil},set:{if !$0 {state.error=nil}})) { Button("OK") {state.error=nil} } message:{Text(state.error ?? "")}
      .onDrop(of:[.fileURL],isTargeted:nil) { providers in
        let group=DispatchGroup(),lock=NSLock();var urls=[URL]()
        for provider in providers {
          group.enter()
          _=provider.loadObject(ofClass:URL.self) { url,_ in
            if let url,url.pathExtension.lowercased()=="stl" {lock.lock();urls.append(url);lock.unlock()}
            group.leave()
          }
        }
        group.notify(queue:.main) {state.importURLs(urls)}
        return true
      }
  }

  var library: some View {
    VStack(alignment:.leading,spacing:0) {
      HStack { eyebrow("MODELS");Spacer();Text("\(state.project.models.count)").font(.system(size:11,design:.monospaced)).foregroundStyle(Palette.muted) }.padding(18)
      Text(state.projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled project").font(.system(size:14,weight:.medium)).padding(.horizontal,18).padding(.bottom,16)
      ScrollView {
        VStack(spacing:6) {
          ForEach(state.project.models) { model in
            Button { state.selectModel(model.id,extend:NSEvent.modifierFlags.contains(.command)) } label: {
              HStack(spacing:10) {
                Image(systemName:"cube").font(.system(size:20,weight:.light))
                VStack(alignment:.leading,spacing:5) {
                  Text(model.name).font(.system(size:12,weight:.medium)).lineLimit(2)
                  Text("\(model.mesh.triangles.count.formatted()) faces").font(.system(size:10)).foregroundStyle(Palette.muted)
                  if state.selected==model.id && !state.extraSelection.isEmpty { Text("PRIMARY").font(.system(size:8,weight:.bold)).foregroundStyle(Palette.mint) }
                };Spacer(minLength:0)
              }.padding(12).foregroundStyle(state.selectedIDs.contains(model.id) ? Palette.mint:.white)
                .background(state.selectedIDs.contains(model.id) ? Palette.mint.opacity(0.1):.clear).clipShape(RoundedRectangle(cornerRadius:7))
            }.buttonStyle(.plain)
          }
          if state.project.models.isEmpty { Text("Import or drop an STL\nto get started.").font(.system(size:12)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).padding(.vertical,40) }
        }.padding(.horizontal,8)
      }
      Text("⌘-click to select several models").font(.system(size:10)).foregroundStyle(Palette.muted).padding(14)
      HStack(spacing:18) {
        Button(action:state.duplicate) { Image(systemName:"plus.square.on.square") }.help("Duplicate model")
        Button(action:state.deleteSelected) { Image(systemName:"trash") }.help("Delete selected models")
        Spacer()
        Button(action:state.arrange) { Image(systemName:"square.grid.2x2") }.help("Arrange models")
      }.buttonStyle(.plain).padding(18).disabled(state.busy || state.selected==nil)
    }.background(Palette.panel.opacity(0.55))
  }
  var workspace: some View {
    ZStack(alignment:.topLeading) {
      ModelViewport(state:state)
      VStack {
        if !state.project.models.isEmpty {EditingViewportToolbar()}
        Spacer()
        if state.project.models.isEmpty {
          VStack(spacing:15) {
            Image(systemName:"scissors").font(.system(size:36,weight:.light)).foregroundStyle(Palette.mint)
            Text("Make the parts you need.").font(.system(size:25,weight:.light))
            Text("Import a model, edit its geometry and export STL parts.").font(.system(size:12)).foregroundStyle(Palette.muted)
            Button(action:state.importSTL) { Label("Add model",systemImage:"plus") }.buttonStyle(MintButton())
            Button("Try a sample model",action:state.loadDemo).buttonStyle(.plain).font(.system(size:11)).foregroundStyle(Palette.muted)
          }.padding(30).background(Palette.background.opacity(0.94)).clipShape(RoundedRectangle(cornerRadius:12))
          Spacer()
        }
        HStack { Text("10 mm grid");Spacer();Label("Orbit",systemImage:"cursorarrow.motionlines").animatedHelp(.action(.orbit));Text("·");Label("Pan & zoom",systemImage:"hand.draw").animatedHelp(.action(.pan)) }
          .font(.system(size:10)).foregroundStyle(Palette.muted).padding(18)
      }
      VStack { Spacer();HStack { EditingPreviewControls();Spacer() }.padding(.leading,16).padding(.bottom,64) }
      if let label=state.transformDragLabel { Text(label).font(.system(size:12,weight:.semibold,design:.monospaced)).padding(10).background(Palette.panel).clipShape(Capsule()).padding(.top,70).padding(.leading,20).allowsHitTesting(false) }
      if state.busy {
        VStack(spacing:15) {
          ProgressView(value:state.progress>0 ? state.progress:nil).frame(width:240)
          Text(state.operation).font(.system(size:13,weight:.medium))
          Button("Cancel") {state.cancelFlag.cancel()}.buttonStyle(QuietButton())
        }.padding(30).background(Palette.panel).clipShape(RoundedRectangle(cornerRadius:12)).frame(maxWidth:.infinity,maxHeight:.infinity).background(.black.opacity(0.2))
      }
    }
  }
}
struct EditingWorkflowSteps:View {
  @EnvironmentObject var state:AppState
  var body:some View {
    HStack(spacing:9){
      step("Add model",number:1,icon:state.project.models.isEmpty ? "1.circle":"checkmark.circle.fill",active:state.project.models.isEmpty)
      Image(systemName:"chevron.right").font(.system(size:8)).foregroundStyle(Palette.muted)
      step("Cut & edit",number:2,icon:"2.circle",active:!state.project.models.isEmpty)
      Image(systemName:"chevron.right").font(.system(size:8)).foregroundStyle(Palette.muted)
      step("Export",number:3,icon:"3.circle",active:false)
    }
  }
  func step(_ title:String,number:Int,icon:String,active:Bool)->some View {
    HStack(spacing:5){Image(systemName:icon);Text(title)}.font(.system(size:10,weight:active ? .semibold:.regular)).foregroundStyle(active ? Palette.mint:Palette.muted).fixedSize()
  }
}
struct AboutSheet: View {
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing:16) {
      Text("SliceBox 0.13.0").font(.title)
      Text("Local model editing, cutting and STL export.")
      Text("AGPL-3.0-or-later · Manifold / Clipper2\nSource and licenses are included in the app.").font(.caption).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
      Button("Done") {dismiss()}.buttonStyle(MintButton())
    }.padding(32).frame(width:420)
  }
}
func eyebrow(_ s: String) -> some View {
  Text(s).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.4)
    .foregroundStyle(Palette.muted)
}
func stat(_ label: String, value: String) -> some View {
  VStack(alignment: .leading, spacing: 7) {
    Text(label).font(.system(size: 8, design: .monospaced)).tracking(1).foregroundStyle(
      Palette.muted)
    Text(value).font(.system(size: 15, weight: .medium, design: .monospaced))
  }
}
func notice(_ text: String, color: Color) -> some View {
  HStack(alignment: .top, spacing: 7) {
    Image(systemName: "info.circle")
    Text(text).lineSpacing(3)
  }.font(.system(size: 10)).foregroundStyle(color).padding(11).frame(
    maxWidth: .infinity, alignment: .leading
  ).background(color.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 6))
}
struct MintButton: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 11, weight: .semibold)).padding(.horizontal, 14).padding(
      .vertical, 10
    ).foregroundStyle(Color(red: 0.06, green: 0.12, blue: 0.09)).background(
      Palette.mint.opacity(configuration.isPressed ? 0.7 : 1)
    ).clipShape(RoundedRectangle(cornerRadius: 6)).opacity(isEnabled ? 1 : 0.35)
  }
}
struct QuietButton: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 10, weight: .medium)).padding(.horizontal, 10).padding(
      .vertical, 9
    ).foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.8)).background(
      Palette.field.opacity(configuration.isPressed ? 0.5 : 1)
    ).clipShape(RoundedRectangle(cornerRadius: 5)).opacity(isEnabled ? 1 : 0.35)
  }
}

struct NumberEntry: View {
  var label: String
  @Binding var value: Double
  var unit: String = ""
  var compact = false
  @State private var text = ""
  @FocusState private var focused: Bool
  func commit() {
    if let v = Double(text), v.isFinite, v != value { value = v }
    refresh()
  }
  func refresh() {
    text = String(format: "%.3f", value).replacingOccurrences(
      of: #"\.?0+$"#, with: "", options: .regularExpression)
    if text.isEmpty { text = "0" }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.system(size: compact ? 9 : 10)).foregroundStyle(Palette.muted)
      HStack(spacing: 2) {
        TextField("", text: $text).font(.system(size: 11, design: .monospaced)).textFieldStyle(
          .plain
        ).focused($focused).onSubmit { commit() }
        Text(unit).font(.system(size: 9)).foregroundStyle(Palette.muted)
      }.padding(.horizontal, 9).frame(height: 32).background(Palette.field).clipShape(
        RoundedRectangle(cornerRadius: 5))
    }.onAppear { refresh() }.onChange(of: value) { _, _ in if !focused { refresh() } }.onChange(
      of: focused
    ) { old, new in if old && !new { commit() } }
  }
}

