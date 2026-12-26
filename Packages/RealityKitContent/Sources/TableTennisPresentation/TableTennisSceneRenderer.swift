import Foundation
import RealityKit
import RealityKitContent
import simd

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Builds and updates a presentation-only table tennis scene. Physics and game
/// rules stay in the caller so this renderer can be driven from any app target.
@MainActor
public final class TableTennisSceneRenderer {
    public typealias SpatialAudioHandler = @MainActor (TableTennisPresentationEvent, Entity) -> Void

    public private(set) var configuration: TableTennisPresentationConfiguration
    public let rootEntity: Entity
    public var spatialAudioHandler: SpatialAudioHandler?

    private let resources = PresentationResourceCache()
    private var assetSource: TableTennisAssetSource = .procedural
    private var ballEntity: ModelEntity?
    private var leftPaddleEntity: Entity?
    private var rightPaddleEntity: Entity?
    private var targetEntities: [ModelEntity] = []
    private var trajectoryEntities: [ModelEntity] = []
    private var projectedTrajectoryEntities: [ModelEntity] = []
    private var effectSlots: [EffectSlot] = []
    private var audioAnchors: [Entity] = []
    private var nextEffectSlot = 0
    private var nextAudioAnchor = 0
    private var lastAppliedTargets: Set<Int> = []
    private var lastAvailableTargets: Set<Int> = []
    private var lastProjectedVerdict: Bool?
    private var robotRoot: Entity?
    private var robotLeftArm: Entity?
    private var robotRightArm: Entity?
    private var ballShadow: ModelEntity?
    private var paddleShadow: ModelEntity?
    private var lightingRoot: Entity?
    private var imageBasedLightEntity: Entity?

    private struct EffectSlot {
        let entity: ModelEntity
        var startTime: TimeInterval = -.infinity
        var duration: TimeInterval = 0
        var origin: SIMD3<Float> = .zero
        var velocity: SIMD3<Float> = .zero
    }

    public init(configuration: TableTennisPresentationConfiguration = .visionPro) {
        self.configuration = configuration
        rootEntity = Entity()
        rootEntity.name = "Table Tennis Presentation"
        rebuild(configuration: configuration)
    }

    /// Rebuilds stable scene structure and all resource pools. Frame updates use
    /// `apply(_:)` and never allocate meshes or materials.
    public func rebuild(configuration: TableTennisPresentationConfiguration) {
        self.configuration = configuration
        removeChildren(from: rootEntity)
        resources.removeAllMeshes()
        resetReferences()

        buildTable()
        // Each bundled table includes its own tape, mesh and posts.
        if assetSource == .procedural { buildStaticNet() }
        buildPaddles()
        buildBall()
        buildTargetPresentation()
        buildRobot()
        buildTrajectoryPools()
        buildEffectPool()
        buildAudioAnchors()
        buildGrounding()
        buildLighting()
        apply(.idle)
    }

    public func setPerformanceProfile(_ profile: TableTennisPerformanceProfile) {
        configuration.performanceProfile = profile
        lightingRoot?.isEnabled = configuration.usesVirtualLighting && profile.enablesDynamicLighting
    }

    public func setTargetSurface(_ surface: TableTennisTargetSurface) {
        guard configuration.targetSurface != surface else { return }
        var updatedConfiguration = configuration
        updatedConfiguration.targetSurface = surface
        rebuild(configuration: updatedConfiguration)
    }

    public func apply(_ state: TableTennisVisualState) {
        apply(state.ball, to: ballEntity, isVisible: state.ballVisible)
        apply(state.leftPaddle, to: leftPaddleEntity, isVisible: state.leftPaddleVisible)
        apply(state.rightPaddle, to: rightPaddleEntity, isVisible: state.rightPaddleVisible)
        applyTrajectory(state.trajectory, to: trajectoryEntities)
        applyProjectedTrajectory(state.projectedTrajectory, succeeds: state.projectedShotSucceeds)
        applyTargets(
            activeIndices: state.activeTargetIndices,
            availableIndices: state.availableTargetIndices,
            time: state.time
        )
        applyRobot(mood: state.robotMood, time: state.time)
        updateEffects(time: state.time)
        updateGrounding(state)
    }

