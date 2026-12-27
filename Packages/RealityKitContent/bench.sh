#!/bin/bash
# Run from the experiment root with a fresh run ID and a verified rally fixture.
set -euo pipefail
run=${1:?supply run ID}
[[ "$run" =~ ^[A-Za-z0-9_-]+$ ]]
root="artifacts/engine-ab/$run"
out="$root/realitykit"
package=Packages/RealityKitContent
street=experiments/vision-engine-ab/street
mkdir -p "$out"
df -g / .
pmset -g batt
sysctl -n machdep.cpu.brand_string
xcodebuild -version
test -s "$root/rally.jsonl"
test -s "$street/scene.json"
scratch="$root/bin/capture-build"
if [[ -e "$scratch" ]]; then scratch="$scratch-$(date +%s)"; fi
for label in cold warm; do
    /usr/bin/time -l swift build --package-path "$package" --scratch-path "$PWD/$scratch" \
        --product RallyCapture -c release 2>&1 | tee "$out/$label.log"
done
exe="$scratch/release/RallyCapture"
assets=("$street/scene.json" "$street/ambience.wav")
if [[ -f "$street/city0.bin" ]]; then
    if [[ -f "$street/puddles.png" ]]; then assets+=("$street/puddles.png"); fi
    if [[ -f "$street/street-probe.png" ]]; then assets+=("$street/street-probe.png"); fi
    for i in 0 1 2; do assets+=("$street/city$i.bin" "$street/atlas$i.jpg"); done
else
    assets+=("$street/wet.png")
fi
du -skL "$exe" "$scratch"/release/*.bundle "${assets[@]}" > "$out/sizeKiB.txt"
/usr/bin/time -l "$exe" "$root" "$street" 2>&1 | tee "$out/capture.log"
python3 "$package/check_capture.py" "$root" "$street"
