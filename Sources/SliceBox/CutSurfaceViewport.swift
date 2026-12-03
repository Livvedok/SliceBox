// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

extension ModelSceneView {
  func rebuildCutSurfaceAreas(_ root:SCNNode) {
    guard let s=state,s.editingPreview==nil,let model=s.model,let preview=s.cutSurfacePreview,
      preview.model==model.id,preview.context==s.editingContextID else{return}
    let scoped=s.surfaceAreaReferences != nil,selected=s.surfaceAreaReferences.flatMap{preview.surface.resolved($0)} ?? []
    for area in preview.surface.areas {
      let color:NSColor = !scoped ? .systemTeal:selected.contains(area.index) ? .systemYellow:.systemGray
      let name="surface-area:\(area.index):\(preview.id)"
      let node=SCNNode(geometry:geometry(area.mesh.transformed(by:model.transform),color:color));node.name=name;node.opacity=scoped && !selected.contains(area.index) ? 0.12:0.5;node.renderingOrder=91
      node.geometry?.materials.forEach{$0.lightingModel = .constant;$0.isDoubleSided=true;$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(node)
      let outline=lineNode(area.boundary.map(model.transform.apply),color:color);outline.name=name;outline.renderingOrder=94
      outline.geometry?.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(outline)
      let text=SCNText(string:"\(area.index+1)",extrusionDepth:0);text.font = .systemFont(ofSize:max(0.8,area.radius*0.16*abs(model.transform.scale)),weight:.semibold);text.materials=[material(color,emission:true)]
      let label=SCNNode(geometry:text),p=model.transform.apply(area.seed);label.position=SCNVector3(p.x,p.y,p.z);label.constraints=[SCNBillboardConstraint()];label.renderingOrder=95;label.name=name
      text.materials.forEach{$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false};root.addChildNode(label)
    }
  }
  func selectCutSurfaceArea(_ event:NSEvent)->Bool {
    guard let s=state,s.surfaceAreaReferences != nil,[.shapeCut,.freeCut].contains(s.editingTool),s.tool == .select,let preview=s.cutSurfacePreview,preview.context==s.editingContextID else{return false}
    for hit in hitTest(convert(event.locationInWindow,from:nil),options:[.searchMode:SCNHitTestSearchMode.all.rawValue,.backFaceCulling:false]) {
      let fields=(hit.node.name ?? "").split(separator:":")
      guard fields.count==3,fields[0]=="surface-area",fields[2]==Substring(preview.id.uuidString),let index=Int(fields[1]) else{continue}
      s.toggleSurfaceArea(index,previewID:preview.id);return true
    };return false
  }
}
