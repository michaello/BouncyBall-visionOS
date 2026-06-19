#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func updateHandPracticeBallRecovery(now: TimeInterval) {
        guard paddleMode == .handController, !autoRally else { return }
        guard now - lastMountedHandHitTime > 1.10, now - lastHandPracticeRefillTime > 1.10 else { return }

        let outLong = abs(simulation.position.x) > TableTennisMatchSimulation.tableLength * 0.5 + 0.30
        let outWide = abs(simulation.position.z) > TableTennisMatchSimulation.tableWidth * 0.5 + 0.25
        let onFloor = simulation.position.y <= TableTennisMatchSimulation.ballRadius + 0.060
        guard outLong || outWide || onFloor else { return }

        lastHandPracticeRefillTime = now
        resetSimulation(
            position: SIMD3<Float>(-0.92, TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.ballRadius + 0.18, 0),
            velocity: .zero,
            angularVelocity: .zero,
            contactLabel: "Hand ready",
            startsPaused: true
        )
        logRally("hand_refeed reason=\(outLong ? "long" : outWide ? "wide" : "floor")")
    }

    func detectMountedHandPaddleHit(now: TimeInterval) {
        guard let paddlePosition = mountedHandPaddlePosition else { return }

        let speed = length(mountedHandPaddleVelocity)
        let paddleStep = length(paddlePosition - (previousMountedHandPaddlePosition ?? paddlePosition))
        let previousPosition = previousMountedHandPaddlePosition ?? paddlePosition
        let ballToPaddle = simulation.position - paddlePosition
        let pointDistance = length(SIMD3<Float>(ballToPaddle.x * 0.85, ballToPaddle.y * 0.92, ballToPaddle.z * 0.92))
        let sweptDistance = distanceFromPoint(simulation.position, toSegmentStart: previousPosition, end: paddlePosition)
        let distance = min(pointDistance, sweptDistance)
        let faceSpeed = mountedHandPaddleAngularSpeed * 0.115
        let swingEnergy = speed + min(faceSpeed, 2.8) * 0.62

        guard mountedHandPoseCountSinceNeutral >= 12, now >= mountedHandHitArmedAt else {
            logHandHitReject(reason: "arming", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now)
            return
        }
        guard now - lastMountedHandHitTime > 0.30 else {
            logHandHitReject(reason: "cooldown", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now)
            return
        }
        guard distance < 0.42 else {
            logHandHitReject(reason: "distance", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now)
            return
        }
        guard swingEnergy > 0.62 && (paddleStep > 0.006 || mountedHandPaddleAngularSpeed > 1.15) else {
            logHandHitReject(reason: "energy", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now)
            return
        }

        let directionX: Float = simulation.position.x <= 0 ? 1 : -1
        let rawNormal = mountedHandPaddleOrientation.act(SIMD3<Float>(0, 0, -1))
        let outgoingNormal = rawNormal.x * directionX >= 0 ? rawNormal : -rawNormal
        let energy01 = clampFloat((swingEnergy - 0.62) / 3.4, 0, 1)
        let targetX = directionX > 0 ? mixFloat(0.58, 1.12, t: energy01) : mixFloat(-0.58, -1.12, t: energy01)
        let targetZ = clampFloat(
            paddlePosition.z * 0.55 + mountedHandPaddleVelocity.z * 0.035 + outgoingNormal.z * 0.16,
            -0.62,
            0.62
        )
        let target = SIMD3<Float>(
            targetX,
            TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.ballRadius,
            targetZ
        )
        let flightTime = mixFloat(0.56, 0.34, t: energy01)
        let hitVelocity = tableClearingVelocity(
            from: simulation.position,
            to: target,
            flightTime: flightTime,
            netClearance: mixFloat(0.040, 0.070, t: energy01)
        )
        let hitSpeed = length(hitVelocity)
        let hitSpin = SIMD3<Float>(
            -topSpin * 0.45 - swingEnergy * 5.5,
            sideSpin * 0.35 + mountedHandPaddleVelocity.z * 2.8,
            directionX * (7 + swingEnergy * 1.4)
        )

        lastMountedHandHitTime = now
        lastAutoHitter = .left
        expectedLandingSide = .right
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        lastAutoHitTime = now
        rallyShotCount += 1
        rallyStatus = "You hit"
        appendMountedHandHitTrace(
            direction: hitVelocity,
            spin: hitSpin,
            hitSpeed: hitSpeed,
            distance: distance,
            swingEnergy: swingEnergy,
            paddleStep: paddleStep
        )
        applyHit(
            direction: hitVelocity,
            speed: hitSpeed,
            spin: hitSpin,
            contactLabel: "Mounted hand",
            showsPaddleProxy: false
        )
        appendHandTraceEvent(
            kind: "handHitApplied",
            status: "Mounted hand",
            note: String(
                format: "ball %.3f %.3f %.3f velocity %.3f %.3f %.3f",
                simulation.position.x,
                simulation.position.y,
                simulation.position.z,
                simulation.velocity.x,
                simulation.velocity.y,
                simulation.velocity.z
            ),
            sequence: handTraceSequence,
            paddlePosition: mountedHandPaddlePosition,
            paddleVelocity: mountedHandPaddleVelocity,
            paddleAngularSpeed: mountedHandPaddleAngularSpeed,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            hitDistance: distance,
            swingEnergy: swingEnergy,
            paddleStep: paddleStep,
            isArmed: true
        )
        logRally("hand_hit speed=\(String(format: "%.2f", hitSpeed)) energy=\(String(format: "%.2f", swingEnergy)) distance=\(String(format: "%.2f", distance)) target=\(String(format: "%.2f", target.x)),\(String(format: "%.2f", target.z)) source=\(handTrackingSourceLabel)")
    }

}
#endif
