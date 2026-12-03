// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import AppKit

enum OperationDiagram:String,CaseIterable {case importModel,plane,shape,free,paint,assembly,repair,hollow,drill,copy,mirror,boolean,label,combine,align,fill,split,move,rotate,resize,preview,apply,export,pins,pan,orbit}
struct OperationGuide:Equatable,Identifiable {
  var id:String,title:String,summary:String,instruction:String,diagram:OperationDiagram
  static func action(_ diagram:OperationDiagram)->Self {
    let text:(String,String,String)
    switch diagram {
    case .importModel:text=("Add an STL model","Open a model to prepare its parts for printing.","Choose an STL file, or drag it into the window.")
    case .move:text=("Move the selected object","Slide the object without changing its size or angle.","Drag a red, green or blue arrow in the scene.")
    case .rotate:text=("Rotate the selected object","Turn the object around its center.","Drag a colored ring. Each color turns a different axis.")
    case .resize:text=("Resize the selected object","Make an object larger or smaller.","Drag a white corner to keep proportions. Cutter face handles can stretch one axis.")
    case .preview:text=("Preview your changes","See the resulting parts before committing the edit.","Try Together, Compare or Apart. Apply changes when the result looks right.")
    case .apply:text=("Apply changes","Keep the preview as editable model parts.","You can undo the complete operation in one step.")
    case .export:text=("Export STL parts","Save the parts as individual files for your printer's slicer.","Choose all models, selected models or the current preview.")
    case .pins:text=("Add assembly pins","A pin on one part fits into a matching socket on its neighbor.","Finish your cuts first. Fit pins, then check the joints in Apart preview.")
    case .pan:text=("Move the camera pivot","Slide your view and its center of rotation together.","Middle-drag or Space + two-finger scroll to pan. Wheel or pinch to zoom; F resets the view.")
    case .orbit:text=("Look around your model","Rotate the camera to inspect another side.","Right-drag or Shift + left-drag. Wheel or pinch to zoom.")
    default:return tool(.cut)
    }
    return Self(id:"action-"+diagram.rawValue,title:text.0,summary:text.1,instruction:text.2,diagram:diagram)
  }
  static func tool(_ tool:ModelEditTool)->Self {
    let text:(String,String,String,OperationDiagram)
    switch tool {
    case .cut:text=("Cut with a plane","Split a model along a flat surface.","Position the plane, choose the area to cut, then preview the parts.",.plane)
    case .shapeCut:text=("Cut with a shape","Use a sphere, box or cylinder to separate a shaped part.","Add a cutter, move and resize it in the scene, then preview all cuts together.",.shape)
    case .freeCut:text=("Draw a cut","Draw your own boundary through the model.","Click to add path points. Drag the points to refine the line.",.free)
    case .part:text=("Split by color","Turn painted regions into separate pieces.","Paint the areas you want to separate, then preview the boundaries.",.paint)
    case .assembly:text=("Find assembly parts","Suggest smaller parts from narrow geometric connections.","Adjust sensitivity, review the colored suggestions, then refine the cuts and pins.",.assembly)
    case .repair:text=("Repair a model","Close gaps and fix damaged surface connections.","Review the highlighted problems, preview the repair, then keep the result.",.repair)
    case .hollow:text=("Make a model hollow","Remove material from the inside while keeping an outer wall.","Choose a wall thickness. Use Drill to add drainage holes if needed.",.hollow)
    case .drill:text=("Drill a hole","Create a round opening in the model.","Click the surface to position the hole. Set its diameter and depth.",.drill)
    case .copy:text=("Make copies","Create several copies with even spacing.","Choose the number of copies and the distance between them.",.copy)
    case .mirror:text=("Mirror a model","Flip a model to make its opposite-handed version.","Choose the axis to reflect across. Preview to check the direction.",.mirror)
    case .split:text=("Separate loose pieces","Turn already-disconnected solids into independent models.","Use this when one imported STL contains several loose pieces.",.split)
    case .boolean:text=("Merge or subtract","Join overlapping models, subtract one, or keep their overlap.","Select two models, choose the operation, and preview the result.",.boolean)
    case .combine:text=("Fuse models","Make one solid from several overlapping models.","Select the models to join. Their overlapping material is fused.",.combine)
    case .label:text=("Add text or a mark","Raise a label above a surface or engrave it into the model.","Enter text or choose an image, then click the model to place it.",.label)
    case .align:text=("Line up models","Bring selected models into alignment.","Choose the edges or centers to line up with the primary model.",.align)
    case .fill:text=("Fill an inner cavity","Replace enclosed empty spaces with solid material.","Choose a cavity, or leave the list empty to fill all enclosed cavities.",.fill)
    }
    return Self(id:tool.rawValue,title:text.0,summary:text.1,instruction:text.2,diagram:text.3)
  }
}

