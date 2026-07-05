<goal>
Implement one repeatable validation path for the BouncyBall visionOS table-tennis app in `/Users/mike/Developer/test-projects/BouncyBall`.

The deliverable is a single shell-command runner that starts from build and app launch, runs deterministic Vision Pro simulator scenarios, collects logs and hand trace data, analyzes paddle quality, controls, physics, visual diagnostics, and startup health, exports stable JSON and Markdown artifacts, and supports repeat-count runs. The first version is simulator-first with explicit Vision Pro device hooks, but physical Vision Pro success is not required for completion.
</goal>

<context>
Read these files first:

- `/Users/mike/Developer/test-projects/BouncyBall/SPEC.md` - confirmed validation-loop spec and user-approved done criteria.
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py` - existing hand trace analysis script to reuse or extend.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceModel.swift` - launch flags, model state, visual and trace state.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSceneLifecycle.swift` - scene setup, teardown, visual diagnostics, thermal handling.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceLoopAndRally.swift` - frame loop, simulated hand, hit detection routing, physics sync.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandInput.swift` - mounted hand pose streams and paddle update.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandTrace.swift` - trace events, guided capture, replay, pose logging.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandHitDetection.swift` - mounted-hand hit accept and reject reasons.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStore.swift` - hand trace record schema and trace directory.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStoreRecording.swift` - trace writing functions.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPhysicsDiagnosticsTabs.swift` - diagnostics UI and trace controls.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisControlsOrnament.swift` - controls surface and immersive hand input opening.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisSceneView.swift` - RealityView scene entry.

Useful discovery commands:

```bash
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short
/opt/homebrew/bin/rg -n "sim-hand|sim-hand-swing|visual-proof|record|trace|guided|validation|diagnostic" /Users/mike/Developer/test-projects/BouncyBall
/usr/bin/xcodebuild -list -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj
/usr/bin/xcrun simctl list devices available
/bin/ls -d /Applications/Xcode*.app 2>/dev/null
```
</context>

<constraints>
- Preserve unrelated user changes. The worktree may already be dirty.
- Read each file before editing it.
- Use the patch/edit tool for manual code edits.
- Prefer `rg` over `grep` when available.
- The validation runner must be read-only with respect to production code. It may write artifacts and logs, but it must not patch Swift, Python, project, or asset files.
- An agent executing this goal may patch app or script code after inspecting validation failures, then rerun the read-only runner.
- Version one is simulator-first. Do not require a connected physical Vision Pro to satisfy done criteria.
- Add Vision Pro device hooks in script options, artifact schema, and documentation, but report unavailable device runs as explicit blockers.
- Do not make the simulator path depend on real hand tracking, real phone motion, or external hardware.
- Do not replace the existing physics engine, hand input pipeline, or trace schema just to satisfy the validator.
- Prefer existing launch flags and trace hooks before adding new validation-only hooks.
- If new app hooks are required, keep them narrow, explicit, and gated by launch arguments or environment variables.
- Do not hide failed repeat attempts. Aggregate reports must preserve all attempts.
- Do not delete or rewrite existing trace data outside the run artifact directory.
- Do not build scheduler, CI service, or nightly infrastructure in this goal.
</constraints>

<done_when>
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
</done_when>

<workflow>
1. Inspect repository state with `/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short`.
2. Read the context files listed above. Batch independent reads and searches in parallel when possible.
3. Discover existing validation hooks:
   - visual proof mode
   - simulated hand mode
   - simulated hand swing mode
   - hand trace recording mode
   - trace replay mode
   - diagnostics tab and trace controls
4. Discover Xcode and simulator state:
   - project schemes
   - stable Xcode path
   - beta Xcode path
   - available visionOS simulator runtimes
   - bundle identifier
5. Design the artifact schema:
   - `run.json`
   - `app.log`
   - `hand-trace.jsonl`
   - `analysis.json`
   - `summary.md`
   - screenshots
   - raw command logs
   - aggregate repeat output
6. Implement `scripts/run_vision_table_tennis_validation.sh`:
   - parse repeat count, output directory, simulator, OS, Xcode path, beta/stable preference, and device-hook options
   - create timestamped artifact directories
   - run xcodebuild and tee output into `raw/xcodebuild.log`
   - boot or select a Vision Pro simulator
   - launch the app with validation flags
   - collect app logs into `app.log`
   - capture screenshots into `screenshots/startup.png` and `screenshots/diagnostics.png`
   - copy or locate `hand-trace.jsonl`
   - call the analyzer
   - write `run.json` and `summary.md`
   - return nonzero when any required gate fails
