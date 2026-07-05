# BouncyBall Vision Pro Validation Loop Spec

Status: confirmed spec. The Q&A interview at `/Users/mike/stuff/qna/2026-06-24-124848-bouncyball` confirmed the runner shape, platform scope, scenario depth, repeat behavior, failure policy, artifact contract, and required validation gates on 2026-06-24.

## Goal

Build one repeatable validation path for the BouncyBall visionOS table-tennis app.

The path should start from the app startup flow, run deterministic simulator scenarios, collect the data needed to judge paddle quality, controls, physics, hand pose streams, visual diagnostics, and logs, export stable JSON artifacts, and support repeat runs that an agent can analyze and use to improve the app.

The first implementation is simulator-first with explicit Vision Pro device hooks. Simulator validation must be deterministic and useful without wearing Vision Pro. Real Vision Pro capture is defined as an extension path so real hand scan quality and ARKit hand data can be collected when a device is connected.

## Confirmed Decisions

- Runner entry point: one shell command.
- First platform scope: simulator first, with device hooks.
- Scenario depth: full core suite.
- Repeat behavior: run once by default plus repeat-count support.
- Failure policy: the runner itself is read-only; an agent may patch code after reading the report and rerun.
- Artifact contract: full timestamped bundle.
- Version-one validation gates: all listed gates are required.

## Non-Goals

- Do not make the validation runner self-edit production code.
- Do not require a physical Vision Pro for version one.
- Do not make the simulator path depend on real hand tracking, real phone motion, or external hardware.
- Do not replace the existing game simulation, hand tracking pipeline, or trace schema just to satisfy the validator.
- Do not build a CI service, scheduler, or nightly infrastructure in version one.
- Do not hide failures by only reporting the final successful attempt. Repeat runs must preserve failed attempts.
- Do not delete or rewrite existing hand trace data outside the run artifact directory.

## User-Visible Behavior

The user or an agent runs one command:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
```

Default behavior:

1. Discover Xcode, Xcode beta, available visionOS simulators, scheme, bundle identifier, and derived data path.
2. Build the `BouncyBall` visionOS scheme.
3. Launch the app in the selected Vision Pro simulator with validation launch flags.
4. Drive the app through a full core validation suite.
5. Collect app logs, validation events, hand traces, screenshots, raw command logs, and structured metrics.
6. Write a timestamped artifact bundle under `artifacts/vision-validation/`.
7. Exit successfully only when all required gates pass.

Repeat behavior:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --repeat 5
```

Repeat mode writes one sub-run artifact folder per attempt plus an aggregate summary. If any required gate fails in any attempt, the aggregate result fails and reports which attempt failed.

## Required Artifact Contract

Every run writes:

```text
artifacts/vision-validation/YYYY-MM-DD-HH-MM-SS/
  run.json
  app.log
  hand-trace.jsonl
  analysis.json
  summary.md
  screenshots/
    startup.png
    diagnostics.png
  raw/
    xcodebuild.log
    simctl.log
```

Repeat runs write:

```text
artifacts/vision-validation/YYYY-MM-DD-HH-MM-SS/
  aggregate.json
  summary.md
  attempts/
    001/
      run.json
      app.log
      hand-trace.jsonl
      analysis.json
      summary.md
      screenshots/
      raw/
    002/
      ...
```

Optional screen recording is allowed later, but it is not required for version one.

## Required Gates

All version-one gates are required:

1. App startup and no crash.
2. Table scene visible.
3. Controls and diagnostics reachable.
4. Hand pose raw, hit, and render traces are recorded in simulator using synthetic or replayed hand input.
5. Paddle hit and reject reasons are exported.
6. Physics bounds are checked for speed, spin, apex, and contact counts.
7. Visual quality and shadow diagnostics are exported.
8. A machine-readable JSON summary is generated.

## Scenario Suite

The first implementation should run the full core suite:

```text
launch app
  -> verify table scene
  -> open diagnostics
  -> switch modes: Auto, Hand, Phone Held, Phone
  -> enable simulated hand swing
  -> collect raw, hit, render traces
  -> force ball contact cases
  -> analyze hit and reject reasons
  -> check ball speed, spin, apex bounds
  -> export report
```

The suite should favor existing app hooks before adding new ones. If a hook is missing, add a small explicit validation hook guarded by launch arguments or environment variables.

## Architecture

### Runner

Primary runner:

- `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh`

Responsibilities:

- Parse options such as repeat count, simulator name, OS version, Xcode path, and output directory.
- Create the artifact directory.
- Run build commands.
- Boot and launch the simulator app.
- Start and stop log collection.
- Trigger validation scenarios through launch arguments, app state, or helper commands.
- Copy trace files into the artifact directory.
- Call the analyzer.
- Write `summary.md`.
- Return nonzero when any required gate fails.

### Analyzer

Recommended first implementation:

- Add or extend a Python analyzer under `/Users/mike/Developer/test-projects/BouncyBall/scripts/`.
- Reuse `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py` where possible.

