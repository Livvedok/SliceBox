// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyDetectionMethod:String,Codable,CaseIterable,Sendable {
  case boxes="Iterative boxes",sections="Section scan (legacy)"
}

struct AssemblyDetectionOptions:Codable,Equatable,Sendable {
  var sensitivity=0.65
  var maximumParts=12
  var method:AssemblyDetectionMethod? = .boxes
  var selectedMethod:AssemblyDetectionMethod {method ?? .boxes}
  var minimumVolumeFraction:Double {pow(10,-2.1-1.8*sensitivity)}
  var slices:Int {24+Int(40*sensitivity)}
  var trials:Int {24+Int(64*sensitivity)}
  var valid:Bool {sensitivity.isFinite && (0...1).contains(sensitivity) && (1...12).contains(maximumParts)}
}
struct AssemblyDetectionCandidate {
  var point:V3,normal:V3,region:PlaneCutRegion,whole:Bool,score:Double,neck:Double,step:Double
  var boxes:[Int]=[]
  var expectedVolume:Double? = nil
  var expectedPoint:V3? = nil
  var expectedSamples:[V3]=[]
}
enum AssemblyDetectionSampling {
  static func candidates(mesh:Mesh,tree:BVH,options:AssemblyDetectionOptions,flag:CancellationFlag)throws ->[AssemblyDetectionCandidate] {
    let b=mesh.bounds,corners=[b.min,V3(b.max.x,b.min.y,b.min.z),V3(b.min.x,b.max.y,b.min.z),V3(b.min.x,b.min.y,b.max.z),b.max,V3(b.min.x,b.max.y,b.max.z),V3(b.max.x,b.min.y,b.max.z),V3(b.max.x,b.max.y,b.min.z)]
    var directions=[V3(0,0,1),V3(1,0,0),V3(0,1,0)]
    if options.sensitivity>=0.2 {directions += [V3(1,0,1),V3(-1,0,1),V3(0,1,1),V3(0,-1,1),V3(1,1,0),V3(1,-1,0)]}
    if options.sensitivity>=0.75 {directions += [V3(1,1,1),V3(1,-1,1),V3(-1,1,1),V3(-1,-1,1)]}
    var result=[AssemblyDetectionCandidate]()
    let sourceVolume=mesh.volume,minimum=sourceVolume*options.minimumVolumeFraction
    for direction in directions {
      let n=unit(direction),positions=corners.map{simd_dot($0,n)},lo=positions.min()!,hi=positions.max()!,step=(hi-lo)/Double(options.slices)
      guard step>1e-6 else{continue}
      var sections=[PlaneSection]()
      for i in 1..<options.slices {
        let offset=lo+(Double(i)+0.173)*step,point=b.center+n*(offset-simd_dot(b.center,n))
        sections.append(try PlaneSection.build(mesh:mesh,tree:tree,point:point,normal:n,flag:flag))
      }
      func neighbor(_ index:Int,_ r:PlaneCutRegion)->PlaneCutRegion? {
        guard sections.indices.contains(index),!sections[index].ambiguous else{return nil}
        let s=sections[index]
        if let owner=s.region(at:r.interior) {return owner}
        return s.regions.filter{length(($0.interior-r.interior)-n*simd_dot($0.interior-r.interior,n))<max($0.radius,r.radius)*0.7}.min{length($0.interior-r.interior)<length($1.interior-r.interior)}
      }
      for (i,s) in sections.enumerated() where !s.ambiguous {
        let total=s.regions.reduce(0){$0+$1.area}
        for r in s.regions where r.area>0.08 && r.holes.isEmpty {
          let left=neighbor(i-2,r),right=neighbor(i+2,r)
          let a=(left?.area ?? r.area)/r.area,c=(right?.area ?? r.area)/r.area
          // A neck widens on both sides. A branch attachment joins a larger
          // section on one side while maintaining its own section on the other.
          let valley=min(0.8,max(0,log(max(1,min(a,c)))))
          let attachment=max(a,c)>1.8 && min(a,c)>0.55 ? min(0.8,log(max(a,c))*0.7):0
          let natural=max(valley,attachment)
          let ratio=r.area/max(1e-8,total)
          let end=i<3 || i>=sections.count-3
          guard s.regions.count>1 ? ratio<0.7 : natural>0.09 || end else{continue}
          var span=step
          for direction in [-1,1] {
            for distance in 1...10 {
              guard let next=neighbor(i+direction*distance,r),next.area>r.area*0.25,next.area<r.area*3 else{break}
              span+=step
            }
          }
          let estimate=r.area*span
          guard estimate>minimum*0.25 else{continue}
          let reach=min(tree.hit(r.interior+n*0.001,n,limit:hi-lo) ?? 0,tree.hit(r.interior-n*0.001,-n,limit:hi-lo) ?? 0)
          // Surface creases can have tiny outlines with high apparent contrast.
          // Require material depth, rather than spending cuts on thin flakes.
          let minimumDepth=0.65-options.sensitivity*0.2
          let baseSeam=n.z>0.85 && s.point.z<b.min.z+b.size.z*0.2 && s.regions.count==1 && natural>0.2
          guard reach>sqrt(r.area)*minimumDepth || baseSeam else{continue}
          let target=sourceVolume*0.05*pow(0.05,options.sensitivity)
          let sizeMatch=exp(-abs(log(max(1e-8,estimate)/target))*0.65)
          let score=natural*2+sizeMatch*3+(s.regions.count>1 ? 0.15:0)
          result.append(AssemblyDetectionCandidate(point:s.point,normal:n,region:r,whole:s.regions.count==1,score:score,neck:natural,step:step))
        }
      }
    }
    return result.sorted { a,b in
      if abs(a.score-b.score)>1e-9 {return a.score>b.score}
      if a.region.area != b.region.area {return a.region.area<b.region.area}
      return a.point.z<b.point.z
    }
  }
  static func refine(_ candidate:AssemblyDetectionCandidate,mesh:Mesh,tree:BVH,flag:CancellationFlag)throws ->AssemblyDetectionCandidate {
    var best=candidate
    let (u,v,n)=ModelEditing.basis(candidate.normal)
    // Refine the seam position around the sampled neck, then orient it more
    // closely perpendicular to the branch instead of forcing world axes.
    if candidate.neck>0.08 {
      for shift in [-0.55,-0.275,0.275,0.55] {
        let p=candidate.point+n*candidate.step*shift
        let s=try PlaneSection.build(mesh:mesh,tree:tree,point:p,normal:n,flag:flag)
        if !s.ambiguous,let r=s.region(at:candidate.region.interior),r.holes.isEmpty,r.area>candidate.region.area*0.55,r.area<best.region.area {
          best.point=p;best.region=r;best.whole=s.regions.count==1
        }
      }
    }
    for axis in [u,v] {for angle in [-0.22,0.22] {
      let normal=simd_act(simd_quatd(angle:angle,axis:axis),n),p=best.region.interior
      let s=try PlaneSection.build(mesh:mesh,tree:tree,point:p,normal:normal,flag:flag)
      if !s.ambiguous,let r=s.region(at:p),r.holes.isEmpty,r.area>candidate.region.area*0.55,r.area<best.region.area*0.99 {
        best.point=p;best.normal=normal;best.region=r;best.whole=s.regions.count==1
      }
    }}
    return best
  }
}
