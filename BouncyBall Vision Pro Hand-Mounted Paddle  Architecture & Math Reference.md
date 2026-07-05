# BouncyBall Vision Pro Hand-Mounted Paddle: Architecture & Math Reference

> **Codebase:** Swift / SwiftUI / RealityKit / ARKit / Vision / CoreMotion  
> **Targets:** visionOS 26, iOS/iPadOS 26  
> **Priority:** Vision Pro hand tracking is authoritative. iPad camera is a fallback/debug harness.

***

## 1. Executive Summary

The root cause of BouncyBall's observed paddle failures — facing inversion, table-paddle/hand-paddle disagreement, rotation-driven translation, missed hits, and explosive ball launches — is a chain of coordinate-space inconsistencies compounded by identical smoothing applied to both visual rendering and hit detection.

**The correct architecture has five pillars:**

1. **One canonical raw pose** derived from wrist + index/middle MCP joints in world/app space using the documented `originFromAnchorTransform × anchorFromJointTransform` formula, with chirality-corrected Gram-Schmidt palm frame and deterministic first-frame sign based on palm-toward-forward heuristic.[^1][^2]

2. **One table-local mapping** that converts the single raw pose into a bounded play volume, where translation comes from palm center offset by a fixed grip vector expressed in *palm frame* (not world frame), so wrist rotation never erroneously translates the paddle.[^3]

3. **Separate render and hit poses**: render pose is One Euro–filtered (fcmin ≈ 1 Hz, β ≈ 0.05–0.1), while hit pose is unfiltered raw or ARKit-predicted (`trackingMode: .predicted`).[^4][^5]

4. **Swept-volume hit detection** between consecutive hit-pose frames, with gating on face alignment, approach side, minimum swing speed, and arming cooldown to eliminate stationary false hits and visible-cross/no-hit misses.[^6][^7]

5. **Two visible paddle entities eliminated to one**: there should be only a single paddle entity, positioned in table-local space. The hand-attached visual is *the table paddle*. Any second floating paddle must be deleted.[^3]

visionOS 26 adds hand tracking up to three times faster than visionOS 2 with no code changes required. The predicted tracking mode (`trackingMode: .predicted`) introduced in visionOS 2 provides the lowest perceived latency for sports interactions and should be used for both rendering and hit detection, with the raw/continuous stream as ground truth for logging.[^8][^9][^10][^4]

***

## 2. Known vs. Unclear

| Topic | Documented Facts | Inferred / Synthesized | Risk if Wrong | Recommended Validation |
|---|---|---|---|---|
| Hand tracking update rate | visionOS 1: 30 Hz; visionOS 2: 90 Hz (display rate); visionOS 26: up to ~270 Hz claimed[^4][^9][^11] | "3× faster" in visionOS 26 may be internal rate; API behavior needs testing | Minor if wrong; higher rate is better for hit detection | Log timestamp delta of `anchorUpdates` on device |
| Chirality coordinate axes | Right: +Y up (dorsal), Left: +Y down (palm-side) — mirrored 180° around X[^12][^13] | Derived from Apple engineer forum response; not in primary docs | **High** — inverts face normal for left hand | Print wrist joint column axes on device; compare to head-up direction |
| `originFromAnchorTransform` space | Confirmed: world/app space (same as `relativeTo: nil` in RealityKit)[^1][^2][^14] | — | High if misidentified | `setTransformMatrix(originFromAnchorTransform × anchorFromJointTransform, relativeTo: nil)` should place sphere at finger |
| AnchorEntity predicted vs. continuous | Predicted has lower perceived lag but can overshoot; continuous more accurate[^8][^15] | — | Medium — affects sports feel | A/B test on device at 90Hz table tennis swing |
| `SpatialTrackingSession` required for transforms | Required in visionOS 2+ to read `AnchorEntity.transform` in code[^16][^17][^18] | — | High — entity transform always returns zero without it | Test `leftHandAnchor.transform` with/without session |
| Wrist local axes | Right hand wrist: +X toward fingertips, +Y dorsal (back of hand up), +Z ulnar[^12][^19] | Inferred from forum posts + wrist-watch tutorial; not in Apple docs | **High** for palm frame | Attach debug axes sphere to wrist; check visually |
| Predicted anchor prediction horizon | Not published by Apple | Likely ~11–16 ms at 90 Hz (one frame forward)[^5][^20] | Medium | Log predicted vs. continuous delta; measure overshoot |
| One Euro filter for rotation | Not Apple-documented | General XR best practice[^21][^22] | Low — well-validated in literature | Compare filtered vs. raw hit pose latency in trace |
| iPad depth for Z-axis | TrueDepth (front) is unreliable at 60+ cm; LiDAR improves but not to 6DOF quality[^23][^24] | — | Low — iPad is fallback only | Compare iPad Z estimate to VP Z trace |

***

## 3. Vision Pro Coordinate System and Transform Model

### 3.1 Coordinate Spaces

**App/World Space** (also called "scene space" or "origin space"): The immersive space coordinate system. Origin is established when the immersive space opens. +Y is up, +X is right, -Z is forward (right-handed). This is the space returned by `HandAnchor.originFromAnchorTransform` and the space used by `setTransformMatrix(_:relativeTo: nil)`.[^2][^14][^1]

**Anchor Space**: A per-hand coordinate frame whose origin is the wrist. `anchorFromJointTransform` is expressed in this space. It is not world space and cannot be used directly.[^13][^1]

**Joint Space**: A per-joint local space. All joint-to-joint relationships are expressed here.

**RealityKit Entity Space**: Entities have transforms relative to their parent. `entity.position(relativeTo: nil)` returns world/app space. `entity.setTransformMatrix(m, relativeTo: nil)` sets the entity's world/app-space pose. Using `relativeTo: nil` is the correct way to set poses derived from ARKit data.[^25][^2]

### 3.2 Exact Transform Formula

```swift
// Apple-documented formula
let worldJointTransform: simd_float4x4 =
    handAnchor.originFromAnchorTransform        // hand in world/app space
    * skeleton.joint(jointName).anchorFromJointTransform  // joint in anchor space
```

This places the joint's full pose (position + orientation) in world/app space. To extract position only:

```swift
let worldJointPosition: SIMD3<Float> =
    (handAnchor.originFromAnchorTransform
     * skeleton.joint(.wrist).anchorFromJointTransform).columns.3.xyz
```

### 3.3 SpatialTrackingSession Requirement

As of visionOS 2, you must run a `SpatialTrackingSession` to read `AnchorEntity` transforms in code. Without it, the entity tracks visually but `.transform` / `.position(relativeTo: nil)` returns stale or zero values:[^16][^17][^18]

```swift
let session = SpatialTrackingSession()
let config = SpatialTrackingSession.Configuration(tracking: [.hand])
let unapproved = await session.run(config)
// Now AnchorEntity transforms are readable
```

### 3.4 Chirality and Local Axes

**Documented behavior** (Apple Developer Forums, confirmed by Apple engineer):[^12]

> "The resting pose for the right hand is easiest to understand in the context of a model posed in the T position. The left hand's transform is the mirror (180-degree x-axis rotation followed by a negative translation of all the joints) of the right hand's transform."

Practical consequence: if the right hand wrist has +Y pointing dorsally (back of hand toward ceiling in T-pose), the left hand wrist has +Y pointing palmward (palm toward ceiling). **This directly causes face-normal inversion when reusing the same cross-product sign for both hands without chirality correction.**

From wrist-watch orientation experiments:[^19]
- Wrist joint, right hand, T-pose: top of wrist → -Y direction; width of wrist → Z-axis
- Practical reading: wrist +X ≈ toward fingertips, wrist +Y ≈ dorsal (right) / palmar (left), wrist +Z ≈ ulnar

### 3.5 Predicted Pose API

visionOS 2 introduced hand prediction:[^26][^4]

- `AnchorEntity(.hand(.right, location: .wrist), trackingMode: .predicted)` — uses internal model to predict future pose for rendering[^27][^15]
- `HandTrackingProvider.handAnchors(at: timestamp)` with Compositor Services — for frame-synchronous low-latency access[^3]
- `HandTrackingProvider.latestAnchors` — poll-based, approximately equivalent to `anchorUpdates`[^2]

Predicted mode is recommended for rendering hand-attached content because perceived latency is reduced. For hit detection, both predicted (for response) and raw (for logging/regression) should be captured per frame.[^15][^8]

***

## 4. Hand Joint Frame Recommendation

### 4.1 Comparison of Joint Bases

