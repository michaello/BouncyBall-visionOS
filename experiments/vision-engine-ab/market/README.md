# Temple Street, HK05 to HK09

This experiment compares five successive RealityKit treatments against the hk04 procedural street. The main run used the M2 Max on Shrimpy, Xcode 27, macOS 27.3.1 and a single offscreen 1920 x 1080 view. The two stereo cameras render separately. These measurements cannot establish Vision Pro performance.

| Run | Added treatment | Clear samples / 480 | Fixed / 9 | Median / p95 ms |
| --- | --- | ---: | ---: | ---: |
| HK04 | Previous procedural street | 459 | 9 | 5.50 / 10.55 |
| HK05 | Original million-splat daytime capture, DC color | 462 | 6 | 7.46 / 10.56 |
| HK06 | Wider spectator aisle, physical pavement, direct light | 462 | 9 | 8.08 / 11.56 |
| HK07 | Two diffuse bounces on pavement | 462 | 9 | 7.48 / 11.02 |
| HK08 | Metal reflections from moving viewpoint | 462 | 9 | 8.26 / 10.67 |
| HK09 | Night colors, illuminated signs, lantern halos, rain and steam | 462 | 9 | 10.22 / 14.46 |

The sideline camera was buried inside a food stall. HK05 retains that failure. The later scenes set back the stalls on that side by up to 1.51 m, tapering the adjustment away from the court. The cameras, table, ball and physics stayed fixed. The first material binding turned the road white despite a valid Metal texture. A separate additive surface fixed that, and the frame check now measures the actual result.

The HK09 package uses a night adaptation of a daylight reconstruction. See [source and license](CREDIT.txt). We derive a degree-zero color per Gaussian, crop the foreground floor, apply spatial lighting masks to the scan, and add 162 glow splats, for 956,319 splats. Signs, mist and rainfall use separate entities. The stage keeps the table, ball and paddle as real meshes. Missing and blurred detail in the source scan remains visible, particularly near the stall fronts and outside the original capture path.

The offline path tracer uses the 25,172 triangles from the table mesh, 13 area lights and simplified stall surfaces. The direct versus bounced images differ by 0.63 mean absolute 8-bit channel levels in the two sampled road patches. The ray pass contributes 13.96 levels there. It traces 524,288 rays against 512 proxy triangles per update. It does not intersect Gaussian ellipsoids. The 0.25 ms p95 Metal command time excludes CPU waits, resource setup and the rest of the frame. The experiment waits for completion to make measurements deterministic. The headset prototype uses a single eye midpoint for the reflection texture, updated at most 60 times per second, and a fixed fallback if tracking is unavailable. Verify it on hardware before promoting it.

## Reproduce

Use a full Xcode 27 toolchain on an Apple silicon Mac running macOS 27, usdcat, Python 3 with Pillow 13.0.0 and NumPy 2.5.5. The movie option uses ffmpeg with libx264. Run these commands from the experiment worktree.

```bash
ab=experiments/vision-engine-ab
MARKET_FILM=1 "$ab/market/run" temple01
python3 "$ab/market/measure.py" artifacts/engine-ab/temple01
```

The runner refuses an existing output directory. It downloads the pinned SOG v3 DC data from the public licensed scan, checks each hash, recreates the meshes and lighting, builds RallyCapture, and runs six comparisons. For offline reproduction set MARKET_SCAN_CACHE to the absolute path of a completed run's scan folder. Each output folder contains the original settings, images, visibility measurements and timing CSVs. The [recorded results](results.json) contain individual image hashes, remaining weak ticks, camera metrics, light transport statistics and timing percentiles. Hashes can differ by OS and GPU.

On Shrimpy the source is under `/Volumes/Pendrive M2 Max/BouncyBall-AB/hk09/source`. The Python dependency directory is the sibling `py` folder. Select `/Applications/Xcode-beta-27.app/Contents/Developer` and set PYTHONPATH to that dependency directory. The primary run data is in `artifacts/engine-ab/hk09` relative to the Shrimpy source. The second run uses `hk09-verify`. Both runs returned the same clear counts and fixed-view passes in all six stages. The converted scans, road maps and both path bakes also matched byte for byte. The second run overlapped simulator activity. HK04 and HK09 p95 rose to 17.393 and 22.053 ms, respectively. Host load was uncontrolled. The original regression suite separately reproduced its 98.65 points on the procedural street.

## Checks and interpretation

- Use the original frozen trajectory, 486 paired renders, 480 timed ball samples and nine keyframes. Each sample requires a luma difference of 32 for at least 55% of the inner 80% radius with and without the ball. The new playability gate is 456/480 and 9/9. The historical 100-point suite includes fixed shop locations from the old street, so its aggregate is unsuitable for this different location.
- Collect 240 separate timing samples per stage. The end-to-end timer spans scene update through GPU completion, including reflection updates. No encoding or PNG readback is timed. Single runs are noisy. Small differences across stages do not establish speedups.
- Render with the scan disabled and require a mean upper-frame difference over five levels. Look away and back, with mean error under three. Reject near-white pavement over 5% of the two foreground road patches. Check direct versus bounced and reflections on versus off at the same pose.
- Compare high-contrast patches between parallel views 64 mm apart. Require positive median horizontal disparity and over 90% of matched patches within one vertical pixel. HK04 scored 85.25%, HK09 scored 95.31%. Reflections, rain and repeated details can confuse this correspondence heuristic. The overall flag describes HK09 only. Keep the failed controls in the table.
- For manual comparisons use the matching camera and time, hide the stage labels, swap order for half the viewers and record each choice separately for ball readability, street realism and reflection stability. Report ties. No wearer ratings have been collected.

## visionOS test build

```bash
experiments/vision-engine-ab/market/vision artifacts/engine-ab/temple01 device
experiments/vision-engine-ab/market/vision artifacts/engine-ab/temple01 simulator
```

The staging script copies the app to the run folder, bundles the night scene, credits and shader, and enables HK_MARKET only for that test build. The device command builds unsigned. For a local development build use the same script with an existing team in MARKET_TEAM and the third word `signed` in place of `device`. The simulator uses the previous street. The default product stays independent of the scan.

On the paired visionOS 27.3 headset, interactive mode enters Temple Street after a cancellable four-second delay. The window also offers mixed play. The first assisted bot feed waits for a real swing. Left and right are selectable, and Auto lets a stroke during the wait select the other hand. Swing assist can be disabled. The `-rally-test` launch flag is for scripted trials only. Run `experiments/vision-engine-ab/eval/reach` for the headless reach and placement checks.

The headset rejected the full cloud and the half-density cloud. Interactive rendering loaded 239,079 splats and reported limited quality. The device reflection layer uses 512 by 256 rays at up to 30 updates per second. The strict Mac benchmark still uses the full scan and 1024 by 512 rays. Compare the two configurations separately. The headset session counters distinguish direct collisions, swing assistance, button presses and scripted returns.
