#if !os(visionOS)
import BouncyBallCore
import Foundation
import RealityKit
import SwiftUI
import TableTennisPresentation
import UIKit
import simd

extension iPadTableTennisHostModel {
    @MainActor
    func setupScene(in content: RealityViewCameraContent) {
        rootEntity?.removeFromParent()
        clothBallColliderEntity = nil
        let root = Entity()
        root.name = "iPad Table Tennis Root"

        let camera = PerspectiveCamera()
        cameraEntity = camera
        updateCameraTransform()
        content.add(camera)

        buildLighting(into: root)
        buildTable(into: root)
        buildBall(into: root)
        buildProjectedTrajectoryMarkers(into: root)
        buildPaddle(into: root)

        var presentationConfiguration: TableTennisPresentationConfiguration = UIDevice.current.userInterfaceIdiom == .phone
            ? .phonePreview
            : .tabletPreview
        presentationConfiguration.prefersAuthoredTable = false
        presentationConfiguration.usesVirtualLighting = false
        presentationConfiguration.targetSurface = .hidden
        let presentation = TableTennisSceneRenderer(configuration: presentationConfiguration)
        for hiddenName in ["Procedural Table", "Authored Table", "Static Net", "Ball", "Left Paddle", "Right Paddle", "Ball Contact Shadow", "Paddle Contact Shadow"] {
            presentation.rootEntity.findEntity(named: hiddenName)?.isEnabled = false
        }
        presentationRenderer = presentation
        root.addChild(presentation.rootEntity)

        rootEntity = root
        content.add(root)
        _ = gameplay.start()
        if startForcedNetTraceIfRequested() {
            status = "Net trace"
        } else if inputMode == .twoPlayer {
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
        } else {
            resetBall()
        }
        startLoop()
        watchRelay?.start()
        applyLaunchGameModeIfNeeded()
        startGameplayProofTourIfRequested()
    }

    func updateCameraTransform() {
        guard let camera = cameraEntity else { return }
        let target = SIMD3<Float>(0, 0.10, 0)
        let horizontal = cameraOrbitDistance * cos(cameraElevation)
        let position = SIMD3<Float>(
            target.x + horizontal * sin(cameraAzimuth),
            target.y + cameraOrbitDistance * sin(cameraElevation),
            target.z + horizontal * cos(cameraAzimuth)
        )
        camera.look(at: target, from: position, relativeTo: nil)
    }

    func handleCameraDrag(translation: CGSize) {
        let previous = lastCameraDragTranslation ?? .zero
        let deltaX = Float(translation.width - previous.width)
        let deltaY = Float(translation.height - previous.height)
        lastCameraDragTranslation = translation
        cameraAzimuth -= deltaX * 0.008
        cameraElevation = min(max(cameraElevation + deltaY * 0.006, 0.04), 1.45)
        updateCameraTransform()
    }

    func endCameraDrag() {
        lastCameraDragTranslation = nil
    }

    func handleCameraZoom(magnification: Float) {
        let base = cameraZoomBaseDistance ?? cameraOrbitDistance
        cameraZoomBaseDistance = base
        cameraOrbitDistance = min(max(base / max(magnification, 0.01), 1.4), 7.0)
        updateCameraTransform()
    }

    func endCameraZoom() {
        cameraZoomBaseDistance = nil
    }

    func activateCurrentInputMode() {
        handleInputModeChanged()
        _ = startForcedNetTraceIfRequested()
    }

    func suspendHost() {
        suspendGameplayProofTour()
        timer?.invalidate()
        timer = nil
        lastLoopTimestamp = nil
        loopAccumulator = 0
        cameraInput.stop()
        disconnectPhone()
        watchRelay?.handleLifecycle(.background)
        paused = true
        status = "Paused in background"
    }

    func resumeHost() {
        guard rootEntity != nil else { return }
        paused = false
        activateCurrentInputMode()
        watchRelay?.handleLifecycle(.active)
        startLoop()
        startGameplayProofTourIfRequested()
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
                    let dwell = mode == .targetPractice ? 8_000_000_000 : Self.gameplayProofTourDwellNanoseconds
                    try await Task.sleep(nanoseconds: 1_100_000_000)
                    if !self.gameplay.usesPracticeWall,
                       mode != .servePractice,
                       mode != .arcadeMatch || self.inputMode != .twoPlayer {
                        self.manualHit()
                    }
                    try await Task.sleep(nanoseconds: dwell - 1_100_000_000)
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

    @discardableResult
    func startForcedNetTraceIfRequested() -> Bool {
        guard ProcessInfo.processInfo.environment["BOUNCY_NET_TRACE"] == "1" else { return false }
        if inputMode != .manual {
            inputMode = .manual
        }
        paused = false
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: SIMD3<Float>(-0.10, activeBallRadius + 0.09, 0),
            velocity: scaledLaunchVelocity(SIMD3<Float>(2.10, -0.05, 0.08)),
            angularVelocity: SIMD3<Float>(-16, 3, 6)
        )
        bounceCount = 0
        contactCount = 0
        status = "Net trace"
        lastContact = "Net trace"
        syncBall()
        return true
    }

}
#endif