    public var showsTrainingEffects = true {
        didSet { robotRoot?.isEnabled = showsTrainingEffects }
    }

    public func handle(_ event: TableTennisPresentationEvent) {
        let isCelebration: Bool
        let requestedCount: Int
        switch event {
        case .pointAwarded:
            isCelebration = true
            requestedCount = configuration.performanceProfile.maximumActiveEffects
        case .targetHit(let index, _, let intensity, _):
            isCelebration = false
            requestedCount = max(6, Int(12 * max(0.25, intensity)))
            applyTargets(
                activeIndices: Array(lastAppliedTargets.union([index])).sorted(),
                availableIndices: Array(lastAvailableTargets.union([index])).sorted(),
                time: event.time
            )
        case .paddleHit(_, let intensity, _),
             .tableBounce(_, let intensity, _),
             .netContact(_, let intensity, _):
            isCelebration = false
            requestedCount = max(4, Int(10 * max(0.25, intensity)))
        case .serve:
            isCelebration = false
            requestedCount = 4
        }

        if showsTrainingEffects {
            spawnEffects(
                at: event.position,
                time: event.time,
                count: min(requestedCount, configuration.performanceProfile.maximumActiveEffects),
                celebration: isCelebration
            )
        }
        routeSpatialAudio(event)
    }

