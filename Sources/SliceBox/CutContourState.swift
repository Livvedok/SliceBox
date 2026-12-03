// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

struct CutSourceSignature: Sendable {
  let id: UUID,transform: Transform,mesh: Mesh
  init(_ model: EditorModel) { id=model.id;transform=model.transform;mesh=model.mesh }
  func matches(_ model: EditorModel) -> Bool {
    guard id==model.id,transform==model.transform else { return false }
    return mesh.triangles.withUnsafeBufferPointer { a in model.mesh.triangles.withUnsafeBufferPointer { b in a.baseAddress==b.baseAddress && a.count==b.count } }
  }
}
final class CutContourSource: @unchecked Sendable {
  let signature: CutSourceSignature,mesh: Mesh,tree: BVH
  init(model: EditorModel,mesh: Mesh) { signature=CutSourceSignature(model);self.mesh=mesh;tree=BVH(mesh.triangles) }
}
actor CutContourWorker {
  private var cached: CutContourSource?
  func prepare(_ model: EditorModel,flag: CancellationFlag) throws -> CutContourSource {
    if flag.cancelled { throw CancellationError() }
    if let cached,cached.signature.matches(model) { return cached }
    let mesh=try NativeSolid(model.world).mesh()
    if flag.cancelled { throw CancellationError() }
    let source=CutContourSource(model:model,mesh:mesh)
    if flag.cancelled { throw CancellationError() }
    cached=source;return source
  }
}
extension AppState {
  func editingRequestIsCurrent(scene: Int,options: Int,context: UUID,selection: Set<UUID>) -> Bool {
    sceneRevision==scene && editOptionsRevision==options && editingContextID==context && selectedIDs==selection
  }
  func updateCutContour() {
    updateRepairAnalysis();updateCutSurface()
    guard workflow == .edit,editingTool == .cut,let model,editOptions.finite else {
      cutContourTask?.cancel();cutContourFlag.cancel();cutContourPending=nil
      cutContourPreparing=false;cutSection=nil;return
    }
    if let source=cutContourSource,source.signature.matches(model) {
      if cutContourPending != nil {
        cutContourFlag.cancel();cutContourTask?.cancel();cutContourPending=nil;cutContourRequest=UUID()
      }
      if cutContourPreparing {cutContourPreparing=false}
      if cutContourError != nil {cutContourError=nil}
      let (p,n)=ModelEditing.plane(for:model,options:editOptions)
      if let section=cutSection,length(section.point-p)<1e-9,length(section.normal-n)<1e-9 { return }
      do {
        cutSection=try PlaneSection.build(mesh:source.mesh,tree:source.tree,point:p,normal:n)
        cutContourError=nil
      } catch { cutSection=nil;cutContourError=error.localizedDescription }
      return
    }
    if let pending=cutContourPending,pending.matches(model) { return }
    cutContourTask?.cancel();cutContourFlag.cancel()
    let flag=CancellationFlag(),token=UUID()
    cutContourFlag=flag;cutContourRequest=token;cutContourPending=CutSourceSignature(model)
    cutContourPreparing=true;cutContourError=nil;cutSection=nil
    cutContourTask=Task {
      do {
        let source=try await cutContourWorker.prepare(model,flag:flag)
        guard !flag.cancelled,cutContourRequest==token,let current=self.model,source.signature.matches(current) else { return }
        cutContourSource=source;cutContourPending=nil;cutContourPreparing=false
        updateCutContour()
      } catch {
        guard cutContourRequest==token,!flag.cancelled else { return }
        cutContourPending=nil;cutContourPreparing=false
        if !(error is CancellationError) { cutContourError=error.localizedDescription }
      }
    }
  }
  var selectedCutRegion: PlaneCutRegion? {
    guard let model,let section=cutSection else { return nil }
    return section.selected(options:editOptions,model:model)
  }
  func selectCutRegion(_ region: PlaneCutRegion,sectionID: UUID? = nil) {
    if let sectionID,cutSection?.id != sectionID { return }
    guard !busy,editingTool == .cut,let model,let section=cutSection else { return }
    var options=editOptions
    options.cutScope="One area";options.cutRegionModel=model.id
    options.cutRegionSeedLocal=simd_inverse(model.transform.matrix)*(region.interior-model.transform.position)
    options.cutRegionAreaLocal=region.area/pow(abs(model.transform.scale),2)
    options.cutRegionRadiusLocal=region.radius/abs(model.transform.scale)
    options.cutRegionContourCount=section.regions.count;options.cutRegionHoleCount=region.holes.count
    options.keys=[];options.keyOverrides=[:]
    editOptions=options;tool = .select;showTransformGizmo=false
    status="Area \(region.index+1) selected. Other cut contours remain joined."
  }
}
