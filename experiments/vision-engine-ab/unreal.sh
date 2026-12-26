#!/bin/bash
set -euo pipefail
base=experiments/vision-engine-ab/unreal
for path in "${UE_ROOT:-}" /Users/Shared/Epic\ Games/UE_* "$HOME"/Developer/UnrealEngine* /Applications/UE_*; do
    if [[ -n "$path" && -f "$path/Engine/Build/BatchFiles/RunUAT.sh" ]]; then engine=$path; break; fi
done
if [[ -z "${engine:-}" ]]; then
    echo 'No licensed Unreal build located (Engine/Build/BatchFiles/RunUAT.sh missing)' >&2
    exit 69
fi
project="$PWD/$base/RallyAB.uproject"
python3 "$base/check.py" stage "$2"
if [[ $1 == package ]]; then
    bash "$engine/Engine/Build/BatchFiles/RunUAT.sh" BuildCookRun -project="$project" -platform=VisionOS -clientconfig=Development -build -cook -stage -pak -package -archive -archivedirectory="$PWD/$2/unreal/device" -unattended
else
    bash "$engine/Engine/Build/BatchFiles/Mac/Build.sh" RallyABEditor Mac Development -Project="$project"
    for phase in A B C D; do
        "$engine/Engine/Binaries/Mac/UnrealEditor.app/Contents/MacOS/UnrealEditor" "$project" -game -RenderOffscreen -metal -unattended -Replay -Phase="$phase" -ResX=1920 -ResY=1080 -benchmark -fps=120 -seconds=60 -csvProfile=1 -abslog="$PWD/$2/unreal/$phase.log"
    done
fi
