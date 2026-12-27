# Hong Kong rally regression suite

The hk03 recording lost the ball behind the paddle five seconds into play. The grip crossed the tabletop during ordinary returns, the two engines used different pivots, and the shop interiors and wet road lost detail at playing distance. This suite replays that rally and tests the geometry and rendered pixels that produced those symptoms.

## Results on 27 December 2026

The same 60 seconds of ball physics scored **37.20 before and 98.65 after**. The pass threshold is 95 plus the gates below. The score measures visibility, motion, lighting and texture sampling. It cannot establish photorealism, perceived depth, comfort or headset frame rate.

| Measure | hk03 | hk04 |
| --- | ---: | ---: |
| Player clear at five seconds, visible fraction of ball core | 0% | 100% |
| Player samples clear | 195/240 | 231/240 |
| Left lean | 100/120 | 116/120 |
| Right lean | 103/120 | 112/120 |
| Peak paddle speed outside resets | 40.832 m/s | 5.692 m/s |
| Steps over 8 m/s | 34 | 0 |
| Grip below tabletop, RealityKit / Unreal poses | 912 / 1,075 | 0 / 0 |
| Blade width difference / grip bottom difference | 10 / 19 mm | <0.001 / <0.001 mm |
| Repair bench pixels below luma 24 | 75.28% | 8.93% |
| Right shop dark share from player | 44.70% | 7.07% |
| Wet curb p95 minus p05, player / low | 25 / 23 | 54 / 31 |
| Median texels per metre, stall / repair | 39.81 / 38.20 | 72.48 / 72.53 |
| Three street meshes plus three atlases | 27,787,811 B | 29,346,626 B |
| Separate Mac capture check, RealityKit / Unreal | 8/9 / 7/9 | 9/9 / 9/9 |

[Baseline](baseline.json) and [verified](verified.json) contain the individual scores and evidence hashes. [Engine frames](engines.json) records the separate check. The scorer and case file stayed unchanged from commit `03ef766`, which adds measurement to the hk03 renderer at `b1eac7a`. The initial run and repeat both failed at 37.20 before the fixes. A clean checkout reproduced both scores. The M4 Max and Shrimpy M2 Max agreed on the final score and clear counts. PNG hashes and readback timings can vary.

| Full suite run | Change | Score |
| --- | --- | ---: |
| baseline, repeat | Original scene and stroke | 37.20 |
| motion | Shared blade dimensions and pivot, eased approach, contact and recovery | 88.28 |
| assisted | Apply causal prediction to button-assisted play, covered separately in Swift | 88.28 |
| detail | Reallocate atlas space along the lane, paint counter and shutter, move price card | 92.78 |
| light | Add work light bounce, improve wet road reflections | 98.03 |
| finish, verified, shrimpy-core | Final texture allocation and lighting balance | 98.65 |

The largest gain was the paddle fix. It preserved all 7,200 ball states and 234 events. Live assistance uses the incoming velocity, whereas the fixture knows the strike times. Tracked-hand input still drives its own paddle. The art pass used original GPT Image dragon and koi textures. [Source PNGs and prompts](../street/art/) are checked in with the baked content. [Material sources](../street/maps/provenance.json) cover the existing asphalt and plaster scans. The images are fixed inputs, so repeating the benchmark requires no image generator.

## Run from the repository root

Tested on Apple silicon with Metal, full Xcode 27.3 selected, Swift 6.4, clang++, usdcat on PATH, Python 3.15 and Pillow 13.0.0. The core run uses RealityKit offscreen plus the portable Unreal replay and asset exporter. It needs neither an Unreal installation nor a device. Use a fresh alphanumeric run name each time. The runner refuses to reuse an output directory.

```bash
ab=experiments/vision-engine-ab
out=artifacts/engine-ab/eval/trial01
"$ab/eval/run" trial01
python3 "$ab/eval/test_harness.py" "$out"
python3 "$ab/eval/score.py" "$out"
```

The runner returns 0 for a pass, 1 for measured failures and 2 for invalid evidence or build errors. Inspect `build.log`, `score.json`, `visibility.csv`, `rally.jsonl`, the copied rules, input hashes and 18 PNGs in the output directory. Rescoring and the six harness controls need only Python, Pillow and the run directory. The controls check repeatability, a missing tick, a moved ball, truncated mesh, flat or blown lighting and a hidden five-second ball. To reproduce the original failure, run the same command in a separate checkout at `03ef766` and expect exit 1.

