// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI

struct OperationIllustration:View {
  let diagram:OperationDiagram,phase:Double
  var body:some View {
    Canvas{context,size in
      let p=phase*phase*(3-2*phase),left=CGPoint(x:size.width*0.23,y:64),right=CGPoint(x:size.width*0.73,y:64)
      let mint=Color(red:0.53,green:0.86,blue:0.72),blue=Color(red:0.35,green:0.65,blue:1),orange=Color.orange
      func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:Color,_ radius:Double=5) {
        context.fill(Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:radius),with:.color(color))
      }
      func line(_ points:[CGPoint],_ color:Color,_ width:Double=2,dashed:Bool=false) {
        guard let first=points.first else{return};var path=Path();path.move(to:first);for point in points.dropFirst(){path.addLine(to:point)}
        context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round,dash:dashed ? [4,4]:[]))
      }
      func circle(_ x:Double,_ y:Double,_ r:Double,_ color:Color) {context.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(color))}
      func block(_ c:CGPoint,_ color:Color=mint,_ w:Double=48,_ h:Double=50) {
        rect(c.x-w/2,c.y-h/2+4,w,h,Color.black.opacity(0.2))
        rect(c.x-w/2,c.y-h/2,w,h,color)
        line([CGPoint(x:c.x-w/2+5,y:c.y-h/2+6),CGPoint(x:c.x+w/2-5,y:c.y-h/2+6)],.white.opacity(0.25),2)
      }
      for y in stride(from:16.0,through:128,by:16){line([CGPoint(x:0,y:y),CGPoint(x:size.width,y:y)],.white.opacity(0.025),1)}
      line([CGPoint(x:size.width*0.45,y:61),CGPoint(x:size.width*0.52,y:61)],.white.opacity(0.35),2)
      line([CGPoint(x:size.width*0.50,y:57),CGPoint(x:size.width*0.52,y:61),CGPoint(x:size.width*0.50,y:65)],.white.opacity(0.35),2)
      switch diagram {
      case .importModel:
        rect(left.x-18,left.y-24,36,48,blue,4);context.draw(Text("STL").font(.system(size:10,weight:.bold)).foregroundColor(.white),at:left)
        block(CGPoint(x:right.x,y:right.y+10*(1-p)),mint.opacity(0.3+0.7*p))
      case .plane,.preview,.apply,.split:
        if diagram == .split {block(CGPoint(x:left.x-14,y:left.y),mint,22,50);block(CGPoint(x:left.x+14,y:left.y),blue,22,50)}else{block(left)}
        let d=p*13
        block(CGPoint(x:right.x-13-d,y:right.y),mint,23,50);block(CGPoint(x:right.x+13+d,y:right.y),blue,23,50)
        if diagram != .split {line([CGPoint(x:right.x,y:25),CGPoint(x:right.x,y:101)],.yellow.opacity(1-p*0.7),2,dashed:true)}
        if diagram == .apply {context.draw(Text("✓").font(.system(size:24,weight:.bold)).foregroundColor(mint),at:CGPoint(x:right.x,y:20))}
      case .shape:
        block(left);block(right)
        circle(right.x+6,right.y-3,17*p,Palette.panel)
        circle(right.x+6+38*p,right.y-3,17,orange.opacity(0.3+p*0.7))
      case .free:
        block(left)
        let first=[CGPoint(x:-24,y:-25),CGPoint(x:5,y:-25),CGPoint(x:-6,y:-7),CGPoint(x:4,y:5),CGPoint(x:-4,y:25),CGPoint(x:-24,y:25)]
        let second=[CGPoint(x:5,y:-25),CGPoint(x:24,y:-25),CGPoint(x:24,y:25),CGPoint(x:-4,y:25),CGPoint(x:4,y:5),CGPoint(x:-6,y:-7)]
        for (points,offset,color) in [(first,-p*8,mint),(second,p*8,blue)] {
          var path=Path();path.move(to:CGPoint(x:right.x+points[0].x+offset,y:right.y+points[0].y))
          for q in points.dropFirst(){path.addLine(to:CGPoint(x:right.x+q.x+offset,y:right.y+q.y))};path.closeSubpath();context.fill(path,with:.color(color))
        }
      case .paint,.assembly:
        block(left);let d=p*13
        block(CGPoint(x:right.x,y:right.y),mint,25,50)
        block(CGPoint(x:right.x-27-d,y:right.y-9),orange,19,29);block(CGPoint(x:right.x+27+d,y:right.y-9),blue,19,29)
        if diagram == .assembly {rect(right.x-19-d,right.y-14,8,6,mint);rect(right.x+11,right.y-14,8,6,mint)}
      case .repair:
        block(left);line([CGPoint(x:left.x-8,y:39),CGPoint(x:left.x-1,y:55),CGPoint(x:left.x-8,y:66),CGPoint(x:left.x+3,y:89)],Palette.panel,6)
        block(right);line([CGPoint(x:right.x-8,y:39),CGPoint(x:right.x-1,y:55),CGPoint(x:right.x-8,y:66),CGPoint(x:right.x+3,y:89)],orange.opacity(1-p),6)
        context.draw(Text("✓").font(.system(size:22,weight:.bold)).foregroundColor(mint.opacity(p)),at:CGPoint(x:right.x,y:63))
      case .hollow,.fill:
        block(left);block(right)
        let hole=diagram == .hollow ? p:1-p
        if diagram == .fill {rect(left.x-13,left.y-14,26,28,Palette.panel)}
        rect(right.x-15*hole,right.y-17*hole,30*hole,34*hole,Palette.panel)
      case .drill:
        block(left);block(right);circle(right.x,right.y,10*p,Palette.panel)
        rect(right.x-4,right.y-41+p*25,8,23,blue.opacity(1-p),2)
      case .copy:
        block(left);block(CGPoint(x:right.x-16*p,y:right.y),mint,34,42)
        block(CGPoint(x:right.x+20*p,y:right.y+8*p),blue.opacity(p),34,42)
      case .mirror:
        rect(left.x-18,left.y-25,12,50,mint);rect(left.x-18,left.y+13,36,12,mint)
        line([CGPoint(x:right.x,y:28),CGPoint(x:right.x,y:100)],.yellow.opacity(0.5),1,dashed:true)
        rect(right.x+6*p-18*(1-p),right.y-25,12,50,blue);rect(right.x-18,right.y+13,36,12,blue)
      case .boolean,.combine:
        block(CGPoint(x:left.x-11,y:left.y),mint,34,46);block(CGPoint(x:left.x+11,y:left.y-8),blue.opacity(0.8),34,46)
        block(CGPoint(x:right.x-10,y:right.y),mint,38,46)
        if diagram == .boolean {rect(right.x-2,right.y-30,30,34,Palette.panel.opacity(p));line([CGPoint(x:right.x-2,y:right.y-30),CGPoint(x:right.x+28,y:right.y-30),CGPoint(x:right.x+28,y:right.y+4)],blue.opacity(1-p),2)}
        else {block(CGPoint(x:right.x+20-14*p,y:right.y-8+8*p),mint,38,46);block(CGPoint(x:right.x+20-14*p,y:right.y-8+8*p),blue.opacity(1-p),38,46)}
      case .label:
        block(left);block(right);context.draw(Text("A").font(.system(size:27,weight:.bold,design:.rounded)).foregroundColor(Palette.panel.opacity(p)),at:CGPoint(x:right.x,y:right.y+14*(1-p)))
      case .align:
        block(CGPoint(x:left.x-16,y:left.y-10),mint,23,34);block(CGPoint(x:left.x+16,y:left.y+9),blue,23,45)
        line([CGPoint(x:right.x-34,y:91),CGPoint(x:right.x+34,y:91)],.yellow,2,dashed:true)
        block(CGPoint(x:right.x-16,y:right.y-10+20*p),mint,23,34);block(CGPoint(x:right.x+16,y:right.y+9+(-4*p)),blue,23,45)
      case .move,.pan:
        block(left);block(CGPoint(x:right.x-14+28*p,y:right.y+10-20*p),mint)
        line([CGPoint(x:right.x-31,y:104),CGPoint(x:right.x+30,y:104)],blue,2);line([CGPoint(x:right.x+23,y:99),CGPoint(x:right.x+30,y:104),CGPoint(x:right.x+23,y:109)],blue)
      case .rotate,.orbit:
        block(left);var rotated=context;rotated.translateBy(x:right.x,y:right.y);rotated.rotate(by:.degrees(p*65))
        rotated.fill(Path(roundedRect:CGRect(x:-24,y:-25,width:48,height:50),cornerRadius:5),with:.color(mint))
        var arc=Path();arc.addArc(center:right,radius:35,startAngle:.degrees(200),endAngle:.degrees(340),clockwise:false);context.stroke(arc,with:.color(blue),lineWidth:2)
      case .resize:
        block(left);let w=30+p*30,h=32+p*30;block(right,mint,w,h)
        for x in [-1.0,1] {for y in [-1.0,1]{rect(right.x+x*w/2-3,right.y+y*h/2-3,6,6,.white,1)}}
      case .pins:
        let gap=12+p*12
        block(CGPoint(x:left.x-16,y:left.y),mint,24,48);block(CGPoint(x:left.x+16,y:left.y),blue,24,48)
        block(CGPoint(x:right.x-gap,y:right.y),mint,25,48);rect(right.x-gap+12,right.y-5,10,10,mint,2)
        block(CGPoint(x:right.x+gap,y:right.y),blue,25,48);rect(right.x+gap-13,right.y-6,7,12,Palette.panel,2)
      case .export:
        block(left);for i in 0..<2{rect(right.x-26+Double(i)*28,right.y-22+p*5,24,42,blue.opacity(0.5+p*0.5),3)}
        context.draw(Text("STL").font(.system(size:9,weight:.bold)).foregroundColor(.white),at:right)
      }
      context.draw(Text("Before").font(.system(size:10)).foregroundColor(Palette.muted),at:CGPoint(x:left.x,y:121))
      context.draw(Text(diagram == .preview ? "Preview":"After").font(.system(size:10,weight:.medium)).foregroundColor(mint),at:CGPoint(x:right.x,y:121))
    }.frame(height:136).background(Palette.background).clipShape(RoundedRectangle(cornerRadius:10)).accessibilityHidden(true)
  }
}
