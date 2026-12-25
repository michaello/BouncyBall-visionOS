#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func ballisticVelocity(from position: SIMD3<Float>, to target: SIMD3<Float>, flightTime: Float) -> SIMD3<Float> {
        let safeFlightTime = max(flightTime, 0.05)
        let delta = target - position
        return SIMD3<Float>(
            delta.x / safeFlightTime,
            (delta.y + 0.5 * 9.8 * safeFlightTime * safeFlightTime) / safeFlightTime,
            delta.z / safeFlightTime
        )
    }

    func side(forX x: Float) -> RallySide {
        x < 0 ? .left : .right
    }

    func randomFloat(_ range: ClosedRange<Float>) -> Float {
        Float.random(in: range, using: &autoRandom)
    }

    func logNetCrossing(from start: SIMD3<Float>, to end: SIMD3<Float>) {
        let crossed = (start.x < 0 && end.x >= 0) || (start.x > 0 && end.x <= 0)
        guard crossed else { return }

        let denominator = end.x - start.x
        let t = abs(denominator) > 0.0001 ? max(0, min(-start.x / denominator, 1)) : 0
        let crossingY = start.y + (end.y - start.y) * t
        let clearsNet = crossingY > TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + activeBallRadius
        crossedNetSinceHit = true
        clearedNetSinceHit = clearsNet
        logRally("crossed_net clear=\(clearsNet) y=\(crossingY) expected=\(expectedLandingSide?.label ?? "none") receiverReady=\(receiverReadySide?.label ?? "none")")
    }

    func handleAutoRallyToggle() {
        guard autoRally else {
            autoRestartAt = nil
            if paddleMode == .autoRally {
                paddleMode = .handController
            }
            return
        }

        paddleMode = .autoRally
        manualPause = false
        if paused || lastAutoHitter == nil {
            paused = true
            autoRestartAt = Date().timeIntervalSinceReferenceDate + 0.18
            rallyStatus = "Auto rally queued"
        }
    }

    func logRally(_ message: String) {
        rallyLogger.info("\(message, privacy: .public)")
        appendHandTraceEvent(kind: "rally", status: rallyStatus, note: message)
    }

    func resetSimulation(
        position: SIMD3<Float>,
        velocity: SIMD3<Float>,
        angularVelocity: SIMD3<Float>,
        contactLabel: String,
        startsPaused: Bool = false,
        appliesSpeedScale: Bool = true
    ) {
        simulation.setBallRadius(activeBallRadius)
        lastMountedHandHitTestBallPosition = nil
        simulation.reset(
            position: position,
            velocity: appliesSpeedScale ? scaledLaunchVelocity(velocity) : velocity,
            angularVelocity: angularVelocity
        )
        trajectorySamples.removeAll()
        trajectoryFrameCounter = 0
        lastContact = contactLabel
        paused = startsPaused
        syncScene(events: .init())
    }

    func applyHit(
        direction: SIMD3<Float>,
        speed: Float,
        spin: SIMD3<Float>,
        contactLabel: String,
        showsPaddleProxy: Bool = true,
        appliesSpeedScale: Bool = true
    ) {
        pointAnnouncement = nil
        simulation.setBallRadius(activeBallRadius)
        let appliedSpeed = appliesSpeedScale ? scaledHitSpeed(speed) : speed
        simulation.applyHandHit(direction: direction, speed: appliedSpeed, spin: spin)
        let now = Date().timeIntervalSinceReferenceDate
        RallyMonitor.shared.contact(contactLabel, speed: appliedSpeed)
        playPaddleHitAudio(speed: appliedSpeed, now: now)
        recordGameplayHit(direction: direction, speed: appliedSpeed, spin: spin, now: now)
        lastContact = contactLabel
        paused = false
        if showsPaddleProxy {
            showPaddleProxy(direction: direction)
        }
        syncScene(events: .init())
    }

    func applyBallDebugConfiguration() {
        simulation.setBallRadius(activeBallRadius)
        applyBallDebugVisuals()
        updateProjectedTrajectoryMarkers()
        publishBallDebugTelemetry()
    }

    func applyBallDebugVisuals() {
        let scale = SIMD3<Float>(repeating: activeBallScale)
        ballEntity?.scale = scale
        clothBallColliderEntity?.scale = scale
    }

    func scaledHitSpeed(_ speed: Float) -> Float {
        speed * hitSpeedScale
    }

    func scaledLaunchVelocity(_ velocity: SIMD3<Float>) -> SIMD3<Float> {
        velocity * hitSpeedScale
    }

    func publishBallDebugTelemetry() {
        ballDebugPosition = simulation.position
        ballDebugVelocity = simulation.velocity
        ballDebugAngularVelocity = simulation.angularVelocity
        ballDebugSpeed = length(simulation.velocity)
    }

    func showPaddleProxy(direction: SIMD3<Float>) {
        guard let paddle = paddleProxyEntity else { return }
        let normal = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(1, 0, 0)
        let hitterSide: RallySide = direction.x >= 0 ? .left : .right
        leftIdlePaddleEntity?.isEnabled = hitterSide != .left
        rightIdlePaddleEntity?.isEnabled = hitterSide != .right
        paddle.position = simulation.position - normal * 0.20 + SIMD3<Float>(0, 0.08, 0)
        paddle.look(at: simulation.position, from: paddle.position, relativeTo: rootEntity)
        TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
        paddle.isEnabled = true
        paddleVisibleTime = 0.95
    }
}
#endif