| Frame | Stability | Grip | Swing | Occlusion Robustness | Self-Occlusion | Notes |
|---|---|---|---|---|---|---|
| Wrist only | High | OK | Good | High | Low | No finger info; pure wrist rotation |
| Index fingertip only | Low | Poor | Poor | Low | High | Jitter-prone; irrelevant for grip |
| Thumb+Index pinch | Low | Poor | Poor | Low | High | Only useful for pinch detection |
| Wrist + index MCP | Good | Good | Good | Medium | Medium | Minimal joints |
| Wrist + index + middle MCP | **Best** | **Best** | **Best** | **High** | **Medium** | Recommended[^13][^28] |
| Wrist + index + middle + ring MCP | Good | Good | Good | Good | Low | More robust; marginal gain over 3 joints |
| Full palm plane (all MCPs) | Good | Good | Medium | Medium | Low | Pinky MCP less stable |
| Metacarpal-based | Good | Best | Good | High | Low | Requires metacarpal joints; more stable in closed fist |

**Recommendation: Wrist + index MCP + middle MCP**, with fallback to wrist + middle MCP on occlusion. The plane defined by these three points is the palm plane, stable under grip, forehand/backhand, and fast swings.

### 4.2 Palm Frame Construction with Gram-Schmidt

```swift
// Apple-inferred; Gram-Schmidt is general math best practice

func palmFrame(
    anchor: HandAnchor,
    chirality: HandAnchor.Chirality
) -> simd_float4x4? {
    guard let skeleton = anchor.handSkeleton else { return nil }
    let M = anchor.originFromAnchorTransform  // world/app space

    // Extract world positions of key joints
    let wP  = (M * skeleton.joint(.wrist).anchorFromJointTransform).columns.3.xyz
    let iP  = (M * skeleton.joint(.indexFingerKnuckle).anchorFromJointTransform).columns.3.xyz
    let mP  = (M * skeleton.joint(.middleFingerKnuckle).anchorFromJointTransform).columns.3.xyz

    // --- Axis 1: finger axis (wrist → middle MCP, "up" the palm / toward fingers) ---
    let rawFingerAxis = normalize(mP - wP)

    // --- Axis 2: lateral axis (index → middle MCP, cross-palm direction) ---
    // For right hand: index MCP is thumb-side; middle MCP is ulnar-side
    // For left hand: chirality is mirrored, so swap cross-product order
    let lateral: SIMD3<Float>
    switch chirality {
    case .right:
        lateral = normalize(mP - iP)  // points ulnar → index side = "rightward" on right hand
    case .left:
        lateral = normalize(iP - mP)  // mirrored
    @unknown default:
        lateral = normalize(mP - iP)
    }

    // --- Gram-Schmidt orthonormalization ---
    // e1 = fingerAxis (primary, kept)
    let e1 = rawFingerAxis

    // e2 = lateral component orthogonal to e1
    let e2 = normalize(lateral - dot(lateral, e1) * e1)

    // e3 = cross product → palm normal (face axis)
    // Right hand: e1 × e2 → dorsal normal (+Z out of back of hand)
    // Left hand: e2 × e1 or use same formula with already-chirality-corrected lateral
    let e3 = normalize(cross(e1, e2))
    // e3 points: for right hand = dorsal (out the back of hand), for left hand = palmar
    // To get STRIKING face normal (palm face = forward strike surface = NEGATIVE face normal in codebase convention):
    //   faceNormal = -e3 for right hand  (palm faces away from dorsal normal)
    //   Chirality correction already handled by swapping lateral above

    // --- Build 4×4 transform ---
    // Convention for this codebase: local +X = fingerAxis, +Y = lateral, +Z = face axis (dorsal/back)
    // faceNormal = local -Z = palm striking face
    let palmCenter = (wP + iP + mP) / 3.0
    return simd_float4x4(
        SIMD4<Float>(e1.x, e1.y, e1.z, 0),      // column 0 = local +X
        SIMD4<Float>(e2.x, e2.y, e2.z, 0),      // column 1 = local +Y
        SIMD4<Float>(e3.x, e3.y, e3.z, 0),      // column 2 = local +Z (faceAxis, back)
        SIMD4<Float>(palmCenter.x, palmCenter.y, palmCenter.z, 1)  // column 3 = origin
    )
}
```

### 4.3 Deterministic First-Frame Sign Convention

**The problem:** On the first frame, there is no previous normal, so any sign correction that relies on continuity is unavailable. Without a deterministic convention, the first-frame sign can randomly invert and all subsequent continuity tracking picks up the wrong sign.

**Recommended solution** (inferred from coordinate geometry; not Apple-documented):

Use the head/device forward direction as the reference. A paddle in neutral position should have its striking face (local -Z) roughly facing toward the table/forward direction. If `dot(computedFaceNormal, forwardFromHead) > 0`, the normal is facing toward the user's view, which means the palm is facing the user — flip to get the striking face:

```swift
func determinateFirstFrameSign(
    faceNormal: SIMD3<Float>,
    headTransform: simd_float4x4
) -> Float {
    // Forward from head in world space: -Z column of head transform
    let headForward = -headTransform.columns.2.xyz
    // Table forward direction (approximate): same as headForward in neutral stance
    // The striking face of the paddle should point roughly AWAY from user (toward table)
    // so dot(faceNormal, headForward) should be NEGATIVE for correct striking orientation
    let d = dot(faceNormal, headForward)
    return d > 0 ? -1.0 : 1.0  // flip if facing user
}
```

**Alternatively**, use the table's -Z axis (toward opponent) as reference. Whichever the first-frame face normal has a positive dot product with the table's forward direction, that is the striking face convention.

### 4.4 Quaternion Continuity (Flip Prevention)

```swift
func continuousPalmQuaternion(
    current: simd_quatf,
    previous: simd_quatf
) -> simd_quatf {
    // simd_slerp picks the short path but doesn't prevent hemisphere flips
    // Check if negating current gives a closer quaternion to previous
    let direct = simd_dot(current.vector, previous.vector)
    return direct < 0 ? simd_quatf(vector: -current.vector) : current
}
```

This ensures continuity across forehand/backhand transitions where the quaternion can jump hemisphere.[^29]

### 4.5 Paddle Local Axis Convention (Codebase Clarification)

| Axis | Local Direction | Meaning | Codebase Name |
|---|---|---|---|
| +X | Finger direction (wrist→MCP) | "up" the paddle blade | — |
| +Y | Cross-palm lateral | Blade width direction | — |
| +Z | Dorsal (back of hand) | Back face of paddle | `faceAxis` |
| -Z | Palm / striking face | Hitting surface normal | `faceNormal` |

**Critical:** `faceAxis` (+Z) and `faceNormal` (-Z) are antiparallel. All hit tests should consistently use `faceNormal` (the -Z direction) as the hitting surface, never mix `faceAxis` into hit logic. Document this invariant with a Swift assertion or precondition.

***

## 5. Table-Local Mapping and Calibration

### 5.1 Table Coordinate Convention

Define a `tableAnchor` entity at the center of the near edge of the table:

