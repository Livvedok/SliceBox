// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension ModelEditing {
  // Partition once by all planes, then reconnect only protected interfaces.
  // This avoids repeatedly intersecting each fragment with overlapping copies
  // of the original surface, and allows each plane its own local contour.
  static func partitionPlanes(model: EditorModel,steps: [CutPlaneStep],flag: CancellationFlag,volumes:[Int:Mesh]=[:]) throws -> [Mesh] {
    let source=try NativeSolid(model.world),mesh=try source.mesh(),tree=BVH(mesh.triangles)
    struct Section { let plane: PlaneSection?;let selected: Int?;let volume:NativeSolid?;var surface:CutSurfaceAreas?=nil;var areas:Set<Int>?=nil }
    var sections=[Section]()
    for (i,step) in steps.enumerated() {
      if flag.cancelled {throw CancellationError()}
      if let cutter=volumes[i] {
        let volume=try NativeSolid(cutter)
        if let refs=step.options.surfaceAreas {
          let surface=try CutSurfaceAreas.build(source:source,cutter:volume,flag:flag)
          sections.append(Section(plane:nil,selected:nil,volume:volume,surface:surface,areas:try surface.selected(refs)))
        }else{sections.append(Section(plane:nil,selected:nil,volume:volume))}
        continue
      }
      let o=step.options
      guard o.finite,length(o.normal)>1e-8,o.planeSize>0 else {throw SliceBoxError.message("Plane \(i+1) has invalid settings.")}
      let (p,n)=plane(for:model,options:o)
      if o.cutScope == "Whole model" {
        let (u,v,_)=basis(n),d=o.planeSize/2
        guard mesh.triangles.allSatisfy({t in t.vertices.allSatisfy{abs(simd_dot($0-p,u))<=d && abs(simd_dot($0-p,v))<=d}}) else{throw SliceBoxError.message("Plane \(i+1) is too small to cover the model. Increase its size.")}
      }
      let section=try PlaneSection.build(mesh:mesh,tree:tree,point:p,normal:n,flag:flag)
      guard !section.segments.isEmpty else {throw SliceBoxError.message("Plane \(i+1) does not intersect the model.")}
      let selected=o.cutScope == "One area" ? section.selected(options:o,model:model)?.index:nil
      if o.cutScope == "One area",section.ambiguous || selected==nil {throw SliceBoxError.message("Plane \(i+1): pick a valid closed cut area again.")}
      sections.append(Section(plane:section,selected:selected,volume:nil))
    }
    struct Cell { let bits:Int,solid:NativeSolid,mesh:Mesh,tree:BVH }
    var cells=[Cell(bits:0,solid:source,mesh:mesh,tree:tree)]
    for (i,section) in sections.enumerated() {
      var next=[Cell](),negativeMaterial=false,positiveMaterial=false
      let n=section.plane?.normal ?? V3(0,0,1),offset=section.plane.map{simd_dot($0.point,n)} ?? 0
      for cell in cells {
        for positive in [false,true] {
          if flag.cancelled {throw CancellationError()}
          let half:NativeSolid
          if let volume=section.volume {half=try cell.solid.boolean(volume,positive ? 2:1)}
          else {half=try cell.solid.plane(n,offset,positive:positive)}
          guard half.triangleCount>0,half.volume>1e-9 else {continue}
          if positive {positiveMaterial=true}else{negativeMaterial=true}
          for component in try half.mesh().connectedSolids {
            let solid=try NativeSolid(component)
            next.append(Cell(bits:cell.bits | (positive ? 1<<i:0),solid:solid,mesh:component,tree:BVH(component.triangles)))
            guard next.count<=256 else {throw SliceBoxError.message("Cut sequence exceeds 256 parts. Use fewer planes.")}
          }
        }
      }
      if section.volume != nil, !negativeMaterial || !positiveMaterial {throw SliceBoxError.message("Cutter \(i+1) must intersect the model and leave material inside and outside it.")}
      cells=next
    }
    var parent=Array(cells.indices)
    func root(_ node:Int)->Int {var n=node;while parent[n] != n {parent[n]=parent[parent[n]];n=parent[n]};return n}
    for (i,section) in sections.enumerated() {
      guard section.selected != nil || section.areas != nil else {continue}
      let bit=1<<i
      let grouped=Dictionary(grouping:cells.indices,by:{cells[$0].bits})
      for a in cells.indices where cells[a].bits & bit != 0 {
        guard let opposite=grouped[cells[a].bits & ~bit] else {continue}
        var joined=Set<Int>()
        for triangle in cells[a].mesh.triangles {
          if flag.cancelled {throw CancellationError()}
          if let plane=section.plane,let selected=section.selected {
            guard simd_dot(triangle.normal,plane.normal)<(-0.999999),abs(simd_dot(triangle.center-plane.point,plane.normal))<0.001,
              let region=plane.region(at:triangle.center),region.index != selected else{continue}
          }else if let surface=section.surface,let selected=section.areas {
            guard let area=surface.area(at:triangle.center),!selected.contains(area) else{continue}
          }else{continue}
          for b in opposite where !joined.contains(b) {
            if [0.001,0.0001].contains(where:{cells[b].tree.contains(triangle.center+triangle.normal*$0)}) {
              let ra=root(a),rb=root(b);parent[ra]=rb;joined.insert(b)
            }
          }
        }
      }
    }
    let groups=Dictionary(grouping:cells.indices,by:{root($0)})
    var result=[Mesh]()
    for key in groups.keys.sorted() {
      if flag.cancelled {throw CancellationError()}
      let indices=groups[key]!
      let solid=try NativeSolid.union(indices.map{cells[$0].solid}),output=try solid.mesh()
      let retained=steps.enumerated().allSatisfy{i,step in
        if step.options.keepSide == "Both"{return true}
        if let surface=sections[i].surface,let selected=sections[i].areas {
          let faces=output.triangles.filter{t in surface.area(at:t.center).map{selected.contains($0)} ?? false}
          if faces.isEmpty{return true}
          let positive=indices.contains{cells[$0].bits & (1<<i) != 0},negative=indices.contains{cells[$0].bits & (1<<i) == 0}
          return step.options.keepSide == "Positive" ? positive:negative
        }
        if let selected=sections[i].selected,let section=sections[i].plane {
          let faces=output.triangles.filter{abs(simd_dot($0.center-section.point,section.normal))<0.001 && section.region(at:$0.center)?.index==selected}
          let positive=faces.contains{simd_dot($0.normal,section.normal)<(-0.999999)},negative=faces.contains{simd_dot($0.normal,section.normal)>0.999999}
          if !positive && !negative{return true}
          return step.options.keepSide == "Positive" ? positive:negative
        }
        let hasPositive=indices.contains{cells[$0].bits & (1<<i) != 0},hasNegative=indices.contains{cells[$0].bits & (1<<i) == 0}
        return step.options.keepSide == "Positive" ? hasPositive:hasNegative
      }
      if !retained{continue}
      result += output.connectedSolids
    }
    let both=steps.allSatisfy{$0.options.keepSide == "Both"},volume=result.reduce(0){$0+$1.volume},tolerance=max(0.1,mesh.volume*0.00001)
    guard !result.isEmpty, !both || result.count>1 else {throw SliceBoxError.message("These selected contours do not detach a part. Adjust the planes or cut areas.")}
    guard both ? abs(volume-mesh.volume)<tolerance:volume<=mesh.volume+tolerance else {throw SliceBoxError.message("The plane sequence did not preserve model volume. Original kept.")}
    for output in result {try MeshAudit.checked(output)}
    return result
  }
}