    /// Installs an app-supplied environment resource. Passing the resource in
    /// keeps image generation and loading outside the render loop.
    public func installImageBasedLight(_ resource: EnvironmentResource, intensityExponent: Float = 0.5) {
        clearImageBasedLight()
        let entity = Entity()
        entity.name = "Presentation Image Based Light"
        var component = ImageBasedLightComponent(source: .single(resource))
        component.intensityExponent = intensityExponent
        entity.components.set(component)
        rootEntity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: entity))
        rootEntity.addChild(entity)
        imageBasedLightEntity = entity
    }

    public func clearImageBasedLight() {
        imageBasedLightEntity?.removeFromParent()
        imageBasedLightEntity = nil
        rootEntity.components.remove(ImageBasedLightReceiverComponent.self)
    }

    public func diagnosticsSnapshot() -> TableTennisPresentationDiagnostics {
        var entityCount = 0
        var modelEntityCount = 0
        countEntities(rootEntity, entityCount: &entityCount, modelEntityCount: &modelEntityCount)
        return TableTennisPresentationDiagnostics(
            requestedTier: configuration.visualTier,
            resolvedTier: configuration.visualTier.resolvedForCurrentPlatform,
            performanceProfile: configuration.performanceProfile,
            assetSource: assetSource,
            entityCount: entityCount,
            modelEntityCount: modelEntityCount,
            targetCount: targetEntities.count,
            effectPoolCapacity: effectSlots.count,
            activeEffectCount: effectSlots.reduce(into: 0) { count, slot in
                count += slot.entity.isEnabled ? 1 : 0
            },
            cachedMeshCount: resources.meshes.count,
            cachedMaterialCount: resources.materialCount,
            hasStaticNet: assetSource == .authored || rootEntity.findEntity(named: "Static Net") != nil,
            hasRobot: robotRoot != nil,
            hasSpatialAudioHooks: !audioAnchors.isEmpty,
            sceneBounds: configuration.sceneBounds,
            targetSurface: configuration.targetSurface,
            availableTargetCount: lastAvailableTargets.count,
            activeTargetCount: lastAppliedTargets.count
        )
    }

    private func buildTable() {
        let proceduralRoot = Entity()
        proceduralRoot.name = "Procedural Table"

        addModel(.tableTop, resources.tableMaterial, name: "Table Top", position: SIMD3<Float>(0, -configuration.tableThickness * 0.5, 0), to: proceduralRoot)
        addModel(.tableLineLong, resources.lineMaterial, name: "Center Line", position: SIMD3<Float>(0, 0.004, 0), to: proceduralRoot)
        for x in [-configuration.tableLength * 0.5 + 0.012, configuration.tableLength * 0.5 - 0.012] {
            addModel(.tableLineShort, resources.lineMaterial, name: "Table End Line", position: SIMD3<Float>(x, 0.004, 0), to: proceduralRoot)
        }
        for z in [-configuration.tableWidth * 0.5 + 0.012, configuration.tableWidth * 0.5 - 0.012] {
            let line = ModelEntity(mesh: resources.mesh(.tableLineLong, configuration: configuration), materials: [resources.lineMaterial])
            line.name = "Table Side Line"
            line.position = SIMD3<Float>(0, 0.004, z)
            proceduralRoot.addChild(line)
        }
        for x in [-configuration.tableLength * 0.36, configuration.tableLength * 0.36] {
            for z in [-configuration.tableWidth * 0.34, configuration.tableWidth * 0.34] {
                addModel(
                    .tableLeg,
                    resources.legMaterial,
                    name: "Table Leg",
                    position: SIMD3<Float>(x, -configuration.tableHeight * 0.5 - configuration.tableThickness * 0.5, z),
                    to: proceduralRoot
                )
                addModel(
                    .tableFoot,
                    resources.footMaterial,
                    name: "Table Foot",
                    position: SIMD3<Float>(x, -configuration.tableHeight + 0.012, z),
                    to: proceduralRoot
                )
            }
        }
        proceduralRoot.components.set(GroundingShadowComponent(castsShadow: configuration.showsGrounding))
        rootEntity.addChild(proceduralRoot)

        if configuration.prefersAuthoredTable,
           let authoredTable = try? Entity.load(named: (configuration.tableAsset ?? .original).rawValue, in: realityKitContentBundle) {
            authoredTable.name = "Authored Table"
            authoredTable.position = SIMD3<Float>(0, -configuration.tableHeight, 0)
            authoredTable.components.set(GroundingShadowComponent(castsShadow: configuration.showsGrounding))
            proceduralRoot.isEnabled = false
            rootEntity.addChild(authoredTable)
            if configuration.tableAsset == .folding {
                TournamentFinish.apply(to: authoredTable, in: rootEntity, height: 0)
            }
            assetSource = .authored
        } else {
            assetSource = .procedural
        }
    }

    private func buildStaticNet() {
        let netRoot = Entity()
        netRoot.name = "Static Net"
        addModel(.net, resources.netMaterial, name: "Net Mesh", position: SIMD3<Float>(0, configuration.netHeight * 0.5, 0), to: netRoot)
        addModel(.netTape, resources.lineMaterial, name: "Net Tape", position: SIMD3<Float>(0, configuration.netHeight + 0.004, 0), to: netRoot)
        for z in [-configuration.tableWidth * 0.5 - 0.05, configuration.tableWidth * 0.5 + 0.05] {
            addModel(.netPost, resources.metalMaterial, name: "Net Post", position: SIMD3<Float>(0, configuration.netHeight * 0.5, z), to: netRoot)
        }
        rootEntity.addChild(netRoot)
    }

    private func buildPaddles() {
        leftPaddleEntity = makePaddle(name: "Left Paddle", material: resources.leftPaddleMaterial)
        rightPaddleEntity = makePaddle(name: "Right Paddle", material: resources.rightPaddleMaterial)
        rootEntity.addChild(leftPaddleEntity!)
        rootEntity.addChild(rightPaddleEntity!)
    }

    private func makePaddle(name: String, material: PhysicallyBasedMaterial) -> Entity {
        let root = Entity()
        root.name = name
        let blade = ModelEntity(mesh: resources.mesh(.paddleBlade, configuration: configuration), materials: [material])
        blade.name = "Paddle Blade"
        blade.scale = SIMD3<Float>(0.16, 0.19, 0.012)
        blade.position.y = 0.085
        root.addChild(blade)
        let rubber = ModelEntity(mesh: resources.mesh(.paddleRubber, configuration: configuration), materials: [material])
        rubber.name = "Paddle Rubber"
        rubber.scale = SIMD3<Float>(0.153, 0.183, 0.013)
        rubber.position = SIMD3<Float>(0, 0.085, 0.003)
        root.addChild(rubber)
        let handle = ModelEntity(mesh: resources.mesh(.paddleHandle, configuration: configuration), materials: [resources.paddleWoodMaterial])
        handle.name = "Paddle Handle"
        handle.position.y = -0.105
        root.addChild(handle)
        root.components.set(GroundingShadowComponent(castsShadow: configuration.showsGrounding))
        return root
    }

    private func buildBall() {
        let ball = ModelEntity(mesh: resources.mesh(.ball, configuration: configuration), materials: [resources.ballMaterial])
        ball.name = "Ball"
        ball.components.set(SpatialAudioComponent(gain: 0))
        ball.components.set(GroundingShadowComponent(castsShadow: configuration.showsGrounding))
        rootEntity.addChild(ball)
        ballEntity = ball
    }

    private func buildTargetPresentation() {
        guard configuration.targetSurface != .hidden else { return }
        let targetRoot = Entity()
        let meshKey: PresentationMeshKey
        switch configuration.targetSurface {
        case .hidden:
            return
        case .wall:
            targetRoot.name = "Reactive Target Wall"
            let wallX = configuration.tableLength * 0.5 + 0.32
            addModel(.targetBacking, resources.targetBackingMaterial, name: "Target Backing", position: SIMD3<Float>(wallX + 0.03, 0.43, 0), to: targetRoot)
            meshKey = .targetTile
        case .table:
            targetRoot.name = "Table Target Surface"
            meshKey = .tableTargetMarker
        }
        for index in 0..<TableTennisPresentationConfiguration.targetSlotCount {
            guard let position = configuration.targetMarkerPosition(for: index) else { continue }
            let target = ModelEntity(mesh: resources.mesh(meshKey, configuration: configuration), materials: [resources.targetMaterial])
            target.name = configuration.targetSurface == .table ? "Table Target \(index)" : "Wall Target \(index)"
            target.position = position
            targetEntities.append(target)
            targetRoot.addChild(target)
        }
        rootEntity.addChild(targetRoot)
    }

    private func buildRobot() {
        guard configuration.showsRobot else { return }
        let root = Entity()
        root.name = "Floating Primitive Robot"
        root.isEnabled = showsTrainingEffects
        root.position = SIMD3<Float>(0.54, 0.49, -configuration.tableWidth * 0.5 - 0.34)

        addModel(.robotBody, resources.robotBodyMaterial, name: "Robot Body", position: .zero, to: root)
        addModel(.robotHead, resources.robotAccentMaterial, name: "Robot Head", position: SIMD3<Float>(0, 0.17, 0), to: root)
        for x in [-0.047 as Float, 0.047 as Float] {
            addModel(.robotEye, resources.robotEyeMaterial, name: "Robot Eye", position: SIMD3<Float>(x, 0.18, -0.082), to: root)
        }
        addModel(.robotAntenna, resources.metalMaterial, name: "Robot Antenna", position: SIMD3<Float>(0, 0.305, 0), to: root)

        let leftArm = Entity()
        leftArm.name = "Robot Left Arm"
        leftArm.position = SIMD3<Float>(-0.13, 0.04, 0)
        addModel(.robotArm, resources.robotAccentMaterial, name: "Robot Arm Segment", position: SIMD3<Float>(0, -0.07, 0), to: leftArm)
        root.addChild(leftArm)
        robotLeftArm = leftArm

        let rightArm = Entity()
        rightArm.name = "Robot Right Arm"
        rightArm.position = SIMD3<Float>(0.13, 0.04, 0)
        addModel(.robotArm, resources.robotAccentMaterial, name: "Robot Arm Segment", position: SIMD3<Float>(0, -0.07, 0), to: rightArm)
        root.addChild(rightArm)
        robotRightArm = rightArm

        rootEntity.addChild(root)
        robotRoot = root
    }

    private func buildTrajectoryPools() {
        let maximumCount = TableTennisPerformanceProfile.quality.maximumTrajectoryMarkers
        for index in 0..<maximumCount {
            let marker = ModelEntity(mesh: resources.mesh(.trajectoryMarker, configuration: configuration), materials: [resources.trajectoryMaterial])
            marker.name = "Trajectory Marker \(index + 1)"
            marker.isEnabled = false
            trajectoryEntities.append(marker)
            rootEntity.addChild(marker)

            let projected = ModelEntity(mesh: resources.mesh(.trajectoryMarker, configuration: configuration), materials: [resources.projectedGoodMaterial])
            projected.name = "Projected Trajectory Marker \(index + 1)"
            projected.isEnabled = false
            projectedTrajectoryEntities.append(projected)
            rootEntity.addChild(projected)
        }
    }

    private func buildEffectPool() {
        for index in 0..<configuration.effectPoolCapacity {
            let entity = ModelEntity(mesh: resources.mesh(.effectSpark, configuration: configuration), materials: [resources.sparkMaterial])
            entity.name = "Pooled Effect \(index + 1)"
            entity.isEnabled = false
            effectSlots.append(EffectSlot(entity: entity))
            rootEntity.addChild(entity)
        }
    }

    private func buildAudioAnchors() {
        for index in 0..<4 {
            let anchor = Entity()
            anchor.name = "Spatial Audio Anchor \(index + 1)"
            anchor.components.set(SpatialAudioComponent(gain: 0))
            audioAnchors.append(anchor)
            rootEntity.addChild(anchor)
        }
    }

    private func buildGrounding() {
        guard configuration.showsGrounding else { return }
        let ball = ModelEntity(mesh: resources.mesh(.shadowBall, configuration: configuration), materials: [resources.shadowMaterial])
        ball.name = "Ball Contact Shadow"
        rootEntity.addChild(ball)
        ballShadow = ball

        let paddle = ModelEntity(mesh: resources.mesh(.shadowPaddle, configuration: configuration), materials: [resources.shadowMaterial])
        paddle.name = "Paddle Contact Shadow"
        rootEntity.addChild(paddle)
        paddleShadow = paddle
    }

    private func buildLighting() {
        guard configuration.usesVirtualLighting else { return }
        let root = Entity()
        root.name = "Presentation Lighting"
        let key = Entity()
        key.name = "Presentation Key Light"
        key.position = SIMD3<Float>(-0.85, 1.25, -0.85)
        key.components.set(SpotLightComponent(color: .white, intensity: 950, innerAngleInDegrees: 32, outerAngleInDegrees: 58, attenuationRadius: 4))
        configureEnhancedLighting(on: key)
        key.look(at: SIMD3<Float>(0, 0, 0), from: key.position, relativeTo: root)
        root.addChild(key)
        let fill = Entity()
        fill.name = "Presentation Fill Light"
        fill.position = SIMD3<Float>(0.9, 0.9, 0.7)
        fill.components.set(DirectionalLightComponent(color: .white, intensity: 210))
        fill.look(at: SIMD3<Float>(0, 0.08, 0), from: fill.position, relativeTo: root)
        root.addChild(fill)
        root.isEnabled = configuration.performanceProfile.enablesDynamicLighting
        rootEntity.addChild(root)
        lightingRoot = root
    }

    private func configureEnhancedLighting(on keyLight: Entity) {
        #if os(visionOS) && compiler(>=6.4)
        if configuration.visualTier.resolvedForCurrentPlatform == .enhanced27,
           #available(visionOS 27.0, *) {
            var shadow = SpotLightComponent.Shadow()
            shadow.lightSize = configuration.performanceProfile == .quality ? 0.18 : 0.11
            shadow.quality = configuration.performanceProfile == .thermalReduced ? .low : .medium
            keyLight.components.set(shadow)
            keyLight.components.set(SpotLightComponent.SurroundingsLight())
            markEnhancedShadowCaster(rootEntity)
        }
        #endif
    }

    private func markEnhancedShadowCaster(_ entity: Entity) {
        #if os(visionOS) && compiler(>=6.4)
        if #available(visionOS 27.0, *) {
            entity.components.set(DynamicLightShadowComponent(castsShadow: true))
            for child in entity.children {
                markEnhancedShadowCaster(child)
            }
        }
        #endif
    }

    private func apply(_ pose: TableTennisPose, to entity: Entity?, isVisible: Bool) {
        guard let entity else { return }
        entity.position = pose.position
        entity.orientation = pose.quaternion
        entity.scale = pose.scale
        entity.isEnabled = isVisible
    }

    private func applyTrajectory(_ points: [SIMD3<Float>], to entities: [ModelEntity]) {
        let count = min(points.count, configuration.performanceProfile.maximumTrajectoryMarkers)
        for index in entities.indices {
            let visible = index < count
            entities[index].isEnabled = visible
            if visible {
                entities[index].position = points[index]
            }
        }
    }

    private func applyProjectedTrajectory(_ points: [SIMD3<Float>], succeeds: Bool?) {
        if succeeds != lastProjectedVerdict {
            let material = succeeds == false ? resources.projectedBadMaterial : resources.projectedGoodMaterial
            for entity in projectedTrajectoryEntities {
                entity.model?.materials = [material]
            }
            lastProjectedVerdict = succeeds
        }
        applyTrajectory(points, to: projectedTrajectoryEntities)
    }

    private func applyTargets(activeIndices: [Int], availableIndices: [Int], time: TimeInterval) {
        let validActiveIndices = Set(activeIndices.filter { targetEntities.indices.contains($0) })
        let validAvailableIndices = Set(availableIndices.filter { targetEntities.indices.contains($0) })
        if validActiveIndices != lastAppliedTargets || validAvailableIndices != lastAvailableTargets {
            for (targetIndex, target) in targetEntities.enumerated() {
                target.isEnabled = validAvailableIndices.contains(targetIndex) || validActiveIndices.contains(targetIndex)
                target.model?.materials = [validActiveIndices.contains(targetIndex) ? resources.activeTargetMaterial : resources.targetMaterial]
            }
            lastAppliedTargets = validActiveIndices
            lastAvailableTargets = validAvailableIndices
        }
        for (targetIndex, target) in targetEntities.enumerated() {
            let pulse = validActiveIndices.contains(targetIndex) ? 1 + Float(sin(time * 8)) * 0.08 : 1
            target.scale = SIMD3<Float>(repeating: pulse)
        }
    }

    private func applyRobot(mood: TableTennisRobotMood, time: TimeInterval) {
        guard let robotRoot else { return }
        robotRoot.position.y = 0.49 + Float(sin(time * 2.2)) * 0.018
        let armAngle: Float
        switch mood {
        case .cheerful:
            armAngle = 0.20 + Float(sin(time * 2.5)) * 0.12
        case .focused:
            armAngle = 0.05
        case .celebrating:
            armAngle = 1.05 + Float(sin(time * 7)) * 0.24
        }
        robotLeftArm?.orientation = simd_quatf(angle: armAngle, axis: SIMD3<Float>(0, 0, 1))
        robotRightArm?.orientation = simd_quatf(angle: -armAngle, axis: SIMD3<Float>(0, 0, 1))
    }

    private func updateGrounding(_ state: TableTennisVisualState) {
        if let ballShadow {
            ballShadow.isEnabled = state.ballVisible
            ballShadow.position = SIMD3<Float>(state.ball.position.x, 0.006, state.ball.position.z)
            let scale = max(0.35, 1 - max(0, state.ball.position.y) * 0.65)
            ballShadow.scale = SIMD3<Float>(repeating: scale)
        }
        if let paddleShadow {
            paddleShadow.isEnabled = state.leftPaddleVisible
            paddleShadow.position = SIMD3<Float>(state.leftPaddle.position.x, 0.005, state.leftPaddle.position.z)
            let scale = max(0.35, 1 - max(0, state.leftPaddle.position.y) * 0.45)
            paddleShadow.scale = SIMD3<Float>(repeating: scale)
        }
    }

    private func spawnEffects(at origin: SIMD3<Float>, time: TimeInterval, count: Int, celebration: Bool) {
        guard !effectSlots.isEmpty else { return }
        for particleIndex in 0..<min(count, effectSlots.count) {
            let slotIndex = (nextEffectSlot + particleIndex) % effectSlots.count
            let angle = Float(slotIndex) * 2.3999632
            let radialSpeed: Float = celebration ? 0.42 : 0.24
            let lift: Float = celebration ? 0.60 + Float(slotIndex % 4) * 0.07 : 0.18 + Float(slotIndex % 3) * 0.05
            effectSlots[slotIndex].startTime = time
            effectSlots[slotIndex].duration = celebration ? 1.15 : 0.48
            effectSlots[slotIndex].origin = origin
            effectSlots[slotIndex].velocity = SIMD3<Float>(cos(angle) * radialSpeed, lift, sin(angle) * radialSpeed)
            effectSlots[slotIndex].entity.position = origin
            effectSlots[slotIndex].entity.model?.materials = [celebration ? resources.celebrationMaterial : resources.sparkMaterial]
            effectSlots[slotIndex].entity.isEnabled = true
        }
        nextEffectSlot = (nextEffectSlot + count) % effectSlots.count
    }

    private func updateEffects(time: TimeInterval) {
        for index in effectSlots.indices {
            let elapsed = time - effectSlots[index].startTime
            guard elapsed >= 0, elapsed < effectSlots[index].duration else {
                effectSlots[index].entity.isEnabled = false
                continue
            }
            let t = Float(elapsed)
            let gravity = SIMD3<Float>(0, -0.78 * t * t, 0)
            effectSlots[index].entity.position = effectSlots[index].origin + effectSlots[index].velocity * t + gravity
            let remaining = max(0.12, 1 - t / Float(effectSlots[index].duration))
            effectSlots[index].entity.scale = SIMD3<Float>(repeating: remaining)
        }
    }

    private func routeSpatialAudio(_ event: TableTennisPresentationEvent) {
        guard !audioAnchors.isEmpty else { return }
        let anchor = audioAnchors[nextAudioAnchor]
        nextAudioAnchor = (nextAudioAnchor + 1) % audioAnchors.count
        anchor.position = event.position
        spatialAudioHandler?(event, anchor)
    }

    @discardableResult
    private func addModel<M: Material>(
        _ meshKey: PresentationMeshKey,
        _ material: M,
        name: String,
        position: SIMD3<Float>,
        to parent: Entity
    ) -> ModelEntity {
        let entity = ModelEntity(mesh: resources.mesh(meshKey, configuration: configuration), materials: [material])
        entity.name = name
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    private func countEntities(_ entity: Entity, entityCount: inout Int, modelEntityCount: inout Int) {
        entityCount += 1
        if entity is ModelEntity {
            modelEntityCount += 1
        }
        for child in entity.children {
            countEntities(child, entityCount: &entityCount, modelEntityCount: &modelEntityCount)
        }
    }

    private func resetReferences() {
        assetSource = .procedural
        ballEntity = nil
        leftPaddleEntity = nil
        rightPaddleEntity = nil
        targetEntities.removeAll(keepingCapacity: true)
        trajectoryEntities.removeAll(keepingCapacity: true)
        projectedTrajectoryEntities.removeAll(keepingCapacity: true)
        effectSlots.removeAll(keepingCapacity: true)
        audioAnchors.removeAll(keepingCapacity: true)
        nextEffectSlot = 0
        nextAudioAnchor = 0
        lastAppliedTargets.removeAll(keepingCapacity: true)
        lastAvailableTargets.removeAll(keepingCapacity: true)
        lastProjectedVerdict = nil
        robotRoot = nil
        robotLeftArm = nil
        robotRightArm = nil
        ballShadow = nil
        paddleShadow = nil
        lightingRoot = nil
        imageBasedLightEntity = nil
    }

    private func removeChildren(from entity: Entity) {
        for child in Array(entity.children) {
            child.removeFromParent()
        }
    }
}
