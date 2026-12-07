#!/bin/sh
# Builds PieTimer.app with Command Line Tools only (no Xcode). Usage: ./build.sh [install]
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
