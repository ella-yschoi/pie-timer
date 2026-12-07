import AppKit

// Launches the app in several timer states and measures its menu bar item. While a timer runs the
// item must keep one width: the menu bar keeps an item's right edge in place, so a width change
// moves the icon. Writes one strip of the captured items to look at.
// Quits a running PieTimer first and reopens /Applications/PieTimer.app at the end.
// Usage: swift MenuBarCheck.swift <PieTimer.app> <out-dir>

let app = CommandLine.arguments[1], out = CommandLine.arguments[2]

/// Menu bar item windows (layer 25; hosted by Control Center on macOS 26) by window id.
func items() -> [Int: CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    var result: [Int: CGRect] = [:]
    for w in list where w[kCGWindowLayer as String] as? Int == 25 {
        if let id = w[kCGWindowNumber as String] as? Int,
           let b = w[kCGWindowBounds as String] as? NSDictionary,
           let r = CGRect(dictionaryRepresentation: b) { result[id] = r }
    }
    return result
}

func run(_ path: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    try? p.run()
    p.waitUntilExit()
}

func quitPieTimer() {
    run("/usr/bin/pkill", ["-x", "PieTimer"])
    while !NSRunningApplication.runningApplications(withBundleIdentifier: "local.pietimer").isEmpty {
        Thread.sleep(forTimeInterval: 0.2)
    }
}

let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "local.pietimer").isEmpty
// Name, launch arguments. Short timers are quit long before they end; the next launch drops their notification.
let cases: [(String, [String])] = [
    ("idle", []),
    ("25m", ["-startMinutes", "25"]),
    ("11m", ["-startMinutes", "11"]),
    ("9m", ["-startMinutes", "9"]),
    ("seconds", ["-startMinutes", "0.75"]),
    ("9s", ["-startMinutes", "0.15"]),  // 9 s, about 6s left when measured
    ("120m", ["-startMinutes", "120"]),
]
var widths: [(String, CGRect)] = []
var shots: [String] = []
for (name, args) in cases {
    quitPieTimer()
    let before = Set(items().keys)
    run("/usr/bin/open", [app, "--args", "-dialShape", "catFace", "-dialColor", "orange"] + args)
    var frame: CGRect?
    for _ in 0..<40 where frame == nil {  // up to 10 s for the item to appear
        Thread.sleep(forTimeInterval: 0.25)
        frame = items().first { !before.contains($0.key) }?.value
    }
    guard let frame else { print("menubar FAIL: no menu bar item for \(name)"); exit(1) }
    Thread.sleep(forTimeInterval: 2.5)  // let `9s` count down so it really shows one digit
    let rect = items().first { !before.contains($0.key) }?.value ?? frame
    widths.append((name, rect))
    print("menubar \(name.padding(toLength: 8, withPad: " ", startingAt: 0))  x=\(Int(rect.minX)) width=\(Int(rect.width))")
    let shot = "\(out)/menubar-\(name).png"
    run("/usr/sbin/screencapture", ["-x", "-R\(Int(rect.minX) - 6),\(Int(rect.minY)),\(Int(rect.width) + 12),\(Int(rect.height))", shot])
    shots.append(shot)
}
quitPieTimer()
if wasRunning { run("/usr/bin/open", ["/Applications/PieTimer.app"]) }

// Strip of all captures (blank without Screen Recording permission).
let reps = shots.compactMap { NSImage(contentsOfFile: $0)?.representations.first as? NSBitmapImageRep }
if !reps.isEmpty {
    let gap = 16
    let strip = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: reps.map(\.pixelsWide).reduce(gap, { $0 + $1 + gap }),
                                 pixelsHigh: reps.map(\.pixelsHigh).max()! + 2 * gap, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: strip)
    NSColor.gray.setFill()
    NSRect(x: 0, y: 0, width: strip.pixelsWide, height: strip.pixelsHigh).fill()
    var x = gap
    for r in reps {
        r.draw(in: NSRect(x: x, y: gap, width: r.pixelsWide, height: r.pixelsHigh))
        x += r.pixelsWide + gap
    }
    NSGraphicsContext.restoreGraphicsState()
    try? strip.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/menubar.png"))
    for s in shots { try? FileManager.default.removeItem(atPath: s) }
    print("menubar strip: \(out)/menubar.png (\(cases.map(\.0).joined(separator: ", ")))")
}

// Every running state under 100 minutes shares one width and right edge; idle (icon only) is narrower.
let running = widths.filter { $0.0 != "idle" && $0.0 != "120m" }
let idle = widths.first { $0.0 == "idle" }!.1
if Set(running.map { Int($0.1.width) }).count == 1, Set(widths.map { Int($0.1.maxX) }).count == 1,
   idle.width < running[0].1.width {
    print("menubar PASS: one width while running (\(Int(running[0].1.width))), icon only when idle (\(Int(idle.width)))")
} else {
    print("menubar FAIL: the menu bar item changes width or position while running")
    exit(1)
}
