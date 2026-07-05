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
        let palmInTable = tablePointFromWorld(pose.palmPosition)
        if tableTransformCalibration.neutralPalmTablePosition == nil {
            tableTransformCalibration.neutralPalmTablePosition = palmInTable
            mountedHandNeutralPalmPosition = palmInTable
            appendHandTraceEvent(
                kind: "handNeutral",
                status: source,
                note: String(format: "tablePalm %.3f %.3f %.3f", palmInTable.x, palmInTable.y, palmInTable.z)
            )
        }

        let neutral = tableTransformCalibration.neutralPalmTablePosition ?? palmInTable
        let mappedPalm = mapMountedHandPointToTable(pose.palmPosition, neutral: neutral)
        let mappedJoints = pose.debugJoints.mapValues { mapMountedHandPointToTable($0, neutral: neutral) }
        var mappedFingerAxis = mapMountedHandVectorToTable(pose.fingerAxis)
        var mappedSideAxis = mapMountedHandVectorToTable(pose.sideAxis)
        let mappedFaceAxisReference = mapMountedHandVectorToTable(pose.faceAxis)
        mappedSideAxis = normalizedOr(mappedSideAxis - simd_dot(mappedSideAxis, mappedFingerAxis) * mappedFingerAxis, fallback: mappedSideAxis)
        var mappedFaceAxis = normalizedOr(simd_cross(mappedSideAxis, mappedFingerAxis), fallback: mappedFaceAxisReference)
        if simd_dot(mappedFaceAxis, mappedFaceAxisReference) < 0 {
            mappedSideAxis = -mappedSideAxis
            mappedFaceAxis = -mappedFaceAxis
        }
        mappedSideAxis = normalizedOr(simd_cross(mappedFingerAxis, mappedFaceAxis), fallback: mappedSideAxis)
        mappedFaceAxis = normalizedOr(simd_cross(mappedSideAxis, mappedFingerAxis), fallback: mappedFaceAxis)
        mappedFingerAxis = normalizedOr(simd_cross(mappedFaceAxis, mappedSideAxis), fallback: mappedFingerAxis)
        var mappedFaceNormal = -mappedFaceAxis
        var normalContinuityDot: Float? = 1
        if let normalReference = lastMountedHandTableFaceNormal {
            let dotValue = simd_dot(mappedFaceNormal, normalReference)
            normalContinuityDot = dotValue
            if dotValue < 0 {
                mappedSideAxis = -mappedSideAxis
                mappedFaceAxis = -mappedFaceAxis
                mappedFaceNormal = -mappedFaceNormal
                normalContinuityDot = -dotValue
            }
        } else if mappedFaceNormal.x < 0 {
            mappedSideAxis = -mappedSideAxis
            mappedFaceAxis = -mappedFaceAxis
            mappedFaceNormal = -mappedFaceNormal
            normalContinuityDot = nil
        }
        assertMountedHandFaceConvention(faceAxis: mappedFaceAxis, faceNormal: mappedFaceNormal)
        let mappedOrientation = orientationFromAxes(x: mappedSideAxis, y: mappedFingerAxis, z: mappedFaceAxis)
        let mappedBladeCenter = mountedPaddleCenterFromGrip(
            gripPosition: mappedPalm,
            fingerAxis: mappedFingerAxis,
            faceAxis: mappedFaceAxis,
            scale: tableStrikePaddleScale
        )
        return MountedHandPose(
            position: mappedBladeCenter,
            orientation: mappedOrientation,
            palmPosition: mappedPalm,
            debugJoints: mappedJoints,
            sideAxis: mappedSideAxis,
            fingerAxis: mappedFingerAxis,
            faceAxis: mappedFaceAxis,
            faceNormal: mappedFaceNormal,
            normalContinuityDot: normalContinuityDot,
            handTracked: pose.handTracked,
            handSampleTime: pose.handSampleTime
        )
    }

    func shouldMapMountedHandPose(_ pose: MountedHandPose, source: String) -> Bool {
        source != "Simulated hand"
    }

    func mapMountedHandPointToTable(_ point: SIMD3<Float>, neutral: SIMD3<Float>) -> SIMD3<Float> {
        let tablePoint = tablePointFromWorld(point)
        let delta = tablePoint - neutral
        let calibration = tableTransformCalibration
        let verticalGain: Float = delta.y < 0 ? calibration.downwardGain : calibration.upwardGain
        return SIMD3<Float>(
            clampFloat(
                calibration.basePaddlePosition.x + delta.x * calibration.depthGain,
                calibration.xClamp.x,
                calibration.xClamp.y
            ),
            clampFloat(
                calibration.basePaddlePosition.y + delta.y * verticalGain,
                calibration.yClamp.x,
                calibration.yClamp.y
            ),
            clampFloat(
                calibration.basePaddlePosition.z + delta.z * calibration.lateralGain,
                calibration.zClamp.x,
                calibration.zClamp.y
            )
        )
    }

    func mapMountedHandVectorToTable(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        normalizedOr(tableVectorFromWorld(vector), fallback: vector)
    }

    func tablePointFromWorld(_ point: SIMD3<Float>) -> SIMD3<Float> {
        let value = tableTransformCalibration.tableFromWorld * SIMD4<Float>(point.x, point.y, point.z, 1)
        return SIMD3<Float>(value.x, value.y, value.z)
    }

    func tableVectorFromWorld(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        let value = tableTransformCalibration.tableFromWorld * SIMD4<Float>(vector.x, vector.y, vector.z, 0)
        return SIMD3<Float>(value.x, value.y, value.z)
    }

    func updateImmersiveHandVisuals(pose: MountedHandPose, source: String) {
        guard source != "Simulated hand", source != "Trace replay" else { return }
        immersiveHandPaddleEntity?.isEnabled = false

        for marker in immersiveHandDebugJointEntities.values {
            marker.isEnabled = false
        }
    }

    func assertMountedHandFaceConvention(faceAxis: SIMD3<Float>, faceNormal: SIMD3<Float>) {
        #if DEBUG
        let axis = normalizedOr(faceAxis, fallback: SIMD3<Float>(0, 0, 1))
        let normal = normalizedOr(faceNormal, fallback: SIMD3<Float>(0, 0, -1))
        assertionFailureIfNeeded(simd_dot(axis, normal) > -0.96, "Mounted hand faceAxis and faceNormal must be antiparallel")
        #endif
    }

    func assertionFailureIfNeeded(_ condition: Bool, _ message: String) {
        #if DEBUG
        if condition {
            assertionFailure(message)
        }
        #endif
    }
}
#endif
