// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

extension ModelEditing {
  static func scopedFreeCut(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->EditingResult {
    let (local,volume,pinOptions)=try freeCutPlan(model:model,options:o,flag:flag)
    return try ShapeCutEngine.run(model:local,options:o,flag:flag,volumeOverrides:[local.assemblyPlan!.parts[0].id:volume],pinOptions:pinOptions)
  }
  static func scopedFreeCutKeys(model:EditorModel,options:EditOptions,flag:CancellationFlag)throws ->[V3] {
    var options=options;options.keys=[];options.keyOverrides=[:]
    let (local,volume,pinOptions)=try freeCutPlan(model:model,options:options,flag:flag),id=local.assemblyPlan!.parts[0].id
    let layout=try ShapeCutLayout(model:local,flag:flag,volumeOverrides:[id:volume],pinOptions:pinOptions)
    return try layout.pins(flag:flag).0.map{$0.key.point}
  }
  private static func freeCutPlan(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->(EditorModel,Mesh,[UUID:EditOptions]) {
    let volume=try freeCutMask(model:model,options:o,flag:flag).mesh(),tree=BVH(volume.triangles),scale=abs(model.transform.scale)
    var part=AssemblyPart(name:"Free cut",label:1);part.kind = .box;part.pins=o.connectors
    part.surfaceAreas=o.surfaceAreas?.map{CutSurfaceReference(seed:model.transform.apply($0.seed),area:$0.area*scale*scale,radius:$0.radius*scale,count:$0.count)}
    part.pinWidth=o.connectorWidth;part.pinLength=o.connectorHeight;part.pinClearance=o.tolerance
    part.pinSpacing=o.connectorSpacing;part.pinCount=o.connectorCount;part.pinShape=o.connectorType;part.autoSize=false
    part.automaticPins=o.keys.isEmpty
    for point in o.keys {
      guard let (face,d)=tree.nearestTriangle(point,limit:0.01),d<0.01 else{throw SliceBoxError.message("A free-cut pin is outside the cutting surface. Refit the pins.")}
      part.keys.append(AssemblyKey(point:point,normal:face.normal))
    }
    var local=model;local.mesh=model.world;local.transform=Transform()
    local.assemblyPlan=AssemblyPlan(sourceFaces:local.mesh.triangles.count,sourceHash:AssemblyPlan.fingerprint(local.mesh),parts:[part])
    return (local,volume,[part.id:o])
  }

  static func freeCutMask(model:EditorModel,options o:EditOptions,flag:CancellationFlag)throws ->NativeSolid {
          guard o.path.count >= 2 else {
            throw SliceBoxError.message("Draw at least two free-cut anchors across the model.")
          }
          let (point,normal)=plane(for:model,options:o)
          let (u, v, _) = basis(normal)
          let path = o.path.map { SIMD2(simd_dot($0 - point, u), simd_dot($0 - point, v)) }
          guard zip(path, path.dropFirst()).allSatisfy({ simd_length($1 - $0) > 0.01 }) else {
            throw SliceBoxError.message("Free-cut anchors must be distinct.")
          }
          let closed = simd_length(path.last! - path[0]) < 0.001 && path.count >= 4
          var extended = path
          if !closed {
            extended[0] -= simd_normalize(path[1] - path[0]) * 10000
            extended[extended.count - 1] +=
              simd_normalize(path.last! - path[path.count - 2]) * 10000
          }
          return try field(
            bounds: padded(model.world.bounds, o.precision * 2), step: o.precision, flag: flag
          ) { p in
            let q = SIMD2(simd_dot(p - point, u), simd_dot(p - point, v))
            var nearest = Double.infinity
            var sign = 1.0
            for i in 0..<extended.count - 1 {
              let d = extended[i + 1] - extended[i]
              let r = q - extended[i]
              let t = max(0, min(1, simd_dot(r, d) / simd_dot(d, d)))
              let dist = simd_length(r - d * t)
              if dist < nearest {
                nearest = dist
                sign = d.x * r.y - d.y * r.x >= 0 ? 1 : -1
              }
            }
            if closed {
              var inside = false
              for i in 0..<path.count - 1 {
                let a = path[i]
                let b = path[i + 1]
                if (a.y > q.y) != (b.y > q.y), q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x {
                  inside.toggle()
                }
              }
              sign = inside ? 1 : -1
            }
            return nearest * sign
          }

  }
}
