---
name: ui-check
description: Check PieTimer's UI end to end after a change - the timer window never changes size, the menu bar icon never moves while a timer runs, every appearance (pie and cats) draws correctly - then list what needs a human click. Use for "UI check", "run the UI tests", "check all cases", or before pushing a change to Sources/.
---

# PieTimer UI check

Two automated checks, one look at the images, then a short manual list. Report in the user's language.

## 1. Run

```sh
./build.sh check
```

This runs the logic tests, builds the app, then:

- **Window check** (`tools/ui-check/WindowCheck.swift`): renders the timer window offscreen for every appearance x state (idle, running, paused, final minute, 90m, 24h). PASS = one size in all cases. A size change makes the open window jump.
- **Menu bar check** (`tools/ui-check/MenuBarCheck.swift`): launches the app in several states and measures its menu bar item. PASS = one width and right edge while running, narrower when idle. Any width change moves the icon, because the menu bar keeps an item's right edge in place.

The menu bar check quits PieTimer, relaunches it about seven times (the user sees it blink in the menu bar) and reopens `/Applications/PieTimer.app` at the end. Tell the user before running it. It needs Screen Recording permission only for the images; the widths work without it.

A FAIL line names the cases that differ. Find the cause before changing anything; do not loosen the check.

## 2. Look at the images

Read both and check what the numbers cannot:

- `build/ui-check/window.png`: rows Pie, Cat, Cat Face, Sleepy Cat; columns idle, running 25m, paused, final minute, 90m, 24h. Expect: idle shows the resting hand (Pie, Cat) or the face, grey 0:00 and disabled buttons; paused is faded with Resume; the final minute countdown is in the chosen color (no red); 90m and 24h are full; nothing clipped or overlapping; the sleepy eyes are two separate arcs.
- `build/ui-check/menubar.png`: idle, 25m, 11m, 9m, seconds, 9s, 120m. Expect: icon then text, text vertically centered, the cat face readable. If the strip is blank, Screen Recording is off: say so and rely on the widths.

## 3. Ask the user to check by hand

Claude cannot click. List only the items the change could affect:

- Left-click the icon: the window opens under it. Click a preset, then Reset: the window stays in place.
- Right-click (and Control-click) the icon: Color, Appearance, Launch at Login, Check for Updates..., Quit PieTimer. A new choice is checked when the menu opens again.
- Check for Updates...: "up to date" when nothing new on the remote; otherwise "A new version of PieTimer is available" with Update / Later.
- Drag on the dial (pie and cat): sets 1 to 60 minutes.
- Custom field: Hangul and other letters cannot be typed; 0 or 2000 shows red; Start is disabled.
- Let a 1-minute timer run out: one chime and a "Time's up" notification.
- Quit while a timer runs: no "Time's up" notification later.

## 4. Report

PASS/FAIL per check with the key numbers, what the images showed, and the manual list. Say plainly what was not verified.
