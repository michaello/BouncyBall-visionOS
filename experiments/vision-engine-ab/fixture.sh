#!/bin/bash
set -euo pipefail
out=$1
src=experiments/vision-engine-ab
mkdir -p "$out/bin"
swiftc -emit-library -emit-module -module-name BouncyBallCore Packages/BouncyBallCore/Sources/BouncyBallCore/*.swift -emit-module-path "$out/bin/BouncyBallCore.swiftmodule" -o "$out/bin/libBouncyBallCore.dylib"
swiftc -I "$out/bin" -L "$out/bin" -lBouncyBallCore BouncyBall/Physics/TableTennisPhysicsController*.swift BouncyBall/Shared/{LocalMatch,TableTennisRallyPlanner}.swift "$src/Fixture.swift" -o "$out/bin/fixture"
"$out/bin/fixture" > "$out/rally.jsonl"
"$out/bin/fixture" | cmp - "$out/rally.jsonl"
shasum -a 256 "$out/rally.jsonl"
