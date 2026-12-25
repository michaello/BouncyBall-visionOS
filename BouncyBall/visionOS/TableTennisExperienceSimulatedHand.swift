#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    struct SimulatedHandPathSample {
        var position: SIMD3<Float>
        var swingEnded: Bool
    }

    func updateSimulatedHandPaddle(now: TimeInterval) {
        guard simulatedHandInputEnabled else { return }
        // Changing controller modes clears the mount while the simulator stream
        // stays enabled. Reacquire on the first returning pose with normal arming.
        if paddleMode.usesMountedHandInput && mountedHandHitArmedAt == .infinity {
            mountedHandHitArmedAt = now + 0.70
            mountedHandPoseCountSinceNeutral = 0
        }
        if simulatedHandPhaseStart == nil {
            simulatedHandPhaseStart = now
        }

        if simulatedHandAutoRally, simulatedHandSwingStart == nil, simulation.velocity.x < -0.4 {
            let timeToHandZone = (simulation.position.x - (-0.82)) / -simulation.velocity.x
            if timeToHandZone > 0, timeToHandZone < 0.46 {
                simulatedHandSwingStart = now
                logRally("sim_hand_swing ball=\(String(format: "%.2f", simulation.position.x)),\(String(format: "%.2f", simulation.position.y)),\(String(format: "%.2f", simulation.position.z)) vx=\(String(format: "%.2f", simulation.velocity.x))")
            }
        }

        // a real player feeds the ball to start play. the unattended rally has no
        // player, so a ball that has settled gets refed toward the simulated hand
        if simulatedHandAutoRally,
           now - lastHandPracticeRefillTime > 1.4,
           now - lastMountedHandHitTime > 1.4,
           paused || length(simulation.velocity) < 0.06 {
            lastHandPracticeRefillTime = now
            let refeed = handPracticeRefeedState(reason: "simRally", from: simulation.position)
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
            logRally("hand_refeed reason=simRally visible=true")
        }

        let elapsed = Float(now - (simulatedHandPhaseStart ?? now))
        let swingElapsed = simulatedHandSwingStart.map { Float(now - $0) }
        let pathSample = Self.simulatedHandPathSample(
            elapsed: elapsed,
            swingElapsed: swingElapsed,
            ballPosition: simulation.position
        )
        if pathSample.swingEnded {
            simulatedHandSwingStart = nil
        }
        let position = pathSample.position

        // fingers up, thumb side toward +z: cross(side, finger) points to -x, so the
        // paddle face normal comes out +x, facing the net like a real forehand. the
        // old axes left the face pointing down and falling balls read as moving away
        let fingerAxis = normalizedOr(SIMD3<Float>(0.10, 0.95, -0.05), fallback: SIMD3<Float>(0, 1, 0))
        let sideAxis = normalizedOr(SIMD3<Float>(0.06, 0.05, 1.0), fallback: SIMD3<Float>(0, 0, 1))
        let faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: SIMD3<Float>(0, 1, 0))
        let orientation = orientationFromAxes(x: sideAxis, y: fingerAxis, z: faceAxis)
        let debugJoints = simulatedHandDebugJoints(position: position, sideAxis: sideAxis, fingerAxis: fingerAxis, faceAxis: faceAxis)
        let pose = MountedHandPose(
            position: position,
            orientation: orientation,
            palmPosition: position - fingerAxis * 0.20,
            debugJoints: debugJoints,
            sideAxis: sideAxis,
            fingerAxis: fingerAxis,
            faceAxis: faceAxis,
            faceNormal: orientation.act(SIMD3<Float>(0, 0, -1))
        )
        updateMountedHandPaddle(with: pose, timestamp: now, source: "Simulated hand")
    }

    static func simulatedHandPathSample(
        elapsed: Float,
        swingElapsed: Float?,
        ballPosition: SIMD3<Float>
    ) -> SimulatedHandPathSample {
        let idleZ = sin(elapsed * 0.72) * (TableTennisMatchSimulation.tableWidth * 0.5 + 0.26)
        let idleX = -1.02 + sin(elapsed * 0.46) * 0.26
        let idleY = TableTennisMatchSimulation.tableHeight + 0.36 + sin(elapsed * 0.92) * 0.045
        var baseZ = idleZ
        var baseX = idleX
        var baseY = idleY

        if let swingElapsed {
            if swingElapsed > 0.86 {
                return SimulatedHandPathSample(position: SIMD3<Float>(baseX, baseY, baseZ), swingEnded: true)
            } else {
                let phase = max(0, min(swingElapsed / 0.86, 1))
                let envelope = sin(phase * Float.pi)
                let easedStroke = phase * phase * (3 - 2 * phase)
                let targetX = ballPosition.x - 0.32 + easedStroke * 0.58
                let targetY = max(TableTennisMatchSimulation.tableHeight + 0.20, ballPosition.y + 0.04)
                let targetZ = ballPosition.z * 0.72 + sin(phase * Float.pi * 2) * 0.035
                baseX = idleX + (targetX - idleX) * envelope
                baseY = idleY + (targetY - idleY) * envelope
                baseZ = idleZ + (targetZ - idleZ) * envelope
            }
        }

        return SimulatedHandPathSample(position: SIMD3<Float>(baseX, baseY, baseZ), swingEnded: false)
    }

    func simulatedHandDebugJoints(position: SIMD3<Float>, sideAxis: SIMD3<Float>, fingerAxis: SIMD3<Float>, faceAxis: SIMD3<Float>) -> [HandSkeleton.JointName: SIMD3<Float>] {
        let palm = position - fingerAxis * 0.20
        let wrist = palm - fingerAxis * 0.09
        let index = palm + sideAxis * 0.035 + fingerAxis * 0.08
        let middle = palm - sideAxis * 0.005 + fingerAxis * 0.09
        let ring = palm - sideAxis * 0.040 + fingerAxis * 0.075
        let little = palm - sideAxis * 0.075 + fingerAxis * 0.055
        let thumb = palm + sideAxis * 0.075 - fingerAxis * 0.005 + faceAxis * 0.018
        return [
            .forearmWrist: wrist,
            .thumbKnuckle: thumb,
            .thumbIntermediateBase: thumb + sideAxis * 0.025,
            .thumbIntermediateTip: thumb + sideAxis * 0.050,
            .thumbTip: thumb + sideAxis * 0.075,
            .indexFingerMetacarpal: index - fingerAxis * 0.035,
            .indexFingerKnuckle: index,
            .indexFingerIntermediateBase: index + fingerAxis * 0.035,
            .indexFingerIntermediateTip: index + fingerAxis * 0.070,
            .indexFingerTip: index + fingerAxis * 0.105,
            .middleFingerMetacarpal: middle - fingerAxis * 0.035,
            .middleFingerKnuckle: middle,
            .middleFingerIntermediateBase: middle + fingerAxis * 0.040,
            .middleFingerIntermediateTip: middle + fingerAxis * 0.080,
            .middleFingerTip: middle + fingerAxis * 0.120,
            .ringFingerMetacarpal: ring - fingerAxis * 0.030,
            .ringFingerKnuckle: ring,
            .ringFingerIntermediateBase: ring + fingerAxis * 0.036,
            .ringFingerIntermediateTip: ring + fingerAxis * 0.072,
            .ringFingerTip: ring + fingerAxis * 0.108,
            .littleFingerMetacarpal: little - fingerAxis * 0.026,
            .littleFingerKnuckle: little,
            .littleFingerIntermediateBase: little + fingerAxis * 0.030,
            .littleFingerIntermediateTip: little + fingerAxis * 0.060,
            .littleFingerTip: little + fingerAxis * 0.090
        ]
    }

    func setSimulatedHandInputEnabled(_ enabled: Bool) {
        let starting = enabled && !simulatedHandInputEnabled
        simulatedHandInputEnabled = enabled
        if enabled {
            setPaddleMode(.handController)
            handTrackingSourceLabel = "Simulated hand"
            handTrackingStatus = "Simulated hand starting"
            simulatedHandPhaseStart = Date().timeIntervalSinceReferenceDate
            if starting {
                mountedHandPoseCountSinceNeutral = 0
                mountedHandHitArmedAt = Date().timeIntervalSinceReferenceDate + 0.70
            }
        } else {
            simulatedHandPhaseStart = nil
            simulatedHandSwingStart = nil
            if !handInputSpaceOpen {
                handTrackingStatus = "Off"
                handTrackingSourceLabel = "Off"
                clearMountedHandPaddle()
                hideHandDebugVisuals()
            }
        }
    }

    func triggerSimulatedHandSwing() {
        setSimulatedHandInputEnabled(true)
        simulatedHandSwingStart = Date().timeIntervalSinceReferenceDate
    }

    func tableLocalTransform(fromWorld worldTransform: simd_float4x4) -> simd_float4x4 {
        tableTransformCalibration.tableFromWorld * worldTransform
    }

    func position(from matrix: simd_float4x4) -> SIMD3<Float> {
        SIMD3<Float>(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
    }

    func orientationFromAxes(x: SIMD3<Float>, y: SIMD3<Float>, z: SIMD3<Float>) -> simd_quatf {
        let matrix = simd_float3x3(columns: (x, y, z))
        return simd_normalize(simd_quatf(matrix))
    }

    func normalizedOr(_ value: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> {
        length(value) > 0.0001 ? normalize(value) : fallback
    }
}
#endif
