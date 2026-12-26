#if os(visionOS)
import SwiftUI
import RealityKit
import BouncyBallCore
import TableTennisPresentation
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func setupScene(in content: RealityViewContent) {
        applySimulatorLaunchOverrides()
        rootEntity?.removeFromParent()
        handDebugJointEntities.removeAll()
        resetVisualOnlyEntityReferences()
        let root = Entity()
        root.name = "Table Tennis Scene Root"
        root.scale = SIMD3<Float>(repeating: displayScale)
        root.position = displayOffset
        root.orientation = displayRotation
        tableTransformCalibration.update(worldFromTable: root.transformMatrix(relativeTo: nil))

        buildTable(into: root)
        buildBall(into: root)
        buildPaddleProxy(into: root)
        buildHandDebugVisuals(into: root)
        buildTrajectoryMarkers(into: root)
        buildProjectedTrajectoryMarkers(into: root)
        buildVisualOnlyEntities(into: root)

        var presentationConfiguration = TableTennisPresentationConfiguration.visionPro
        presentationConfiguration.prefersAuthoredTable = false
        presentationConfiguration.targetSurface = .hidden
        presentationConfiguration.showsGrounding = false
        presentationConfiguration.showsRobot = true
        let presentation = TableTennisSceneRenderer(configuration: presentationConfiguration)
        presentation.rootEntity.position.y = TableTennisMatchSimulation.tableHeight
        for hiddenName in ["Procedural Table", "Authored Table", "Static Net", "Ball", "Left Paddle", "Right Paddle", "Ball Contact Shadow", "Paddle Contact Shadow"] {
            presentation.rootEntity.findEntity(named: hiddenName)?.isEnabled = false
        }
        presentationRenderer = presentation
        root.addChild(presentation.rootEntity)
        presentationRenderer?.showsTrainingEffects = false
        buildAttachmentAnchors(into: root)
        configureECSRuntime(on: root)

        rootEntity = root
        content.add(root)
        setupSpatialAudio()
        startPaddleObjectTracking()
        resetBall()
        _ = gameplay.start()
        updateVisualEffects()
        startVisualThermalObservation()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--sim-hand") {
            setSimulatedHandInputEnabled(true)
        }
        if ProcessInfo.processInfo.arguments.contains("--sim-hand-swing") {
            triggerSimulatedHandSwing()
        }
        if ProcessInfo.processInfo.arguments.contains("--sim-hand-rally") {
            simulatedHandAutoRally = true
            setSimulatedHandInputEnabled(true)
        }
        #endif
        if ProcessInfo.processInfo.arguments.contains("--replay-hand-trace") ||
            ProcessInfo.processInfo.environment["BOUNCYBALL_REPLAY_HAND_TRACE"] == "1" {
            loadLatestHandTraceReplay()
        }
        logRally("scene_setup auto=\(autoRally) proficiency=\(botProficiency.rawValue) mode=\(paddleMode.rawValue)")
        startTimer()
        applyLaunchGameModeIfNeeded()
        startGameplayProofTourIfRequested()
        startValidationScenarioIfNeeded()
    }

    func stopScene() {
        suspendGameplayProofTour()
        validationTask?.cancel()
        validationTask = nil
        stopPaddleObjectTracking()
        updateSubscription?.cancel()
        updateSubscription = nil
        if let visualThermalObserver {
            NotificationCenter.default.removeObserver(visualThermalObserver)
            self.visualThermalObserver = nil
        }
        rootEntity?.removeFromParent()
        rootEntity = nil
        presentationRenderer = nil
        ballEntity = nil
        clothBallColliderEntity = nil
        paddleProxyEntity = nil
        leftIdlePaddleEntity = nil
        rightIdlePaddleEntity = nil
        scoreboardAttachmentAnchorEntity = nil
        pointAnnouncementAttachmentAnchorEntity = nil
        trainingCueAttachmentAnchorEntity = nil
        trajectoryMarkers.removeAll()
        trajectorySamples.removeAll()
        projectedTrajectoryMarkers.removeAll()
        decorativeDetailEntities.removeAll()
        resetVisualOnlyEntityReferences()
    }

    func applyLaunchGameModeIfNeeded() {
        guard !didApplyLaunchGameMode else { return }
        didApplyLaunchGameMode = true
        guard !Self.launchesGameplayProofTour, let mode = Self.launchGameMode else { return }
        selectGameMode(mode)
    }

    func startGameplayProofTourIfRequested() {
        guard Self.launchesGameplayProofTour,
              gameplayProofTourTask == nil,
              gameplayProofTourNextIndex < TableTennisGameMode.allCases.count else {
            return
        }
        selectedTab = .match
        didApplyLaunchGameMode = true
        gameplayProofTourGeneration &+= 1
        let generation = gameplayProofTourGeneration
        let modes = gameplayProofTourModes()
        gameplayProofTourTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.gameplayProofTourNextIndex < modes.count {
                guard !Task.isCancelled, self.rootEntity != nil else { break }
                let mode = modes[self.gameplayProofTourNextIndex]
                self.selectGameMode(mode)
                do {
                    try await Task.sleep(nanoseconds: 1_100_000_000)
                    if mode != .servePractice {
                        self.scriptedHandHit()
                    }
                    try await Task.sleep(nanoseconds: Self.gameplayProofTourDwellNanoseconds - 1_100_000_000)
                } catch {
                    break
                }
                self.gameplayProofTourNextIndex += 1
            }
            if self.gameplayProofTourGeneration == generation {
                self.gameplayProofTourTask = nil
            }
        }
    }

    func suspendGameplayProofTour() {
        gameplayProofTourGeneration &+= 1
        gameplayProofTourTask?.cancel()
        gameplayProofTourTask = nil
    }

    private func gameplayProofTourModes() -> [TableTennisGameMode] {
        let modes = TableTennisGameMode.allCases
        guard let requested = Self.launchGameMode,
              let startIndex = modes.firstIndex(of: requested) else {
            return modes
        }
        return Array(modes[startIndex...]) + Array(modes[..<startIndex])
    }

    func setupHandInputScene(in content: RealityViewContent) {
        immersiveHandRootEntity?.removeFromParent()
        immersiveHandDebugJointEntities.removeAll()

        let root = Entity()
        root.name = "Hand Mounted Paddle Root"

        immersiveHandPaddleEntity = nil

        immersiveHandRootEntity = root
        content.add(root)
        appendHandTraceEvent(kind: "handInputVisualsReady", status: "Hand input ready", note: "single table paddle visual")
    }

    func buildAttachmentAnchors(into root: Entity) {
        let scoreboardAnchor = Entity()
        scoreboardAnchor.name = "Scoreboard Attachment Anchor"
        scoreboardAnchor.position = SIMD3<Float>(-0.20, TableTennisMatchSimulation.tableHeight + 0.72, -0.82)
        scoreboardAnchor.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(scoreboardAnchor)
        scoreboardAttachmentAnchorEntity = scoreboardAnchor

        let pointAnchor = Entity()
        pointAnchor.name = "Point Announcement Attachment Anchor"
        pointAnchor.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.92, -0.76)
        pointAnchor.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(pointAnchor)
        pointAnnouncementAttachmentAnchorEntity = pointAnchor

        let trainingAnchor = Entity()
        trainingAnchor.name = "Training Cue Attachment Anchor"
        trainingAnchor.position = SIMD3<Float>(-0.82, TableTennisMatchSimulation.tableHeight + 0.18, -0.70)
        trainingAnchor.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(trainingAnchor)
        trainingCueAttachmentAnchorEntity = trainingAnchor
    }

    func attachSceneAttachment(_ attachment: Entity?, to anchor: Entity?, scale: Float) {
        guard let attachment, let anchor else { return }
        guard attachment.parent !== anchor else { return }
        attachment.setScale(SIMD3<Float>(repeating: scale), relativeTo: nil)
        attachment.position = .zero
        anchor.addChild(attachment)
    }

    func applySceneSettings() {
        let activeMarkers = activeTrajectoryMarkerCount()

        if lastAppliedVisualQuality != visualQuality ||
            lastAppliedThermalQualityLimited != visualThermalQualityLimited {
            applyVisualQualitySettings()
            lastAppliedVisualQuality = visualQuality
            lastAppliedThermalQualityLimited = visualThermalQualityLimited
        }

        if lastAppliedShowTrajectory != showTrajectory ||
            lastAppliedTrajectoryMarkerCount != activeMarkers {
            for index in trajectoryMarkers.indices {
                trajectoryMarkers[index].isEnabled = showTrajectory && index < activeMarkers
            }
            lastAppliedShowTrajectory = showTrajectory
            lastAppliedTrajectoryMarkerCount = activeMarkers
        }

        let activeProjectedMarkers = activeProjectedTrajectoryMarkerCount()
        if lastAppliedShowProjectedTrajectory != showProjectedTrajectory ||
            lastAppliedProjectedTrajectoryMarkerCount != activeProjectedMarkers {
            for index in projectedTrajectoryMarkers.indices {
                projectedTrajectoryMarkers[index].isEnabled = showProjectedTrajectory && index < activeProjectedMarkers
            }
            lastAppliedShowProjectedTrajectory = showProjectedTrajectory
            lastAppliedProjectedTrajectoryMarkerCount = activeProjectedMarkers
        }
    }

    func resetVisualOnlyEntityReferences() {
        visualRootEntity = nil
        visualLightingRootEntity = nil
        courtShadows = nil
        visualTrainingProjectionRootEntity = nil
        visualAmbientLightEntity = nil
        visualKeyLightEntity = nil
        visualProjectorEntity = nil
        netImpactFlashEntity = nil
        realityKit27VisualAPIsAvailable = false
        nativeSoftShadowsActive = false
        nativeProjectiveTrainingLightActive = false
        nativePhysicalLightingActive = false
        generatedAmbientLightActive = false
        nativeLightmapAPIsAvailable = false
        netImpactFlashRemaining = 0
        lastAppliedVisualQuality = nil
        lastAppliedThermalQualityLimited = nil
        lastAppliedShowTrajectory = nil
        lastAppliedTrajectoryMarkerCount = -1
        lastAppliedShowProjectedTrajectory = nil
        lastAppliedProjectedTrajectoryMarkerCount = -1
        netFlashAlphaBucket = -1
    }

    func rebuildVisualOnlyEntities() {
        visualRootEntity?.removeFromParent()
        resetVisualOnlyEntityReferences()
        guard let rootEntity else {
            configureVisualDiagnostics()
            return
        }
        buildVisualOnlyEntities(into: rootEntity)
        updateVisualEffects()
    }

    func buildVisualOnlyEntities(into root: Entity) {
        configureVisualDiagnostics()

        let visualRoot = Entity()
        visualRoot.name = "Visual Quality Root"
        root.addChild(visualRoot)
        visualRootEntity = visualRoot

        buildVisualLighting(into: visualRoot)
        buildVisualContactShadows(into: visualRoot)
        buildTrainingProjectionFallback(into: visualRoot)
        configureRealityKit27LightmapReadiness()
        buildNetImpactFlash(into: visualRoot)
        applyVisualQualitySettings()
    }

    func configureVisualDiagnostics() {
        visualNativeShadowStatus = nativeSoftShadowsActive ? "Native active" : (realityKit27VisualAPIsAvailable ? "Native available" : "SDK fallback")
        visualLightmapStatus = nativeLightmapAPIsAvailable ? "API ready" : "Awaiting authored asset"
        visualPhysicalLightingStatus = visualPhysicalLightingStatusText()
        visualShadowStatus = visualQuality.enablesFallbackShadows ? "Fallback active" : "Disabled"
        visualProjectionStatus = nativeProjectiveTrainingLightActive && visualQuality.enablesTrainingProjectionFallback ? "Projective active" : (visualQuality.enablesTrainingProjectionFallback ? "Decals active" : "Disabled")
        visualLodStatus = visualThermalQualityLimited ? "Reduced detail" : "Full detail"
        visualFeatureStatus = "\(visualQuality.rawValue) quality - \(visualThermalStatus)"
        updateVisualAssetStatus()
    }

    func applyVisualQualitySettings() {
        let fallbackShadowsEnabled = visualQuality.enablesFallbackShadows
        let projectionEnabled = visualQuality.enablesTrainingProjectionFallback && !visualThermalQualityLimited

        visualLightingRootEntity?.isEnabled = visualQuality != .off
        visualAmbientLightEntity?.isEnabled = visualQuality != .off
        courtShadows?.root.isEnabled = fallbackShadowsEnabled
        visualTrainingProjectionRootEntity?.isEnabled = projectionEnabled
        netImpactFlashEntity?.isEnabled = false
        for detail in decorativeDetailEntities {
            detail.isEnabled = !visualThermalQualityLimited
        }

        TableTennisPaddleFactory.setHitBoxVisible(paddleProxyEntity, visible: visualQuality.showsPaddleHitBox)
        TableTennisPaddleFactory.setHitBoxVisible(leftIdlePaddleEntity, visible: visualQuality.showsPaddleHitBox)
        TableTennisPaddleFactory.setHitBoxVisible(rightIdlePaddleEntity, visible: visualQuality.showsPaddleHitBox)

        visualShadowStatus = nativeSoftShadowsActive
            ? "Fallback + native"
            : (fallbackShadowsEnabled ? "Fallback active" : "Disabled")
        visualNativeShadowStatus = nativeSoftShadowsActive
            ? (visualThermalQualityLimited ? "Native low" : "Native medium/high")
            : (realityKit27VisualAPIsAvailable ? "Native available" : "SDK fallback")
        visualProjectionStatus = nativeProjectiveTrainingLightActive && projectionEnabled
            ? "Projective active"
            : (projectionEnabled ? "Decals active" : "Disabled\(visualThermalQualityLimited ? " by thermal" : "")")
        visualPhysicalLightingStatus = visualPhysicalLightingStatusText()
        if !nativeLightmapAPIsAvailable {
            visualLightmapStatus = authoredTableVisualLoaded ? "Atlas pending" : "Awaiting authored asset"
        }
        visualLodStatus = visualThermalQualityLimited
            ? "Reduced detail"
            : "Full detail"
        visualFeatureStatus = "\(visualQuality.rawValue) quality - \(visualThermalStatus)"

        let activeMarkers = activeTrajectoryMarkerCount()
        for index in trajectoryMarkers.indices where index >= activeMarkers {
            trajectoryMarkers[index].isEnabled = false
        }
        let activeProjectedMarkers = activeProjectedTrajectoryMarkerCount()
        for index in projectedTrajectoryMarkers.indices where index >= activeProjectedMarkers {
            projectedTrajectoryMarkers[index].isEnabled = false
        }
        updateVisualEffects()
    }

    func visualPhysicalLightingStatusText() -> String {
        if nativePhysicalLightingActive {
            return "Surroundings light + generated IBL"
        }
        if generatedAmbientLightActive {
            return "Generated ambient IBL"
        }
        #if targetEnvironment(simulator)
        return "Virtual only"
        #else
        return "System room probe"
        #endif
    }

    func activeTrajectoryMarkerCount() -> Int {
        guard showTrajectory else { return 0 }
        guard visualThermalQualityLimited else { return trajectoryMarkers.count }
        return min(14, trajectoryMarkers.count)
    }

    func activeProjectedTrajectoryMarkerCount() -> Int {
        guard showProjectedTrajectory else { return 0 }
        guard visualThermalQualityLimited else { return projectedTrajectoryMarkers.count }
        return min(16, projectedTrajectoryMarkers.count)
    }

    func startVisualThermalObservation() {
        if let visualThermalObserver {
            NotificationCenter.default.removeObserver(visualThermalObserver)
        }
        visualThermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleVisualThermalState(ProcessInfo.processInfo.thermalState)
            }
        }
        handleVisualThermalState(ProcessInfo.processInfo.thermalState)
    }

    func handleVisualThermalState(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal:
            visualThermalStatus = "Thermal nominal"
            visualThermalQualityLimited = false
        case .fair:
            visualThermalStatus = "Thermal fair"
            visualThermalQualityLimited = false
        case .serious:
            visualThermalStatus = "Thermal serious: visual effects reduced"
            visualThermalQualityLimited = true
        case .critical:
            visualThermalStatus = "Thermal critical: visual effects reduced"
            visualThermalQualityLimited = true
        @unknown default:
            visualThermalStatus = "Thermal unknown: conservative visuals"
            visualThermalQualityLimited = true
        }
        if let visualKeyLightEntity {
            configureRealityKit27SpotlightEffects(on: visualKeyLightEntity)
        }
        configureVisualDiagnostics()
        applyVisualQualitySettings()
        lastAppliedVisualQuality = visualQuality
        lastAppliedThermalQualityLimited = visualThermalQualityLimited
    }

    func setPaddleMode(_ mode: TableTennisPaddleMode) {
        paddleMode = mode
        switch mode {
        case .autoRally:
            autoRally = true
            controllerEnabled = false
            phoneHeldReady = false
            phoneHeldStatus = "Auto rally"
            clearMountedHandPaddle(resetSelectedHand: true)
        case .handController, .manualHit, .manipulate:
            autoRally = false
            controllerEnabled = false
            phoneHeldReady = false
            phoneHeldStatus = "Off"
            autoRestartAt = nil
            if paused && !manualPause {
                paused = false
            }
        case .phoneController:
            autoRally = false
            controllerEnabled = true
            phoneHeldReady = false
            phoneHeldStatus = "Phone mode"
            autoRestartAt = nil
            clearMountedHandPaddle(resetSelectedHand: true)
            if paused && !manualPause {
                paused = false
            }
        case .phoneHeldController:
            autoRally = false
            controllerEnabled = phoneMotionRunning
            phoneHeldReady = false
            phoneHeldStatus = "Checking inputs"
            autoRestartAt = nil
            handPaddleMounted = false
            resetMountedHandTrackingState(resetSelectedHand: false)
            updatePhoneHeldReadiness(now: Date().timeIntervalSinceReferenceDate)
            if paused && !manualPause {
                paused = false
            }
        }
        applySceneSettings()
    }

}
#endif
