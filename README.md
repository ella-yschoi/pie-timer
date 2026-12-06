<p align="center">
  <img src="docs/logo.png" width="128" alt="PieTimer logo">
</p>

<h1 align="center">PieTimer</h1>

<p align="center">A visual countdown timer that lives in the macOS menu bar.<br>
See how much time is left at a glance: a colored pie that shrinks on a 60-minute dial.</p>

<p align="center">
  <img src="docs/menubar-idle.png" height="30" alt="Idle">&nbsp;
  <img src="docs/menubar-running.png" height="30" alt="Running, 25 minutes left">&nbsp;
  <img src="docs/menubar-final-minute.png" height="30" alt="Final minute">&nbsp;
  <img src="docs/menubar-done.png" height="30" alt="Done">
</p>

## Features

- **Pie + minutes in the menu bar.** The pie shows remaining time on a 60-minute dial, next to `25m` (seconds in the last minute).
- **Presets and custom time.** 5, 10, 15, 20, 25, 30, 45, 60 minutes, or type whole minutes from 1 to 1440 (24 hours).
- **Drag to set.** Drag on the big dial to pick 1 to 60 minutes, like turning a timer knob.
- **Pause, resume, reset.**
- **Final-minute cue.** In the last 60 seconds the dial and countdown in the window switch to a warning color.
- **Color choice.** System accent, red, orange, green, blue or purple. Remembered between launches.
- **Alarm and notification.** Plays a sound three times and shows a "Time's up" notification when time is up. macOS asks for notification permission the first time you start a timer.
- **Accurate after sleep.** Remaining time is computed from the end time, so closing the lid does not make it drift.
- **Launch at login**, no Dock icon.

## Requirements

- macOS 14 or later
- Xcode **or** just the Command Line Tools (`xcode-select --install`)

## Install

```sh
git clone https://github.com/ella-yschoi/pie-timer.git
cd pie-timer
./build.sh install
```

`build.sh` runs the tests, builds `PieTimer.app`, copies it to `/Applications` and opens it.
Run `./build.sh` without `install` to only build into `build/PieTimer.app`.

## Usage

Click the pie in the menu bar to open the timer.

<p align="center">
  <img src="docs/popover.png" width="306" alt="PieTimer window: dial, countdown, presets, color choice">
</p>

| To do this | Do this |
|---|---|
| Start a timer | Click a preset (`5` to `60`), or type whole minutes (1 to 1440) in **Custom** and press Return or **Start** |
| Set time by hand | Drag on the dial. Counter-clockwise from 12 o'clock: 9 o'clock = 15 min, 6 o'clock = 30 min |
| Pause / resume | **Pause**, then **Resume** |
| Stop | **Reset** |
| Change color | Click a dot next to **Color** |
| Start with your Mac | Turn on **Launch at login** |
| Quit | **Quit** (there is no Dock icon) |

### What the menu bar shows

| Icon | Meaning |
|---|---|
| <img src="docs/menubar-idle.png" height="24" alt=""> | Idle. The hand rests at 12, where the pie will start. |
| <img src="docs/menubar-running.png" height="24" alt=""> | Running. 25 minutes left. |
| <img src="docs/menubar-final-minute.png" height="24" alt=""> | Final minute. Seconds count down. |
| <img src="docs/menubar-done.png" height="24" alt=""> | Time is up. Click **Reset** or start a new timer. |

A faded pie means the timer is paused. Timers longer than 60 minutes show a full pie until less than an hour is left.

### When time is up

PieTimer plays a sound three times and shows a notification, which stays in Notification Center if you were away.

<p align="center">
  <img src="docs/notification.png" width="368" alt="Notification: Time's up. Timer for 1 minute finished.">
</p>

The first time you start a timer, macOS asks whether PieTimer may send notifications. If you chose **Don't Allow**, turn them on in System Settings > Notifications > PieTimer.

### Start from Terminal or Shortcuts

```sh
open -a PieTimer --args -startMinutes 25
```

If PieTimer is already running, quit it first: macOS only passes arguments to a new launch.

## Development

```
Sources/TimerState.swift   timer logic (pure, tested)
Sources/App.swift          menu bar icon, window, colors, drag gesture
Tests/main.swift           assert-based tests, run by build.sh
tools/make-icon.swift      regenerates AppIcon.icns
build.sh                   test + build + optional install
```

- Run tests only: `swiftc Sources/TimerState.swift Tests/main.swift -o build/tests && build/tests`
- Regenerate the app icon: `swift tools/make-icon.swift`

The app is signed ad hoc and not notarized. Building it yourself with `build.sh` runs without warnings; a prebuilt copy downloaded from elsewhere would need to be allowed once in System Settings > Privacy & Security.

## License

[MIT](LICENSE) (c) 2026 ella-yschoi
