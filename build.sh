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
mkdir -p "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"  # regenerate with: swift tools/make-icon.swift
swiftc -O -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/PieTimer"
codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
    pkill -x PieTimer || true
    while pgrep -x PieTimer >/dev/null; do sleep 0.2; done  # `open` fails (-600) while it is still quitting
    rm -rf /Applications/PieTimer.app
    cp -R "$APP" /Applications/
    open /Applications/PieTimer.app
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
    swiftc -O -parse-as-library Sources/App.swift Sources/Shapes.swift Sources/TimerState.swift tools/ui-check/WindowCheck.swift \
        -o "$OUT/PieTimer.app/Contents/MacOS/WindowCheck"
    "$OUT/PieTimer.app/Contents/MacOS/WindowCheck" "$OUT"
    rm -rf "$OUT/PieTimer.app"
    swift tools/ui-check/MenuBarCheck.swift "$APP" "$OUT"
fi
