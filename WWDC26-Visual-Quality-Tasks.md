# WWDC26 Visual Quality Task Plan

Status: implementation tracked. Compile-safe fallback paths build with XROS 26.5, and native xrOS 27 visual API paths build with `/Applications/Xcode-beta.app` on 2026-06-20. True baked lightmap atlas production remains an authored Reality Composer Pro 3 asset task.
Created: 2026-06-20.

## Purpose

Implement the WWDC26 visual-quality recommendations that are still missing from BouncyBall. The previous visual pass only covered a bounded code-native slice: ball spin markers, table edge detail, net readability, paddle material cleanup, and removal of the duplicate hand-mounted paddle visual. This plan covers the remaining table and paddle quality work: authored assets, better materials, soft contact shadows, lightmaps, physical space lighting, projective training lights, LOD, and thermal quality adaptation.

## Source Docs Read

- `/Users/mike/Developer/test-projects/BouncyBall/SPEC.md`
- `/Users/mike/Developer/test-projects/BouncyBall/GOAL.md`
- `/Users/mike/Developer/test-projects/BouncyBall/WWDC25-26-Table-Tennis-Executive-Roadmap.md`
- `/Users/mike/Developer/test-projects/BouncyBall/README.md`
- `/Users/mike/Developer/test-projects/BouncyBall/Packages/RealityKitContent/README.md`
- `/Users/mike/Developer/test-projects/BouncyBall/BouncyBall Vision Pro Hand-Mounted Paddle  Architecture & Math Reference.md`
- `/Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md`
- `/Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-280 - Iterate your spatial scenes faster with Reality Composer Pro 3.md`
- `/Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-287 - Build next-generation experiences with visionOS 27.md`
- `/Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-393 - Supercharge your spatial workflows with Reality Composer Pro 3.md`

## Current State

- The scene now prefers bundled `AuthoredTable.usda` from `Packages/RealityKitContent` and keeps the procedural table as a diagnostics fallback.
- The visual polish slice added table edge bands, ball spin markers, authored-table loading, paddle material/opacity controls, fallback contact shadows, native xrOS 27 soft-shadow hooks, projective training light hooks, surroundings-light hooks, and thermal quality diagnostics.
- The paddle architecture now expects one visible table-local paddle, so all future paddle visuals must use the single `paddleProxyEntity` path.
- Gameplay collision must remain separate from visual geometry.
- visionOS 27 or future-only APIs are compiler and availability guarded with a current-SDK fallback using `BOUNCYBALL_HAS_REALITYKIT27_VISUALS`.
- Native soft shadows, projective textures, physical space lighting, authored USD loading, and lightmap API readiness are implemented. Bundled baked lightmap atlas textures are still missing.

## Non-Goals

- Do not replace the physics engine.
- Do not make authored USD assets mandatory for the first compile-safe pass.
- Do not reintroduce a second hand-attached paddle.
- Do not implement real paddle object tracking in this visual-quality pass.
- Do not require visionOS 27 APIs for basic table-tennis play.

## Task Backlog

### 1. Visual Quality Configuration

- [x] Add a `TableTennisVisualQualitySettings` model or equivalent state on `TableTennisExperienceModel`.
- [x] Add quality levels: `off`, `balanced`, `high`, and `diagnostic`.
- [x] Route quality settings into scene build and update paths without changing simulation state.
- [x] Add diagnostics that report active visual features: native shadows, fallback shadows, authored asset, lightmaps, projective lights, physical space lighting, LOD tier, thermal tier.
- [x] Add a single reset path that rebuilds visual-only entities without resetting the rally.

Acceptance:
- Visual quality can be switched without changing ball physics, paddle hit detection, score, or table transform calibration.

### 2. Code-Native Table and Paddle Baseline

- [x] Refine procedural table material into separate tabletop, edge, underside, leg, line, and net-post materials.
- [x] Add subtle bevel-like geometry using small edge strips where RealityKit procedural boxes currently read too sharp.
- [x] Improve line clarity with slightly raised, non-z-fighting line geometry and consistent white material.
- [x] Add table underside detail that makes the table thickness and scale read from low angles.
- [x] Refine paddle materials: rubber roughness, rim material, handle material, and grip bands.
- [x] Add visible front/back paddle face contrast that remains readable in `Hand`, `Phone Held`, `Phone`, and `Auto` modes.
- [x] Keep the cyan hit-box visualization diagnostic-only or disable it outside diagnostic quality.

