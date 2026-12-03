// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

extension ModelEditing {
  static func freeCutCurtain(model:EditorModel,options:EditOptions,path:[V3],worldBounds:Bounds?=nil)->Mesh {
    guard path.count>=2 else{return Mesh(triangles:[])}
    let (origin,n)=plane(for:model,options:options),bounds=worldBounds ?? model.mesh.transformedBounds(model.transform)
    let half=bounds.size/2,distance=simd_dot(bounds.center-origin,n),reach=simd_dot(half,abs(n))+max(1,length(bounds.size)*0.04)
    let low=distance-reach,high=distance+reach
    let points=path.map{$0-n*simd_dot($0-origin,n)}
    var faces=[Triangle]()
    for (a,b) in zip(points,points.dropFirst()) where length(a-b)>0.0001 {
      faces.append(Triangle(a:a+n*low,b:b+n*low,c:b+n*high));faces.append(Triangle(a:a+n*low,b:b+n*high,c:a+n*high))
    }
    return Mesh(triangles:faces)
  }
}
extension ModelSceneView {
  func drawFreeCutCurtain(_ root:SCNNode,model:EditorModel,options:EditOptions,path:[V3],draft:Bool=false) {
    let mesh=ModelEditing.freeCutCurtain(model:model,options:options,path:path,worldBounds:displayedBounds[model.id])
    guard !mesh.triangles.isEmpty else{return}
    let node=SCNNode(geometry:geometry(mesh,color:draft ? .systemYellow:.systemCyan));node.name="free-cut-curtain";node.opacity=draft ? 0.12:0.08;node.renderingOrder=75
    node.geometry?.materials.forEach{$0.isDoubleSided=true;$0.lightingModel = .constant;$0.readsFromDepthBuffer=false;$0.writesToDepthBuffer=false}
    root.addChildNode(node)
    let edges=mesh.triangles.enumerated().flatMap{i,t in i%2==0 ? [t.a,t.b,t.b,t.c]:[t.b,t.c,t.c,t.a]}
    let line=lineNode(edges,color:draft ? .systemYellow:.systemCyan);line.name="free-cut-curtain-outline";line.opacity=0.45;root.addChildNode(line)
  }
}
