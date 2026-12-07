import AppKit
import SwiftUI

// Renders the timer window offscreen for every appearance x timer state, then checks that the size
// never changes (a size change makes the open window jump). Writes one contact sheet to look at.
// Built and run by `./build.sh check` together with Sources/ (minus Main.swift).
// Usage: WindowCheck <out-dir>

@main
enum WindowCheck {
    @MainActor static func main() {
        let out = CommandLine.arguments[1]
        let timer = TimerController()
        let states: [(String, () -> Void)] = [
            ("idle", { timer.reset() }),
            ("running 25m", { timer.start(minutes: 25) }),
            ("paused", { timer.start(minutes: 25); timer.pause() }),
            ("final minute", { timer.start(minutes: 0.6) }),
            ("90m", { timer.start(minutes: 90) }),
            ("24h", { timer.start(minutes: 1440) }),
        ]
        // A separate store, so the check never touches the user's saved color and appearance.
        let suite = "local.pietimer.ui-check"
        let store = UserDefaults(suiteName: suite)!
        store.set("orange", forKey: "dialColor")

        var sizes: [String: [String]] = [:]
        var renders: [NSBitmapImageRep] = []
        for shape in DialShape.allCases {
            store.set(shape.rawValue, forKey: "dialShape")
            for (name, setUp) in states {
                setUp()
                let view = NSHostingView(rootView: ControlsView(timer: timer).defaultAppStorage(store))
                let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 400, height: 900),
                                      styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = view
                view.frame.size = view.fittingSize
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date() + 0.3)
                let size = "\(Int(view.fittingSize.width))x\(Int(view.fittingSize.height))"
                sizes[size, default: []].append("\(shape.name) / \(name)")
                print("window  \(shape.name.padding(toLength: 11, withPad: " ", startingAt: 0))  \(name.padding(toLength: 13, withPad: " ", startingAt: 0))  \(size)")
                if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    renders.append(rep)
                }
            }
        }
        timer.reset()  // cancels the "Time's up" notification the starts above scheduled
        UserDefaults.standard.removePersistentDomain(forName: suite)

        // Contact sheet: one row per appearance, one column per state, half size.
        if let first = renders.first {
            let w = first.pixelsWide / 2, h = first.pixelsHigh / 2
            let cols = states.count, rows = renders.count / cols
            let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * cols, pixelsHigh: h * rows,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
            NSColor(white: 0.15, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: w * cols, height: h * rows).fill()
            for (i, rep) in renders.enumerated() {
                rep.draw(in: NSRect(x: (i % cols) * w, y: (rows - 1 - i / cols) * h, width: w, height: h))
            }
            NSGraphicsContext.restoreGraphicsState()
            try? sheet.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/window.png"))
            print("window  sheet: \(out)/window.png (rows: \(DialShape.allCases.map(\.name).joined(separator: ", ")))")
        }

        if sizes.count == 1 {
            print("window  PASS: same size in all \(renders.count) cases")
        } else {
            print("window  FAIL: the window changes size")
            for (size, cases) in sizes { print("  \(size): \(cases.joined(separator: ", "))") }
            exit(1)
        }
    }
}
