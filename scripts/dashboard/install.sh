#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
cd "$root"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/Rally Monitor.app"
target="/Applications/Rally Monitor.app"
identifier=com.test.BouncyBall.RallyMonitor
mkdir -p "$app/Contents/"{MacOS,Resources}
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 \
    BouncyBall/Shared/{MatchTransport,Telemetry}.swift scripts/dashboard/{App,Monitor,DashboardView}.swift \
    -o "$app/Contents/MacOS/RallyMonitor"
swift scripts/dashboard/Icon.swift "$temp/Rally.iconset"
iconutil -c icns "$temp/Rally.iconset" -o "$app/Contents/Resources/Rally.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>Rally Monitor</string>
<key>CFBundleIconFile</key><string>Rally.icns</string>
<key>CFBundleExecutable</key><string>RallyMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Find your Vision Pro to view live BouncyBall measurements and control tests.</string>
<key>NSBonjourServices</key><array><string>_bbrallymon._tcp</string></array>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
identity=${RALLY_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/B6H3TK7577/ && !/CSSMERR/ {print $2;exit}')}
[[ -n "$identity" ]] || { echo "Set RALLY_SIGNING_IDENTITY to your Apple Development identity"; exit 1; }
codesign --force --timestamp=none --options runtime --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$target" ]]; then
    [[ $(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist") == "$identifier" ]]
    swift - "$identifier" <<'SWIFT'
import AppKit
let running = NSRunningApplication.runningApplications(withBundleIdentifier:CommandLine.arguments[1])
for app in running { app.terminate() }
let until = Date().addingTimeInterval(15)
while running.contains(where:{ !$0.isTerminated }) {
    if Date()>until { exit(1) }
    RunLoop.current.run(until:Date().addingTimeInterval(0.1))
}
SWIFT
fi
ditto "$app" "$target"
codesign --verify --deep --strict "$target"
diff -qr "$app" "$target"
open -a "$target"
sleep 2
ps -ax -o pid=,command= | grep -F "$target/Contents/MacOS/RallyMonitor" | grep -v 'grep -F'
