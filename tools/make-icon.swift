// Regenerates AppIcon.icns ("Sweep" logo). Usage: swift tools/make-icon.swift
import AppKit

// Brand orange: NSColor.systemOrange in light mode (#FF8D28), the default timer color.
let brand = NSColor(srgbRed: 1, green: 0.553, blue: 0.157, alpha: 1)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let size = CGFloat(px)

    // Apple's macOS icon grid: 824/1024 rounded square, centered.
    let sq = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 100 / 1024, dy: size * 100 / 1024)
    let tile = NSBezierPath(roundedRect: sq, xRadius: sq.width * 0.225, yRadius: sq.width * 0.225)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = size * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.01)
    shadow.set()
    NSColor(white: 0.98, alpha: 1).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()

    let c = NSPoint(x: sq.midX, y: sq.midY)
    let r = sq.width * 0.34
    NSColor(white: 0.9, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()

    let wedge = NSBezierPath()
    wedge.move(to: c)
    wedge.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: 90 + 360 * 0.7, clockwise: false)
    wedge.close()
    brand.setFill()
    wedge.fill()

    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.12, y: c.y - r * 0.12, width: r * 0.24, height: r * 0.24)).fill()

    return rep.representation(using: .png, properties: [:])!
}

// Work from the repo root wherever this is run from, so outputs never land elsewhere.
FileManager.default.changeCurrentDirectoryPath(
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path)
let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    try! render(pt).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try! render(pt * 2).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "AppIcon.icns"]
try! task.run()
task.waitUntilExit()
precondition(task.terminationStatus == 0, "iconutil failed")
print("wrote AppIcon.icns")
