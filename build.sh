#!/bin/zsh
# Builds build/BatteryBro.app (./build.sh), runs the tests (./build.sh test)
# or draws the interface with sample data to build/*.png (./build.sh preview).
set -eu
cd "$(dirname "$0")"
mkdir -p build
case "${1:-}" in
test)
    swiftc -o build/tests Sources/{Battery,Estimates,Alerts}.swift Tests/main.swift
    exec build/tests
    ;;
preview)
    swiftc -o build/preview Sources/{Battery,Estimates,Alerts,Icons,MenuBarTitle,Preferences,PanelView,Statistics}.swift Preview/main.swift
    exec build/preview build
    ;;
esac
app=build/BatteryBro.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -O -target "$(uname -m)-apple-macos13.0" -o "$app/Contents/MacOS/BatteryBro" Sources/*.swift
# An ad-hoc signature identifies one exact build. macOS remembers that for "Open at Login" and
# refuses every later build, so identify the app by its bundle identifier instead.
codesign --force --sign - -r="designated => identifier \"$(plutil -extract CFBundleIdentifier raw Info.plist)\"" "$app"
echo "Built $app"
