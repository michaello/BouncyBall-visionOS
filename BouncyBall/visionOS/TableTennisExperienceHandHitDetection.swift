#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    struct HandPracticeRefeedState {
        var reason: String
        var position: SIMD3<Float>
        var target: SIMD3<Float>
        var velocity: SIMD3<Float>
        var angularVelocity: SIMD3<Float>
    }

    func updateHandPracticeBallRecovery(now: TimeInterval) {
        guard paddleMode.usesHandMatchFlow, !autoRally else { return }
        guard now - lastMountedHandHitTime > 1.10, now - lastHandPracticeRefillTime > 1.10 else { return }

        let outLong = abs(simulation.position.x) > TableTennisMatchSimulation.tableLength * 0.5 + 0.30
        let outWide = abs(simulation.position.z) > TableTennisMatchSimulation.tableWidth * 0.5 + 0.25
        let onFloor = simulation.position.y <= activeBallRadius + 0.060
        let lowAndFalling = simulation.position.y < TableTennisMatchSimulation.tableHeight + 0.09 && simulation.velocity.y <= 0.04
        guard onFloor || ((outLong || outWide) && lowAndFalling) else { return }

        lastHandPracticeRefillTime = now
        let reason = outLong ? "long" : outWide ? "wide" : "floor"
        let refeed = handPracticeRefeedState(reason: reason, from: simulation.position)
        resetSimulation(
            position: refeed.position,
            velocity: refeed.velocity,
            angularVelocity: refeed.angularVelocity,
            contactLabel: "Hand refeed"
        )
        lastAutoHitter = .right
        expectedLandingSide = .left
        receiverReadySide = nil
        rallyStatus = "Hand refeed"
        logRally("hand_refeed reason=\(refeed.reason) visible=true feed=\(String(format: "%.2f", refeed.position.x)),\(String(format: "%.2f", refeed.position.y)),\(String(format: "%.2f", refeed.position.z))")
    }

    func handPracticeRefeedState(reason: String, from ballPosition: SIMD3<Float>) -> HandPracticeRefeedState {
        let feedPosition = SIMD3<Float>(
            TableTennisMatchSimulation.tableLength * 0.5 + 0.11,
            TableTennisMatchSimulation.tableHeight + 0.30,
            clampFloat(ballPosition.z * 0.35, -0.28, 0.28)
        )
        let feedTarget = SIMD3<Float>(
            -0.92,
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            clampFloat(ballPosition.z * 0.22, -0.22, 0.22)
        )
        return HandPracticeRefeedState(
            reason: reason,
            position: feedPosition,
            target: feedTarget,
            velocity: tableClearingVelocity(from: feedPosition, to: feedTarget, flightTime: 1.05, netClearance: 0.055),
            angularVelocity: SIMD3<Float>(-18, 2, -8)
        )
    }

    func detectMountedHandPaddleHit(now: TimeInterval) {
        guard let paddlePosition = mountedHandPaddlePosition else { return }
        defer { lastMountedHandHitTestBallPosition = simulation.position }

        let speed = length(mountedHandPaddleVelocity)
        let paddleStep = length(paddlePosition - (previousMountedHandPaddlePosition ?? paddlePosition))
        let previousPosition = previousMountedHandPaddlePosition ?? paddlePosition
        let previousOrientation = previousMountedHandPaddleOrientation ?? mountedHandPaddleOrientation
        let half = SIMD3<Float>(0.175, 0.155, 0.038) * tableStrikePaddleScale
        let ballStart = lastMountedHandHitTestBallPosition ?? simulation.position
        let entry = PaddleSweep.contact(
            ballStart: ballStart, ballEnd: simulation.position,
            start: previousPosition, end: paddlePosition,
            from: previousOrientation, to: mountedHandPaddleOrientation,
            half: half, radius: activeBallRadius
        )
        let distance: Float = entry == nil ? length(simulation.position - paddlePosition) : 0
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
        guard let entry else {
            logHandHitReject(reason: "obbDistance", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now)
            return
        }

        let directionX: Float = simulation.position.x <= 0 ? 1 : -1
        let atContact = simd_slerp(previousOrientation, mountedHandPaddleOrientation, entry)
        let tableFaceNormal = normalizedOr(atContact.act(SIMD3<Float>(0, 0, -1)), fallback: SIMD3<Float>(directionX, 0, 0))
        let outgoingNormal = tableFaceNormal.x * directionX >= 0 ? tableFaceNormal : -tableFaceNormal
        let center = previousPosition + (paddlePosition - previousPosition) * entry
        let impact = ballStart + (simulation.position - ballStart) * entry
        let ballDirectionFromPaddle = normalizedOr(impact - center, fallback: outgoingNormal)
        let faceDot = simd_dot(ballDirectionFromPaddle, outgoingNormal)
        guard faceDot > -0.18 else {
            logHandHitReject(reason: "wrongFaceSide", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now, faceDot: faceDot)
            return
        }

        let approachDot = simd_dot(simulation.velocity, outgoingNormal)
        let ballIsNearlyStill = length(simulation.velocity) < 0.30
        guard ballIsNearlyStill || approachDot < 1.20 else {
            logHandHitReject(reason: "ballMovingAway", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now, faceDot: faceDot, approachDot: approachDot)
            return
        }

        let minimumSwingEnergy: Float = 0.62
        let minimumPaddleStep: Float = 0.006
        let activeSwing = swingEnergy > minimumSwingEnergy && (paddleStep > minimumPaddleStep || mountedHandPaddleAngularSpeed > 1.15)
        guard approachDot < -0.30 || activeSwing else {
            logHandHitReject(reason: "energy", distance: distance, speed: speed, angularSpeed: mountedHandPaddleAngularSpeed, energy: swingEnergy, paddleStep: paddleStep, now: now, faceDot: faceDot, approachDot: approachDot)
            return
        }

        let energy01 = clampFloat((swingEnergy - minimumSwingEnergy) / 3.4, 0, 1)
        let targetX = directionX > 0 ? mixFloat(0.58, 1.12, t: energy01) : mixFloat(-0.58, -1.12, t: energy01)
        let targetZ = clampFloat(
            paddlePosition.z * 0.55 + mountedHandPaddleVelocity.z * 0.035 + outgoingNormal.z * 0.16,
            -0.62,
            0.62
        )
        let target = SIMD3<Float>(
            targetX,
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            targetZ
        )
        let flightTime = mixFloat(0.56, 0.34, t: energy01)
        let rawHitVelocity = tableClearingVelocity(
            from: simulation.position,
            to: target,
            flightTime: flightTime,
            netClearance: mixFloat(0.040, 0.070, t: energy01)
        )
        // blend the aim-assisted shot with the impulse rebound off the real paddle
        // face so paddle angle, swing direction, and brushing contact shape the shot
        let rebound = paddleRebound(
            ballVelocity: simulation.velocity,
            ballSpin: simulation.angularVelocity,
            paddleVelocity: mountedHandPaddleVelocity,
            faceNormal: outgoingNormal
        )
        let physicsBlend = handAssist.physicsWeight
        let blendedVelocity = rawHitVelocity + (rebound.velocity - rawHitVelocity) * physicsBlend
        let hitVelocity = handAssist == .realistic ? rebound.velocity : clampVectorMagnitude(blendedVelocity, maxLength: 6.8)
        let hitSpeed = length(hitVelocity)
        let assistSpin = SIMD3<Float>(
            -topSpin * 0.45 - swingEnergy * 5.5,
            sideSpin * 0.35 + mountedHandPaddleVelocity.z * 2.8,
            directionX * (7 + swingEnergy * 1.4)
        )
        let hitSpin = assistSpin + (rebound.angularVelocity - assistSpin) * physicsBlend
        let boundedHitSpin = handAssist == .realistic ? rebound.angularVelocity : clampVectorMagnitude(hitSpin, maxLength: 140)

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
            spin: boundedHitSpin,
            hitSpeed: hitSpeed,
            distance: distance,
            swingEnergy: swingEnergy,
            paddleStep: paddleStep
        )
        applyHit(
            direction: hitVelocity,
            speed: hitSpeed,
            spin: boundedHitSpin - simulation.angularVelocity,
            contactLabel: "Mounted hand",
            showsPaddleProxy: false,
            appliesSpeedScale: handAssist != .realistic
        )
        injectBotInterceptAfterHumanHit(now: now)
        assessProjectedShot(receiver: .right)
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
        if validationNaturalContactPending {
            validationNaturalContactPending = false
            validationNaturalContactObserved = true
            appendHandTraceEvent(
                kind: "validationNaturalContact",
                status: "accepted",
                note: "frameLoop=true",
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
        }
        logRally("hand_hit speed=\(String(format: "%.2f", hitSpeed)) energy=\(String(format: "%.2f", swingEnergy)) distance=\(String(format: "%.2f", distance)) target=\(String(format: "%.2f", target.x)),\(String(format: "%.2f", target.z)) source=\(handTrackingSourceLabel)")
    }

}
#endif
