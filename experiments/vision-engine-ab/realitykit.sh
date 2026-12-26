#!/bin/bash
set -euo pipefail
if [[ $1 == bench ]]; then
    bash Packages/RealityKitContent/bench.sh "${2##*/}"
else
    RUN="${2##*/}" bash experiments/vision-engine-ab/vision.sh
fi
