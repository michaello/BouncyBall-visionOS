# WWDC25 and WWDC26 Table Tennis Roadmap

Executive summary for BouncyBall, focused on visionOS, RealityKit, ARKit, SwiftUI, and game-facing features that can improve the table tennis experience.

## Executive Position

The most valuable direction is not spatial accessories yet. Apple spatial accessory APIs are built around recognized or custom hardware that includes LEDs, IMU, and Bluetooth. An iPhone is not currently exposed as a generic spatial accessory anchor. For the current game, the better path is to treat iPhone as a high-rate motion controller and fuse it with Vision Pro hand tracking or future object tracking.

The highest leverage additions are:

1. Phone-held paddle fusion using current iPhone IMU samples plus Vision Pro hand pose.
2. Real paddle tracking with ARKit object tracking when visionOS 27 APIs are available.
3. RealityKit visual and audio polish: soft shadows, lightmaps, projective textures, physical space lighting, LOD, and reverb.
4. Entity-attached SwiftUI controls and spatial overlays for calibration, drills, and replay.
5. Nearby multiplayer or coaching via SharePlay and ARKit shared spatial context.

Current code already has strong foundations:

- Paddle modes include Hand, Phone, Manual, Manipulate, and Auto in [TableTennisTypes.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisTypes.swift:30).
- The iPhone controller already sends attitude, rotation rate, user acceleration, and gravity in [PaddleControllerMessages.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/Shared/PaddleControllerMessages.swift:79).
- The scene is mostly procedural geometry in [TableTennisExperienceSceneBuilder.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceSceneBuilder.swift:11), so visual upgrades have a clear target.
- A visionOS 27-gated cloth net path already exists in [TableTennisExperienceClothNet.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceClothNet.swift:7).

## Ranked Additions

