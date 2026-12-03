// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import SwiftUI

@MainActor enum AssemblyDetectionReview {
  static func capture(model:EditorModel,result:EditingResult,output:URL)throws {
    let state=AppState();state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.assembly)
    state.assemblySelectedPart=nil
    let host=NSHostingView(rootView:ContentView().environmentObject(state).preferredColorScheme(.dark))
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1440,height:1000),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false;window.contentView=host;window.orderFront(nil)
    defer{window.orderOut(nil)}
    func viewport(_ node:NSView)->ModelSceneView? {
      if let v=node as? ModelSceneView{return v}
      for child in node.subviews{if let v=viewport(child){return v}};return nil
    }
    func settle(){host.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date().addingTimeInterval(0.3));host.layoutSubtreeIfNeeded()}
    func save(_ name:String)throws {
      settle();guard let view=viewport(host),let parent=view.superview else{throw SliceBoxError.message("Missing assembly review viewport")}
      let image=NSImageView(frame:view.frame);image.image=view.snapshot();image.imageScaling = .scaleAxesIndependently
      parent.addSubview(image,positioned:.above,relativeTo:view);view.isHidden=true
      defer{view.isHidden=false;image.removeFromSuperview()}
      guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else{throw SliceBoxError.message("Cannot capture assembly review")}
      host.cacheDisplay(in:host.bounds,to:bitmap)
      guard let png=bitmap.representation(using:.png,properties:[:]) else{throw SliceBoxError.message("Cannot encode assembly review")}
      try png.write(to:output.appendingPathComponent(name+".png"))
    }
    settle();state.assemblySelectedPart=nil;settle();viewport(host)?.focusSelection();try save("detected-parts")
    state.camera = .right;state.cameraRevision+=1;try save("detected-parts-side")
    state.camera = .perspective;state.cameraRevision+=1;state.editingPreview=result
    state.editingPreviewMode = .separated;state.previewSeparation=5
    settle();viewport(host)?.focusSelection(allPreview:true);try save("assembly-pieces")
  }
}
