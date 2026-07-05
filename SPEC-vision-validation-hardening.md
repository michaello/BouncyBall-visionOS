# BouncyBall Vision Pro Validation Hardening Spec

Status: approved defaults on 2026-06-24. This spec builds on the completed simulator-first validation loop and raises it into a harder-to-fool quality gate for Vision Pro table-tennis paddle gameplay, rendering, and trace analysis.

## Goal

Upgrade the existing BouncyBall visionOS validation loop so a passing run proves more than event existence. The hardened loop must verify rendered scene quality, deterministic build/runtime selection, natural simulated paddle contact through the frame loop, trace durability, hand stream quality, visual quality evidence, regression drift, and project hygiene.

The deliverable is an upgraded validation command and app support hooks that produce machine-readable proof artifacts and annotated screenshot proof while remaining simulator-first. Physical Vision Pro remains an extension path, not a required pass gate.

## Approved Defaults

- Keep the completed `SPEC.md` and `GOAL.md` intact.
- Create this separate hardening spec plus `GOAL-vision-validation-hardening.md`.
- Include all audit items as required done criteria.
- Save annotated proof images with bounding boxes and labels.
- Do not auto-update baselines. Baseline writes require an explicit `--update-baseline` flag.

## Non-Goals

- Do not rebuild table-tennis gameplay or replace the existing physics engine.
- Do not require physical Vision Pro hardware for completion.
- Do not make the runner self-edit production code.
- Do not hide failed attempts or only report the final passing run.
- Do not replace trace JSONL compatibility. Add optional fields and companion analysis files.
- Do not create CI, scheduling, or unattended infrastructure in this pass.
- Do not accept app-emitted checkpoints as the only proof for rendered visual correctness.

## User-Visible Behavior

The main command remains:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
```

Default behavior after hardening:

1. Select Xcode and visionOS runtime deterministically and record the exact build matrix.
2. Build primary, stable, and beta paths when available, failing when an available required build fails.
3. Launch the Vision Pro simulator app with validation flags.
4. Run the deterministic validation suite.
5. Wait for a trace flush marker before copying trace data.
6. Capture startup and diagnostics screenshots.
7. Analyze screenshots for table, paddle, ball, diagnostics panel, overlap, contrast, and visible scene quality.
8. Produce annotated proof images.
9. Analyze trace metrics for sample interval, jitter, smoothing effect, prediction capability, hit/reject behavior, and physics bounds.
10. Run natural simulated swing contact through the frame loop in addition to forced detector cases.
11. Compare metrics to a checked-in or generated baseline without updating it unless `--update-baseline` is passed.
12. Write stable JSON and Markdown outputs and return nonzero on any failed gate.

## Required Artifact Contract

Every hardened run writes the existing artifact bundle plus:

```text
artifacts/vision-validation/YYYY-MM-DD-HH-MM-SS/
  run.json
  app.log
  hand-trace.jsonl
  analysis.json
  summary.md
  baseline-comparison.json
  screenshots/
    startup.png
    diagnostics.png
    startup-annotated.png
    diagnostics-annotated.png
  raw/
    xcodebuild.log
    xcodebuild-stable.log
    xcodebuild-beta.log
    simctl.log
    simulators.json
  proof/
    visual-analysis.json
    trace-quality.json
    natural-swing-contact.json
```

Repeat runs preserve each attempt and write aggregate comparison data:

```text
artifacts/vision-validation/YYYY-MM-DD-HH-MM-SS/
  aggregate.json
  summary.md
  attempts/
    001/
      ...