Responsibilities:

- Parse `hand-trace.jsonl`.
- Parse app logs or validation event JSON.
- Compute hand pose stream metrics:
  - raw-to-hit distance
  - raw-to-render distance
  - render filter alpha
  - sample interval
  - prediction flags when present
- Compute hit metrics:
  - accepted hit count
  - reject reason counts
  - cooldown rejects
  - approach direction rejects
  - face side rejects
  - energy rejects
- Compute physics metrics:
  - max ball speed
  - max spin
  - max apex
  - bounce count
  - contact count
  - out-of-bounds or NaN state
- Compute visual diagnostics:
  - selected quality level
  - fallback shadow status
  - native shadow status
  - authored asset status
  - projection status
  - thermal status
- Emit `analysis.json` and the relevant section of `summary.md`.

### App Validation Hooks

Prefer launch arguments or environment variables that already exist:

- visual proof mode
- simulated hand mode
- simulated hand swing mode
- hand trace recording mode
- trace replay mode

If existing hooks are insufficient, add narrow hooks such as:

- enable validation scenario mode
- force diagnostics tab visible
- emit validation checkpoints as JSON log lines
- trigger deterministic simulated hand swing sequence
- write a trace flush marker before app termination

Do not add broad debug-only behavior that changes normal gameplay.

### Vision Pro Device Hooks

Version one must document and structure hooks for future real device capture, but it does not need to pass a connected Vision Pro run.

Device hook expectations:

- Discover connected Vision Pro when available.
- Use a separate artifact marker such as `runMode: "device"`.
- Preserve the same artifact shape as simulator runs.
- Capture real hand pose streams when the app is launched on device and hand tracking permission is granted.
- Report unavailable device, signing, pairing, or permission states as explicit blockers, not as simulator failures.

## Likely Files

Read these first during implementation:

- `/Users/mike/Developer/test-projects/BouncyBall/GOAL.md`
- `/Users/mike/Developer/test-projects/BouncyBall/SPEC.md`
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceModel.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSceneLifecycle.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceLoopAndRally.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandInput.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandTrace.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandHitDetection.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStore.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStoreRecording.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPhysicsDiagnosticsTabs.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisControlsOrnament.swift`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisSceneView.swift`

Useful discovery commands:

```bash
/opt/homebrew/bin/rg -n "sim-hand|sim-hand-swing|visual-proof|record|trace|guided|validation|diagnostic" /Users/mike/Developer/test-projects/BouncyBall
/usr/bin/xcodebuild -list -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj
/usr/bin/xcrun simctl list devices available
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short
```

## Verification

Minimum verification for this goal:

1. Validate shell script syntax.
2. Validate Python analyzer syntax.
3. Run the validation runner once in simulator mode.
4. Confirm the artifact directory exists and contains all required files.
5. Confirm `analysis.json` parses as JSON.
6. Confirm `summary.md` lists every required gate and marks pass or fail.
7. Confirm the runner exits nonzero when a required gate is intentionally impossible or missing.
8. Build the visionOS app with the available stable Xcode path.
9. Build the visionOS app with Xcode beta and visionOS 27 simulator if available.

## Done When

1. `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh` exists, is executable, and is the primary validation entry point.
2. Running the script with no arguments performs a simulator validation run from build to launch to analysis.
3. Running the script with repeat count performs multiple attempts and writes aggregate results.
4. The runner creates a timestamped artifact bundle with `run.json`, `app.log`, `hand-trace.jsonl`, `analysis.json`, `summary.md`, `screenshots/startup.png`, `screenshots/diagnostics.png`, `raw/xcodebuild.log`, and `raw/simctl.log`.
5. `analysis.json` reports every required gate: startup, scene visible, controls diagnostics, hand pose streams, hit and reject reasons, physics bounds, visual diagnostics, and JSON summary.
6. Simulator scenarios exercise startup, diagnostics, mode switching, simulated hand swing or trace replay, paddle contact or reject events, physics bounds, and visual diagnostics.
7. The runner is read-only with respect to production code. It may write artifacts and logs, but it does not patch Swift, Python, project, or asset files.
8. The GOAL execution path allows an agent to inspect failed validation artifacts, patch code outside the runner, and rerun until gates pass or an exact blocker is reported.
9. Vision Pro device hooks are represented in script options, artifact schema, and documentation, but physical Vision Pro success is not required for version one.
10. Stable and beta visionOS build paths are validated when available, with exact command output recorded in the artifact bundle.

## Risks

- Simulator cannot prove real hand scan quality. The simulator path must still validate trace shape, deterministic hand movement, hit logic, physics bounds, controls, and diagnostics.
- Real device automation may require signing, pairing, and permissions that are not always available.
- UI automation for visionOS simulator may be less reliable than build and log automation. The runner should fall back to app-emitted validation checkpoints when UI automation cannot inspect the scene directly.
- Existing dirty worktree may include unrelated user changes. Implementation must preserve them.
