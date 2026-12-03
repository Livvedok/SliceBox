// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension NativeSolid {
  static func union(_ solids: [NativeSolid]) throws -> NativeSolid {
    let handles=solids.map { Optional($0.handle) }
    return try withExtendedLifetime(solids) {
      try handles.withUnsafeBufferPointer { try NativeSolid(pb_union($0.baseAddress,Int32($0.count))) }
    }
  }
}
struct LocalPlanePartition {
  let positive: NativeSolid,negative: NativeSolid
  let region: PlaneCutRegion
  let section: PlaneSection
  func pinIsInRegion(_ p: V3) -> Bool { region.contains(section.projected(p)) }
  func allowsPin(_ p: V3,normal: V3,samples: [V3]) -> Bool {
    abs(simd_dot(normal,section.normal))>0.999 && abs(simd_dot(p-section.point,section.normal))<0.005
      && samples.allSatisfy { region.contains(section.projected(p+$0)) }
  }
  func generatedPins(options: EditOptions) throws -> [V3] {
    let direction=options.connectorFlip ? -section.normal : section.normal
    let samples=try ModelEditing.keySamples(normal:direction,options:options)
    return ModelEditing.boundaryKeys(try positive.mesh(),try negative.mesh(),options:options,excluding:[],allowed: { p,n in
      allowsPin(p,normal:n,samples:samples)
    }).map(\.point)
  }
}
extension ModelEditing {
  static func localPlaneCut(source: NativeSolid,model: EditorModel,point: V3,normal: V3,options: EditOptions,flag: CancellationFlag) throws -> LocalPlanePartition {
    let mesh=try source.mesh()
    let section=try PlaneSection.build(mesh:mesh,point:point,normal:normal,flag:flag)
    guard !section.ambiguous else { throw SliceBoxError.message("This contour crosses a vertex junction. Move the plane slightly and pick the area again.") }
    guard let region=section.selected(options:options,model:model) else {
      throw SliceBoxError.message("The selected area no longer intersects this plane, or has merged with another area. Pick the target area again.")
    }
    let offset=simd_dot(point,normal)
    let positive=try source.plane(normal,offset,positive:true),negative=try source.plane(normal,offset,positive:false)
    guard positive.triangleCount>0,negative.triangleCount>0 else { throw SliceBoxError.message("Move the plane inside the model before cutting this area.") }
    let positives=try positive.parts(),negatives=try negative.parts()
    let solids=positives+negatives
    let trees=try solids.map { BVH(try $0.mesh().triangles) }
    var parent=Array(solids.indices)
    func root(_ node: Int) -> Int { var r=node;while parent[r] != r { r=parent[r] };return r }
    func owners(_ area: PlaneCutRegion) throws -> (Int,Int) {
      for epsilon in [0.001,0.01,0.1] {
        let a=positives.indices.filter { trees[$0].contains(area.interior+normal*epsilon) }
        let b=negatives.indices.filter { trees[positives.count+$0].contains(area.interior-normal*epsilon) }
        if a.count==1,b.count==1 { return (a[0],positives.count+b[0]) }
      }
      throw SliceBoxError.message("Could not resolve both sides of a cut contour. Move the plane slightly; your original was kept.")
    }
    var selectedOwners: (Int,Int)?
    for area in section.regions {
      if flag.cancelled { throw CancellationError() }
      let (a,b)=try owners(area)
      if area.index==region.index { selectedOwners=(a,b) }
      else { let ra=root(a),rb=root(b);parent[ra]=rb }
    }
    guard let (positiveOwner,negativeOwner)=selectedOwners else { throw SliceBoxError.message("Pick the cut area again.") }
    let pr=root(positiveOwner),nr=root(negativeOwner)
    guard pr != nr else {
      throw SliceBoxError.message("That contour alone cannot detach a part because the model reconnects elsewhere. Adjust the plane or select a different area.")
    }
    // Reconnect every untouched contour before choosing the detached part.
    // Reuse the clipped components directly. Re-intersecting coincident source
    // surfaces creates slivers on dense meshes and repeats expensive Booleans.
    let positiveMask=try NativeSolid.union(solids.indices.filter { root($0)==pr }.map { solids[$0] })
    let negativeMask=try NativeSolid.union(solids.indices.filter { root($0)==nr }.map { solids[$0] })
    let positiveVolume=positiveMask.volume
    let negativeVolume=negativeMask.volume
    let detachPositive=positiveVolume<=negativeVolume
    let detached: NativeSolid,remainder: NativeSolid
    if solids.allSatisfy({ $0.volume>=0 }) {
      let detachedRoot=detachPositive ? pr:nr
      detached=detachPositive ? positiveMask:negativeMask
      remainder=try NativeSolid.union(solids.indices.filter { root($0) != detachedRoot }.map { solids[$0] })
    } else {
      // Fully enclosed negative cavity shells need the original signed solid
      // to associate them with their enclosing component.
      (detached,remainder)=try source.split(detachPositive ? positiveMask:negativeMask)
    }
    guard detached.triangleCount>0,remainder.triangleCount>0 else { throw SliceBoxError.message("The selected contour does not detach a nonempty part.") }
    let a=detachPositive ? detached : remainder,b=detachPositive ? remainder : detached
    let sourceVolume=mesh.volume,outputVolume=a.volume+b.volume
    guard abs(sourceVolume-outputVolume)<max(0.1,sourceVolume*0.00001) else { throw SliceBoxError.message("The local cut did not preserve the source volume. Your original was kept.") }
    return LocalPlanePartition(positive:a,negative:b,region:region,section:section)
  }
}
