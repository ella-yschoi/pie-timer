import Foundation

/// Pure timer logic. Remaining time is derived from `endDate`, so sleep/wake never drifts.
struct TimerState {
    static let dialSeconds: TimeInterval = 60 * 60  // the face is a 60-minute dial
    static let maxSeconds: TimeInterval = 24 * 60 * 60  // also keeps Int(remaining) from trapping

    private(set) var endDate: Date?                 // non-nil while running
    private(set) var pausedRemaining: TimeInterval? // non-nil while paused
    private(set) var finished = false

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isIdle: Bool { !isRunning && !isPaused }

    func remaining(at now: Date) -> TimeInterval {
        if let endDate { return max(0, endDate.timeIntervalSince(now)) }
        return pausedRemaining ?? 0
    }

    /// Share of the 60-minute dial still red (0...1).
    func dialFraction(at now: Date) -> Double {
        min(1, remaining(at: now) / Self.dialSeconds)
    }

    /// Last 60 seconds of a running or paused timer.
    func isFinalMinute(at now: Date) -> Bool {
        let r = remaining(at: now)
        return !isIdle && r > 0 && r <= 60
    }

    mutating func start(seconds: TimeInterval, now: Date) {
        guard seconds > 0, seconds <= Self.maxSeconds else { return }  // also rejects NaN
        endDate = now + seconds
        pausedRemaining = nil
        finished = false
    }

    mutating func pause(now: Date) {
        guard isRunning else { return }
        pausedRemaining = remaining(at: now)
        endDate = nil
    }

    mutating func resume(now: Date) {
        guard let r = pausedRemaining, r > 0 else { return }
        endDate = now + r
        pausedRemaining = nil
    }

    mutating func reset() { self = TimerState() }

    /// Returns true exactly once, on the tick the timer reaches zero.
    mutating func checkFinished(now: Date) -> Bool {
        guard isRunning, remaining(at: now) == 0 else { return false }
        endDate = nil
        finished = true
        return true
    }
}

/// Minutes (1...60) for a drag point on the dial, measured counter-clockwise from 12 o'clock.
/// `dx`/`dy` are offsets from the dial center with y pointing down (screen coordinates).
/// `previous` is the last value of this drag, so the hand stops at 12 instead of wrapping around.
func dialMinutes(dx: Double, dy: Double, previous: Int?) -> Int {
    var degrees = atan2(-dx, -dy) * 180 / .pi
    if degrees < 0 { degrees += 360 }
    let m = Int((degrees / 6).rounded())  // 0...60
    if let p = previous {
        if p >= 45 && m <= 15 { return 60 }
        if p <= 15 && m >= 45 { return 1 }
    }
    return min(60, max(1, m))
}

/// Custom field: whole minutes 1...1440 written with ASCII digits only.
/// Rejects decimals ("1.5"), signs, exponents ("1e2") and hex ("0x1A"), so seconds cannot sneak in.
func parseCustomMinutes(_ text: String) -> Int? {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard !t.isEmpty, t.allSatisfy({ ("0"..."9").contains($0) }),
          let m = Int(t), m >= 1, Double(m) * 60 <= TimerState.maxSeconds else { return nil }
    return m
}

/// Custom field edit filter: keeps `new` only if it is at most 4 ASCII digits, otherwise keeps `old`.
/// Rejecting the whole edit (not stripping characters) means pasting "1.5" never turns into "15".
func acceptMinutesEdit(old: String, new: String) -> String {
    new.count <= 4 && new.allSatisfy({ ("0"..."9").contains($0) }) ? new : old
}

/// Menu bar text: whole minutes rounded up, seconds in the last minute.
func shortLabel(_ remaining: TimeInterval) -> String {
    let s = Int(remaining.rounded(.up))
    return s >= 60 ? "\(Int((Double(s) / 60).rounded(.up)))m" : "\(s)s"
}
