# RealityKitContent

This package contains Reality Composer Pro assets and RealityKit runtime assets
used by the BouncyBall visionOS experience.

## Authored Table

- Runtime asset: `Sources/RealityKitContent/RealityKitContent.rkassets/AuthoredTable.usda`
- Loader: `Entity.load(named: "AuthoredTable", in: realityKitContentBundle)`
- Source: hand-authored USD in this repository. No external model source is used.
- Scale: meters, Y-up, with the origin aligned to the table-local origin used by
  `TableTennisMatchSimulation` and `TableTransformCalibration`.
- Coverage: tabletop, raised lines, edge bands, underside spine, net body, top
  tape, net posts, legs, and feet.
- Fallback: `TableTennisExperienceModel.buildProceduralTable(into:)` remains the
  runtime fallback and can be compared from diagnostics with the procedural table
  compare toggle.

## Lightmaps

The xrOS 27 beta SDK exposes `LightmapResource` and `LightmapComponent`, and the
app reports that API readiness at runtime. A baked atlas is not bundled yet.
Apple's beta `realitytool` currently exposes asset compile and image processing,
but not a command-line lightmap bake. The remaining production step is to open
the authored table asset in Reality Composer Pro 3, bake static table/net/leg
lighting, export the generated atlas textures into this package, then attach the
lightmap resource to the authored table visual.
