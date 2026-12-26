#!/bin/bash
set -euo pipefail
out=artifacts/engine-ab/${RUN:?}
app="$HOME/Library/Developer/Xcode/DerivedData/BouncyBall-AB-$RUN/Build/Products/Release-xrsimulator/BouncyBall.app"
id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(x["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "xrOS-27" in k for x in v))')
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" "$app"
bid=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
test "$bid" = com.test.BouncyBall.AB
log="$PWD/$out/sim$1.log"
: > "$log"
SIMCTL_CHILD_NSUnbufferedIO=YES xcrun simctl launch --terminate-running-process --stdout="$log" --stderr="$log.err" "$id" "$bid" -rally-test "${2:-neutral}"
xcrun simctl io "$id" recordVideo --force --codec=h264 "$out/rally$1.mov" &
pid=$!
sleep 17
kill -INT "$pid" || true
wait "$pid" || true
grep -m20 'AB ' "$log" || tail -5 "$log.err"
for marker in 'authored true' serve- table hit-left reset; do grep -q "$marker" "$log"; done
