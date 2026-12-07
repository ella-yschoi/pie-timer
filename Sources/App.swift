import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UserNotifications

/// Shows the banner even while PieTimer is the active app (popover open);
/// macOS hides banners from the frontmost app by default.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }
}

@MainActor
final class TimerController: ObservableObject {
    @Published private(set) var state = TimerState()
    @Published private(set) var now = Date()

    private static let doneNotificationID = "timer-done"
    private let notificationDelegate = NotificationDelegate()  // the center holds its delegate weakly
    private var lengthText = ""

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate

        // .common mode keeps ticking while the popover/menu is open.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)

        // A new process has no timer running: drop a "Time's up" left from one that quit mid-timer.
        scheduleDoneNotification()

        // `open -a PieTimer --args -startMinutes 25` starts a timer from Terminal or Shortcuts.
        // Read launch arguments only, so a value saved with `defaults write` cannot start one on every launch.
        let args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let m = Double("\(args["startMinutes"] ?? "")") { start(minutes: m) }
    }

    private func tick() {
        now = Date()
        if state.checkFinished(now: now) { playAlarm() }
    }

    private func playAlarm() { NSSound(named: "Glass")?.play() }

    var remaining: TimeInterval { state.remaining(at: now) }
    var fraction: Double { state.dialFraction(at: now) }
    var isFinalMinute: Bool { state.isFinalMinute(at: now) }

    func start(minutes: Double) {
        now = Date()
        state.start(seconds: minutes * 60, now: now)
        guard state.isRunning else { return }
        lengthText = Self.lengthFormatter.string(from: minutes * 60) ?? ""
        // Asks once; later calls return the saved answer without a prompt.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        scheduleDoneNotification()
    }
    func pause() { now = Date(); state.pause(now: now); scheduleDoneNotification() }
    func resume() { now = Date(); state.resume(now: now); scheduleDoneNotification() }
    func reset() { now = Date(); state.reset(); scheduleDoneNotification() }

    /// Replaces any pending "time's up" notification with one for the current run, or none if not running.
    /// macOS delivers it at the end time even if this process is throttled; the alarm sound stays on the tick.
    private func scheduleDoneNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.doneNotificationID])
        guard state.isRunning else { return }
        let content = UNMutableNotificationContent()
        content.title = "Time's up"
        content.body = lengthText.isEmpty ? "Your timer finished." : "Timer for \(lengthText) finished."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, remaining), repeats: false)
        center.add(UNNotificationRequest(identifier: Self.doneNotificationID, content: content, trigger: trigger))
    }

    private static let lengthFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute, .second]
        f.unitsStyle = .full  // "25 minutes", "1 hour, 30 minutes"
        return f
    }()

    var menuBarText: String {
        if state.finished { return "Done" }
        if state.isIdle { return "" }
        return shortLabel(remaining)
    }
}

enum DialColor: String, CaseIterable {
    case accent, red, orange, green, blue, purple

    var nsColor: NSColor {
        switch self {
        case .accent: .controlAccentColor
        case .red: .systemRed
        case .orange: .systemOrange
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        }
    }

    var name: String { self == .accent ? "System accent" : rawValue.capitalized }
}

