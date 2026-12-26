# BouncyBall on Shrimpy | RealityKit 27 vs Unreal Engine

Decide whether the visual improvement and production speed of Unreal justify migrating the playable Vision Pro game. Keep the existing RealityKit game intact. Build two isolated prototypes of the same 60-second Mong Kok rally. Test the smallest playable scene on hardware before building the street.

## 1. Remote readiness, checked 2026-12-26

| Check | Observed | Consequence |
|---|---|---|
| SSH over Tailscale | `ssh shrimpy` reaches 100.89.224.49, Apple M2 Max, 64 GiB, macOS 27.3.1 | Initiate transfers and jobs from Mike's Mac. Run each benchmark locally on Shrimpy without streaming. |
| Toolchains | Default Xcode 26.5. Separate Xcode 27.0 with xros 27.0, Metal compiler and visionOS 27 simulator | Select per job with DEVELOPER_DIR. Leave the system default unchanged. |
| Unreal | No UnrealEditor.app found in Applications, Shared or the developer tree | First determine access to a licensed Mac build with visionOS support. |
| Storage | Internal 89 GiB free, external USB HFS+ volume 152 GiB free | Check actual engine, intermediate, shader cache, cooked build and archive sizes before downloading. Reserve 40 GiB internally for Xcode and OS headroom. No deletion or reformatting. |
| Source | Local HEAD 3be975c plus uncommitted sources and assets. Shrimpy checkout 581074e and separate snapshot BouncyBall-291f155-20261226 | Neither existing remote directory is the baseline. Preserve both. |
| Device | Shrimpy lists a simulator only. Mike's Mac lists a physical Vision Pro as unavailable. | Mac work can proceed. Headset results require a connected, paired device and a wearer. |

## 2. Freeze one input set

1. Create a unique run directory under `/Users/shrimpy/Developer/test-projects/BouncyBall-AB/<run-id>/` with source, shared, unreal and results subdirectories. Use SSH and rsync from `/Users/mike/Developer/test-projects/BouncyBall`. Include current untracked game packages, tests, project targets, authored USDC resources and required scripts. Exclude secrets, local agent config, user state, build caches and previous captures. Compare SHA-256 manifests on both Macs. Record HEAD, dirty paths and exact content hashes.
2. In that snapshot, validate the baseline before editing. These are planned commands, with RUN set to the absolute run directory.

```sh
export DEVELOPER_DIR=/Applications/Xcode-beta-27.app/Contents/Developer
ROOT="$RUN/source"
xcodebuild -version
xcrun --sdk xros --show-sdk-version
swift test --package-path "$ROOT/Packages/BouncyBallCore"
swift test --package-path "$ROOT/Packages/RealityKitContent"
xcodebuild -project "$ROOT/BouncyBall.xcodeproj" -scheme BouncyBall \
  -configuration Release -destination 'generic/platform=visionOS Simulator' \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/BouncyBall-AB-$(basename "$RUN")" build
```

3. Save logs and test counts. Confirm an authored table loads without fallback. Export a seeded 60-second practice session from BouncyBallCore at 120 Hz, including timestamps, poses, spin, contact events and three camera paths. Include slow serves, fast lateral returns and a near-edge shot. Share the same data file between engines. Check 7,200 samples, units, handedness, orientations and table landmarks within 1 mm. Document the Swift meters to Unreal centimeters conversion. Validate contact ordering and timestamps within one simulation tick. Playback tests rendering only.
4. Run builds in persistent remote jobs with separate logs and exit status files. Run timed tests serially, on AC power, with identical power settings and no competing builds or model workloads. Pull results back over Tailscale after each stage.

## 3. Prove both delivery paths before art production

| RealityKit | Unreal |
|---|---|
| Start from RallyCourt in BouncyBall/visionOS/RallySpace.swift. Add a selectable full immersive court beside the existing mixed option. Enable virtual lighting for this venue. Keep the world at meter scale independent of table placement. | Start with a blank C++ project. Check the exact engine revision, visionOS target, OpenXR visionOS plugin, shader compilation and compatible Xcode. Package a minimal standalone immersive game for device before importing art. |
| Reuse TableTennisSceneRenderer, the existing simulation and hand input. Use TableTennisVisualLab for Mac camera comparisons after adding deterministic playback. | Implement a replay reader, one table, one ball and one live hand-driven paddle. Verify joint access, timestamps, loss and reacquisition. If necessary, time-box a native ARKit bridge to one engineer-day and record the cost. |
| Verify the simulator build, device archive and launch. | Verify the cooked arm64 device build, archive and launch. Simulator support is optional. A Mac preview alone cannot pass this gate. |

