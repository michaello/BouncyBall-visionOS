#!/bin/bash
set -euo pipefail
out=artifacts/engine-ab/${RUN:?}
app="$HOME/Library/Developer/Xcode/DerivedData/BouncyBall-AB-$RUN/Build/Products/Release-xrsimulator/BouncyBall.app"
id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(x["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "xrOS-27" in k for x in v))')
xcrun simctl bootstatus "$id" -b
bid=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
test "$bid" = com.test.BouncyBall.AB
xcrun simctl terminate "$id" "$bid" 2>/dev/null || true
xcrun simctl install "$id" "$app"
log="$PWD/$out/sim$1.log"
: > "$log"
SIMCTL_CHILD_NSUnbufferedIO=YES xcrun simctl launch --terminate-running-process --stdout="$log" --stderr="$log.err" "$id" "$bid" -rally-test "${2:-neutral}"
for i in {1..60}; do
    if grep -q 'AB authored' "$log"; then break; fi
    sleep 1
done
grep -q 'AB authored true' "$log"
if [[ ${2:-neutral} == -street ]]; then
    grep -q 'street baked=true' "$log"
    grep -q 'AB authored true street true' "$log"
    grep -q 'court finish rubber meshes=' "$log"
fi
sleep 1
xcrun simctl io "$id" recordVideo --force --codec=h264 "$out/rally$1.mov" &
pid=$!
sleep 17
kill -INT "$pid" || true
wait "$pid"
test -s "$out/rally$1.mov"
grep -m20 'AB ' "$log" || tail -5 "$log.err"
for marker in 'authored true' serve- table hit-left reset; do grep -q "$marker" "$log"; done
