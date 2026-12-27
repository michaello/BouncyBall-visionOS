#!/bin/bash
set -euo pipefail
: "${RUN:?set RUN}"
src=experiments/vision-engine-ab/street
dest=BouncyBall/visionOS
cp "$src"/{ambience.wav,scene.json,wet.png,puddles.png,street-probe.png,city{0,1,2}.bin,atlas{0,1,2}.jpg} "$dest/"
{
 echo '#if os(visionOS)'
 sed 's/import AppKit/import UIKit/;s/NSColor/UIColor/g;s/srgbRed:/red:/' Packages/RealityKitContent/Sources/RallyCapture/Venue.swift
 echo '#endif'
} > "$dest/Street.swift"
dd="$HOME/Library/Developer/Xcode/DerivedData/BouncyBall-AB-$RUN"
xcodebuild -project BouncyBall.xcodeproj -scheme BouncyBall -configuration Release -destination 'generic/platform=visionOS Simulator' -derivedDataPath "$dd" PRODUCT_BUNDLE_IDENTIFIER=com.test.BouncyBall.AB build
