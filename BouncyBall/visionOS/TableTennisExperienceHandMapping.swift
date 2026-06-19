#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func selectMountedHand(_ chirality: HandAnchor.Chirality, label: String, now: TimeInterval) {
        activeMountedHandChirality = chirality
        activeMountedHandSelectedTime = now
        resetMountedHandTrackingState(resetSelectedHand: false)
        appendHandTraceEvent(kind: "handSelected", status: label, note: nil)
    }

    func mountedHandTablePose(from pose: MountedHandPose, source: String) -> MountedHandPose {
        guard shouldMapMountedHandPose(pose, source: source) else { return pose }
        if mountedHandNeutralPalmPosition == nil {
            mountedHandNeutralPalmPosition = pose.palmPosition
            appendHandTraceEvent(
                kind: "handNeutral",
                status: source,
                note: String(format: "palm %.3f %.3f %.3f", pose.palmPosition.x, pose.palmPosition.y, pose.palmPosition.z)
            )
        }

        let neutral = mountedHandNeutralPalmPosition ?? pose.palmPosition
        let mappedPalm = mapMountedHandPointToTable(pose.palmPosition, neutral: neutral)
        let mappedPaddle = SIMD3<Float>(
            clampFloat(mappedPalm.x + 0.16, -1.32, -0.06),
            clampFloat(mappedPalm.y + 0.02, TableTennisMatchSimulation.tableHeight + 0.05, TableTennisMatchSimulation.tableHeight + 0.86),
            clampFloat(mappedPalm.z, -TableTennisMatchSimulation.tableWidth * 0.5 - 0.08, TableTennisMatchSimulation.tableWidth * 0.5 + 0.08)
        )
        let mappedJoints = pose.debugJoints.mapValues { mapMountedHandPointToTable($0, neutral: neutral) }
        return MountedHandPose(
            position: mappedPaddle,
            orientation: pose.orientation,
            palmPosition: mappedPalm,
            debugJoints: mappedJoints
        )
    }

    func shouldMapMountedHandPose(_ pose: MountedHandPose, source: String) -> Bool {
        source != "Simulated hand"
    }

    func mapMountedHandPointToTable(_ point: SIMD3<Float>, neutral: SIMD3<Float>) -> SIMD3<Float> {
        let delta = point - neutral
        let base = SIMD3<Float>(-1.18, TableTennisMatchSimulation.tableHeight + 0.28, 0)
        return SIMD3<Float>(
            clampFloat(base.x - delta.z * 3.4, -1.36, -0.22),
            clampFloat(base.y + delta.y * 1.25, TableTennisMatchSimulation.tableHeight + 0.03, TableTennisMatchSimulation.tableHeight + 0.84),
            clampFloat(base.z - delta.x * 2.2, -TableTennisMatchSimulation.tableWidth * 0.5 - 0.10, TableTennisMatchSimulation.tableWidth * 0.5 + 0.10)
        )
    }

    func updateImmersiveHandVisuals(pose: MountedHandPose, source: String) {
        guard source != "Simulated hand", source != "Trace replay" else { return }
        if let paddle = immersiveHandPaddleEntity {
            if paddle.isEnabled {
                paddle.position = mix(paddle.position, pose.position, t: 0.82)
                paddle.orientation = simd_slerp(paddle.orientation, pose.orientation, 0.72)
            } else {
                paddle.position = pose.position
                paddle.orientation = pose.orientation
            }
            paddle.isEnabled = true
        }

        for marker in immersiveHandDebugJointEntities.values {
            marker.isEnabled = false
        }
    }
}
#endif