| Rank | Addition | Why it matters | API / framework | Source |
|---:|---|---|---|---|
| 1 | Phone-held paddle fusion | Best near-term way to make the iPhone feel like a physical paddle without custom hardware. Use hand tracking for position and iPhone IMU for face angle, swing speed, and spin estimate. | ARKit hand tracking, Core Motion, existing Multipeer controller protocol | Existing motion packet in [PaddleControllerMessages.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/Shared/PaddleControllerMessages.swift:79) |
| 2 | Real paddle object tracking | Track a physical paddle or marker-mounted paddle as a real object. Use rendered pose for visual alignment and metric pose for hit math. | ARKit object tracking, Reference Object Configuration, Coordinate Space Correction | WWDC26 object tracking transcript: high-frame-rate tracking and metric pose at [wwdc2026-283](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-283 - Explore enhancements to visionOS object tracking.md:118>) |
| 3 | Marker-mounted paddle fallback | If a photorealistic paddle model is not reliable, mount a trained marker on the paddle. | ARKit reference object training, Create ML | WWDC26 says a 3D printed marker can track handheld objects at [wwdc2026-283](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-283 - Explore enhancements to visionOS object tracking.md:160>) |
| 4 | Authored table asset | Replace procedural table boxes with a real USD table, net posts, table edges, and material detail. | Reality Composer Pro 3, USD, RealityKit ModelEntity | RCP3 imports and optimizes USD assets at [wwdc2026-280](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-280 - Iterate your spatial scenes faster with Reality Composer Pro 3.md:118>) |
| 5 | Lightmapped environment | Use baked indirect lighting for a more grounded table scene without runtime lighting cost. | Reality Composer Pro 3 Lightmap component, RealityKit lightmaps | Lightmaps described at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:112>) and [wwdc2026-280](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-280 - Iterate your spatial scenes faster with Reality Composer Pro 3.md:326>) |
| 6 | Soft shadows | Add soft contact shadows under ball, paddle, net, and table so the scale reads correctly. | SpotLightComponent.Shadow, shadow lightSize, shadow quality | Soft shadows and performance tradeoff at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:146>) |
| 7 | Physical space lighting | Let virtual table lighting or training effects interact with the user's room in mixed immersion. | SpotLight/PointLight SurroundingsLight component | Physical space lighting uses scene understanding mesh at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:274>) |
| 8 | Projective training textures | Project serve zones, target zones, landing heatmaps, or coaching cues onto the table and surrounding space. | SpotLight projectiveTexture, RealityKit lights | Projective textures described at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:224>) |
| 9 | Better ball material and spin cues | Make ball rotation readable with subtle graphics, seams, or decals. This improves skill feedback. | RealityKit materials, Shader Graph, textures | RCP3 Shader Graph enhancements referenced at [wwdc2026-393](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-393 - Supercharge your spatial workflows with Reality Composer Pro 3.md:90>) |
| 10 | Cloth net feedback | Treat the existing cloth net as gameplay feedback: speed-dependent deformation, visible net contact, and tuned damping. | ClothSimulationComponent, ClothBodyComponent, ClothColliderComponent | RealityKit cloth components described at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:426>); current implementation starts at [TableTennisExperienceClothNet.swift](/Users/mike/Developer/test-projects/BouncyBall/BouncyBall/visionOS/TableTennisExperienceClothNet.swift:7) |
| 11 | Thermal adaptation | Automatically reduce trajectory markers, shadow quality, cloth steps, effects, and LOD thresholds under heat pressure. | ProcessInfo.thermalStateDidChangeNotification, LevelOfDetailComponent, shadow quality | WWDC26 recommends thermal-state adaptation at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:622>) |
| 12 | Level of detail for table, room, and effects | Keep high-fidelity near the player and cheapen distant or peripheral scene pieces. | LevelOfDetailComponent, addByCameraDistance, addByScreenArea | LOD APIs described at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:536>) |
| 13 | Spatial audio for ball and paddle contact | Ball bounces, paddle hits, net clips, and table edge hits should originate from their physical locations. | RealityKit spatial audio | WWDC26 RealityKit audio realism at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:730>) |
| 14 | Custom reverb mesh for training rooms | Make bounces sound different in a small room, gym, or virtual arena. | ReverbMeshResource, ReverbComponent, audio materials | Custom reverb mesh described at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:756>) |
| 15 | Entity-attached calibration UI | Put calibration prompts directly next to the paddle or table instead of in a detached panel. | SwiftUI PresentationComponent, RealityKit Observable entities | WWDC25 SwiftUI notes cite RealityKit Observable, coordinate conversion, and PresentationComponent at [WWDC25-256](/Users/mike/Developer/repos/WWDCNotes/Sources/WWDCNotes/WWDCNotes.docc/WWDC25/WWDC25-256-Whats-new-in-SwiftUI.md:109) |
| 16 | Spatial overlays for scoreboard and drills | Scoreboard, serve mode, spin target, and replay controls should live spatially near the game. | SwiftUI spatialOverlay, volumetric layout | WWDC25 SwiftUI spatial layout notes at [WWDC25-256](/Users/mike/Developer/repos/WWDCNotes/Sources/WWDCNotes/WWDCNotes.docc/WWDC25/WWDC25-256-Whats-new-in-SwiftUI.md:85) |
| 17 | Manipulable drill targets | Let users grab and place serve targets, landing zones, and robot-feeder aim points. | ManipulationComponent, SwiftUI manipulable | WWDC25 RealityKit notes mention object manipulation at [WWDC25-287](/Users/mike/Developer/repos/WWDCNotes/Sources/WWDCNotes/WWDCNotes.docc/WWDC25/WWDC25-287-Whats-new-in-RealityKit.md:3); Apple docs: [ManipulationComponent](https://developer.apple.com/documentation/RealityKit/ManipulationComponent) |
| 18 | RealityKit coordinate conversion cleanup | Use improved coordinate conversion for ball trails, target overlays, UI pointers, and table-relative diagnostics. | SwiftUI/RealityKit coordinate conversion APIs | WWDC25 "Better together" notes mention unified coordinate conversion at [WWDC25-274](/Users/mike/Developer/repos/WWDCNotes/Sources/WWDCNotes/WWDCNotes.docc/WWDC25/WWDC25-274-Better-together-SwiftUI-and-RealityKit.md:3) |
| 19 | Nearby coaching mode | A second Vision Pro user can watch, mark targets, inspect replays, and share the same table space. | SharePlay, ARKit shared experiences | WWDC25 nearby sharing notes at [WWDC25-318](/Users/mike/Developer/repos/WWDCNotes/Sources/WWDCNotes/WWDCNotes.docc/WWDC25/WWDC25-318-Share-visionOS-experiences-with-nearby-people.md:3) |
| 20 | Nearby multiplayer rally | Two players in the same room share one authoritative ball simulation and separate paddle inputs. | SharePlay, GroupActivities, ARKit world alignment | WWDC26 structured 3D collaboration describes shared fidelity and shared space at [wwdc2026-284](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-284 - Collaborate on structured 3D models in visionOS.md:36>) |
| 21 | Replay review as structured 3D model | Save rallies as a structured USD scene: ball path, paddle pose, contact events, annotations. | USDKit, Spatial Preview, Quick Look, USD stages | Spatial Preview supports live USD sessions and Vision Pro full-scale preview at [wwdc2026-282](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-282 - Discover the Spatial Preview framework.md:158>) |
| 22 | Mac-side replay analysis tool | Use macOS to inspect rallies, change material overlays, and preview the result on Vision Pro. | Spatial Preview framework, USDKit, Mac Virtual Display endpoint | Spatial Preview supports Mac-to-Vision-Pro live synchronization at [wwdc2026-282](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-282 - Discover the Spatial Preview framework.md:52>) |
| 23 | RCP3 prototype library | Build reusable table, ball, paddle, serve target, score display, and training-effect prototypes. | Reality Composer Pro 3 prototypes and overrides | RCP3 prototypes described at [wwdc2026-280](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-280 - Iterate your spatial scenes faster with Reality Composer Pro 3.md:234>) |
| 24 | RCP3 Script Graph prototypes | Prototype training mini-games and target interactions visually before moving stable behavior into Swift. | Script Graph, Scripting Component, Input Target, Collision, Hover Effect | Script Graph event logic and drag interactions described at [wwdc2026-252](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-252 - Design no-code games with Reality Composer Pro 3.md:64>) |
| 25 | Coach avatar or practice partner | Add an animated coach that demonstrates serves, points at impact timing, and walks around table targets. | Animation Graph, Behavior Tree, NavigationMeshResource, NavigationComponent | RCP3 animation graphs and behavior trees described at [wwdc2026-393](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-393 - Supercharge your spatial workflows with Reality Composer Pro 3.md:74>); RealityKit navigation mesh at [wwdc2026-279](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-279 - Explore advances in RealityKit.md:346>) |

## Near-Term Product Plan

### Phase 1: Better Paddle Input

Ship a `Phone Held` mode before any custom accessory work.

- Position: Vision Pro hand tracking, using the wrist or palm pose.
- Orientation: iPhone attitude quaternion after calibration.
- Velocity: blend iPhone rotation rate and hand translation.
- Fallback: current `Phone` mode if hand tracking drops.
- UI: calibration target next to the hand or paddle.

Why: this gives the physical sensation of holding something without waiting for custom spatial accessory hardware.

### Phase 2: Visual and Physical Credibility

Replace the procedural table with an authored USD asset, add soft shadows, bake indirect light, tune the ball material, and make the net response visible. This directly upgrades what users see every second.

Implementation notes:

- Keep gameplay collision simple and separate from the visual asset.
- Use lightmaps only for static content.
- Use dynamic soft shadows only for the ball, paddle, and near-table objects.
- Add thermal-state quality tiers.

### Phase 3: Coaching and Replay

Add target-zone drills, replay trails, contact event markers, and entity-attached analysis UI.

Implementation notes:

- Store rallies as a compact event stream first.
- Later export a USD replay scene for Spatial Preview or Mac-side inspection.
- Attach SwiftUI popovers to RealityKit entities for "why this hit failed" feedback.

### Phase 4: Real Paddle Tracking

When visionOS 27 object tracking is available in the target SDK, prototype a physical paddle fallback.

Implementation notes:

- Start with a trained marker mounted to the paddle.
- Use high-frame-rate tracking for paddle movement.
- Use metric-space pose for physics and rendered pose for visual alignment.
- Keep Phone Held mode as fallback.

### Phase 5: Shared Play

Add nearby coaching first, then true multiplayer.

Implementation notes:

- Coaching requires shared table pose and replay events.
- Multiplayer requires authoritative simulation, input timestamping, and rollback or correction for ball state.

## Spatial Accessories Decision

Do not invest in spatial accessories now unless we plan to build or buy hardware. WWDC26 defines a custom spatial accessory as an electronic device with LEDs visible to Vision Pro, an IMU, and Bluetooth. The session also describes `GCSpatialAccessory`, `AccessoryTrackingProvider`, and reference accessory bundles. That path is appropriate for a future dedicated paddle, not for using an iPhone as an anchor.

References:

- WWDC26 custom spatial accessory hardware requirements at [wwdc2026-283](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-283 - Explore enhancements to visionOS object tracking.md:336>).
- WWDC26 `GCSpatialAccessory` and `AccessoryTrackingProvider` flow at [wwdc2026-283](</Users/mike/Developer/repos/WWDC26-Transcripts/wwdc2026-283 - Explore enhancements to visionOS object tracking.md:534>).
- WWDC25 spatial accessory input session: <https://developer.apple.com/videos/play/wwdc2025/289/>.
- Apple docs: [Discovering and tracking spatial game controllers and styli](https://developer.apple.com/documentation/GameController/discovering-and-tracking-spatial-game-controllers-and-styli).
- Apple docs: [Preparing spatial accessories for tracking in your visionOS app](https://developer.apple.com/documentation/ARKit/preparing-spatial-accessories-for-tracking-in-your-visionos-app).

## API Reference Index

- RealityKit advances WWDC26: <https://developer.apple.com/videos/play/wwdc2026/279/>.
- Object tracking WWDC26: <https://developer.apple.com/videos/play/wwdc2026/283/>.
- Reality Composer Pro 3 iteration WWDC26: <https://developer.apple.com/videos/play/wwdc2026/280/>.
- Reality Composer Pro 3 workflows WWDC26: <https://developer.apple.com/videos/play/wwdc2026/393/>.
- Spatial Preview WWDC26: <https://developer.apple.com/videos/play/wwdc2026/282/>.
- RealityKit WWDC25: <https://developer.apple.com/videos/play/wwdc2025/287/>.
- SwiftUI and RealityKit WWDC25: <https://developer.apple.com/videos/play/wwdc2025/274/>.
- Nearby shared visionOS experiences WWDC25: <https://developer.apple.com/videos/play/wwdc2025/318/>.
- ARKit object tracking documentation: [Exploring object tracking with ARKit](https://developer.apple.com/documentation/visionOS/exploring_object_tracking_with_arkit).
- RealityKit manipulation documentation: [ManipulationComponent](https://developer.apple.com/documentation/RealityKit/ManipulationComponent).
- RealityKit navigation documentation: [NavigationComponent](https://developer.apple.com/documentation/realitykit/navigationcomponent).
- RealityKit spotlight shadow documentation: [SpotLightComponent.Shadow](https://developer.apple.com/documentation/realitykit/spotlightcomponent/shadow).

## Recommendation

Start with `Phone Held` input fusion, visual table polish, and entity-attached coaching UI. These are aligned with WWDC25 and WWDC26 platform direction, build on code already present in BouncyBall, and avoid waiting on custom spatial accessory hardware.
