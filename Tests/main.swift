import Foundation

let t0 = Date(timeIntervalSince1970: 1_000_000)
var s = TimerState()

assert(s.isIdle && s.remaining(at: t0) == 0)

s.start(seconds: 15 * 60, now: t0)
assert(s.isRunning)
assert(s.remaining(at: t0 + 60) == 14 * 60)
assert(abs(s.dialFraction(at: t0) - 0.25) < 1e-9, "15 min = quarter of the dial")

s.pause(now: t0 + 300)
assert(s.isPaused && s.remaining(at: t0 + 9999) == 600, "paused time does not move")

s.resume(now: t0 + 1000)
assert(s.remaining(at: t0 + 1000) == 600)

assert(!s.checkFinished(now: t0 + 1599))
assert(s.checkFinished(now: t0 + 1700), "finishes at/after zero")
assert(!s.checkFinished(now: t0 + 1800), "fires only once")
assert(s.finished && s.remaining(at: t0 + 1800) == 0)

var long = TimerState()
long.start(seconds: 90 * 60, now: t0)
assert(long.dialFraction(at: t0) == 1, "over 60 min caps at full dial")

var bad = TimerState()
for secs in [0, -5, .nan, .infinity, TimerState.maxSeconds + 1] {
    bad.start(seconds: secs, now: t0)
    assert(bad.isIdle, "invalid start \(secs) is ignored")
}
bad.start(seconds: TimerState.maxSeconds, now: t0)
assert(bad.isRunning, "24 hours is allowed")

assert(shortLabel(12 * 60) == "12m")
assert(shortLabel(11 * 60 + 1) == "12m")
assert(shortLabel(60) == "1m")
assert(shortLabel(45) == "45s")
assert(shortLabel(0.2) == "1s")

// Final-minute cue
var f = TimerState()
assert(!f.isFinalMinute(at: t0), "idle is not final minute")
f.start(seconds: 120, now: t0)
assert(!f.isFinalMinute(at: t0 + 59))
assert(f.isFinalMinute(at: t0 + 60))
f.pause(now: t0 + 90)
assert(f.isFinalMinute(at: t0 + 500), "paused in last minute keeps the cue")
f.resume(now: t0 + 500)
_ = f.checkFinished(now: t0 + 600)
assert(!f.isFinalMinute(at: t0 + 600), "finished is not final minute")

// Drag on dial (y points down): counter-clockwise from 12 o'clock
assert(dialMinutes(dx: -10, dy: 0, previous: nil) == 15, "9 o'clock = 15 min")
assert(dialMinutes(dx: 0, dy: 10, previous: nil) == 30, "6 o'clock = 30 min")
assert(dialMinutes(dx: 10, dy: 0, previous: nil) == 45, "3 o'clock = 45 min")
assert(dialMinutes(dx: 0, dy: -10, previous: nil) == 1, "12 o'clock alone = 1 min, never 0")
assert(dialMinutes(dx: 0.5, dy: -10, previous: 58) == 60, "stops at 60, no wrap to 0")
assert(dialMinutes(dx: -1, dy: -10, previous: 59) == 60, "crossing 12 from 59 stays 60")
assert(dialMinutes(dx: 1, dy: -10, previous: 2) == 1, "crossing 12 from 2 stays 1")

// Custom minutes field: whole minutes 1...1440 only
assert(parseCustomMinutes("25") == 25)
assert(parseCustomMinutes(" 25 ") == 25)
assert(parseCustomMinutes("1") == 1)
assert(parseCustomMinutes("1440") == 1440)
assert(parseCustomMinutes("0025") == 25)
for bad in ["", " ", "0", "1441", "-5", "+5", "1.5", "0.5", ".5", "25.", "1,5", "1e2", "0x1A",
            "abc", "5min", "inf", "nan", "\u{FF12}\u{FF15}", "99999999999999999999"] {
    assert(parseCustomMinutes(bad) == nil, "custom \"\(bad)\" must be rejected")
}

// Custom field edits: accept digits only, reject the whole edit otherwise
assert(acceptMinutesEdit(old: "2", new: "25") == "25")
assert(acceptMinutesEdit(old: "25", new: "2") == "2", "deleting is fine")
assert(acceptMinutesEdit(old: "", new: "") == "")
assert(acceptMinutesEdit(old: "1440", new: "14400") == "1440", "max 4 digits")
for bad in ["2a", "2.", "1.5", "-", "+5", " ", "\u{D55C}", "\u{3131}", "\u{FF12}", "5\u{BD84}", "1e2"] {
    assert(acceptMinutesEdit(old: "2", new: bad) == "2", "edit \"\(bad)\" must be rejected")
}

print("All tests passed")
