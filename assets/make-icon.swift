// Draws the app icon. Run: swift assets/make-icon.swift (writes assets/AppIcon.icns and assets/icon.png)
import AppKit

func draw(_ pixels: Int) -> Data {
    let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels)/1024)
    scale.concat()
    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat(hex >> 8 & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
    }
    // Apple's macOS icon grid: an 824pt rounded square centred on a 1024pt canvas.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x3A3D46), ending: color(0x17181C))!.draw(in: tile, angle: -90)
    // The token. Tiny sizes get a larger one so the bars stay readable.
    let radius: CGFloat = pixels <= 32 ? 360 : 310
    color(0xF6F4EF).setFill()
    NSBezierPath(ovalIn: NSRect(x: 512-radius, y: 512-radius, width: radius*2, height: radius*2)).fill()
    let width: CGFloat = pixels <= 32 ? 120 : 92, gap: CGFloat = pixels <= 32 ? 64 : 52, height: CGFloat = 330
    for (i, bar) in [(0.42, 0x23252B), (0.86, 0xF5871F), (0.6, 0x23252B)].enumerated() {
        let x = 512 - width*1.5 - gap + CGFloat(i)*(width+gap)
        let slot = NSBezierPath(roundedRect: NSRect(x: x, y: 512-height/2, width: width, height: height), xRadius: width/2, yRadius: width/2)
        color(0xDAD6CC).setFill()
        slot.fill()
        color(bar.1).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 512-height/2, width: width, height: height*bar.0), xRadius: width/2, yRadius: width/2).fill()
    }
    return map.representation(using: .png, properties: [:])!
}

let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size*2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try draw(256).write(to: assets.appendingPathComponent("icon.png"))
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", assets.appendingPathComponent("AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
precondition(tool.terminationStatus == 0)
