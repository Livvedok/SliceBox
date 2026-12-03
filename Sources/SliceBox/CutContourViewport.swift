// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

extension ModelSceneView {
  func drawContour(_ region: PlaneCutRegion,root: SCNNode,color: NSColor,name: String,labels: Bool) {
    guard let section=state?.cutSection else { return }
    let projected=projectPoint(worldPoint(region.interior))
    let a=unprojectPoint(projected),b=unprojectPoint(SCNVector3(projected.x+1.5,projected.y,projected.z))
    let radius=max(0.025,min(0.3,length(V3(Double(b.x-a.x),Double(b.y-a.y),Double(b.z-a.z)))/2))
    var triangles=[Triangle]()
    for loop in [region.outer]+region.holes {
      let points=simplifyContour(loop,tolerance:radius*0.2)
      for i in points.indices {
        triangles += Mesh.rod(from:points[i],to:points[(i+1)%points.count],r0:radius,r1:radius,sides:6).triangles
      }
    }
    let node=SCNNode(geometry:geometry(Mesh(triangles:triangles),color:color));node.name=name;node.renderingOrder=96
    node.geometry?.materials.forEach { $0.lightingModel = .constant;$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false }
    root.addChildNode(node)
    if labels {
      let text=SCNText(string:"Area \(region.index+1)",extrusionDepth:0)
      text.font = .systemFont(ofSize:max(1,radius*16),weight:.semibold);text.materials=[material(color,emission:true)]
      text.materials.forEach { $0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false }
      let label=SCNNode(geometry:text);let p=region.interior+section.normal*0.05
      label.position=SCNVector3(p.x,p.y,p.z);label.constraints=[SCNBillboardConstraint()];label.renderingOrder=97;label.name=name
      root.addChildNode(label)
    }
  }
  func simplifyContour(_ points: [V3],tolerance: Double) -> [V3] {
    guard points.count>4 else { return points }
    func simplify(_ path: [V3]) -> [V3] {
      guard path.count>2 else { return path }
      let a=path[0],d=path.last!-a
      var best=0.0,index=0
      for i in 1..<(path.count-1) {
        let t=max(0,min(1,simd_dot(path[i]-a,d)/max(1e-20,simd_dot(d,d))))
        let distance=simd_length_squared(path[i]-a-d*t)
        if distance>best { best=distance;index=i }
      }
      if best<=tolerance*tolerance { return [path[0],path.last!] }
      return Array(simplify(Array(path[...index])).dropLast())+simplify(Array(path[index...]))
    }
    let farthest=points.indices.max { simd_length_squared(points[$0]-points[0])<simd_length_squared(points[$1]-points[0]) }!
    guard farthest>0 else { return points }
    let result=Array(simplify(Array(points[...farthest])).dropLast())+Array(simplify(Array(points[farthest...])+[points[0]]).dropLast())
    return result.count>=3 ? result : points
  }
  func rebuildCutContours(_ root: SCNNode) {
    guard let s=state,s.workflow == .edit,s.editingTool == .cut,!s.cutPlanCleared,s.editingPreview == nil,let model=s.model,let section=s.cutSection else { return }
    if section.ambiguous {
      let line=lineNode(section.segments.flatMap { [$0.0,$0.1] },color:.systemOrange)
      line.name="cut-contour-ambiguous";line.renderingOrder=96;line.geometry?.materials.forEach { $0.readsFromDepthBuffer=false }
      root.addChildNode(line);return
    }
    let selected=s.selectedCutRegion?.index
    if let source=s.cutContourSource,source.signature.matches(model) {
      for (index,step) in s.cutPlanSnapshots.enumerated() where index != s.activeCutPlane {
        let (p,n)=ModelEditing.plane(for:model,options:step.options)
        if let other=try? PlaneSection.build(mesh:source.mesh,tree:source.tree,point:p,normal:n) {
          let target=other.selected(options:step.options,model:model)?.index
          for region in other.regions where step.options.cutScope == "Whole model" || region.index==target {
            drawContour(region,root:root,color:NSColor.systemPurple.withAlphaComponent(0.65),name:"queued-plane-\(index)",labels:false)
          }
        }
      }
    }
    for region in section.regions {
      let local=s.editOptions.cutScope == "One area"
      let color: NSColor = !local ? .systemTeal : selected==region.index ? .systemYellow : .systemGray
      drawContour(region,root:root,color:color,name:"cut-contour:\(region.index):\(model.id):\(s.editingContextID)",labels:local)
    }
  }
  func cutRegionUnderPointer(_ event: NSEvent,surfaceFallback: Bool) -> PlaneCutRegion? {
    guard let s=state,let section=s.cutSection,let model=s.model else { return nil }
    let p=convert(event.locationInWindow,from:nil),pointer=SIMD2(Double(p.x),Double(p.y))
    var closest: PlaneCutRegion?,best=144.0
    for region in section.regions {
      for loop in [region.outer]+region.holes {
        for i in loop.indices {
          let pa=projectPoint(worldPoint(loop[i])),pb=projectPoint(worldPoint(loop[(i+1)%loop.count]))
          guard pa.z>=0,pa.z<=1,pb.z>=0,pb.z<=1 else { continue }
          let a=SIMD2(Double(pa.x),Double(pa.y)),b=SIMD2(Double(pb.x),Double(pb.y)),d=b-a
          let t=max(0,min(1,simd_dot(pointer-a,d)/max(1e-20,simd_dot(d,d))))
          let distance=simd_length_squared(pointer-a-d*t)
          if distance<best { best=distance;closest=region }
        }
      }
    }
    if let closest { return closest }
    if surfaceFallback,let (id,_,p)=pick(event),id==model.id { return section.region(at:p) }
    return nil
  }
}
