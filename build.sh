#!/bin/zsh
# Builds build/BatteryBro.app (./build.sh), runs the tests (./build.sh test)
# draws the interface with sample data to build/*.png (./build.sh preview) or makes
# build/BatteryBro.zip for Apple silicon and Intel (./build.sh release).
set -eu
cd "$(dirname "$0")"
mkdir -p build
case "${1:-}" in
test)
    swiftc -o build/tests Sources/{Battery,Estimates,Alerts,HistoryStore}.swift Tests/main.swift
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
rm -f build/BatteryBro-*  # So a failed build is not hidden by an old one.
archs=("$(uname -m)")
[[ "${1:-}" == release ]] && archs=(arm64 x86_64)
for arch in $archs; do
    swiftc -O -target "$arch-apple-macos13.0" -o "build/BatteryBro-$arch" Sources/*.swift &
done
wait
lipo -create -output "$app/Contents/MacOS/BatteryBro" build/BatteryBro-$^archs
# An ad-hoc signature identifies one exact build. macOS remembers that for "Open at Login" and
# refuses every later build, so identify the app by its bundle identifier instead.
codesign --force --sign - -r="designated => identifier \"$(plutil -extract CFBundleIdentifier raw Info.plist)\"" "$app"
echo "Built $app"
if [[ "${1:-}" == release ]]; then
    rm -f build/BatteryBro.zip
    ditto -c -k --keepParent "$app" build/BatteryBro.zip
    echo "Built build/BatteryBro.zip"
fi