- Table +X: table right (player's right)
- Table +Y: table up (normal to playing surface)
- Table +Z: toward near player (opposite of ball travel direction into opponent)
- Table origin: center of the near half at table surface height

Derive the table anchor from a WorldAnchor stored at scene setup, or from a scene entity placed via Reality Composer Pro.[^30]

### 5.2 Transform Chain

```
worldJointPose               (ARKit output: originFromAnchorTransform × anchorFromJointTransform)
    → rawPalmPose            (Gram-Schmidt palm frame at palm center, in world/app space)
    → rawHandPose            (rawPalmPose + grip offset applied in palm-local frame)
    → tableLocalPose         (tableAnchor.worldTransform.inverse × rawHandPose)
    → mappedPose             (position scaled/clamped to play volume; rotation preserved or blended)
    → renderPose             (One Euro filtered mappedPose — drives visual entity)
    → hitPose                (raw or lightly filtered mappedPose — drives collision proxy)
```

**Exact transform inversion:**

```swift
let tableWorldTransform: simd_float4x4 = tableAnchor.transformMatrix(relativeTo: nil)
let tableLocalHandPose: simd_float4x4 = tableWorldTransform.inverse * rawHandWorldPose
```

### 5.3 Grip Offset (Prevents Rotation→Translation Bug)

The grip offset must be expressed as a **local offset in palm frame**, not a world-space offset. When the wrist rotates, the offset rotates with it, keeping the blade center fixed relative to the hand grip:

```swift
// gripOffset: SIMD3<Float> in palm-local space (e.g., [0, 0, -0.05] = 5cm forward in palm frame)
let gripOffsetWorld: SIMD3<Float> = rawPalmPose.upperLeft3x3 * gripOffset
let bladeCenterWorldPos = palmCenterWorldPos + gripOffsetWorld
```

**If grip offset is applied in world space**, rotating the wrist will translate the blade center. This is the root cause of the "wrist twist translates the paddle" failure mode.

### 5.4 Play Volume Mapping

```swift
struct TablePlayVolume {
    // Tunable defaults — mark all as @AppStorage or configurable constants
    var lateralGain: Float = 1.4        // hand X → table X; 1.0 = 1:1
    var verticalGain: Float = 1.2       // hand Y → table Y
    var depthGain: Float = 1.8          // hand Z → table Z
    var lateralClamp: Float = 0.75      // half-width of table in meters
    var verticalMin: Float = -0.05      // slightly below table surface
    var verticalMax: Float = 0.6        // max paddle height
    var depthMin: Float = -0.05         // near edge (player's side)
    var depthMax: Float = 1.37          // full table length
    var neutralHandPosition: SIMD3<Float> = .zero  // calibrated at session start
}

func mapToPlayVolume(_ handPos: SIMD3<Float>, volume: TablePlayVolume) -> SIMD3<Float> {
    let delta = handPos - volume.neutralHandPosition
    let mapped = SIMD3<Float>(
        x: clamp(delta.x * volume.lateralGain, -volume.lateralClamp, volume.lateralClamp),
        y: clamp(delta.y * volume.verticalGain, volume.verticalMin, volume.verticalMax),
        z: clamp(-delta.z * volume.depthGain, volume.depthMin, volume.depthMax)
        // Note: hand moves toward camera (−Z in ARKit) → table +Z away from player
        // So negate depth component; verify sign during guided capture
    )
    return mapped
}
```

**Important:** The depth sign mapping (`-delta.z`) must be verified during guided capture. If "move hand toward camera" produces positive table Z (toward net), the sign is correct. If it produces negative Z, invert.

### 5.5 Failure Mode Diagnosis Table

| Failure | Root Cause | Fix |
|---|---|---|
| Table paddle faces opposite to hand paddle | Two separate paddles in different spaces; or raw vs. mapped normal not synchronized | Use ONE paddle entity. Map it via the table transform. Hand-attached visual IS the table paddle. |
| Moving hand toward camera maps sideways | Depth axis sign inversion in mapping | Negate hand Z when mapping to table depth |
| Wrist twist translates paddle | Grip offset applied in world space, not palm frame | Apply grip offset in palm-local frame (see §5.3) |
| Vertical smash not registered | Vertical gain too low, or hit detection not checking Y component of swing velocity | Increase verticalGain; add smash detection using Y-velocity threshold in table space |
| Paddle disappears at table edge | Clamp is too tight or visualization uses hit proxy entity instead of render entity | Widen lateralClamp; ensure only render entity is clamped, not hit proxy |
| Hand left → paddle moves right | Lateral axis sign inverted (chirality bug) | Chirality correction in cross-product order; verify left-hand lateral axis sign |

### 5.6 Calibration Data to Store

```swift
struct HandCalibrationData: Codable {
    var neutralHandPositionTableSpace: SIMD3<Float>  // recorded at session start in neutral grip
    var gripOffset: SIMD3<Float>          // palm-local offset to blade center
    var handedness: HandAnchor.Chirality  // dominant hand
    var tableCenterWorldTransform: simd_float4x4  // world pose of table anchor
    var captureTimestamp: Double
}
```

***

## 6. Phone Held Mode

### 6.1 Architecture Recommendation

**Vision Pro hand tracking provides position; iPhone CoreMotion provides orientation.** This is the clearest separation of concerns because:

- VP hand tracking position is highly accurate in 3D space but orientation from wrist joints can be less stable under occlusion
- iPhone accelerometer/gyroscope provides high-frequency, low-latency orientation — but has no position data

```
phoneHeldController:
    position = mappedHandPosition (from VP wrist/palm, same as handController)
    orientation = blendedOrientation(vpPalmQuaternion, iphoneAttitudeQuaternion, blend)
```

**Blend factor:** Start with iPhone orientation dominant (blend = 0.8 for iPhone, 0.2 for VP) during fast swings; revert to VP dominant (blend = 0.3) at rest. Use swing energy or rotation rate magnitude as the blend key.

### 6.2 iPhone Attitude Calibration Protocol

1. At session start, record the VP palm quaternion `Q_vp_neutral` and iPhone attitude quaternion `Q_phone_neutral` simultaneously
2. Compute alignment quaternion: `Q_align = Q_vp_neutral * Q_phone_neutral.inverse`
3. At runtime: `Q_blended = Q_align * Q_phone_runtime`
4. Apply `Q_blended` as the table-local paddle orientation

This corrects for device hold angle and iPhone mounting orientation.[^31][^32][^33]

### 6.3 What to Use from CoreMotion

| CoreMotion Data | Use | Notes |
|---|---|---|
| `attitude.quaternion` | Primary orientation source | Most stable; use `CMAttitudeReferenceFrameXArbitraryZVertical`[^33] |
| `rotationRate` | Swing energy estimation, blend factor | Raw gyro; filter with 1€ before using as blend input |
| `userAcceleration` | Smash detection, swing energy | Subtract gravity; useful for fast strikes |
| `gravity` | Table-space alignment calibration | Confirms phone is held level |

### 6.4 Failure Cases

- **Yaw drift:** iPhone gyro drifts in yaw over minutes without magnetic reference. Solution: periodically re-align from VP wrist quaternion when VP tracking is high confidence and motion is slow.
- **Mounting angle change:** If user re-grips phone, Q_align is stale. Trigger re-calibration on significant yaw discontinuity.
- **Network dropout:** If Bonjour connection drops, fall back to VP orientation only. Do not freeze phone orientation at last-known value — it will become stale.

***

## 7. Smoothing, Prediction, and Latency

### 7.1 Filter Comparison

| Filter | Lag | Jitter Reduction | Tunability | Sports Suitability |
|---|---|---|---|---|
| None (raw) | 0 ms | None | N/A | Best for hit proxy |
| Exponential (LERP/SLERP) | Medium-high | Good | One param | Poor — fixed lag regardless of speed |
| **One Euro** | Low at high speed, medium at rest | Very good | Two params (fcmin, β) | **Best for render pose**[^21][^22][^34] |
| Velocity clamp | None | Poor | Threshold | Useful as spike rejection |
| Kalman | Low | Good | Complex | Good; likely used internally by Apple[^20] |
| ARKit predicted pose | Negative (future) | Internal | None | Best for hit detection |

**The One Euro filter** adapts its cutoff frequency to signal speed: low speed → low cutoff (more smoothing), high speed → high cutoff (less lag). Recommended parameters for table tennis paddle:[^21][^22][^35]

- `fcmin` = 1.0 Hz (tunable; increase to reduce slow-motion jitter)
- `β` = 0.05–0.15 (tunable; increase to reduce fast-motion lag)

### 7.2 Recommended Four-Stream Pipeline

```
ARKit Frame (90–270 Hz)
    │
    ├─[^1] RAW POSE ─────────────────────────────── Log to trace; no filtering
    │
    ├─[^2] HIT POSE ──── ARKit predicted anchor ─── Used for collision testing
    │     (or raw with spike rejection only)         No smoothing except velocity clamp
    │
    ├─[^3] STABLE POSE ─ One Euro filter ────────── Used for ball physics response
    │                   (position + orientation)     Moderately smoothed
    │
    └─[^4] RENDER POSE ─ One Euro filter ────────── Used for visual entity
          (same as stable or slightly lighter)       fcmin = 0.5–1.0 Hz
```

**Why separate hit and render poses?**

If you apply One Euro filtering to the hit proxy, the proxy lags behind the hand by 20–60ms at slow/medium speeds. The user sees the visual paddle cross the ball, but the hit proxy has not yet reached that position → no hit registered. The fix is to drive hit detection from the raw ARKit predicted pose (which is ahead of reality) and drive rendering from the filtered pose (which is smooth).[^5][^8]

### 7.3 Target Latency and Logging Fields

| Metric | Target | Log Field |
|---|---|---|
| ARKit update → render entity update | < 11 ms (one frame at 90 Hz) | `ark_to_render_ms` |
| ARKit update → hit proxy update | < 5 ms | `ark_to_hit_ms` |
| Render pose filter lag (estimated) | < 20 ms at paddle speed > 0.3 m/s | `render_filter_lag_ms` |
| Hit pose prediction horizon | +8–16 ms | `hit_prediction_horizon_ms` |
| Total perceived hand latency | < 40 ms | — |

**Avoid the common mistake:** Do not apply the render-pose One Euro filter to the hit proxy. Either use two separate `OneEuroFilter` instances, or apply a lighter/no filter to the hit entity.

***

## 8. Hit Detection and Ball Response

### 8.1 Collision Strategy Comparison

| Strategy | Misses Fast Swings | Ghost Hits | Implementation Complexity | Recommended |
|---|---|---|---|---|
| Single-frame sphere overlap | High (tunneling) | Low | Low | No |
| Plane intersection (ray) | Medium | Medium | Low | Partial |
| **Swept OBB vs. sphere** | **Low** | **Low** | **Medium** | **Yes** |
| RealityKit physics (kinematic paddle) | Medium | Medium | Low | Supplement only |
| Swept sphere vs. sphere | Low | Low | Medium | Alternative |

**Recommended: Swept OBB (oriented bounding box) of paddle between consecutive hit-pose frames vs. ball sphere.** This correctly handles fast swings where the paddle travels past the ball in a single frame.[^7][^36][^6]

### 8.2 Swept Paddle Collision — Pseudocode

```swift
struct PaddleFrame {
    var center: SIMD3<Float>
    var orientation: simd_quatf
    var halfExtents: SIMD3<Float>  // paddle half-width, half-height, half-thickness
    var velocity: SIMD3<Float>
    var angularVelocity: SIMD3<Float>
    var faceNormal: SIMD3<Float>   // local -Z in world space
}

func checkSweptPaddleBallHit(
    prevPaddle: PaddleFrame,
    currPaddle: PaddleFrame,
    ballCenter: SIMD3<Float>,
    ballRadius: Float,
    ballVelocity: SIMD3<Float>
) -> HitResult? {

    // 1. Quick distance reject: if ball center is more than (paddleDiagonal + ballRadius + paddleMaxTravelDistance) away, skip
    let approxMaxDist = length(currPaddle.halfExtents) * 2 + ballRadius + length(currPaddle.velocity) / 90.0
    let ballToCurr = length(ballCenter - currPaddle.center)
    guard ballToCurr < approxMaxDist else { return nil }

    // 2. Construct swept convex hull between prevPaddle and currPaddle OBBs
    // Approximate: create capsule between prevCenter and currCenter with radius = max(halfExtents) + ballRadius
    let sweptAxis = currPaddle.center - prevPaddle.center
    let sweptLength = length(sweptAxis)
    let capsuleRadius = max(currPaddle.halfExtents.x, currPaddle.halfExtents.y) + ballRadius

    // 3. Test ball center vs. capsule
    let t = clamp(dot(ballCenter - prevPaddle.center, sweptAxis) / (sweptLength * sweptLength), 0, 1)
    let closestPoint = prevPaddle.center + t * sweptAxis
    let dist = length(ballCenter - closestPoint)
    guard dist < capsuleRadius else { return nil }

    // 4. Gating: face orientation check
    let ballToPaddle = normalize(currPaddle.center - ballCenter)
    let faceDot = dot(ballToPaddle, currPaddle.faceNormal)
    // Ball should be approaching from the striking face side (faceDot > 0 means ball is in front of palm)
    guard faceDot > 0.1 else { return nil }  // reject back-face hits

    // 5. Gating: minimum swing speed
    let swingSpeed = length(currPaddle.velocity)
    guard swingSpeed > 0.05 else { return nil }  // 5 cm/s minimum to prevent stationary false hits

    // 6. Compute contact point and normal
    let contactNormal = normalize(ballCenter - closestPoint)
    let hitPoint = closestPoint + contactNormal * capsuleRadius

    return HitResult(
        hitPoint: hitPoint,
        contactNormal: contactNormal,
        paddleVelocityAtContact: currPaddle.velocity,
        paddleFaceNormal: currPaddle.faceNormal,
        swingSpeed: swingSpeed,
        timestamp: CACurrentMediaTime()
    )
}
```

### 8.3 Ball Response Formula

Based on physics of table tennis ball-rubber impact:[^37][^38][^39]

```swift
func computeBallResponse(
    hit: HitResult,
    ballVelocity: SIMD3<Float>,
    ballAngularVelocity: SIMD3<Float>,
    ballMass: Float = 0.0027,   // kg (ITTF standard)
    ballRadius: Float = 0.020,  // m
    restitution: Float = 0.85,  // normal coefficient of restitution
    frictionCoeff: Float = 0.5  // tangential friction
) -> (velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) {

    let n = hit.paddleFaceNormal  // unit normal of paddle striking face
    let vPaddle = hit.paddleVelocityAtContact

    // Relative velocity of ball w.r.t. paddle
    let vRel = ballVelocity - vPaddle

    // Normal component of relative velocity
    let vNormalMag = dot(vRel, n)
    let vNormal = vNormalMag * n

    // Tangential component of relative velocity
    let vTangential = vRel - vNormal

    // Spin contribution at contact point: ω × r where r = -n * ballRadius
    let contactRadius = -n * ballRadius
    let vSpin = cross(ballAngularVelocity, contactRadius)
    let vContact = vTangential + vSpin  // total tangential velocity at contact

    // New normal velocity: reflect with restitution
    let vNormalNew = -restitution * vNormal + (1.0 + restitution) * dot(vPaddle, n) * n

    // New tangential velocity: friction impulse
    let vTangentialNew = vTangential - frictionCoeff * vContact

    // Recombine (paddle-frame velocity add-back)
    let vBallNew_raw = vNormalNew + vTangentialNew + vPaddle

    // Spin imparted from tangential velocity change
    let deltaVTangential = vTangentialNew - vTangential
    let omegaDelta = cross(deltaVTangential, n) / (0.4 * ballRadius)  // thin shell moment: I = 2/3 mR²
    let angVelNew = ballAngularVelocity + omegaDelta

    // --- Safety clamps (tunable) ---
    let maxBallSpeed: Float = 12.0   // m/s (competitive serve ~12 m/s)
    let maxSpinRate: Float = 100.0   // rad/s (~955 RPM; typical topspin)
    let vFinal = length(vBallNew_raw) > maxBallSpeed
        ? normalize(vBallNew_raw) * maxBallSpeed
        : vBallNew_raw
    let omegaFinal = length(angVelNew) > maxSpinRate
        ? normalize(angVelNew) * maxSpinRate
        : angVelNew

    return (vFinal, omegaFinal)
}
```

### 8.4 Hit Gating Criteria

All criteria must pass before a hit is registered:

| Criterion | Threshold | Purpose |
|---|---|---|
| Ball-to-contact distance | < capsule radius | Basic contact |
| Face alignment (ballToPaddle · faceNormal) | > 0.1 | Correct striking side |
| Approach direction | Ball velocity has component toward paddle | Prevents paddle chasing ball from behind |
| Minimum swing speed | > 0.05 m/s | Prevents stationary false hits |
| Arming cooldown | > 150 ms since last hit | Prevents double-hits on slow balls |
| Joint confidence | isTracked == true | Prevents noise-driven hits during tracking loss |

### 8.5 Preventing Visible-Cross/No-Hit and Explosive Launch

**Visible cross, no hit:** Occurs when hit proxy lags behind rendered paddle. Fix: use predicted ARKit pose for hit proxy, not filtered render pose.

**Explosive launch:** Occurs when paddle velocity estimate is computed as finite-difference from successive frames and a single outlier frame creates a spike. Fix: clamp paddle velocity derivative; apply velocity smoothing (One Euro β = 0.5 for velocity, not position); add maxBallSpeed clamp in ball response.

**Log rejection reasons for every frame where visual cross occurs but no hit is registered:**

```swift
enum HitRejectReason: String, Codable {
    case distanceTooFar
    case wrongFaceSide
    case ballMovingAwayFromPaddle
    case swingSpeedTooLow
    case coolingDown
    case jointNotTracked
    case noSweepIntersection
}
```

***

## 9. Trace Logging and Guided Capture

### 9.1 Complete JSONL Schema

Each line is a self-contained JSON object. Fields marked `*` are required; others are optional but recommended.

```jsonc
{
  // --- Identity ---
  "seq": 42,                         // * monotonic frame counter
  "ts": 1750000000.123,              // * CACurrentMediaTime()
  "session_id": "uuid-string",       // * session identifier
  "mode": "handController",          // * TableTennisPaddleMode
  "guided_step": "pitchForward",     // null or string step name

  // --- ARKit Hand ---
  "hand_tracked": true,              // * handAnchor.isTracked
  "hand_chirality": "right",         // *
  "hand_confidence": 0.98,           // isTracked float if available
  "joint_world_transforms": {        // Raw 4×4 matrices in world space for key joints
    "wrist": [[...],[...],[...],[...]],
    "indexKnuckle": [[...],[...],[...],[...]],
    "middleKnuckle": [[...],[...],[...],[...]]
  },
  "joint_positions_world": {         // Extracted position vectors (convenience)
    "wrist": [x, y, z],
    "indexKnuckle": [x, y, z],
    "middleKnuckle": [x, y, z]
  },
  "origin_from_anchor": [[...],[...],[...],[...]],   // Full 4×4 hand anchor matrix
  "palm_center_world": [x, y, z],

  // --- Raw Pose (world space) ---
  "raw_pose_position": [x, y, z],        // Palm center + grip offset, world space
  "raw_pose_quaternion": [x, y, z, w],
  "raw_face_normal_world": [x, y, z],    // faceNormal in world space
  "raw_face_axis_world": [x, y, z],      // faceAxis in world space
  "palm_finger_axis_world": [x, y, z],
  "palm_lateral_axis_world": [x, y, z],
  "chirality_sign": 1.0,                 // +1 or -1

  // --- Mapped Pose (table-local space) ---
  "mapped_pose_position": [x, y, z],     // table-local position
  "mapped_pose_quaternion": [x, y, z, w],
  "mapped_face_normal_table": [x, y, z], // faceNormal in table space
  "mapped_face_axis_table": [x, y, z],

  // --- Render Pose (filtered) ---
  "render_pose_position": [x, y, z],
  "render_pose_quaternion": [x, y, z, w],
  "render_filter_state": { "x_alpha": 0.9, "y_alpha": 0.85, ... },

  // --- Hit Pose (predicted/raw) ---
  "hit_pose_position": [x, y, z],
  "hit_pose_quaternion": [x, y, z, w],
  "hit_pose_is_predicted": true,

  // --- Velocity ---
  "paddle_velocity_world": [vx, vy, vz],        // m/s, finite-differenced from hit pose
  "paddle_angular_velocity_world": [wx, wy, wz],
  "paddle_speed": 0.45,
  "swing_energy": 0.12,

  // --- Table Transform ---
  "table_world_transform": [[...],[...],[...],[...]],

  // --- Ball State ---
  "ball_position_table": [x, y, z],
  "ball_velocity_table": [vx, vy, vz],
  "ball_angular_velocity": [wx, wy, wz],
  "ball_to_paddle_distance": 0.08,
  "ball_is_in_play": true,

  // --- Hit Decision ---
  "hit_detected": false,
  "hit_reject_reason": "swingSpeedTooLow",
  "hit_face_dot": 0.87,
  "hit_approach_dot": -0.43,
  "hit_cooldown_remaining_ms": 0.0,
  "swept_capsule_miss_dist": 0.12,

  // --- Phone/Network ---
  "phone_connected": true,
  "phone_sample_seq": 1234,
  "phone_sample_ts": 1750000000.098,
  "phone_attitude_q": [x, y, z, w],
  "phone_rotation_rate": [rx, ry, rz],
  "phone_latency_ms": 12.3,
  "bonjour_state": "connected",

  // --- Guided Capture ---
  "guided_step_index": 3,
  "guided_expected_axis": "+X",
  "guided_expected_sign": 1.0,
  "guided_actual_axis_world": [x, y, z],
  "guided_pass": true,

  // --- Metadata ---
  "visionos_version": "26.0",
  "app_version": "1.4.2",
  "device_model": "AVP1,1"
}
```

### 9.2 One-Button Guided Capture Protocol

The capture script advances automatically after a dwell period when the user holds a stable pose:

| Step | User Action | Duration | Expected Change | Pass Metric |
|---|---|---|---|---|
| 0: Neutral | Hold paddle naturally, arm relaxed, facing table | 3 s | Baseline pose established | — |
| 1: Move Left | Move hand ~20 cm to user's left | 2 s | Mapped X decreases | deltaX < -0.15 m |
| 2: Move Right | Move hand ~20 cm to user's right | 2 s | Mapped X increases | deltaX > +0.15 m |
| 3: Move Up | Raise hand ~15 cm | 2 s | Mapped Y increases | deltaY > +0.12 m |
| 4: Move Down | Lower hand ~15 cm | 2 s | Mapped Y decreases | deltaY < -0.12 m |
| 5: Move Forward | Push hand ~20 cm toward table | 2 s | Mapped Z changes correctly | sign matches expected |
| 6: Move Back | Pull hand ~20 cm toward body | 2 s | Mapped Z reverses | sign matches expected |
| 7: Pitch Up | Tilt blade face toward ceiling | 2 s | Face normal Y increases | deltaN.y > +0.3 |
| 8: Pitch Down | Tilt blade face toward floor | 2 s | Face normal Y decreases | deltaN.y < -0.3 |
| 9: Roll CW | Rotate wrist clockwise | 2 s | Face normal rotates | No position jump |
| 10: Roll CCW | Rotate wrist counterclockwise | 2 s | Face normal rotates opposite | No position jump |
| 11: Yaw Left | Sweep face left | 2 s | Face normal X changes | — |
| 12: Yaw Right | Sweep face right | 2 s | Face normal X reverses | — |
| 13: Forehand | Forehand swing motion | 2 s | High swing speed, positive face alignment | swingSpeed > 0.5 m/s |
| 14: Backhand | Backhand swing motion | 2 s | Face inverted? Check normal sign | Normal continuous |
| 15: Smash | Fast downward strike | 1.5 s | High Y velocity + face normal downward | speed > 1.0 m/s |
| 16: Tracking Loss | Move hand behind back | 2 s | isTracked = false | State logged correctly |

### 9.3 Offline Replay Architecture

```python
# scripts/vision_hand_trace.py — replay modes

class TraceReplayer:
    def replay_visual(trace):
        """Render paddle mesh, joint spheres, table, ball, hit box, normals frame by frame"""
        # Use matplotlib 3D or Open3D for visualization
        # Plot: raw_pose (gray), render_pose (blue), hit_pose (red), ball (yellow)
        # Arrows: face_normal (green), palm axes (RGB)

    def replay_mapping(trace):
        """Re-run mapToPlayVolume() with current code on raw joint data"""
        # Output: comparison of stored mapped_pose vs. newly computed
        # Detect regressions in axis signs, gain values

    def replay_hit(trace):
        """Re-run hit detection on stored hit_pose and ball_state"""
        # Output: hit/no-hit per frame, rejection reasons
        # Highlight frames where hit_detected differs from stored value

    def replay_ball_response(trace):
        """Re-run ball response formula on stored hit events"""
        # Output: predicted ball trajectory vs. stored trajectory

    def regression_compare(trace_a, trace_b):
        """Compare two traces of the same guided capture step"""
        # Metrics: RMSE of mapped_pose, face normal alignment error,
        # hit detection agreement rate, latency delta
```

### 9.4 Required Plots and Metrics

| Plot | Description | Auto-Generated |
|---|---|---|
| Axis sign verification | Plot face_normal_world X/Y/Z over each guided step; compare sign to expected | Yes |
| Rotation-to-translation coupling | Plot position delta vs. angular velocity during roll steps | Yes |
| Hit latency histogram | Distribution of `ark_to_hit_ms` | Yes |
| Rejection reason bar chart | Count of each HitRejectReason across trace | Yes |
| Ball velocity post-hit scatter | Hit speed input vs. ball velocity output; flag outliers > maxBallSpeed | Yes |
| Phone latency timeline | `phone_latency_ms` over trace duration | Yes |
| Tracking loss heatmap | Fraction of frames `hand_tracked = false` by guided step | Yes |

***

## 10. iPad Fallback Reality Check

### 10.1 What `VNDetectHumanHandPoseRequest` Can Provide

- **21 2D landmark points** (normalized image coordinates, origin at bottom-left with Y up in Vision framework) — 4 per finger + wrist[^40]
- **Confidence per joint** (0.0–1.0)
- **Handedness** estimate (left/right)
- **No 3D position** — only image-space (u, v) normalized coordinates

**Coordinate system:** Vision framework returns `(x, y)` in normalized image coordinates where Y is **flipped** relative to UIKit. When displaying in AVFoundation preview: `y_avfoundation = 1 - y_vision`.[^41][^40]

### 10.2 What iPad Cannot Provide

| Capability | Vision Pro ARKit | iPad Camera (Vision) | Improvable with Depth |
|---|---|---|---|
| 3D joint positions | ✅ Metric world space | ❌ 2D image space only | Partial (see below) |
| Z-depth (distance) | ✅ mm-accurate | ❌ Not available | ✅ LiDAR/TrueDepth if iPad Pro |
| Wrist orientation (roll/pitch/yaw) | ✅ Full 6DOF per joint | ❌ Rough 2D only | ❌ |
| Palm normal (face normal) | ✅ 3D vector | Approximated from keypoint geometry | ❌ |
| Left/right hand disambiguation | ✅ Chirality property | Estimated by model | ✅ |
| Sub-cm lateral accuracy | ✅ | ~1–2 cm at arm's length | ~1 cm |
| Tracking behind occluder | ✅ | ❌ | ❌ |
| 90 Hz update rate | ✅ visionOS 2+ | 30–60 Hz camera-bound | No improvement |

### 10.3 TrueDepth / LiDAR Depth Improvement

- **TrueDepth (front-facing, Face ID iPads):** Provides structured-light depth for face/close objects. At arm's length (60+ cm), depth accuracy degrades significantly. Useful for relative depth but not absolute position.[^23]
- **LiDAR (iPad Pro back camera):** Provides time-of-flight depth for back-facing camera. Cannot simultaneously capture front-facing hand and back-camera depth. Only useful if the user holds the iPad on a stand and puts hand in front of the LiDAR camera.
- **Practical conclusion:** iPad depth is insufficient to reconstruct the hand's Z-position with the accuracy required for table tennis depth mapping. iPad should be treated as providing XY image-space hand position only.

### 10.4 Best Fallback Mapping Strategy

```swift
// iPad fallback: 2D normalized → 3D table-local approximation
func ipadFallbackPaddlePosition(
    wristPoint: VNRecognizedPoint,  // normalized, y-flipped
    middleMCPPoint: VNRecognizedPoint,
    imageSize: CGSize,
    fixedDepth: Float = 0.5         // assumed table midpoint depth
) -> SIMD3<Float> {
    // Convert normalized Vision coords to meters via calibrated scale
    let lateralScale: Float = 1.5   // table width / camera FoV at arm's length (tunable)
    let verticalScale: Float = 1.2
    let x = (Float(wristPoint.location.x) - 0.5) * lateralScale
    let y = (Float(1.0 - wristPoint.location.y) - 0.5) * verticalScale  // flip Y
    // Z is fixed; can use finger span as rough depth proxy
    return SIMD3<Float>(x, y, fixedDepth)
}
```

### 10.5 What Can Be Validated on iPad

| VP Metric | iPad Can Validate |
|---|---|
| Axis sign conventions (X left/right) | ✅ Partially — if lateral axis is visible |
| Depth axis sign | ❌ No reliable Z |
| Face normal direction (rough) | ✅ Via wrist-to-MCP direction in 2D |
| Smoothing filter behavior | ✅ At 30–60 Hz |
| Hit detection logic (2D approximation) | ✅ With large tolerance |
| Mapping gain tuning (XY only) | ✅ |
| Rotation-to-translation coupling | ❌ No orientation data |
| Per-joint confidence gating | ✅ confidence field available |
| Guided capture step detection | ✅ For lateral/vertical movements |

***

## 11. Implementation Checklist

### `TableTennisExperienceHandInput.swift`

- [ ] Require `SpatialTrackingSession` with `.hand` configuration before reading any `AnchorEntity` transforms
- [ ] Switch from `anchorUpdates` to `HandTrackingProvider.latestAnchors` polled inside a 90 Hz `Task.sleep` loop, OR keep `anchorUpdates` but also poll `handAnchors(at: displayLinkTimestamp)` for predicted access
- [ ] Capture separate predicted anchor (`.trackingMode: .predicted`) and continuous anchor (`.trackingMode: .continuous`) simultaneously; pass both downstream
- [ ] Log `handAnchor.isTracked` and timestamp every frame to trace

### `TableTennisExperienceHandMapping.swift`

- [ ] Replace arbitrary reference normal initialization with deterministic first-frame sign using head forward direction (see §4.3)
- [ ] Implement chirality-aware lateral axis: swap cross-product order for `.left` hand (see §4.2)
- [ ] Apply grip offset in palm-local frame, not world frame (see §5.3)
- [ ] Create `tableLocalPose = tableWorldTransform.inverse * rawHandWorldPose` — ensure exact transform inversion (see §5.2)
- [ ] Verify depth sign mapping: "hand toward camera" should map to expected table Z sign (see §5.4)
- [ ] Store `mappedFaceNormal` and `mappedFaceAxis` as separate named properties; assert they are antiparallel
- [ ] Remove any code that maintains two separate paddle entities (hand-attached + table); one entity, one space

### `TableTennisExperiencePhoneMotion.swift`

- [ ] Implement alignment quaternion calibration at session start (see §6.2)
- [ ] Use `CMAttitudeReferenceFrameXArbitraryZVertical` for iPhone attitude[^33]
- [ ] Switch blend factor dynamically based on `rotationRate` magnitude from phone
- [ ] On phone disconnect, fall back to VP orientation only (do not freeze)

### `TableTennisExperienceHandHitDetection.swift`

- [ ] Split into two paths: `hitPose` (predicted/raw) and `renderPose` (filtered)
- [ ] Implement swept OBB capsule vs. ball sphere test (see §8.2)
- [ ] Add all six gating criteria (see §8.4)
- [ ] Log `HitRejectReason` every frame where visual cross is possible but no hit
- [ ] Apply velocity finite-difference with spike rejection (clamp `|dV/dt| < maxAcceleration`)
- [ ] Apply safety clamps on ball response output (maxBallSpeed, maxSpinRate)

### `VisionHandTraceStore*.swift`

- [ ] Extend schema to include all fields in §9.1 JSONL schema
- [ ] Add `guided_step` and `guided_pass` fields
- [ ] Store both `raw_pose_*` and `hit_pose_*` separately (not just final pose)
- [ ] Store `hit_reject_reason` for every frame

### `VisionHandTraceReplay.swift`

- [ ] Implement `replay_mapping()` mode: re-run mapping code on stored raw joint transforms, compare to stored mapped pose
- [ ] Implement `replay_hit()` mode: re-run hit detection on stored hit/ball state, compare decisions
- [ ] Render debug normals, hit box, and ball trajectory from trace data

### `scripts/vision_hand_trace.py`

- [ ] Add axis sign verification plots for each guided capture step
- [ ] Add rotation-to-translation coupling plot (angular velocity vs. position delta)
- [ ] Add hit rejection reason histogram
- [ ] Add regression comparison between two traces

### `iPadCameraHandInput*.swift`

- [ ] Fix Vision coordinate Y-flip: `y_display = 1.0 - y_vision`[^40][^41]
- [ ] Apply One Euro filter to 2D point positions only (no Z filtering — Z is fixed)
- [ ] Annotate clearly that depth axis cannot be validated on iPad
- [ ] Disable smoothing that was causing lag: replace with lightweight 1€ at `fcmin = 5 Hz, β = 0.5`

### `PaddleControllerClient.swift` / `PaddleControllerNetworking.swift`

- [ ] On Bonjour stale endpoint detection (connection timeout > 3 s), remove endpoint from active list and restart browse — do not retry same endpoint[^14]
- [ ] Log `bonjour_state` transitions to trace
- [ ] On phone disconnect, set `phone_connected = false` in trace record — do not silently continue with stale motion data

***

## 12. Recommendations Ranked by Priority

| Rank | Recommendation | Evidence Strength | Feasibility | Expected Gameplay Impact |
|---|---|---|---|---|
| 1 | **Eliminate second paddle entity; use one entity in table-local space** | Apple-documented (one entity, one space) | High | Eliminates facing-inversion bug entirely |
| 2 | **Use ARKit predicted anchor for hit pose** | Apple-documented (visionOS 2+)[^4][^8] | High | Eliminates visual-cross/no-hit |
| 3 | **Apply grip offset in palm-local frame** | General math (section 5.3) | High | Eliminates wrist-twist-translates-paddle |
| 4 | **Deterministic first-frame sign from head forward** | Inferred from coordinate geometry | High | Eliminates random face-normal inversion on start |
| 5 | **Chirality-correct cross-product order for left hand** | Inferred from Apple engineer post[^12] | High | Fixes left-hand paddle facing |
| 6 | **One Euro filter on render pose only, raw on hit proxy** | Best practice (One Euro)[^21][^22] | Medium | Eliminates smoothing lag on hit detection |
| 7 | **Swept OBB/capsule collision** | General graphics best practice[^6][^36] | Medium | Eliminates tunneling/missed hits on fast swings |
| 8 | **Ball velocity safety clamps** | Physics + tuning | High | Eliminates explosive launch |
| 9 | **Verify depth axis sign via guided capture** | Engineering judgment | High | Fixes forward-motion not mapping to table depth |
| 10 | **SpatialTrackingSession for AnchorEntity transforms** | Apple-documented (visionOS 2+)[^16][^17] | High | Ensures transform data is valid |

***

## 13. Key Uncertainties and Required Experiments

| Uncertainty | Experiment / Trace Needed |
|---|---|
| Exact wrist joint +X/+Y/+Z axes on device | Attach debug axis spheres to wrist in guided capture; log `joint_world_transforms.wrist`; compare column 0/1/2 directions to head-up and head-forward vectors |
| Whether predicted anchor overshoots during fast swings | Log predicted vs. continuous position delta per frame during guided Step 15 (smash); measure overshoot magnitude |
| Correct depth axis sign in table-local mapping | Run guided capture Steps 5–6 (forward/back); check sign of `mapped_pose_position.z` delta |
| Left-hand chirality axis direction on device | Repeat guided capture with left hand; compare `raw_face_normal_world` direction to right-hand trace at same pose |
| One Euro optimal parameters for paddle | Sweep `fcmin` [0.5, 1.0, 2.0] × `β` [0.05, 0.1, 0.2] in replay; measure RMSE to hit pose and subjective lag at 90 Hz |
| visionOS 26 actual hand tracking rate | Log `ts` delta between consecutive `anchorUpdates`; compute Hz histogram |
| Bonjour stale endpoint — exact disconnect detection time | Log Bonjour connection state transitions; measure time from iPhone UI showing "active" to `0 Hz` logged |
| Whether `AnchorEntity.trackingMode = .predicted` works for ARKit `HandTrackingProvider` | Test on device: create both `.predicted` and `.continuous` anchors; compare position delta at fast swings |

***

## 14. Sources

| # | Source | URL | Relevance |
|---|---|---|---|
| 1 | Apple WWDC23: Meet ARKit for spatial computing | https://developer.apple.com/videos/play/wwdc2023/10082/ | Establishes visionOS ARKit coordinate systems, hand skeleton joint names, `originFromAnchorTransform` semantics |
| 2 | Apple WWDC24: Build a spatial drawing app with RealityKit | https://developer.apple.com/videos/play/wwdc2024/10104/ | Demonstrates `SpatialTrackingSession` requirement for transform access; AnchorEntity hand tracking for drawing app |
| 3 | Apple WWDC24: Create enhanced spatial computing experiences with ARKit | https://developer.apple.com/videos/play/wwdc2024/10100/ | Confirms 90 Hz hand tracking update rate in visionOS 2; predicted hand anchors API |
| 4 | Reconstructing Reality — ARKit Hand Tracking Basics (Peachpit) | https://www.peachpit.com/articles/article.aspx?p=3197435 | Clear explanation of `originFromAnchorTransform × anchorFromJointTransform` formula with Swift code |
| 5 | Step Into Vision: ARKit Hand Tracking Basics | https://stepinto.vision/example-code/arkit-hand-tracking-basics/ | Complete working Swift code; `setTransformMatrix(transform * jointTransform, relativeTo: nil)` |
| 6 | Apple Developer Forums: Retrieve AnchorEntity Position | https://forums.developer.apple.com/forums/thread/762722 | Confirms `SpatialTrackingSession` is required to read AnchorEntity transform in code |
| 7 | Apple Developer Forums: What is the reason for hand-tracking joint axes? | https://developer.apple.com/forums/thread/752795 | Apple engineer confirms right/left hand chirality: left is 180° X-axis rotation mirror of right |
| 8 | Stuart Varrall: Hand Tracking in VisionOS | https://varrall.substack.com/p/hand-tracking-visionos | visionOS 1 hand tracking overview; joint hierarchy; limitations |
| 9 | Upload VR: visionOS 2 Improves Hand Tracking | https://www.uploadvr.com/visionos-2-improves-apple-vision-pro-hand-tracking/ | Confirms 30 Hz → 90 Hz upgrade; prediction feature |
| 10 | Road to VR: VisionOS 2 Latency Improvement | https://www.roadtovr.com/visionos-2-hand-tracking-latency-prediction/ | Estimated 127.7 ms total latency in visionOS 1; prediction reduces perceived latency |
| 11 | Apple Developer Forums: Attach hand in VisionOS | https://forums.developer.apple.com/forums/thread/759697 | Using `DeviceAnchor` to face entity toward user; wrist direction extraction |
| 12 | Apple Developer Forums: Hand Tracking Palm toward face | https://forums.developer.apple.com/forums/thread/763704 | Chirality coordinate system explanation; wrist/thumb/little finger triangle for palm normal |
| 13 | Step Into Vision: How to Set Tracking Mode | https://stepinto.vision/example-code/how-to-set-tracking-mode-for-a-hand-anchors/ | `.continuous` vs `.predicted` behavior comparison |
| 14 | WWDC25: What's New in visionOS 26 | https://developer.apple.com/videos/play/wwdc2025/317/ | "Up to 3× faster hand tracking" in visionOS 26 |
| 15 | WWDC25: Explore Spatial Accessory Input | https://developer.apple.com/videos/play/wwdc2025/289/ | `AccessoryAnchor` velocity/angular velocity properties; predicted vs. continuous tracking mode |
| 16 | Casiez et al.: The 1€ Filter | https://gery.casiez.net/publications/CHI2012-casiez.pdf | Original One Euro filter paper: adaptive low-pass filter for noisy human motion signals |
| 17 | GitHub: casiez/OneEuroFilter | https://github.com/casiez/OneEuroFilter | Reference implementation; parameter tuning guidelines (fcmin, β) |
| 18 | VisionOS Watch Tutorial (Zevez7) | https://www.youtube.com/watch?v=OAvGewbz-uo | Practical demonstration of wrist joint axes: top of wrist = -Y, width = Z axis, right hand |
| 19 | GitHub: XanderXu/HandVector | https://github.com/XanderXu/HandVector | Gesture matching library; cosine similarity for joint transforms; simulator hand testing |
| 20 | GitHub: Improbable-AI/VisionProTeleop | https://github.com/Improbable-AI/VisionProTeleop | Streaming hand/wrist/finger tracking over WiFi; reference for joint extraction |
| 21 | Stack Overflow: Understanding ARKit Transform Matrices | https://stackoverflow.com/questions/52231542/understanding-arkit-world-transform-matrices | Column major layout; column 3 = translation; columns 0-2 = rotation axes |
| 22 | Stack Overflow: VisionOS predicted hand tracking | https://stackoverflow.com/questions/79221811/predicted-hand-tracking-in-vision-os-2-0 | Community inference that Kalman filter is used internally; no Apple confirmation |
| 23 | Mark Horgan: Physics in RealityKit | https://markhorgan.com/blog/physics-in-realitykit/ | Kinematic body mode; `PhysicsMotionComponent`; `addForce` for dynamic balls |
| 24 | Adam Heins: CCD Visual | https://adamheins.com/blog/ccd-visual | Continuous collision detection and swept volume explanation |
| 25 | Reddit: VR Table Tennis Physics (Unity) | https://discussions.unity.com/t/vr-table-tennis-physics/946361 | Kinematic paddle, continuous dynamic collision, ball `Vector3.reflect` with face normal |
| 26 | WWDC24: Discover RealityKit APIs | https://developer.apple.com/videos/play/wwdc2024/10103/ | `SpatialTrackingSession` new in visionOS 2; querying entity position; hand distance throttle example |
| 27 | Apple WWDC20: Detect Body and Hand Pose with Vision | https://developer.apple.com/videos/play/wwdc2020/10653/ | `VNDetectHumanHandPoseRequest` basics; coordinate system (Y flipped vs. UIKit); converting Vision → AVFoundation coords |
| 28 | CocoaHeads Aachen 2024: VisionPro Tracking Capabilities | https://hci.rwth-aachen.de/files/CocoaHeads/2024/CocoaHeads-Aachen-2024-08-Vision-Pro-Tracking-Capabilities-Matthias-Weber.pdf | Comprehensive overview of all visionOS tracking APIs; lag notes; predicted timestamp example |
| 29 | N-euro Predictor arXiv | https://arxiv.org/html/2602.21702v1 | Successor to One Euro filter; neural network–based approach for motion smoothing |
| 30 | Physics of Ping-Pong Ball Juggling (Portland State) | https://pdxscholar.library.pdx.edu/cgi/viewcontent.cgi?article=1265&context=phy_fac | Ball-paddle collision physics; tangential coefficient of restitution; spin analysis |

---

## References

1. [Reconstructing Reality | Hand-Tracking - Peachpit](https://www.peachpit.com/articles/article.aspx?p=3197435)

2. [ARKit Hand Tracking Basics](https://stepinto.vision/example-code/arkit-hand-tracking-basics/) - A simple RealityKit scene that uses HandTrackingProvider to update anchors on our hands.

3. [iOSDevUK2024-VisionPro-Tracking](https://hci.rwth-aachen.de/files/CocoaHeads/2024/CocoaHeads-Aachen-2024-08-Vision-Pro-Tracking-Capabilities-Matthias-Weber.pdf)

4. [visionOS 2 Also Improves Apple Vision Pro's Hand Tracking](https://www.uploadvr.com/visionos-2-improves-apple-vision-pro-hand-tracking/) - visionOS 2 brings major improvements to hand tracking on Apple Vision Pro and expands the headset's ...

5. [VisionOS 2 Improvement Targets Key Vision Pro Critique Among ...](https://www.roadtovr.com/visionos-2-hand-tracking-latency-prediction/) - For basic Vision Pro interactions like navigating apps and scrolling web pages, the headset’s look-a...

6. [Continuous Collision Detection as a Visual Effect - Adam Heins](https://adamheins.com/blog/ccd-visual) - Continuous collision detection is useful in physics engines and can also look quite cool.

7. [Module ccd Copy item path](https://docs.rs/bevy_falling_sand/latest/bevy_falling_sand/physics/dynamics/ccd/index.html) - Contains components and functionality for Continuous Collision Detection.

8. [Explore Spatial Accessory Input on visionOS: A Developer's Guide to Immersive App Creation](https://manuals.plus/video/1c7267d566904db6d98a3faec94f02172b5b3cf391d45095aabea9317983bb66) - This session from WWDC25 introduces developers to the new spatial accessory support on visionOS, ena...

9. [What's new in visionOS 26 - WWDC25 - Videos](https://developer.apple.com/videos/play/wwdc2025/317/) - ARKit. Find out how you can build more engaging apps and games using faster hand tracking and input ...

10. [WWDC25: What's new in visionOS 26 | Apple](https://www.youtube.com/watch?v=81bsjbTN88g) - ... ARKit. Find out how you can build more engaging apps and games using faster hand tracking and in...

11. [visionOS 2 will bring greatly improved hand tracking to Apple Vision ...](https://mixed-news.com/en/vision-pro-visionos-2-hand-tracking/) - With visionOS 2, the hand tracking update rate is increased from a low 30 Hz to the display's frame ...

12. [What is the reason the hand-tracking joints have these axes? visionOS](https://developer.apple.com/forums/thread/752795)

13. [Hand tracking in VisionOS - by Stuart Varrall](https://varrall.substack.com/p/hand-tracking-in-visionos) - It allows the device to keep track of a user's hand position, rotation and size (transform) in the s...

14. [Hand tracking in VisionOS](https://buttondown.com/varrall/archive/hand-tracking-in-visionos/) - Updated for visionOS 1.0 beta 2 Hand Tracking is a key feature of the Vision Pro, enabling the main ...

15. [How to set tracking mode for a Hand Anchors](https://stepinto.vision/example-code/how-to-set-tracking-mode-for-a-hand-anchors/) - The default tracking mode “.continuous” is very accurate but it can lag slightly behind. We can also...

16. [Build a spatial drawing app with RealityKit - WWDC24](https://developer.apple.com/videos/play/wwdc2024/10104/?time=69) - Harness the power of RealityKit through the process of building a spatial drawing app. As you create...

17. [Retrieve AnchorEntity (Hand Locations) Position through update(context: Scene) function](https://forums.developer.apple.com/forums/thread/762722)

18. [How to Access Hand Anchor Transform Data with Spatial Tracking ...](https://stepinto.vision/example-code/how-to-access-hand-anchor-transform-data-with-spatial-tracking-session/) - When using Spatial Tracking Session with Hand Anchors, we gain access to the anchors transform data....

19. [VisionOS Hand Tracking Tutorial (Part 2) – Real-Time Hand Tracking with RealityKit & ARKit](https://www.youtube.com/watch?v=OAvGewbz-uo) - In Part 2 of this VisionOS tutorial series, you'll learn how to access and visualize real-time hand ...

20. [Predicted hand tracking in Vision OS 2.0 - Stack Overflow](https://stackoverflow.com/questions/79221811/predicted-hand-tracking-in-vision-os-2-0) - I would like to know how predicted hand tracking works in ARKit. Does it use the Kalman filter, or d...

21. [[PDF] a simple speed-based low-pass filter for noisy input in ... - Géry Casiez](https://gery.casiez.net/publications/CHI2012-casiez.pdf) - The 1€ filter (“one Euro filter”) is a simple algorithm to filter noisy signals for high precision a...

22. [casiez/OneEuroFilter: Algorithm to filter noisy signals for ... - GitHub](https://github.com/casiez/OneEuroFilter) - The 1€ filter ("one Euro filter") is a simple algorithm to filter noisy signals for high precision a...

23. [VNDetectHumanBodyPose3DRequest Gives Inconsistent Results](https://forums.developer.apple.com/forums/thread/744794)

24. [Robust 3D Hand Pose Estimation in Single Depth Images - arXiv](https://arxiv.org/abs/1606.07253) - We propose to first project the query depth image onto three orthogonal planes and utilize these mul...

25. [RealityKit – Rotating an Entity affects its Scale](https://stackoverflow.com/questions/72267172/realitykit-rotating-an-entity-affects-its-scale) - I am loading an entity using the USDZ file. I want after loading the entity, I want to rotate is for...

26. [WWDC24: Create enhanced spatial computing experiences with ARKit | Apple](https://www.youtube.com/watch?v=eCMisjfNcNg&vl=zh-Hans) - Learn how to create captivating immersive experiences with ARKit’s latest features. Explore ways to ...

27. [Quickly track your hands](https://developer.apple.com/forums/thread/765816)

28. [Implementing Custom Hand Gestures on Apple Vision](https://www.danieltperry.me/post/implementing-hand-gestures-on-apple-vision/) - The goal of this tutorial is to use ARKit hand tracking data to implement custom hand gestures insid...

29. [VR Table Tennis Physics - Unity Discussions](https://discussions.unity.com/t/vr-table-tennis-physics/946361) - The paddle must be able to detect collisions with the rigidbody ball, so the paddle needs to also be...

30. [Physics in RealityKit - Mark Horgan](https://markhorgan.com/blog/physics-in-realitykit/)

31. [CMAttitude Class (CoreMotion)](https://learn.microsoft.com/en-us/dotnet/api/coremotion.cmattitude?view=net-ios-26.0-10.0) - Used to pull spacial information from the device in either quaternion, rotation matrix or with 3D an...

32. [[PDF] What's New in Core Motion - Huihoo](https://docs.huihoo.com/apple/wwdc/2011/session_423__whats_new_in_core_motion.pdf)

33. [How to understand initial reference frame of iOS 8 device attitude？](https://stackoverflow.com/questions/32162877/how-to-understand-initial-reference-frame-of-ios-8-device-attitude/32163093) - In apple developer document about Event Handling Guide for iOS we can find a statement “Core Motion ...

34. [One Euro Filter for Noisy Signals | PDF | Low Pass Filter - Scribd](https://www.scribd.com/document/898509293/Casiez-et-al-1-eur-filter) - The 1e filter, or 'one Euro filter', is a simple adaptive low-pass filter designed to reduce noise i...

35. [GitHub - MKSharaf/OneEuroFilterExplained: This is my attempt at explaining 1€ Filter, or One Euro Filter. Hope you find it useful](https://github.com/MKSharaf/OneEuroFilterExplained) - This is my attempt at explaining 1€ Filter, or One Euro Filter. Hope you find it useful - MKSharaf/O...

36. [Collision detection](https://www.cs.auckland.ac.nz/compsci777s2c/archive/2005/lectures/Jarno/lecture6.pdf)

37. [Paddle Angle and Ball Spin in Table Tennis](https://www.isjos.org/ISJOSv11p4-TableTennisSpin.pdf)

38. [Spin Doctor: A ping pong physics simulation](http://sonic.net/~goddard/home/spin/docs/spin.html)

39. [Understanding Spin in Table Tennis: Physics, Technique, and ...](https://topspin11.com/science/spin/) - Table tennis spin explained: Magnus effect physics, 4 spin types with RPM data, rubber properties (t...

40. [Detect Body and Hand Pose with Vision - WWDC20 - Apple Developer](https://developer.apple.com/videos/play/wwdc2020/10653/) - Explore how the Vision framework can help your app detect body and hand poses in photos and video. W...

41. [Convert points from Vision coordinates to UIKit coordinates in VNDetectHumanHandPoseRequest](https://stackoverflow.com/questions/68280813/convert-points-from-vision-coordinates-to-uikit-coordinates-in-vndetecthumanhand) - I'm trying to implement Detecting Hand Poses with Vision in ARSCNView. I've successfully made the VN...
