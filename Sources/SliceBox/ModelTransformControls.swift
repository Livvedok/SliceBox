// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI

struct ModelTransformControls: View {
  @EnvironmentObject var state: AppState
  var body: some View {
    if let model=state.model {
      let context=state.editingContextID
      VStack(alignment:.leading,spacing:12) {
        Text("Position").font(.system(size:10)).foregroundStyle(Palette.muted)
        HStack {ForEach(0..<3) { axis in
          NumberEntry(label:["X","Y","Z"][axis],value:Binding(get:{state.model?.transform.position[axis] ?? model.transform.position[axis]},set:{if state.selected==model.id && state.editingContextID==context {state.setPosition(axis:axis,value:$0)}}),unit:"mm",compact:true)
        }}
        Text("Rotation").font(.system(size:10)).foregroundStyle(Palette.muted)
        HStack {ForEach(0..<3) {axis in
          NumberEntry(label:["X","Y","Z"][axis],value:Binding(get:{state.model?.transform.rotation[axis] ?? model.transform.rotation[axis]},set:{if state.selected==model.id && state.editingContextID==context {state.setRotation(axis:axis,value:$0)}}),unit:"°",compact:true)
        }}
        NumberEntry(label:"Uniform scale",value:Binding(get:{state.model?.transform.scale ?? model.transform.scale},set:{if state.selected==model.id && state.editingContextID==context {state.setTransform(\.scale,$0)}}),unit:"×")
        HStack {
          Button("Center X/Y",action:state.center)
          Button("Bottom to Z = 0") {state.placeOnGround()}
        }.font(.system(size:10)).buttonStyle(QuietButton())
      }.padding(.top,8).disabled(state.busy)
    }
  }
}