/// Popover dial sector; animatable so it sweeps smoothly between ticks.
struct PieSlice: Shape {
    var fraction: Double
    var center: UnitPoint = .center
    var radiusScale: CGFloat = 1  // above 1 to overfill a clip shape
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.minX + rect.width * center.x, y: rect.minY + rect.height * center.y)
        var p = Path()
        guard fraction > 0 else { return p }
        p.move(to: c)
        // SwiftUI's y axis points down, so counter-clockwise on screen is clockwise: true.
        p.addArc(center: c, radius: min(rect.width, rect.height) / 2 * radiusScale,
                 startAngle: .degrees(-90), endAngle: .degrees(-90 - 360 * fraction), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// Big dial; drag on it to set 1 to 60 minutes like turning a timer knob.
struct Dial: View {
    let shape: DialShape
    let fraction: Double
    let color: Color
    let paused: Bool
    let onSet: (Int) -> Void

    @State private var dragMinutes: Int?
    private let size: CGFloat = 132

    /// Sector center: the middle of the circle, or of the cat's face.
    private var center: UnitPoint {
        shape.isCat ? UnitPoint(x: CatGeometry.center.x / CatGeometry.box,
                                y: 1 - CatGeometry.center.y / CatGeometry.box) : .center
    }

    var body: some View {
        ZStack {
            if shape.isCat {
                UnitPath(path: CatGeometry.head).fill(.quaternary.opacity(0.5))
                PieSlice(fraction: fraction, center: center, radiusScale: 1.6)
                    .fill(color.opacity(paused ? 0.45 : 1))
                    .clipShape(UnitPath(path: CatGeometry.head))
                    .animation(sweep, value: fraction)
            } else {
                Circle().fill(.quaternary.opacity(0.5))
                PieSlice(fraction: fraction)
                    .fill(color.opacity(paused ? 0.45 : 1))
                    .padding(6)
                    .animation(sweep, value: fraction)
            }
            if fraction == 0 && shape.showsIdleHand {
                // Same resting hand as the menu bar icon.
                let dy = (center.y - 0.5) * size
                Capsule().fill(color).frame(width: 3, height: size * 0.3)
                    .offset(y: dy - size * 0.15)
                Circle().fill(color).frame(width: 9, height: 9).offset(y: dy)
            }
            if shape == .catFace || shape == .sleepyCat {
                // Faded as one layer, so the nose and mouth do not darken where they overlap.
                ZStack {
                    UnitPath(path: CatGeometry.faceFill(sleepy: shape == .sleepyCat)).fill(.primary)
                    UnitPath(path: CatGeometry.mouth)
                        .stroke(.primary, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                    if shape == .sleepyCat {
                        UnitPath(path: CatGeometry.sleepyEyes)
                            .stroke(.primary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    }
                }
                .compositingGroup()
                .opacity(0.75)
            }
            if shape.isCat {
                UnitPath(path: CatGeometry.head)
                    .stroke(.tertiary, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            } else {
                Circle().strokeBorder(.tertiary, lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
        .contentShape(shape.isCat ? AnyShape(UnitPath(path: CatGeometry.head)) : AnyShape(Circle()))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let m = dialMinutes(dx: g.location.x - size * center.x, dy: g.location.y - size * center.y,
                                        previous: dragMinutes)
                    if m != dragMinutes {
                        dragMinutes = m
                        onSet(m)
                    }
                }
                .onEnded { _ in dragMinutes = nil }
        )
        .help("Drag to set minutes")
        .accessibilityHidden(true)  // presets and the custom field cover this for VoiceOver
    }

    /// Follow the pointer directly while dragging; sweep smoothly otherwise.
    private var sweep: Animation? { dragMinutes == nil ? .linear(duration: 1) : nil }
}

/// Custom minutes field. AppKit instead of SwiftUI's TextField because it needs three things SwiftUI
/// cannot do: reject an edit before it shows, block IME composition (Hangul etc.), and skip initial focus.
struct MinutesField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let invalid: Bool
    let onSubmit: () -> Void

    func makeNSView(context: Context) -> DigitsTextField {
        let field = DigitsTextField()
        // Default placeholder grey nearly vanishes on the capsule fill.
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor(name: nil) { a in
                a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white.withAlphaComponent(0.55) : .black.withAlphaComponent(0.4)
            }, .font: field.font ?? .systemFont(ofSize: 0)])
        // No bezel: ControlsView draws a capsule like the buttons next to it.
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.toolTip = "Whole minutes, 1 to 1440"
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit)  // Return
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: DigitsTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.textColor = invalid ? .systemRed : .labelColor
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: MinutesField
        init(_ parent: MinutesField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            let kept = acceptMinutesEdit(old: parent.text, new: field.stringValue)
            if kept != field.stringValue {
                field.stringValue = kept
                NSSound.beep()
            }
            parent.text = kept
        }

        @objc func submit() { parent.onSubmit() }
    }
}

final class DigitsTextField: NSTextField {
    private var keyObserver: NSObjectProtocol?

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        // Latin input sources only while editing, as password fields do: no Hangul or other IME composition.
        if ok { currentEditor()?.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier] }
        return ok
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
        guard let window else { return }
        // The timer window focuses its first text field whenever it opens; start with nothing focused.
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
        ) { [weak window] _ in
            DispatchQueue.main.async { window?.makeFirstResponder(nil) }
        }
    }
}

struct ControlsView: View {
    @ObservedObject var timer: TimerController
    @AppStorage("dialColor") private var dialColor: DialColor = .orange
    @AppStorage("dialShape") private var dialShape: DialShape = .pie
    @State private var customMinutes = ""

    private let presets: [Double] = [5, 10, 15, 20, 25, 30, 45, 60]

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Dial(shape: dialShape, fraction: timer.fraction, color: tint, paused: timer.state.isPaused) { m in
                    timer.start(minutes: Double(m))
                }
                Text(timer.state.finished ? "Done" : clock(timer.remaining))
                    .font(.system(size: 40, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(numberStyle)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.default, value: Int(timer.remaining.rounded(.up)))
            }
            .padding(.top, 4)

            // Always present (only disabled): showing/hiding it resizes the timer window and makes it jump.
            HStack(spacing: 8) {
                Button {
                    timer.state.isPaused ? timer.resume() : timer.pause()
                } label: {
                    Text(timer.state.isPaused ? "Resume" : "Pause").frame(minWidth: 64)
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .disabled(timer.state.isIdle)

                Button { timer.reset() } label: {
                    Text("Reset").frame(minWidth: 64)
                }
                .buttonStyle(.bordered)
                .disabled(timer.state.isIdle && !timer.state.finished)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)

            VStack(alignment: .leading, spacing: 8) {
                Text("Minutes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                          spacing: 6) {
                    ForEach(presets, id: \.self) { m in
                        Button { timer.start(minutes: m) } label: {
                            Text("\(Int(m))")
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                        }
                        .accessibilityLabel("\(Int(m)) minutes")
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)

                HStack(spacing: 6) {
                    // Red for digits out of range (0, over 1440); no extra row, so the window never resizes.
                    MinutesField(text: $customMinutes, placeholder: "Custom",
                                 invalid: !customMinutes.isEmpty && parsedCustom == nil,
                                 onSubmit: startCustom)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(.quaternary, in: Capsule())
                    Button("Start", action: startCustom)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .disabled(parsedCustom == nil)
                }
            }
        }
        .padding(16)
        .frame(width: 260)
    }

