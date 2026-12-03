// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SceneKit
import simd

@MainActor struct ModelDisplayCache {
  let mesh: Mesh
  let geometry: SCNGeometry
  let bounds: Bounds
  let selected: Bool
  let painted: Bool
  let colors: [Int:Int]?
  var assemblyRevision:Int? = nil
  var assemblySelection:UUID? = nil
  var sourceFaces:[Int]? = nil
  func matches(_ model: EditorModel,state: AppState) -> Bool {
    // Retaining the mesh retains this Array storage, so its address cannot be
    // recycled while the cache exists. Transforms leave the storage unchanged.
    let sameStorage = mesh.triangles.withUnsafeBufferPointer { old in
      model.mesh.triangles.withUnsafeBufferPointer { incoming in old.baseAddress == incoming.baseAddress && old.count == incoming.count }
    }
    return sameStorage && selected == state.selectedIDs.contains(model.id)
      && assemblyRevision == (state.editingTool == .assembly ? model.assemblyPlan?.paintRevision:nil)
      && assemblySelection == (state.editingTool == .assembly ? state.assemblySelectedPart:nil)
      && painted == (state.workflow == .edit && state.editingTool == .part)
      && colors == model.editColors
  }
}
extension ModelSceneView {
  func cachedModelGeometry(_ model: EditorModel,state: AppState) -> SCNGeometry {
    if let cached = modelGeometryCache[model.id], cached.matches(model,state:state) { return cached.geometry }
    let selected = state.selectedIDs.contains(model.id)
    if state.editingTool == .assembly,let plan=model.assemblyPlan {
      let (display,faces,colors)=AssemblyPaint.display(mesh:model.mesh,plan:plan,selected:state.assemblySelectedPart,radius:state.editOptions.brushRadius/abs(model.transform.scale))
      let result=geometry(display,color:.white,vertexColors:colors)
      modelGeometryCache[model.id]=ModelDisplayCache(mesh:model.mesh,geometry:result,bounds:model.mesh.bounds,selected:selected,painted:false,colors:model.editColors,assemblyRevision:plan.paintRevision,assemblySelection:state.assemblySelectedPart,sourceFaces:faces)
      return result
    }
    let painted = state.workflow == .edit && state.editingTool == .part
    let tint = selected ? NSColor(calibratedRed:0.58,green:0.72,blue:0.68,alpha:1) : NSColor(calibratedRed:0.45,green:0.51,blue:0.57,alpha:1)
    let colors: [NSColor]? = painted ? model.mesh.triangles.indices.map { EditingVisuals.part(model.editColors?[$0] ?? 0) }:nil
    let result = geometry(model.mesh,color:tint,faceColors:colors)
    modelGeometryCache[model.id] = ModelDisplayCache(mesh:model.mesh,geometry:result,bounds:model.mesh.bounds,
      selected:selected,painted:painted,colors:model.editColors)
    return result
  }
  func applyDisplayTransform(_ model: EditorModel,to node: SCNNode) {
    let m = model.transform.matrix, p = model.transform.position
    node.simdTransform = simd_float4x4(columns:(
      SIMD4(Float(m.columns.0.x),Float(m.columns.0.y),Float(m.columns.0.z),0),
      SIMD4(Float(m.columns.1.x),Float(m.columns.1.y),Float(m.columns.1.z),0),
      SIMD4(Float(m.columns.2.x),Float(m.columns.2.y),Float(m.columns.2.z),0),
      SIMD4(Float(p.x),Float(p.y),Float(p.z),1)))
    let bounds = modelGeometryCache[model.id]!.bounds
    displayedBounds[model.id] = Bounds(boxCorners(bounds).map(model.transform.apply))
    displayedModels[model.id] = model
  }
  func boxCorners(_ bounds: Bounds) -> [V3] {
    let a = bounds.min, b = bounds.max
    return [V3(a.x,a.y,a.z),V3(b.x,a.y,a.z),V3(b.x,b.y,a.z),V3(a.x,b.y,a.z),V3(a.x,a.y,b.z),V3(b.x,a.y,b.z),V3(b.x,b.y,b.z),V3(a.x,b.y,b.z)]
  }
}