Use a licensed engine distribution supplied through an authorized machine. Check [Epic's Vision Pro guide](https://dev.epicgames.com/community/learning/tutorials/1JWr/unreal-engine-apple-vision-pro-quick-start-guide) and [UE 5.9 platform notes](https://dev.epicgames.com/documentation/unreal-engine/unreal-engine-5-9-release-notes) against the actual installed build. Pin each toolchain separately. If source compilation exceeds available storage, use a compatible prebuilt engine with visionOS support or provision adequate workspace first. Do not assume a Launcher install includes the target. Record access or packaging failures as blocked.

Use separate test bundle IDs. Transfer archives and matching symbols to Mike's paired Mac for signing and installation if Shrimpy lacks provisioning or device access. If archive signing requires the paired Mac, rebuild the identical snapshot there with matching tools. Verify installed build IDs. Keep hand tracking, rendering and physics on the headset. Tailscale carries files and commands only.

**Stop condition** If either build cannot run a greybox rally with a tracked paddle, resolve that first. Defer the expensive environment pass. While hardware is unavailable, finish replay and asset parity on Shrimpy and leave device gates pending.

## 4. Build one street twice

Author one shared geometry and texture set in Blender on Shrimpy. Export engine-appropriate assets with matching dimensions, UVs, normals, roughness, color space and texture limits. Preserve the quiet background behind the ball. Use a fixed lighting reference and matched exposure. Avoid dependencies on desktop-only rendering features.

| Pass | Scene | Purpose |
|---|---|---|
| A | Grey court, net, ball, paddle, neutral light | Establish engine overhead and tracking baseline |
| B | One 20 m street section, two storefronts, 12 neon signs, apartment façades, baked light, wet pavement | Compare material quality, stereo depth, reflections and ball contrast |
| C | Add rain, steam, moving taxi headlights and spatial street audio | Measure incremental costs and distractions |
| D | One equal four-hour optimization session per engine | Compare the best result each can sustain. Log all effects, render scale and quality reductions. |

Use RealityKit lightmaps, image-based lighting, shader graphs and particles. Use Unreal baked lighting, reflection captures, materials and Niagara where supported. Allow targeted Metal compute in RealityKit and equivalent engine-specific work in Unreal during D. Record engineering time including import fixes, shader cooks and native bridges. Time one change to a storefront and one relight in both engines.

## 5. Measure and decide

**Shrimpy** Compare matched 1920 × 1080 Mac renders at fixed timestamps from the player, sideline and low pavement cameras. Check sign readability, wet highlights, scale, missing materials and ball contrast. Record cold build, warm iteration, memory and package size. Use actual Metal rendering for captures. A null renderer only validates logic. Mac and simulator timings cannot establish headset performance.

**Vision Pro** Use the same headset, OS, room, lighting, player and starting thermal state. Compare the current mixed court as a tracking reference. For each immersive variant, warm up for two minutes, then run three paired 60-second trials with alternating order. Repeat the final candidates for 30 minutes each after cooling. Log actual refresh, render scale and foveation. Use Instruments and engine signposts for comparable timings. Keep video capture outside timed runs.

| Proposed decision gate | Evidence |
|---|---|
| Frame pacing | Target 90 Hz or better. At 90 Hz the display interval is 11.11 ms. Report p50/p95/p99 CPU and GPU times separately, missed presentations below 1%, and sustained drops. Use the actual refresh interval at other rates. |
| Live play | Same wearer, 30 serves and 30 fast returns per engine. Record tracking gaps, false hits, missed contacts and recovery. Compare p95 pose age at simulation against the existing court, allowing one extra simulation tick at most. Match clock domains first. Pose age is not motion-to-photon latency. |
| Thermal stability | No crashes or serious/critical thermal state. Compare first and last five minutes, including any dynamic resolution changes. Retain the pacing gate throughout. |
| Visual quality | Blind-label matched views and alternate headset order. Score ball readability, depth, neon spill, wet surfaces and atmosphere from 1 to 5. Require no readability regression. Record the number of reviewers. |
| Production cost | Compare time to first playable device build, repeatable archive, relight, asset replacement and unresolved platform work. |

Save the manifest, per-run CSV, build logs, Instruments traces, matched captures and decision summary under the run's results directory. Stage screenshots in /tmp with YY-MM-DD-HH-MM-SS timestamps. Pull verified results to `/Users/mike/Developer/test-projects/BouncyBall/artifacts/engine-ab/<run-id>/`.

**Decision rule** Keep RealityKit if both pass and quality is close. Recommend migration only if Unreal passes the device gates and gains at least one point in mean visual score or reduces measured repeat-edit time by at least 30% at equivalent quality, with a credible path to recovering migration cost. If both fail, isolate the first expensive pass and retest. If device evidence is missing, leave the decision open.