struct AnimatedOperationCard:View {
  let guide:OperationGuide
  var progressOverride:Double? = nil
  @State private var started=Date()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body:some View {
    VStack(alignment:.leading,spacing:12){
      HStack{Image(systemName:"play.rectangle.fill").foregroundStyle(Palette.mint);Text(guide.title).font(.system(size:14,weight:.semibold))}
      if let progressOverride {OperationIllustration(diagram:guide.diagram,phase:progressOverride)}
      else {TimelineView(.animation(minimumInterval:1.0/24,paused:reduceMotion)){timeline in
        let elapsed=timeline.date.timeIntervalSince(started).truncatingRemainder(dividingBy:4.2)/4.2
        let phase=reduceMotion ? 0.85:min(1,max(0,(elapsed-0.12)/0.65))
        OperationIllustration(diagram:guide.diagram,phase:phase)
      }}
      Text(guide.summary).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
      Label(guide.instruction,systemImage:"hand.draw").font(.system(size:11)).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
    }.padding(18).frame(width:290).background(Palette.panel).preferredColorScheme(.dark).onAppear{started=Date()}
  }
}
struct AnimatedHelpModifier:ViewModifier {
  let guide:OperationGuide
  @State private var showing=false
  @State private var overTrigger=false
  @State private var overCard=false
  @State private var pending:Task<Void,Never>?
  func hover(_ value:Bool,card:Bool=false) {
    guard (card ? overCard:overTrigger) != value else{return}
    if card {overCard=value}else{overTrigger=value}
    pending?.cancel()
    if value {
      if !card {pending=Task{@MainActor in
        do {try await Task.sleep(nanoseconds:450_000_000);if overTrigger {showing=true}}catch{}
      }}
    }else{pending=Task{@MainActor in
      do{try await Task.sleep(nanoseconds:220_000_000);if !overTrigger && !overCard {showing=false}}catch{}
    }}
  }
  func body(content:Content)->some View {
    content.background(OperationHoverRegion{hover($0)}).popover(isPresented:$showing,arrowEdge:.trailing){
      AnimatedOperationCard(guide:guide).id(guide.id).background(OperationHoverRegion{hover($0,card:true)})
    }.accessibilityHint(guide.summary+" "+guide.instruction)
      .accessibilityAction(named:Text("Explain operation")){showing=true}
      .onDisappear{pending?.cancel();showing=false}
  }
}
// A non-intercepting native tracking area also works on static labels and
// disabled controls. It never takes clicks away from the underlying operation.
private struct OperationHoverRegion:NSViewRepresentable {
  var changed:(Bool)->Void
  func makeNSView(context:Context)->TrackingView {let view=TrackingView();view.changed=changed;return view}
  func updateNSView(_ view:TrackingView,context:Context){view.changed=changed}
  final class TrackingView:NSView {
    var changed:((Bool)->Void)?
    private var region:NSTrackingArea?
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func updateTrackingAreas(){
      super.updateTrackingAreas()
      if let region {removeTrackingArea(region)}
      let next=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil)
      addTrackingArea(next);region=next
    }
    override func mouseEntered(with event:NSEvent){changed?(true)}
    override func mouseExited(with event:NSEvent){changed?(false)}
  }
}
extension View {
  func animatedHelp(_ guide:OperationGuide)->some View {modifier(AnimatedHelpModifier(guide:guide))}
}
