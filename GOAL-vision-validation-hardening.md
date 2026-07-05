<goal>
Upgrade the BouncyBall visionOS table-tennis validation loop in `/Users/mike/Developer/test-projects/BouncyBall` into a harder-to-fool quality gate.

The deliverable is still one runnable validation command, but a passing run must now prove rendered scene quality, deterministic Xcode/runtime selection, real build-matrix results, trace flush durability, natural simulated paddle contact through the frame loop, stricter hand pose stream quality, visual proof from screenshots, baseline regression comparison, project resource hygiene, and clearer code organization.
</goal>

<context>
Read these files first:

- `/Users/mike/Developer/test-projects/BouncyBall/SPEC-vision-validation-hardening.md` - approved hardening spec and user-approved done criteria.
- `/Users/mike/Developer/test-projects/BouncyBall/SPEC.md` - previous completed simulator validation loop spec for compatibility context.
- `/Users/mike/Developer/test-projects/BouncyBall/GOAL.md` - previous completed execution contract for the current runner shape.
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh` - primary validation runner to harden.
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_validation_analyze.py` - current analyzer to extend or split.
- `/Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py` - existing hand trace analysis script.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceModel.swift` - launch flags, model state, trace state, validation state.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSceneLifecycle.swift` - current scene setup plus validation scenario code that must be split out.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceLoopAndRally.swift` - frame loop, simulated hand, hit detection routing, physics sync.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSimulatedHand.swift` - synthetic hand path implementation.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandInput.swift` - raw, hit, render hand pose streams and paddle updates.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandMapping.swift` - world/table transform mapping.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHandHitDetection.swift` - mounted hand hit gates.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceHitMath.swift` - swept OBB and hit math.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStore.swift` - hand trace record schema and trace writing.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/VisionHandTraceStoreRecording.swift` - trace record population.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPaddleFactory.swift` - paddle geometry and hit-box dimensions.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisPhysicsDiagnosticsTabs.swift` - diagnostics UI text and visual quality controls.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisControlsOrnament.swift` - controls surface.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisSceneView.swift` - RealityView scene entry.
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj/project.pbxproj` - resource phase cleanup for `.bak` files.

Useful discovery commands:

```bash
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short
/opt/homebrew/bin/rg -n "validation|sim-hand|sim-hand-swing|visual-proof|traceFlush|flush|handPose|handHit|handHitReject|xcodebuild-stable|xcodebuild-beta" /Users/mike/Developer/test-projects/BouncyBall
/opt/homebrew/bin/rg -n "\\.bak|PBXResourcesBuildPhase|ContentView_iOS_old|ARViewContainer|ContentView_iOS_simple" /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj/project.pbxproj /Users/mike/Developer/test-projects/BouncyBall/BouncyBall-iPad /Users/mike/Developer/test-projects/BouncyBall/BouncyBall-iOS /Users/mike/Developer/test-projects/BouncyBall/BouncyBall
/usr/bin/xcodebuild -list -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj
/usr/bin/xcrun simctl list devices available
/bin/ls -d /Applications/Xcode*.app 2>/dev/null
```
</context>

<constraints>
- Preserve unrelated user changes. The worktree is dirty.
- Read each file before editing it.
- Use `apply_patch` or the edit tool for manual code edits.
- Prefer `rg` over `grep` when available.
- Keep the runner as the primary one-command entry point.
- The runner must remain read-only with respect to production code during normal validation runs.
- An agent may patch app, analyzer, runner, or project files only while implementing this goal or responding to validation failures.
- Do not require a connected physical Vision Pro for simulator-mode completion.
- Do not replace the physics engine, hand input pipeline, or trace JSONL schema. Add optional fields or companion files.
- Do not make app-emitted checkpoints the only proof for rendered visual correctness.
- Do not auto-update baselines. Baseline writes require `--update-baseline`.
- Do not hide failed repeat attempts. Aggregate reports must preserve all attempts.
- Do not delete or rewrite trace data outside the current run artifact directory.
- Do not build CI, scheduling, or unattended infrastructure in this goal.
- Keep validation-only app behavior gated by `--validation-suite` or `BOUNCYBALL_VALIDATION_SUITE=1`.
- Avoid broad refactors except moving validation scenario code out of scene lifecycle as required.
</constraints>

<done_when>
1. `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh` remains executable and supports the existing no-argument path plus hardening options including `--update-baseline`, `--baseline PATH`, and `--proof-detail normal|strict`.
2. Running `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh` performs simulator validation from build to launch to hardened analysis and exits zero only when every hardened gate passes.
3. `run.json` records deterministic runtime selection: selected Xcode app, developer dir, simulator UDID, simulator runtime/OS, destination string, bundle id, scheme, started/ended timestamps, and a `buildMatrix` with exact commands, availability, exit codes, and log paths.
4. Stable and beta visionOS builds are treated as real gates when their Xcode/runtime paths are available, with exact output recorded in `raw/xcodebuild-stable.log` and `raw/xcodebuild-beta.log`.
5. The app emits a validation trace flush marker before the runner copies `hand-trace.jsonl`, and the runner waits for that marker or fails with an exact timeout reason in `analysis.json`.
6. The diagnostics screenshot analysis verifies table, ball, paddle, and diagnostics panel visibility and writes `proof/visual-analysis.json`.
7. The runner writes annotated proof images at `screenshots/startup-annotated.png` and `screenshots/diagnostics-annotated.png` with bounding boxes or labels for detected scene/UI regions.
8. The analyzer checks UI overlap and a contrast/readability proxy for the diagnostics panel and reports pass/fail in `analysis.json`.
9. A natural simulated swing contact occurs through the normal frame loop, not only by directly calling `detectMountedHandPaddleHit(now:)`, and is reported in `proof/natural-swing-contact.json`.
10. Forced detector coverage remains present: at least one `handHit`, at least one `handHitApplied`, and at least one `handHitReject` with reject reasons are present in `hand-trace.jsonl` and summarized in `analysis.json`.
11. `analysis.json` reports hand stream quality metrics: raw/hit/render counts, sample interval p95/max, raw-to-hit distance, raw-to-render distance, render jitter reduction, filter alpha, prediction capability state, and finite pose/velocity checks.
12. `analysis.json` reports physics quality metrics: max ball speed, max spin, max apex/height, contact counts, bounce counts, NaN/infinite state, out-of-bounds state, and pass/fail thresholds.
13. Visual quality evidence combines screenshot analysis and diagnostics strings for authored table asset, paddle, ball, shadow/projection status, thermal status, and diagnostic mode.
14. `baseline-comparison.json` is written on every simulator run and compares current metrics to baseline thresholds. Normal runs fail on meaningful drift. Baselines are created or updated only when `--update-baseline` is passed.
15. Repeat mode `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --repeat 2` produces two complete attempt bundles and an aggregate result that fails if any attempt fails.
16. Device hook mode `/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --run-mode device --out /tmp/bouncyball-validation-device-hook` returns an explicit blocked artifact when no physical Vision Pro run is available, with parseable `run.json`, `analysis.json`, and `summary.md`.
17. `.bak` Swift files are not copied into the app bundle as resources. The Xcode project resource phase no longer includes `ContentView_iOS_old.swift.bak`, `ARViewContainer.swift.bak`, or `ContentView_iOS_simple.swift.bak` if they are present.
18. Validation scenario Swift code is moved out of `TableTennisExperienceSceneLifecycle.swift` into a focused file such as `TableTennisExperienceValidationScenario.swift`, while scene lifecycle keeps setup/teardown responsibilities.
19. Required artifact files exist and are nonempty for passing simulator runs: `run.json`, `app.log`, `hand-trace.jsonl`, `analysis.json`, `summary.md`, `baseline-comparison.json`, `screenshots/startup.png`, `screenshots/diagnostics.png`, `screenshots/startup-annotated.png`, `screenshots/diagnostics-annotated.png`, `raw/xcodebuild.log`, `raw/simctl.log`, `proof/visual-analysis.json`, `proof/trace-quality.json`, and `proof/natural-swing-contact.json`.
20. Static validation passes: shell syntax, Python compile, Swift visionOS build, `git diff --check`, JSON parse checks for all generated JSON artifacts, and visual opening/inspection of generated annotated screenshots.
</done_when>

<workflow>
1. Inspect repository state with `/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall status --short`.
2. Read the context files listed above. Batch independent reads and searches in parallel.
3. Inspect the latest passing artifact under `/Users/mike/Developer/test-projects/BouncyBall/artifacts/vision-validation/` to understand current output shape and metrics.
4. Design the hardened artifact schema additions: build matrix, visual analysis, trace quality, natural swing contact, baseline comparison, annotated screenshots.
5. Fix deterministic Xcode/runtime selection in the runner. Avoid mutating `OS_VERSION` inside command substitution as the only state path.
6. Add build matrix recording to the runner. Capture exact commands, availability, exit codes, log paths, and whether each build is required.
7. Add runner options for `--update-baseline`, `--baseline PATH`, and `--proof-detail normal|strict`.
8. Add a trace flush marker path:
   - add an app-side validation marker emitted at suite completion
   - ensure the trace store flushes or synchronizes before app termination
   - make the runner wait for the marker before copying trace data
9. Move validation scenario code from `TableTennisExperienceSceneLifecycle.swift` into a focused Swift file.
10. Add a natural simulated swing contact scenario that runs through the normal frame loop and emits proof markers only when the normal mounted-hand hit path accepts contact.
11. Keep forced hit/reject scenarios for detector coverage, but label them separately from natural contact in trace events.
12. Extend the analyzer to compute trace quality metrics and write `proof/trace-quality.json`.
13. Add screenshot/image analysis. Prefer Pillow if available. If unavailable, implement a fallback or record a concrete blocker and keep nonblank/dimension checks as insufficient failing evidence.
14. Generate annotated proof images for startup and diagnostics screenshots.
15. Add baseline comparison logic with explicit `--update-baseline` behavior.
16. Remove `.bak` Swift resources from the Xcode project resource phase if present. Do not delete source files unless necessary and clearly safe.
17. Run focused syntax and compile checks.
18. Run the full validation runner once. If it fails, inspect the artifact bundle, patch the root cause, and rerun.
19. Run repeat mode with `--repeat 2` and verify aggregate behavior.
20. Run device hook mode and verify blocked artifact behavior.
21. Open annotated screenshots in the current session for visual validation.
22. Review diff for unintended edits and ensure unrelated dirty worktree changes were preserved.
</workflow>

<verification_loop>
Start with static checks:

```bash
/bin/zsh -n /Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
/usr/bin/python3 -m py_compile /Users/mike/Developer/test-projects/BouncyBall/scripts/vision_hand_trace.py /Users/mike/Developer/test-projects/BouncyBall/scripts/vision_validation_analyze.py
/usr/bin/git -C /Users/mike/Developer/test-projects/BouncyBall diff --check
```

Run build checks:

```bash
/usr/bin/xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj -scheme BouncyBall -configuration Debug -destination 'platform=visionOS Simulator,name=Apple Vision Pro' -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Stable build
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer /usr/bin/xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj -scheme BouncyBall -configuration Debug -destination 'platform=visionOS Simulator,name=Apple Vision Pro,OS=27.0' -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Beta build
```

Run the hardened simulator path:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh
```

