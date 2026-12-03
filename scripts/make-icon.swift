import AppKit
import Foundation

let out=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
func render(_ size: Int)->Data {
    let img=NSImage(size:NSSize(width:size,height:size));img.lockFocus()
    let scale=CGFloat(size)/1024
    NSAffineTransform().apply { $0.scale(by:scale);$0.concat() }
    NSColor(calibratedRed:0.055,green:0.08,blue:0.085,alpha:1).setFill()
    NSBezierPath(roundedRect:NSRect(x:0,y:0,width:1024,height:1024),xRadius:220,yRadius:220).fill()
    let mint=NSColor(calibratedRed:0.65,green:0.88,blue:0.76,alpha:1)
    func shape(_ points: [NSPoint],_ color: NSColor){let p=NSBezierPath();p.move(to:points[0]);for q in points.dropFirst(){p.line(to:q)};p.close();color.setFill();p.fill()}
    for y: CGFloat in [250,320,390] {let p=NSBezierPath();p.move(to:NSPoint(x:210,y:y));p.line(to:NSPoint(x:512,y:y-130));p.line(to:NSPoint(x:814,y:y));p.lineWidth=18;mint.withAlphaComponent(0.35).setStroke();p.stroke()}
    shape([NSPoint(x:210,y:610),NSPoint(x:512,y:780),NSPoint(x:814,y:610),NSPoint(x:512,y:440)],mint)
    shape([NSPoint(x:210,y:610),NSPoint(x:512,y:440),NSPoint(x:512,y:265),NSPoint(x:210,y:435)],NSColor(calibratedRed:0.32,green:0.57,blue:0.47,alpha:1))
    shape([NSPoint(x:512,y:440),NSPoint(x:814,y:610),NSPoint(x:814,y:435),NSPoint(x:512,y:265)],NSColor(calibratedRed:0.46,green:0.72,blue:0.6,alpha:1))
    img.unlockFocus();return NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.png,properties:[:])!
}
extension NSAffineTransform {func apply(_ work:(NSAffineTransform)->Void){work(self)}}
for size in [16,32,128,256,512] {try render(size).write(to:out.appendingPathComponent("icon_\(size)x\(size).png"));try render(size*2).write(to:out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))}