Acceptance:
- The procedural fallback looks materially distinct from the pre-polish table.
- Paddle front, back, rim, and handle are visually separable.
- No extra visible paddle entity appears.

### 3. Contact Shadow Fallback

- [x] Implement compile-safe fallback contact shadows using flat translucent geometry under the ball, paddle, net posts, and table legs.
- [x] Add one ball shadow entity that follows the ball and scales/fades with height above table or floor.
- [x] Add one paddle shadow entity that follows the render pose, not the hit pose.
- [x] Add static table-leg and net-post grounding shadows.
- [x] Keep fallback shadows parented to the table scene root and excluded from collision.

Acceptance:
- The scene has grounding shadows even when native soft-shadow APIs are unavailable.
- Ball height is easier to read during bounces.
- Paddle distance from the table is easier to read during hand and phone-held play.

### 4. Native Soft Shadows

- [x] Audit the local SDK for `SpotLightComponent.Shadow`, `lightSize`, and shadow quality API names.
- [x] Add a dedicated scene-lighting builder, for example `buildVisualLighting(into:)`.
- [x] Add a key spotlight aimed at the table center.
- [x] Configure soft shadow `lightSize` and medium quality where the API compiles. Implemented behind xrOS 27 SDK flags.
- [x] Use medium shadow quality by default because WWDC26 notes low quality stays hard and high quality costs more. High/diagnostic uses high, thermal-limited mode uses low.
- [x] Add a high-quality mode for screenshots and short proof captures.
- [x] Keep fallback contact shadows enabled when native soft shadows are unavailable or disabled.
- [x] Verify ball, paddle, net, and table legs cast or receive readable shadows through the fallback path.

Acceptance:
- Native soft shadows compile behind the correct guards.
- Medium quality produces soft contact shadows in simulator or on device.
- Quality downgrades cleanly when thermal tier requires it.

### 5. Authored Table Asset Pipeline

- [x] Decide whether to create or import a USD table asset in `Packages/RealityKitContent`.
- [x] If importing, store source asset notes and generated import bundle paths.
- [x] Build the table as an authored visual entity with tabletop, edges, net posts, legs, and materials.
- [x] Preserve the existing simple simulation table dimensions and collision math.
- [x] Map the authored asset origin to the canonical table transform used by hand mapping.
- [x] Add a compile-time or runtime fallback to the procedural table.
- [x] Add a debug toggle to compare authored and procedural table visuals.

Acceptance:
- Authored table can replace the visual table without changing ball collision, table hit rules, or hand mapping.
- Procedural table remains available as a fallback.

### 6. Lightmaps for Static Content

- [ ] Use Reality Composer Pro 3 lightmaps for static table, legs, net posts, and any static floor or environment anchor. Remaining: bake and export atlas textures from Reality Composer Pro 3.
- [ ] Bake indirect lighting and ambient occlusion where the authored asset pipeline exists. Remaining: no baked atlas is bundled yet.
- [x] Keep dynamic objects such as ball and paddle out of baked lightmap assumptions.
- [ ] Store lightmap textures in the asset bundle, not as ad hoc generated runtime files. Remaining: add exported atlas textures after the RCP 3 bake.
- [x] Add a fallback path when lightmap components or assets are unavailable.

Acceptance:
- Static table areas, especially underside and corners, read with bounced light or ambient occlusion.
- Dynamic paddle and ball remain visually coherent with the baked table.

### 7. Projective Training Lights

- [x] Prototype projective spotlight textures for serve target zones, return zones, and guided-capture axis cues behind xrOS 27 SDK flags.
- [x] Gate projective texture APIs by compiler and availability checks.
- [x] Add a plain-material fallback: table-surface target decals or thin translucent planes.
- [x] Keep training projections separate from normal match mode unless explicitly enabled.
- [x] Add diagnostics showing which projection path is active.

Acceptance:
- A serve or target zone can be projected or displayed on the table without affecting collision.
- The fallback path works on the current SDK.

### 8. Physical Space Lighting

- [x] Audit the local SDK for the spotlight or point-light surroundings-light component names.
- [x] Add physical space lighting only behind guards and only where the xrOS 27 surroundings-light API compiles.
- [x] Apply it to optional training or room-light effects, not to core table readability.
- [x] Add a current-SDK fallback that keeps effects contained to virtual table entities.
- [x] Add a runtime status field that says whether physical space lighting is active, unsupported, or disabled.

