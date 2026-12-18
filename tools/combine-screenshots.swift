// Puts two screenshots side by side, top-aligned, with a transparent gap. Used by screenshots.sh.
import AppKit
let a = CommandLine.arguments
let images = [a[1], a[2]].map { NSBitmapImageRep(data:try! Data(contentsOf:URL(fileURLWithPath:$0)))! }
let gap = 48
let width = images.map(\.pixelsWide).reduce(0,+) + gap
let height = images.map(\.pixelsHigh).max()!
let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
var x = 0
for rep in images {
    ctx.draw(rep.cgImage!, in:CGRect(x:x,y:height-rep.pixelsHigh,width:rep.pixelsWide,height:rep.pixelsHigh))
    x += rep.pixelsWide + gap
}
let rep = NSBitmapImageRep(cgImage:ctx.makeImage()!)
try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:a[3]))