7. Implement or extend analyzer code under `/Users/mike/Developer/test-projects/BouncyBall/scripts/`:
   - parse hand trace JSONL
   - parse validation log checkpoints
   - compute hand stream metrics
   - compute hit accept and reject counts
   - compute physics bounds
   - compute visual diagnostics
   - emit `analysis.json`
8. Add narrow app validation hooks only if required:
   - validation launch mode
   - deterministic simulated hand swing sequence
   - validation checkpoint JSON log lines
   - trace flush marker before app termination
   - diagnostics tab visibility for screenshots
9. Implement repeat-count behavior:
   - one artifact folder per attempt
   - aggregate JSON and summary
   - fail aggregate if any required attempt fails
10. Add Vision Pro device hooks without making them required:
   - device discovery option
   - device run mode in `run.json`
   - explicit unavailable-device blocker
   - same artifact shape as simulator mode
11. Run focused verification after each major phase.
12. Run the full runner once.
13. Run the runner with repeat count.
14. Review generated artifacts and fix app, script, or analyzer failures until all required gates pass or an exact external blocker is documented.
15. Review the diff for unrelated edits before finalizing.
</workflow>

<verification_loop>
Start with static checks:

```bash
/bin/zsh -n /Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
/usr/bin/python3 -m py_compile /Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall diff --check
```

Discover build targets:

```bash
/usr/bin/xcodebuild -list -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj
/usr/bin/xcrun simctl list devices available
/bin/ls -d /Applications/Xcode*.app 2>/dev/null
```

Run stable build when available:

```bash
/usr/bin/xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj \
  -scheme BouncyBall \
  -configuration Debug \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Stable \
  build
```

Run beta visionOS 27 build when `/Applications/Xcode-beta.app` and visionOS 27 simulator are available:

```bash
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer /usr/bin/xcodebuild \
  -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj \
  -scheme BouncyBall \
  -configuration Debug \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro,OS=27.0' \
  -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Beta \
  build
```

Run the validation runner:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
```

Run repeat mode:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --repeat 2
```

Verify artifacts:

```bash
/usr/bin/test -s ARTIFACT_DIR/run.json
/usr/bin/test -s ARTIFACT_DIR/app.log
/usr/bin/test -s ARTIFACT_DIR/hand-trace.jsonl
/usr/bin/test -s ARTIFACT_DIR/analysis.json
/usr/bin/test -s ARTIFACT_DIR/summary.md
/usr/bin/test -s ARTIFACT_DIR/screenshots/startup.png
/usr/bin/test -s ARTIFACT_DIR/screenshots/diagnostics.png
/usr/bin/python3 -m json.tool ARTIFACT_DIR/analysis.json >/dev/null
```

Required manual or automated evidence:

- `summary.md` lists all required gates and their pass/fail state.
- `analysis.json` includes startup, scene visibility, controls diagnostics, hand pose streams, hit and reject reasons, physics bounds, visual diagnostics, and JSON summary status.
- Screenshots exist and are nonempty.
- Repeat mode preserves each attempt and reports aggregate pass/fail.

If verification fails:

- Do not stop after reporting failure.
- Inspect `raw/xcodebuild.log`, `raw/simctl.log`, `app.log`, and `analysis.json`.
- Fix failures caused by this goal.
- Rerun the focused check first, then rerun the full runner.
- If blocked by local platform, simulator, signing, device, or permission availability, record the exact command, exact failure, and mitigation attempted in the final response and in `summary.md`.
</verification_loop>

<execution_rules>
- Check git status before edits.
- Preserve unrelated user changes.
- Prefer `rg` over `grep` when available.
- Use the Edit and Write tools for manual edits. Read a file before editing it.
- Read context files before implementation.
- Batch independent file reads and searches in parallel in a single message.
- Run focused tests before broad tests.
- Do not paper over failures.
- Do not widen scope.
- Keep the final answer concise.
- Use absolute paths in commands and artifact references.
- Do not use destructive git commands.
- Do not remove DerivedData or SPM caches.
- Keep validation runner writes inside `/Users/mike/Developer/test-projects/BouncyBall/artifacts/vision-validation/` unless the user explicitly changes the output path.
- Keep the runner read-only with respect to production code.
- If an app process or log stream is started for verification, stop it or record why it remains running.
</execution_rules>

<output_contract>
At completion, provide:

- A concise summary of changed files and behavior.
- The exact validation runner command that was run and its result.
- The final artifact directory path.
- The stable and beta build commands that were run and their results, or exact unavailability reasons.
- Confirmation that `analysis.json`, `summary.md`, required screenshots, app log, hand trace JSONL, and raw command logs exist.
- A short pass/fail list for the required gates.
- Any unresolved blocker with exact command output and mitigation attempted.

Do not end with optional next steps. End with actual status.
</output_contract>
