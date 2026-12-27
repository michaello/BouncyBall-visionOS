#!/bin/bash
set -euo pipefail
base=experiments/vision-engine-ab/unreal
for path in "${UE_ROOT:-}" "$PWD/../install/UE_5.9" /Users/Shared/Epic\ Games/UE_* "$HOME"/Developer/UnrealEngine* /Applications/UE_*; do
    if [[ -n "$path" && -f "$path/Engine/Build/BatchFiles/RunUAT.sh" ]]; then engine=$path; break; fi
done
if [[ -z "${engine:-}" ]]; then
    echo 'No licensed Unreal build located (Engine/Build/BatchFiles/RunUAT.sh missing)' >&2
    exit 69
fi
project="$PWD/$base/RallyAB.uproject"
python3 "$base/check.py" stage "$2"
if [[ $1 == package ]]; then
    # Build a device archive without requesting a new identifier or provisioning profile.
    export XCODE_XCCONFIG_FILE="$PWD/$2/unreal/unsigned.xcconfig"
    printf '%s\n' 'CODE_SIGNING_ALLOWED = NO' 'CODE_SIGNING_REQUIRED = NO' > "$XCODE_XCCONFIG_FILE"
    bash "$engine/Engine/Build/BatchFiles/RunUAT.sh" BuildCookRun -project="$project" -platform=VisionOS -clientconfig=Development -ubtargs="-NoDebugInfo -MaxParallelActions=8" -build -cook -stage -pak -package -archive -archivedirectory="$PWD/$2/unreal/device" -unattended
else
    dest="$PWD/$2/unreal"
    app="$engine/Engine/Binaries/Mac/UnrealEditor.app"
    if [[ ${AB_BUILT:-0} != 1 ]]; then
        /usr/bin/time -l bash "$engine/Engine/Build/BatchFiles/Mac/Build.sh" RallyABEditor Mac Development -Project="$project" -architecture=arm64 -NoDebugInfo -NoUBA -MaxParallelActions=8
    fi
    test -x "$app/Contents/MacOS/UnrealEditor"
    for phase in ${AB_PHASES:-grey A B C D}; do
        for camera in player sideline low; do
            if [[ "$phase" == grey && "$camera" != player ]]; then continue; fi
            label="$dest/$phase-$camera"
            # Discrete replays jump 250 ms. Old occlusion queries can hide a ball
            # that has already emerged from behind the table on the next sample.
            mode=(-Replay "-Phase=$phase" "-ExecCmds=r.AllowOcclusionQueries 0")
            if [[ "$phase" == grey ]]; then mode=(-Scripted -Phase=A); fi
            open -n -g -W -a "$app" --args "$project" -game -RenderOffscreen -metal -unattended -NoSplash -NoSoundStartup -NoLiveCoding -NoVSync -ResX=1920 -ResY=1080 -ForceRes -Windowed "${mode[@]}" "-View=$camera" "-CaptureBase=$label" "-abslog=$label.log"
            for t in 5 30 55; do test -s "$label-$t.png"; done
            if [[ "$phase" == grey ]]; then
                for e in serve bounce return reset; do grep -m1 "rally $e" "$label.log"; done
            else
                test "$(wc -l < "$label.csv")" -eq 240
            fi
        done
    done
fi