```

## Required Gates

All gates are required in simulator mode:

1. Startup: app launches, emits `sessionStart`, and app log has no termination crash signature.
2. Build matrix: primary build passes; stable and beta builds pass when their Xcode/runtime paths are available; exact commands and exit codes are recorded.
3. Runtime selection: `run.json` records selected Xcode app, developer dir, simulator UDID, simulator OS/runtime, and destination string.
4. Trace durability: the app emits a validation trace flush marker, runner waits for it, and copied `hand-trace.jsonl` contains that marker.
5. Scene image proof: screenshot analysis confirms the table, ball, paddle, and diagnostics panel are visible in the diagnostics screenshot.
6. UI quality proof: screenshot analysis reports panel bounds, overlap checks, readable contrast proxy, and annotated proof images.
7. Natural contact: a simulated swing causes at least one contact through the normal frame loop, not only by directly calling the hit detector.
8. Forced hit/reject coverage: forced contact and forced reject still run and export accepted hit plus reject reason counts.
9. Hand stream quality: raw, hit, and render streams exist and report sample interval p95/max, raw-to-hit, raw-to-render, render jitter reduction, filter alpha, and prediction capability state.
10. Physics bounds: ball speed, spin, apex, contact counts, NaN/infinite state, and out-of-bounds state remain inside configured limits.
11. Visual quality evidence: diagnostics strings and screenshot analysis agree that authored table, paddle, ball, shadow/projection status, and diagnostic mode are present.
12. Regression baseline: `baseline-comparison.json` compares current metrics to baseline thresholds and fails on meaningful drift. Baseline updates require `--update-baseline`.
13. Project hygiene: `.bak` Swift files are not copied into the app bundle as resources and are removed from the Xcode project resource phase if present.
14. Code organization: validation scenario Swift code is moved out of `TableTennisExperienceSceneLifecycle.swift` into a focused validation scenario file.
15. Repeat mode: `--repeat 2` produces two complete attempt bundles and aggregate pass/fail without hiding failures.
16. Device hook: `--run-mode device` still returns an explicit blocked artifact when no physical Vision Pro path is implemented or available.

## Likely Files

Read these first:

- `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh`
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_validation_analyze.py`
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceModel.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSceneLifecycle.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceLoopAndRally.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSimulatedHand.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandInput.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandHitDetection.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHitMath.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStore.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStoreRecording.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPaddleFactory.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPhysicsDiagnosticsTabs.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisControlsOrnament.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisSceneView.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj/project.pbxproj`

Discovery commands:

```bash
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short
/opt/homebrew/bin/rg -n "validation|sim-hand|sim-hand-swing|visual-proof|traceFlush|flush|handPose|handHit|handHitReject|xcodebuild-stable|xcodebuild-beta" /Users/mike/Developer/test-projects/BouncyBall
/opt/homebrew/bin/rg -n "\\.bak|PBXResourcesBuildPhase|ContentView_iOS_old|ARViewContainer|ContentView_iOS_simple" /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj/project.pbxproj /Users/mike/Developer/test-projects/BouncyBall/BouncyBall-iPad /Users/mike/Developer/test-projects/BouncyBall/BouncyBall-iOS /Users/mike/Developer/test-projects/BouncyBall/BouncyBall
/usr/bin/xcodebuild -list -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj
/usr/bin/xcrun simctl list devices available
/bin/ls -d /Applications/Xcode*.app 2>/dev/null
```

## Architecture Notes

### Runner

The runner should remain the single entry point. Add deterministic runtime selection, build matrix reporting, baseline flags, and proof artifact wiring.

New suggested options:

```bash
--update-baseline
--baseline PATH
--skip-optional-builds
--proof-detail normal|strict
```

Default should be strict enough to fail real regressions but stable enough not to fail on minor simulator variance.

### Analyzer

The analyzer can stay in `vision_validation_analyze.py` or be split into helper modules under `scripts/`. It must emit `analysis.json`, `visual-analysis.json`, `trace-quality.json`, `natural-swing-contact.json`, `baseline-comparison.json`, and annotated PNGs.

Use Python libraries available locally when possible. If Pillow is unavailable, the implementation must either add a small dependency-free PNG strategy or report a concrete blocker and use a fallback that still verifies screenshot dimensions and nonblank regions.

### App Hooks

Keep hooks narrow and gated by `--validation-suite` or `BOUNCYBALL_VALIDATION_SUITE=1`.

Required hook additions:

- trace flush marker written synchronously enough for the runner to wait on it
- natural simulated swing contact marker emitted only after a normal frame-loop hit
- validation scenario moved into its own Swift file
- validation checkpoint notes include enough structured key-value data for image/trace correlation

### Baselines

Store baseline data in a repo-local path such as:

```text
scripts/vision_validation_baseline.json
```

The baseline must not change unless the runner is invoked with `--update-baseline`. Normal validation compares against it and writes `baseline-comparison.json`.

## Verification

Minimum commands:

```bash
/bin/zsh -n /Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
/usr/bin/python3 -m py_compile /Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py /Users/mike/Developer/test-projects/BouncyBall/scripts/vision_validation_analyze.py
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall diff --check
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --repeat 2
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --run-mode device --out /tmp/bouncyball-validation-device-hook
```

Artifact verification:

```bash
ARTIFACT_DIR=/Users/mike/Developer/test-projects/BouncyBall/artifacts/vision-validation/<timestamp>
/bin/test -s "$ARTIFACT_DIR/analysis.json"
/bin/test -s "$ARTIFACT_DIR/baseline-comparison.json"
/bin/test -s "$ARTIFACT_DIR/proof/visual-analysis.json"
/bin/test -s "$ARTIFACT_DIR/proof/trace-quality.json"
/bin/test -s "$ARTIFACT_DIR/proof/natural-swing-contact.json"
/bin/test -s "$ARTIFACT_DIR/screenshots/startup-annotated.png"
/bin/test -s "$ARTIFACT_DIR/screenshots/diagnostics-annotated.png"
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/analysis.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/baseline-comparison.json" >/dev/null
```

Build verification:

```bash
/usr/bin/xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj -scheme BouncyBall -configuration Debug -destination 'platform=visionOS Simulator,name=Apple Vision Pro' -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Stable build
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer /usr/bin/xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj -scheme BouncyBall -configuration Debug -destination 'platform=visionOS Simulator,name=Apple Vision Pro,OS=27.0' -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Beta build
```

## Risks

- Pixel-based screenshot analysis can be brittle. Use coarse region checks, object color/material heuristics, annotated evidence, and trace correlation instead of exact pixel-perfect thresholds.
- Simulator rendering may vary by runtime. Store runtime details and use thresholds with p95/max ranges.
- Natural contact can be flaky if the synthetic hand path and ball timing are too tight. Use deterministic app-side scheduling and explicit markers, but do not bypass the frame loop.
- The worktree is dirty. Preserve unrelated changes and avoid sweeping project rewrites.