Acceptance:
- The app builds and runs when physical space lighting is unavailable.
- When available, optional virtual light effects can interact with surrounding room surfaces.

### 9. Ball and Paddle Material Upgrade

- [x] Replace ball dot markers with a more deliberate spin-readable pattern or authored texture.
- [x] Consider a subtle seam, logo-like stripe, or asymmetric decal that reads during fast rotation.
- [x] Keep material contrast high enough for simulator screenshots and Vision Pro display.
- [x] Use RCP3 Shader Graph or PBR Surface 2 only after asset pipeline support exists.
- [x] Add a lower-cost code-native material fallback.
- [x] Tune paddle rubber and handle materials so the paddle does not look translucent unless diagnostic mode requires it.

Acceptance:
- Ball spin is readable in replay and live rally.
- Paddle looks like one coherent physical object, not a debug proxy, in normal play.

### 10. Net Readability and Cloth Feedback

- [x] Preserve the existing visionOS 27 cloth gate and static net fallback.
- [x] Improve static net material, edge tape, posts, and top band readability.
- [x] If cloth simulation is available, tune spring stiffness, friction, damping, and contact response for quick table-tennis impacts.
- [x] Add an impact flash or brief deformation marker for net clips if cloth is unavailable.
- [x] Keep net visual feedback separate from rally scoring logic.

Acceptance:
- Net is clearly visible from normal player viewpoint.
- Ball-net contact is visible even when cloth simulation is unavailable.

### 11. LOD and Thermal Quality Tiers

- [x] Add a thermal-state observer using `ProcessInfo.thermalStateDidChangeNotification`.
- [x] Add quality downgrades for serious or critical thermal states:
  - lower native shadow quality
  - disable projective lighting
  - disable physical space lighting
  - reduce trajectory marker count or update rate
  - prefer procedural or lower-detail asset variants
  - reduce cloth quality or use static net fallback
- [ ] Add LOD groups for authored table, paddle, and optional training effects once lower-detail authored variants exist.
- [ ] Prefer camera-distance LOD for table-side details and screen-area LOD for small training effects. Remaining: no lower-detail variants are bundled yet.

Acceptance:
- Thermal downgrade is logged and visible in diagnostics.
- Visual quality degrades gracefully without changing physics.

### 12. Visual QA and Proof

- [x] Build the `BouncyBall` visionOS scheme.
- [x] Launch on Apple Vision Pro simulator when available.
- [x] Capture screenshots for:
  - normal match with procedural fallback
  - normal match with authored table
  - hand or phone-held paddle visible
  - ball near table with shadow visible
  - training projection enabled, if implemented
  - thermal or low-quality fallback state
- [x] Use screenshot files under `/tmp` with timestamped names.
- [x] Confirm no duplicate paddle appears.
- [x] Confirm ball, paddle, and net visuals do not alter collision behavior.
- [x] Confirm current `Hand`, `Phone Held`, `Phone`, `Auto`, `Manual`, and `Manipulate` modes still compile and remain selectable.

Suggested build command:

```bash
xcodebuild -project /Users/mike/Developer/test-projects/BouncyBall/BouncyBall.xcodeproj \
  -scheme BouncyBall \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  -derivedDataPath /Users/mike/Library/Developer/Xcode/DerivedData \
  build
```

## Implementation Order

1. Add visual-quality settings and diagnostics.
2. Add fallback contact shadows and refine current procedural materials.
3. Add guarded native soft shadows.
4. Add screenshot proof and fix visual overlap or readability issues.
5. Add authored table asset pipeline in `RealityKitContent`.
6. Add projective training lights with fallback decals.
7. Add physical space lighting as an optional guarded enhancement.
8. Add lightmap API readiness and document the remaining RCP 3 baked-atlas task.
9. Add LOD and thermal quality tiers.

## Done When

- Table, ball, paddle, and net look intentionally authored or polished in normal play.
- Soft grounding is present through native shadows or fallback contact shadows.
- Static table content can use baked light where authored assets are available.
- Optional future APIs are guarded and have fallbacks.
- Visual features are observable in diagnostics.
- The relevant visionOS build passes.
- Simulator or device screenshots prove the visual improvement.
- Existing gameplay simulation, hit detection, score, table transform, and paddle mode behavior are unchanged.
