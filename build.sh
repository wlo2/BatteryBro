#!/bin/zsh
# Builds build/BatteryBro.app (./build.sh), runs the tests (./build.sh test)
# draws the interface with sample data to build/*.png (./build.sh preview), makes
# build/BatteryBro.zip for a release (./build.sh release) or compiles the app icon after a
# change to Icon/AppIcon.icon (./build.sh icon).
set -eu
cd "$(dirname "$0")"
mkdir -p build
case "${1:-}" in
test)
    swiftc -o build/tests Sources/{Battery,Estimates,Alerts,HistoryStore,Preferences}.swift Tests/main.swift
    exec build/tests
    ;;
preview)
    swiftc -o build/preview Sources/{Battery,Estimates,Alerts,Icons,MenuBarTitle,Preferences,PanelView,Statistics}.swift Preview/main.swift
    exec build/preview build
    ;;
icon)
    # Needs all of Xcode, so the results are kept in the repository: Assets.car for macOS 26
    # and later, AppIcon.icns for earlier versions.
    exec xcrun actool Icon/AppIcon.icon --compile Icon --app-icon AppIcon --platform macosx --target-device mac \
        --minimum-deployment-target 13.0 --output-partial-info-plist build/icon.plist --errors --warnings
    ;;
esac
app=build/BatteryBro.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Icon/{Assets.car,AppIcon.icns} "$app/Contents/Resources/"
swiftc -O -target arm64-apple-macos13.0 -o "$app/Contents/MacOS/BatteryBro" Sources/*.swift
# An ad-hoc signature identifies one exact build. macOS remembers that for "Open at Login" and
# refuses every later build, so identify the app by its bundle identifier instead.
codesign --force --sign - -r="designated => identifier \"$(plutil -extract CFBundleIdentifier raw Info.plist)\"" "$app"
echo "Built $app"
if [[ "${1:-}" == release ]]; then
    rm -f build/BatteryBro.zip
    ditto -c -k --keepParent "$app" build/BatteryBro.zip
    echo "Built build/BatteryBro.zip"
fi
