#if !os(visionOS)
import SwiftUI
import RealityKit
import BouncyBallCore
import TableTennisPresentation
import UIKit
import os
import simd

extension iPadTableTennisHostModel {
    func detectActivePaddleHit(now: TimeInterval) {
        switch inputMode {
        case .twoPlayer:
            break
        case .phone:
            detectPhoneHit(now: now)
        case .cameraHand:
            detectCameraHit(now: now)
        case .debug:
            if debugScenario == .smash {
                detectCameraHit(now: now)
            } else {
                setCameraHitResult("replay-only")
            }
        case .manual:
            break
        }
    }

    func incomingBallIsPlayable(near paddlePosition: SIMD3<Float>, maxDistance: Float) -> Bool {
        let distance = ballDistance(to: paddlePosition)
        return distance < maxDistance && (simulation.velocity.x < 0.35 || simulation.position.x < -0.45)
    }

    func ballDistance(to paddlePosition: SIMD3<Float>) -> Float {
        length(SIMD3<Float>(
            simulation.position.x - paddlePosition.x,
            (simulation.position.y - paddlePosition.y) * 0.85,
            (simulation.position.z - paddlePosition.z) * 1.1
        ))
    }

    func applyHit(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>, label: String) {
        let adjustedSpeed = scaledHitSpeed(speed)
        simulation.applyHandHit(direction: direction, speed: adjustedSpeed, spin: spin)
        gameplayDeadBallReported = false
        _ = gameplay.send(.paddleHit(.init(
            hitter: direction.x >= 0 ? .left : .right,
            speed: Double(adjustedSpeed),
            spin: .init(x: Double(spin.x), y: Double(spin.y), z: Double(spin.z)),
            paddleVelocity: .init(x: Double(direction.x * adjustedSpeed), y: Double(direction.y * adjustedSpeed), z: Double(direction.z * adjustedSpeed))
        )))
        let now = Date().timeIntervalSinceReferenceDate
        presentationRenderer?.handle(.paddleHit(position: simulation.position, intensity: min(max(adjustedSpeed / 5.5, 0.25), 1), time: now))
        watchRelay?.sendHaptic(intensity: min(max(adjustedSpeed / 5.5, 0.25), 1))
        paused = false
        lastContact = label
        status = label
        logger.info("hit label=\(label, privacy: .public) speed=\(adjustedSpeed, privacy: .public)")
    }

    func syncBall() {
        let scale = SIMD3<Float>(repeating: activeBallScale)
        ballEntity?.position = simulation.position
        ballEntity?.orientation = simulation.orientation
        ballEntity?.scale = scale
        clothBallColliderEntity?.position = simulation.position
        clothBallColliderEntity?.scale = scale
        ballDebugPosition = simulation.position
        ballDebugVelocity = simulation.velocity
        ballDebugAngularVelocity = simulation.angularVelocity
        ballDebugSpeed = length(simulation.velocity)
    }

    func applyBallDebugConfiguration() {
        simulation.replaceConfiguration(activeTablePhysicsConfiguration)
        syncBall()
        updateProjectedTrajectoryMarkers()
    }

    func scaledHitSpeed(_ speed: Float) -> Float {
        speed * hitSpeedScale
    }

    func scaledLaunchVelocity(_ velocity: SIMD3<Float>) -> SIMD3<Float> {
        velocity * hitSpeedScale
    }

    func movePaddle(
        to position: SIMD3<Float>,
        orientation: simd_quatf,
        positionBlend: Float = 0.46,
        orientationBlend: Float = 0.36
    ) {
        movePaddle(paddleEntity, to: position, orientation: orientation, positionBlend: positionBlend, orientationBlend: orientationBlend)
    }

    func moveOpponentPaddle(
        to position: SIMD3<Float>,
        orientation: simd_quatf,
        positionBlend: Float = 0.46,
        orientationBlend: Float = 0.36
    ) {
        movePaddle(opponentPaddleEntity, to: position, orientation: orientation, positionBlend: positionBlend, orientationBlend: orientationBlend)
    }

    private func movePaddle(
        _ paddle: Entity?,
        to position: SIMD3<Float>,
        orientation: simd_quatf,
        positionBlend: Float,
        orientationBlend: Float
    ) {
        guard let paddle else { return }
        paddle.position = mix(paddle.position, position, t: positionBlend)
        paddle.orientation = simd_slerp(paddle.orientation, orientation, orientationBlend)
    }

    func resetCameraTrackingState() {
        latestCameraControlSample = nil
        lastProcessedCameraSequence = nil
        cameraPaddleTargetPosition = nil
        cameraPaddleTargetOrientation = nil
        cameraDepthControlDelta = 0
        cameraFilter.reset()
    }

    func moveCameraPaddleTowardTarget(positionBlend: Float, orientationBlend: Float, verticalBlend: Float? = nil) {
        guard let position = cameraPaddleTargetPosition,
              let orientation = cameraPaddleTargetOrientation,
              let paddle = paddleEntity else { return }
        let clampedPositionBlend = clampFloat(positionBlend, 0, 1)
        let clampedVerticalBlend = clampFloat(verticalBlend ?? positionBlend, 0, 1)
        let desiredPosition = SIMD3<Float>(
            paddle.position.x + (position.x - paddle.position.x) * clampedPositionBlend,
            paddle.position.y + (position.y - paddle.position.y) * clampedVerticalBlend,
            paddle.position.z + (position.z - paddle.position.z) * clampedPositionBlend
        )
        let delta = desiredPosition - paddle.position
        let distance = length(delta)
        let maxRenderedStep: Float = 0.18
        if distance > maxRenderedStep, distance > 0.0001 {
            paddle.position += simd_normalize(delta) * maxRenderedStep
        } else {
            paddle.position = desiredPosition
        }
        paddle.orientation = simd_slerp(paddle.orientation, orientation, orientationBlend)
    }

    func limitedCameraTargetPosition(_ position: SIMD3<Float>, confidence: Float) -> SIMD3<Float> {
        guard let previous = cameraPaddleTargetPosition else { return position }
        let confidenceFactor = clampFloat((confidence - 0.24) / 0.52, 0, 1)
        let maxDepthStep: Float = 0.035 + confidenceFactor * 0.055
        let maxVerticalStep: Float = 0.14 + confidenceFactor * 0.22
        let maxLateralStep: Float = 0.10 + confidenceFactor * 0.16
        return SIMD3<Float>(
            previous.x + clampFloat(position.x - previous.x, -maxDepthStep, maxDepthStep),
            previous.y + clampFloat(position.y - previous.y, -maxVerticalStep, maxVerticalStep),
            previous.z + clampFloat(position.z - previous.z, -maxLateralStep, maxLateralStep)
        )
    }
}
#endif
