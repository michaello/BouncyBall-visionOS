#if !os(visionOS)
import Foundation
import RealityKit
import SwiftUI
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

        rootEntity = root
        content.add(root)
        if startForcedNetTraceIfRequested() {
            status = "Net trace"
        } else if inputMode == .twoPlayer {
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
        } else {
            resetBall()
        }
        startLoop()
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