## Rules

[Cases](cases.json) defines the camera poses in metres, vertical field of view, tick phases, contrast cutoffs, pixel boxes and limits. [Scoring](score.py) defines the awards. Change those inputs only for a new comparison series. Add a camera with a positive stride to sample visibility or zero for fixed frames. Match a new lighting box to a view that captures all three times and rebalance its weight to keep 100 points. Keep the player, low, sideline and tick 600 for historical comparisons.

- **40 points for visibility.** At 120 Hz, sample every 30 ticks from the player and every 60 ticks from each lean, starting at ticks 11 and 37. Compare each render with the ball hidden at the same pose. Require a luma change of at least 32 on 55% of pixels inside 80% of projected radius. Each view contributes equally to 20 points, scaling from 75% to 96% clear. Player at five seconds earns 10. The other eight named frames share 10. Six low and sideline pairs bring the total to 486.
- **30 for motion and geometry.** Speed earns 10 minus a proportional penalty per jump relative to 34 contacts. Each grip earns five, reaching zero when 10% of ticks clip. Use the actual RealityKit bounds and exported Unreal vertices for the yaw-only replay. Matching width, height and bottom within 1 mm earns 10.
- **20 for exposure and contrast.** Five regions earn four each using their worst frame at 5, 30 and 55 seconds. Use the lowest normalized score for median range, p95 minus p05, share below 24 and share above 245. Values are 8-bit.
- **10 for resolution.** Each shop earns up to five, linear to 72 median texels per metre from UVs and world area of large quads over 0.25 square metres. Meshes and atlases together must fit 39 MiB.
- **Gates.** Pass requires all nine named views clear, zero grip penetrations deeper than 1 mm over the table, zero speed violations outside resets and aligned blades. Reject changed physics including spin and event timing, impact separation over 45 mm, missing or duplicate samples, bad meshes, missing paddle or stale mesh data. The JSON failures list also names partial-credit categories in passing runs.

## Optional regeneration and cross-engine test

For edits to the generator, regenerate the shared assets and light probe before the next run. This rewrites the tracked street files. The vision script also refreshes the simulator target and builds Release.

```bash
ab=experiments/vision-engine-ab
pkg=Packages/RealityKitContent
cook=artifacts/engine-ab/eval/cook
python3 "$ab/street/district.py" "$cook"
swift build -c release --package-path "$pkg" --product RallyCapture
"$pkg/.build/release/RallyCapture" "$cook" "$ab/street" --probe
RUN=hk04 bash "$ab/vision.sh"
```

To check real Unreal frames, use a Mac with the licensed UE 5.9 toolchain and UE_ROOT pointing at its installation. Use an existing core run for the same revision and run the following from the root. This stages the project and runs the offscreen Mac players. To analyze existing paired captures, only the final command is needed, with the folder containing rally.jsonl, realitykit/ and unreal/.

```bash
ab=experiments/vision-engine-ab
out=artifacts/engine-ab/eval/trial01
Packages/RealityKitContent/.build/release/RallyCapture "$out" "$ab/street"
AB_STREET=baked AB_PHASES=C bash "$ab/unreal.sh" replay "$out"
python3 "$ab/eval/witnesses.py" "$out"
```

The separate check projects the white ball into each phase C image and requires at least 55% core coverage by pixels with minimum RGB above 110 and channel spread under 70. White backgrounds can fool this check. It supplements the paired difference test. In hk03 both engines missed player at five seconds. Unreal also missed low at five seconds. Replaying the same low shot with delayed occlusion queries disabled restored the ball. This setting applies only to stepped Unreal captures. Do not compare those timings with previous Unreal runs.

## Remaining risks

Of 21 weak samples, 16 were within four ticks of paddle contact, two were below the image after a miss and three occurred in the right lean during flight. The repair bench contrast measured 51 of 53 and the low curb 31 of 34. The fixture covers one rally and fixed lighting. Short occlusions between samples and real head or hand motion need separate testing. The simulator exercised assisted returns and resets. Neither physical Vision Pro performance nor wearer preference was measured.
