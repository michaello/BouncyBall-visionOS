#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func updateSimulatedHandPaddle(now: TimeInterval) {
        guard simulatedHandInputEnabled else { return }
        if simulatedHandPhaseStart == nil {
            simulatedHandPhaseStart = now
        }

        let elapsed = Float(now - (simulatedHandPhaseStart ?? now))
        let baseZ = sin(elapsed * 0.90) * (TableTennisMatchSimulation.tableWidth * 0.5 + 0.12)
        var baseX = -0.98 + sin(elapsed * 0.58) * 0.24
        var baseY = TableTennisMatchSimulation.tableHeight + 0.34 + sin(elapsed * 1.15) * 0.05

        if let swingStart = simulatedHandSwingStart {
            let swingElapsed = Float(now - swingStart)
            if swingElapsed > 0.55 {
                simulatedHandSwingStart = nil
            } else {
                let phase = max(0, min(swingElapsed / 0.55, 1))
                let stroke = sin(phase * Float.pi)
                baseX = simulation.position.x - 0.28 + stroke * 0.46
                baseY = max(TableTennisMatchSimulation.tableHeight + 0.18, simulation.position.y + 0.03)
            }
        }

        let fingerAxis = normalizedOr(SIMD3<Float>(0.88, 0.08, 0.06), fallback: SIMD3<Float>(1, 0, 0))
        let sideAxis = normalizedOr(SIMD3<Float>(0.06, 0.03, 1.0), fallback: SIMD3<Float>(0, 0, 1))
        let faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: SIMD3<Float>(0, 1, 0))
        let position = SIMD3<Float>(baseX, baseY, baseZ)
        let orientation = orientationFromAxes(x: sideAxis, y: fingerAxis, z: faceAxis)
        let debugJoints = simulatedHandDebugJoints(position: position, sideAxis: sideAxis, fingerAxis: fingerAxis, faceAxis: faceAxis)
        let pose = MountedHandPose(position: position, orientation: orientation, palmPosition: position - fingerAxis * 0.20, debugJoints: debugJoints)
        updateMountedHandPaddle(with: pose, timestamp: now, source: "Simulated hand")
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
        simulatedHandInputEnabled = enabled
        if enabled {
            setPaddleMode(.handController)
            handTrackingSourceLabel = "Simulated hand"
            handTrackingStatus = "Simulated hand starting"
            simulatedHandPhaseStart = Date().timeIntervalSinceReferenceDate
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
        guard let rootEntity else { return worldTransform }
        return simd_inverse(rootEntity.transformMatrix(relativeTo: nil)) * worldTransform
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
