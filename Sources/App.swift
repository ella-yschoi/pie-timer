import AppKit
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

        // `open -a PieTimer --args -startMinutes 25` starts a timer from Terminal or Shortcuts.
        // Read launch arguments only, so a value saved with `defaults write` cannot start one on every launch.
        let args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let m = Double("\(args["startMinutes"] ?? "")") { start(minutes: m) }
    }

    private func tick() {
        now = Date()
        if state.checkFinished(now: now) { playAlarm() }
    }

    private func playAlarm() {
        // Ring three times so it is hard to miss.
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.2) {
                NSSound(named: "Glass")?.play()
            }
        }
    }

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

enum DialColor: String, CaseIterable, Identifiable {
    case accent, red, orange, green, blue, purple
    var id: String { rawValue }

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

    /// Final-minute color; must differ from the chosen color to be noticed.
    var warningColor: NSColor { self == .orange ? .systemRed : .systemOrange }

    func tint(warning: Bool) -> NSColor { warning ? warningColor : nsColor }

    var name: String { self == .accent ? "System accent" : rawValue.capitalized }
}

/// Menu bar icon: colored sector from 12 o'clock, counter-clockwise, on a 60-minute dial.
func pieImage(fraction: Double, diameter: CGFloat, color: NSColor, paused: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
        let inset = rect.insetBy(dx: 1, dy: 1)
        let center = NSPoint(x: rect.midX, y: rect.midY)

        if fraction > 0 {
            let sector = NSBezierPath()
            sector.move(to: center)
            sector.appendArc(withCenter: center, radius: inset.width / 2 - 1.5,
                             startAngle: 90, endAngle: 90 + 360 * fraction, clockwise: false)
            sector.close()
            color.withAlphaComponent(paused ? 0.45 : 1).setFill()
            sector.fill()
        } else {
            // Idle/done: a hand resting at 12, where the sector will start.
            let s = diameter / 16
            let hand = NSBezierPath()
            hand.move(to: center)
            hand.line(to: NSPoint(x: center.x, y: center.y + 5 * s))
            hand.lineWidth = 1.6 * s
            hand.lineCapStyle = .round
            color.setStroke()
            hand.stroke()
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: center.x - 1.4 * s, y: center.y - 1.4 * s,
                                        width: 2.8 * s, height: 2.8 * s)).fill()
        }

        let ring = NSBezierPath(ovalIn: inset)
        ring.lineWidth = 1.2
        NSColor.labelColor.withAlphaComponent(0.75).setStroke()
        ring.stroke()
        return true
    }
    image.isTemplate = false  // keep the chosen color
    return image
}

/// Popover dial sector; animatable so it sweeps smoothly between ticks.
struct PieSlice: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        guard fraction > 0 else { return p }
        p.move(to: c)
        // SwiftUI's y axis points down, so counter-clockwise on screen is clockwise: true.
        p.addArc(center: c, radius: min(rect.width, rect.height) / 2,
                 startAngle: .degrees(-90), endAngle: .degrees(-90 - 360 * fraction), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// Big dial; drag on it to set 1 to 60 minutes like turning a timer knob.
struct Dial: View {
    let fraction: Double
    let color: Color
    let paused: Bool
    let onSet: (Int) -> Void

    @State private var dragMinutes: Int?
    private let size: CGFloat = 132

    var body: some View {
        ZStack {
            Circle().fill(.quaternary.opacity(0.5))
            PieSlice(fraction: fraction)
                .fill(color.opacity(paused ? 0.45 : 1))
                .padding(6)
                // Follow the pointer directly while dragging; sweep smoothly otherwise.
                .animation(dragMinutes == nil ? .linear(duration: 1) : nil, value: fraction)
            if fraction == 0 {
                // Same resting hand as the menu bar icon.
                Capsule().fill(color).frame(width: 3, height: size * 0.32)
                    .offset(y: -size * 0.16)
                Circle().fill(color).frame(width: 9, height: 9)
            }
            Circle().strokeBorder(.tertiary, lineWidth: 1)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let m = dialMinutes(dx: g.location.x - size / 2, dy: g.location.y - size / 2,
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
}

struct ColorPickerRow: View {
    @Binding var selection: DialColor

    var body: some View {
        HStack(spacing: 8) {
            ForEach(DialColor.allCases) { c in
                Button { selection = c } label: {
                    Circle()
                        .fill(Color(nsColor: c.nsColor))
                        .frame(width: 14, height: 14)
                        .padding(3)
                        .overlay(Circle().strokeBorder(.secondary, lineWidth: selection == c ? 1.5 : 0))
                }
                .buttonStyle(.plain)
                .help(c.name)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(selection == c ? .isSelected : [])
            }
        }
    }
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
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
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
        // The menu bar window focuses its first text field whenever it opens; start with nothing focused.
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
        ) { [weak window] _ in
            DispatchQueue.main.async { window?.makeFirstResponder(nil) }
        }
    }
}

struct ControlsView: View {
    @ObservedObject var timer: TimerController
    @AppStorage("dialColor") private var dialColor: DialColor = .accent
    @State private var customMinutes = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let presets: [Double] = [5, 10, 15, 20, 25, 30, 45, 60]

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Dial(fraction: timer.fraction, color: tint, paused: timer.state.isPaused) { m in
                    timer.start(minutes: Double(m))
                }
                Text(timer.state.finished ? "Done" : clock(timer.remaining))
                    .font(.system(size: 40, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(numberStyle)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.default, value: Int(timer.remaining.rounded(.up)))
            }
            .padding(.top, 4)

            // Always present (only disabled): showing/hiding it resizes the menu bar window and makes it jump.
            HStack(spacing: 8) {
                Button {
                    timer.state.isPaused ? timer.resume() : timer.pause()
                } label: {
                    Text(timer.state.isPaused ? "Resume" : "Pause").frame(minWidth: 64)
                }
                .buttonStyle(.borderedProminent)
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
                    MinutesField(text: $customMinutes, placeholder: "Custom (1-1440)",
                                 invalid: !customMinutes.isEmpty && parsedCustom == nil,
                                 onSubmit: startCustom)
                    Button("Start", action: startCustom)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .disabled(parsedCustom == nil)
                }
            }

            HStack {
                Text("Color")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ColorPickerRow(selection: $dialColor)
            }

            Divider()

            HStack {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 260)
    }

    private var tint: Color { Color(nsColor: dialColor.tint(warning: timer.isFinalMinute)) }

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

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("PieTimer: launch-at-login change failed: \(error)")
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

@main
struct PieTimerApp: App {
    @StateObject private var timer = TimerController()
    @AppStorage("dialColor") private var dialColor: DialColor = .accent

    var body: some Scene {
        MenuBarExtra {
            ControlsView(timer: timer)
        } label: {
            // Image + Text: macOS shows both side by side in the status item.
            Image(nsImage: pieImage(fraction: timer.fraction, diameter: 16,
                                    color: dialColor.nsColor,
                                    paused: timer.state.isPaused))
            Text(timer.menuBarText)
        }
        .menuBarExtraStyle(.window)
    }
}
