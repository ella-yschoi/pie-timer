#!/bin/sh
# Builds PieTimer.app with Command Line Tools only (no Xcode). Usage: ./build.sh [install | check]
set -eu
cd "$(dirname "$0")"
mkdir -p build

# Logic tests first (asserts need a non -O build).
swiftc Sources/TimerState.swift Tests/main.swift -o build/tests
./build/tests

APP=build/PieTimer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
# For "Check for Updates...": this clone's folder and the commit being built.
plutil -insert PieTimerSourceDir -string "$(pwd)" "$APP/Contents/Info.plist"
plutil -insert PieTimerCommit -string "$(git rev-parse HEAD 2>/dev/null || true)" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"  # regenerate with: swift tools/make-icon.swift
swiftc -O -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/PieTimer"
codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
    # -a: Check for Updates runs this script from PieTimer, and pkill/pgrep skip their own ancestors by default.
    pkill -a -x PieTimer || true
    while pgrep -a -x PieTimer >/dev/null; do sleep 0.2; done
    rm -rf /Applications/PieTimer.app
    cp -R "$APP" /Applications/
    # `open` can still fail (-600) for a moment after the old app quits.
    for _ in 1 2 3 4 5; do open /Applications/PieTimer.app && break; sleep 1; done
    echo "Installed to /Applications"
fi

if [ "${1:-}" = "check" ]; then
    # UI checks (see .claude/skills/ui-check): the window never changes size, the menu bar item
    # never changes width while running. The window check runs inside a copy of the app bundle,
    # so notifications work without touching build/PieTimer.app's signature.
    OUT=build/ui-check
    rm -rf "$OUT"
    mkdir -p "$OUT"
    cp -R "$APP" "$OUT/"
    swiftc -O -parse-as-library $(ls Sources/*.swift | grep -v Main.swift) tools/ui-check/WindowCheck.swift \
        -o "$OUT/PieTimer.app/Contents/MacOS/WindowCheck"
    "$OUT/PieTimer.app/Contents/MacOS/WindowCheck" "$OUT"
    rm -rf "$OUT/PieTimer.app"
    swift tools/ui-check/MenuBarCheck.swift "$APP" "$OUT"
fi