Run repeat mode:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --repeat 2
```

Run device hook mode:

```bash
/Users/mike/Developer/test-projects/BouncyBall/scripts/run_vision_table_tennis_validation.sh --run-mode device --out /tmp/bouncyball-validation-device-hook
```

Verify passing simulator artifacts:

```bash
ARTIFACT_DIR=/Users/mike/Developer/test-projects/BouncyBall/artifacts/vision-validation/<timestamp>
/bin/test -s "$ARTIFACT_DIR/run.json"
/bin/test -s "$ARTIFACT_DIR/app.log"
/bin/test -s "$ARTIFACT_DIR/hand-trace.jsonl"
/bin/test -s "$ARTIFACT_DIR/analysis.json"
/bin/test -s "$ARTIFACT_DIR/summary.md"
/bin/test -s "$ARTIFACT_DIR/baseline-comparison.json"
/bin/test -s "$ARTIFACT_DIR/screenshots/startup.png"
/bin/test -s "$ARTIFACT_DIR/screenshots/diagnostics.png"
/bin/test -s "$ARTIFACT_DIR/screenshots/startup-annotated.png"
/bin/test -s "$ARTIFACT_DIR/screenshots/diagnostics-annotated.png"
/bin/test -s "$ARTIFACT_DIR/raw/xcodebuild.log"
/bin/test -s "$ARTIFACT_DIR/raw/simctl.log"
/bin/test -s "$ARTIFACT_DIR/proof/visual-analysis.json"
/bin/test -s "$ARTIFACT_DIR/proof/trace-quality.json"
/bin/test -s "$ARTIFACT_DIR/proof/natural-swing-contact.json"
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/run.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/analysis.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/baseline-comparison.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/proof/visual-analysis.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/proof/trace-quality.json" >/dev/null
/usr/bin/python3 -m json.tool "$ARTIFACT_DIR/proof/natural-swing-contact.json" >/dev/null
```

Required inspection:

- Open `screenshots/startup-annotated.png` and `screenshots/diagnostics-annotated.png` in the current session and verify annotations correspond to visible UI/scene regions.
- Inspect `analysis.json` and confirm every required gate is present and passed.
- Inspect `baseline-comparison.json` and confirm normal runs did not update the baseline unless `--update-baseline` was used.
- Inspect the built app resource copy logs or project file and confirm `.bak` Swift files are not app resources.

Failure loop:

- If validation fails, inspect `raw/xcodebuild.log`, `raw/simctl.log`, `app.log`, `hand-trace.jsonl`, `analysis.json`, and proof JSON files.
- Patch the app, runner, analyzer, or project only after identifying the root cause.
- Rerun the narrow failed check first, then rerun the full simulator runner.
- Do not report success until no required gate fails.
- If blocked by local platform, simulator, signing, device, or missing Python image dependency, record the exact command, exact failure, and mitigation attempted in the generated `summary.md` and final response.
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
- Keep the runner read-only with respect to production code during normal validation runs.
- If an app process or log stream is started for verification, stop it or record why it remains running.
- Generated or updated Markdown, JSON, and image artifacts must be verified to exist. Open generated Markdown summaries and annotated images before final response.
</execution_rules>

<output_contract>
At completion, provide:

- A concise summary of changed files and behavior.
- The exact validation runner command that was run and its result.
- The final artifact directory path.
- The stable and beta build commands that were run and their results, or exact unavailability reasons.
- Confirmation that required JSON, Markdown, screenshots, annotated screenshots, app log, hand trace JSONL, raw command logs, and proof files exist.
- A short pass/fail list for the hardened gates.
- Baseline path used and whether it was read or updated.
- Device hook result and artifact path.
- Any unresolved blocker with exact command output and mitigation attempted.

End with actual status, not optional next steps.
</output_contract>