    private var tint: Color { Color(nsColor: dialColor.nsColor) }

    private var numberStyle: AnyShapeStyle {
        if timer.isFinalMinute { return AnyShapeStyle(tint) }
        if timer.state.isIdle && !timer.state.finished { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(.primary)
    }

    private var parsedCustom: Int? { parseCustomMinutes(customMinutes) }

    private func startCustom() {
        guard let m = parsedCustom else { return }
        timer.start(minutes: Double(m))
        customMinutes = ""
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Status item: left click opens the timer, right click (or Control-click) opens the settings menu.
/// AppKit instead of SwiftUI's MenuBarExtra, which cannot tell the two clicks apart.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let timer = TimerController()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var updates: AnyCancellable?
    private var popoverClosedAt = Date.distantPast
    private let anchor: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .statusBar
        return p
    }()

    private var color: DialColor {
        DialColor(rawValue: UserDefaults.standard.string(forKey: "dialColor") ?? "") ?? .orange
    }
    private var shape: DialShape {
        DialShape(rawValue: UserDefaults.standard.string(forKey: "dialShape") ?? "") ?? .pie
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = NSHostingController(rootView: ControlsView(timer: timer))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self

        // Redraw on every tick and whenever a setting (color, shape) changes.
        updates = timer.objectWillChange.map { _ in () }
            .merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }

    private func refresh() {
        guard let button = item.button else { return }
        let icon = menuBarImage(shape: shape, fraction: timer.fraction, color: color.nsColor,
                                paused: timer.state.isPaused)
        let text = timer.menuBarText
        button.image = statusImage(icon: icon, text: text)
        button.setAccessibilityLabel(text.isEmpty ? "PieTimer" : "PieTimer, \(text)")  // the text is in the image
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            item.menu = settingsMenu()
            sender.performClick(nil)  // shows item.menu under the icon
            item.menu = nil           // so the next left click opens the timer again
        } else if popover.isShown {
            popover.performClose(nil)
        } else if Date().timeIntervalSince(popoverClosedAt) > 0.3 {
            // A click on the icon first closes the transient popover; don't reopen it on the same click.
            NSApp.activate()
            showPopover(below: sender)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Quit from the menu while a timer runs: macOS would still show "Time's up" later.
    func applicationWillTerminate(_ notification: Notification) { timer.reset() }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
        anchor.orderOut(nil)
    }

    /// Anchors the popover to an invisible window over the icon instead of the status item itself:
    /// the item changes width when the text changes, and the popover would follow it sideways.
    private func showPopover(below button: NSStatusBarButton) {
        guard let window = button.window else { return }
        let image = button.cell?.imageRect(forBounds: button.bounds) ?? button.bounds
        let iconRect = NSRect(x: image.minX, y: image.minY, width: min(menuBarIconSize, image.width), height: image.height)
        anchor.setFrame(window.convertToScreen(button.convert(iconRect, to: nil)), display: false)
        anchor.orderFrontRegardless()
        popover.show(relativeTo: anchor.contentView!.bounds, of: anchor.contentView!, preferredEdge: .minY)
    }

    private func settingsMenu() -> NSMenu {
        let menu = NSMenu()

        let colors = NSMenu()
        for c in DialColor.allCases {
            let i = colors.addItem(withTitle: c.name, action: #selector(pickColor), keyEquivalent: "")
            i.target = self
            i.representedObject = c.rawValue
            i.state = c == color ? .on : .off
            i.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
                c.nsColor.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
        }
        menu.addItem(withTitle: "Color", action: nil, keyEquivalent: "").submenu = colors

        let shapes = NSMenu()
        for s in DialShape.allCases {
            let i = shapes.addItem(withTitle: s.name, action: #selector(pickShape), keyEquivalent: "")
            i.target = self
            i.representedObject = s.rawValue
            i.state = s == shape ? .on : .off
            i.image = menuBarImage(shape: s, fraction: 25.0 / 60, color: color.nsColor, paused: false)
        }
        menu.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = shapes

        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: "Check for Updates\u{2026}", action: #selector(checkForUpdates), keyEquivalent: "").target = self

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PieTimer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func pickColor(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: "dialColor")
    }

    @objc private func pickShape(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: "dialShape")
    }

    @objc private func checkForUpdates() { Updater.check() }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("PieTimer: launch-at-login change failed: \(error)")
        }
    }
}
