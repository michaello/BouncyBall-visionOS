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
        var orientation: simd_quatf
    }

    struct SimulatedStrokePlan {
        let contact: SIMD3<Float>
        let timeToContact: Float
        var elapsed: Float = 0

        static func predict(_ simulation: TableTennisMatchSimulation, step: Float) -> Self? {
            // Commit to the incoming bounce once. The follow-through must never
            // change direction when the ball leaves the racket.
            var flight = simulation
            var time: Float = 0
            while time < 0.78 {
                _ = flight.step(dt: step)
                time += step
                let p = flight.position
                guard flight.velocity.x < 0, p.y >= TableTennisMatchSimulation.tableHeight else { break }
                let shortFeed = p.x < -0.88 && flight.velocity.y < 0 && p.y < 1.09
                if p.x <= -1.25 || shortFeed {
                    guard time >= 0.18, abs(p.z) < 0.86 else { break }
                    return Self(contact: p, timeToContact: time)
                }
            }
            return nil
        }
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
            let zone: Float = abs(simulation.velocity.x) < 1.35 ? -0.94 : -1.25
            let timeToHandZone = (simulation.position.x - zone) / -simulation.velocity.x
            if timeToHandZone > 0.18, timeToHandZone < 0.42,
               let plan = SimulatedStrokePlan.predict(simulation, step: fixedTimeStep) {
                simulatedStrokePlan = plan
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
        let plan = simulatedStrokePlan
        let pathSample = Self.simulatedHandPathSample(
            elapsed: elapsed,
            swingElapsed: plan?.elapsed,
            ballPosition: plan?.contact ?? .zero,
            timeToContact: plan?.timeToContact ?? 0.40
        )
        // The app may take several fixed physics steps in one render update.
        if pathSample.swingEnded {
            simulatedHandSwingStart = nil
            simulatedStrokePlan = nil
        } else if plan != nil {
            simulatedStrokePlan?.elapsed += fixedTimeStep
        }
        let position = pathSample.position
        let orientation = pathSample.orientation
        let fingerAxis = orientation.act(SIMD3<Float>(0, 1, 0))
        let sideAxis = orientation.act(SIMD3<Float>(1, 0, 0))
        let faceAxis = orientation.act(SIMD3<Float>(0, 0, 1))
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
        ballPosition: SIMD3<Float>,
        timeToContact: Float = 0.40
    ) -> SimulatedHandPathSample {
        typealias Vector = SIMD3<Float>
        let idle = Vector(-1.39 + 0.012 * sin(elapsed * 1.8),
                          TableTennisMatchSimulation.tableHeight + 0.33 + 0.012 * sin(elapsed * 2.3),
                          0.07 + 0.026 * sin(elapsed * 1.2))
        let side: Float = ballPosition.z < -0.07 ? -1 : 1
        let t = (swingElapsed ?? 0) - timeToContact
        func ease(_ lo: Float, _ hi: Float) -> Float {
            let u = min(1, max(0, (t - lo) / (hi - lo)))
            return u * u * (3 - 2 * u)
        }

        // Load, drive through the contact plane, then recover to the ready pose.
        let load = ease(-timeToContact, -0.115)
        let drive = ease(-0.135, 0.135)
        let recover = ease(0.135, 0.46)
        let target = Vector(min(-0.88, max(-1.30, ballPosition.x)) - 0.034,
                            min(1.52, max(1.04, ballPosition.y)),
                            min(0.80, max(-0.80, ballPosition.z)))
        let through = 2 * drive - 1
        let arc = Vector(0.224 * through, 0.105 * through + 0.07 * through * through,
                         -side * 0.118 * through)
        let position = idle + (target + arc - idle) * (load * (1 - recover))
        let wrist = ease(-0.11, 0.17)
        let weight = load * (1 - recover)
        let yaw = -Float.pi / 2 + side * weight * (0.22 - wrist * 0.42)
        let pitch = 0.08 + weight * (-0.19 + wrist * 0.32)
        let roll = -0.25 + weight * (0.25 - side * (0.74 - wrist * 0.72))
        let orientation = simd_quatf(angle: yaw, axis: [0,1,0])
            * simd_quatf(angle: pitch, axis: [1,0,0])
            * simd_quatf(angle: roll, axis: [0,0,1])
        return SimulatedHandPathSample(position: position, swingEnded: t >= 0.46, orientation: orientation)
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
            if starting {
                simulatedHandPhaseStart = Date().timeIntervalSinceReferenceDate
                mountedHandPoseCountSinceNeutral = 0
                mountedHandHitArmedAt = Date().timeIntervalSinceReferenceDate + 0.70
            }
        } else {
            simulatedHandPhaseStart = nil
            simulatedStrokePlan = nil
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
        guard simulatedStrokePlan == nil else { return }
        simulatedStrokePlan = SimulatedStrokePlan.predict(simulation, step: fixedTimeStep)
            ?? SimulatedStrokePlan(contact: [-1.23, 1.12, 0.13], timeToContact: 0.37)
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
