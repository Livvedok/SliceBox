// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum AssemblyCutKind:String,Codable,CaseIterable,Sendable {
  case plane="Local plane",paint="Paint boundary",box="Box volume",ellipsoid="Ellipsoid volume",cylinder="Cylinder volume",shell="Existing shell"
}
struct AssemblyStroke:Codable,Equatable,Sendable {
  var point:V3,normal:V3,radius:Double,label:Int
}
struct AssemblyKey:Codable,Equatable,Sendable {
  var point:V3,normal:V3
}
struct AssemblyPart:Codable,Identifiable,Equatable,Sendable {
  var id=UUID()
  var name:String
  var label:Int
  var enabled=true,kind=AssemblyCutKind.plane
  var planePoint=V3.zero,planeNormal=V3(0,0,1),regionSeed=V3.zero,partSeed=V3.zero
  var surfaceAreas:[CutSurfaceReference]? = nil
  var wholePlane=false
  var center=V3.zero,rotation=V3.zero,size=V3(10,10,10)
  var pins=true,automaticPins=true,autoSize=true
  var pinWidth=2.0,pinLength=3.0,pinClearance=0.1,pinSpacing=6.0,pinCount=1,pinShape="Hexagonal pin"
  var keys=[AssemblyKey](),keysStale=false,warning=""
  var paintOffset=0.0
  var detectionBoxIDs:[Int]? = nil
  func keyOptions()->EditOptions {
    var o=EditOptions();o.connectorType=pinShape;o.connectorWidth=pinWidth;o.connectorHeight=pinLength
    o.connectorTop=pinWidth*0.75;o.tolerance=pinClearance;o.connectorCount=pinCount;o.connectorSpacing=pinSpacing
    return o
  }
  var shapeTransform:Transform {Transform(position:center,rotation:rotation,scale:1)}
}
struct AssemblyPlan:Codable,Equatable,Sendable {
  var id=UUID()
  var sourceFaces:Int
  var sourceHash:String
  var parts=[AssemblyPart](),labels=[Int:Int](),strokes=[AssemblyStroke]()
  var revision=0,paintRevision=0
  var detectionOptions:AssemblyDetectionOptions? = nil
  var detectionBoxes:[AssemblyFittedBox]? = nil
  var boxFitReport:AssemblyBoxFitReport? = nil
  static func fingerprint(_ mesh:Mesh)->String {
    var hash:UInt64=14695981039346656037
    for t in mesh.triangles {for p in t.vertices {for value in [p.x,p.y,p.z] {hash=(hash ^ value.bitPattern)&*1099511628211}}}
    return String(hash,radix:16)
  }
  func validate(mesh:Mesh)throws {
    if let options=detectionOptions,!options.valid {throw SliceBoxError.message("Invalid assembly detection settings.")}
    if let boxes=detectionBoxes {
      guard boxes.count<=64,boxes.allSatisfy({b in Self.finite(b.center) && Self.finite(b.size) && simd_reduce_min(b.size)>0 && b.axes.count==3 && b.axes.allSatisfy{Self.finite($0) && abs(length($0)-1)<0.001}}) else{throw SliceBoxError.message("Invalid detection boxes.")}
      guard parts.allSatisfy({p in p.detectionBoxIDs?.allSatisfy{boxes.indices.contains($0)} ?? true}) else{throw SliceBoxError.message("Invalid box-region reference.")}
    }
    guard sourceFaces==mesh.triangles.count,sourceHash==Self.fingerprint(mesh),parts.count<=16,strokes.count<=4096,
      Set(parts.map(\.id)).count==parts.count,Set(parts.map(\.label)).count==parts.count,
      labels.count<=sourceFaces,labels.keys.allSatisfy({(0..<sourceFaces).contains($0)}) else {throw SliceBoxError.message("This assembly plan does not match the model geometry. Detect parts again.")}
    let allowed=Set(parts.map(\.label)).union([0])
    guard labels.values.allSatisfy({allowed.contains($0)}),strokes.allSatisfy({allowed.contains($0.label) && $0.radius.isFinite && $0.radius>0 && $0.radius<10000}),parts.allSatisfy({p in
      (p.surfaceAreas.map{$0.count<=256 && $0.allSatisfy(\.valid)} ?? true) &&
      p.label>0 && p.name.count<=120 && p.pinCount>=1 && p.pinCount<=6 && p.keys.count<=100 &&
      [p.pinWidth,p.pinLength,p.pinClearance,p.pinSpacing,p.paintOffset].allSatisfy{$0.isFinite} &&
      p.pinWidth>=0.3 && p.pinWidth<=30 && p.pinLength>=0.3 && p.pinLength<=40 && p.pinClearance>=0 && p.pinClearance<=2 && p.pinSpacing>=0 &&
      [p.planePoint,p.planeNormal,p.regionSeed,p.partSeed,p.center,p.rotation,p.size].allSatisfy(Self.finite) && simd_reduce_min(p.size)>0.01 && length(p.planeNormal)>1e-8 &&
      p.keys.allSatisfy{Self.finite($0.point) && Self.finite($0.normal) && length($0.normal)>1e-8}
    }),strokes.allSatisfy({Self.finite($0.point) && Self.finite($0.normal) && length($0.normal)>1e-8}) else {throw SliceBoxError.message("Assembly parameters are invalid.")}
  }
  static func finite(_ p:V3)->Bool {p.x.isFinite && p.y.isFinite && p.z.isFinite && simd_reduce_max(abs(p))<1e7}
}
struct AssemblyJointReport:Sendable {var name:String,kind:String,pins:Int,width:Double,length:Double}
struct AssemblyReport:Sendable {var joints:[AssemblyJointReport];var pieces:Int
  var summary:String {"\(pieces) assembly pieces · \(joints.reduce(0){$0+$1.pins}) fitted key pins"}
}
extension BVH {
  func nearestTriangle(_ p:V3,limit:Double = .infinity)->(Triangle,Double)? {
    guard bounds.distanceSquared(p)<=limit else {return nil}
    var best=limit,result:Triangle?
    for t in triangles {let d=t.distanceSquared(p);if d<best {best=d;result=t}}
    let children=[left,right].compactMap{$0}.sorted{$0.bounds.distanceSquared(p)<$1.bounds.distanceSquared(p)}
    for child in children {if let (t,d)=child.nearestTriangle(p,limit:best),d<best {best=d;result=t}}
    return result.map{($0,best)}
  }
}
