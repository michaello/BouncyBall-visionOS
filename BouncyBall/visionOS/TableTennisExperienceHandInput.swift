#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func processHandAnchor(_ anchor: HandAnchor) {
        let now = Date().timeIntervalSinceReferenceDate
        let handLabel = anchor.chirality == .left ? "Left hand" : "Right hand"
        if let activeMountedHandChirality {
            guard activeMountedHandChirality == anchor.chirality else { return }
        }

        guard anchor.isTracked else {
            guard activeMountedHandChirality == nil || activeMountedHandChirality == anchor.chirality else { return }
            handTrackingStatus = "\(handLabel) lost"
            appendHandTraceEvent(kind: "handLost", status: handTrackingStatus, note: nil, throttle: 0.25)
            clearMountedHandPaddle(resetSelectedHand: false)
            hideHandDebugVisuals()
            return
        }

        guard let pose = mountedHandPose(from: anchor) else {
            guard activeMountedHandChirality == nil || activeMountedHandChirality == anchor.chirality else { return }
            handTrackingStatus = "\(handLabel) incomplete"
            appendHandTraceEvent(kind: "handIncomplete", status: handTrackingStatus, note: nil, throttle: 0.25)
            clearMountedHandPaddle(resetSelectedHand: false)
            hideHandDebugVisuals()
            return
        }

        if activeMountedHandChirality != anchor.chirality {
            selectMountedHand(anchor.chirality, label: handLabel, now: now)
        }

        updateMountedHandPaddle(with: pose, timestamp: now, source: handLabel)
    }

    func mountedHandPose(from anchor: HandAnchor) -> MountedHandPose? {
        guard let skeleton = anchor.handSkeleton else { return nil }
        guard let wrist = handJointPosition(.forearmWrist, skeleton: skeleton, anchor: anchor),
              let indexKnuckle = handJointPosition(.indexFingerKnuckle, skeleton: skeleton, anchor: anchor),
              let middleKnuckle = handJointPosition(.middleFingerKnuckle, skeleton: skeleton, anchor: anchor) else {
            return nil
        }

        let knuckleCenter = (indexKnuckle + middleKnuckle) * 0.5
        let fingerAxis = normalizedOr(knuckleCenter - wrist, fallback: SIMD3<Float>(0, 0, -1))
        var sideAxis = normalizedOr(indexKnuckle - middleKnuckle, fallback: SIMD3<Float>(1, 0, 0))
        var faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: SIMD3<Float>(0, 1, 0))
        sideAxis = normalizedOr(simd_cross(fingerAxis, faceAxis), fallback: sideAxis)
        faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: faceAxis)
        if faceAxis.x > 0 {
            sideAxis = -sideAxis
            faceAxis = -faceAxis
        }

        let palmPosition = wrist + fingerAxis * 0.085
        let paddlePosition = palmPosition + fingerAxis * 0.245 + faceAxis * 0.018
        let orientation = orientationFromAxes(x: sideAxis, y: fingerAxis, z: faceAxis)

        var debugJoints: [HandSkeleton.JointName: SIMD3<Float>] = [:]
        for jointName in mountedHandJointNames {
            if let position = handJointPosition(jointName, skeleton: skeleton, anchor: anchor) {
                debugJoints[jointName] = position
            }
        }

        return MountedHandPose(position: paddlePosition, orientation: orientation, palmPosition: palmPosition, debugJoints: debugJoints)
    }

    func handJointPosition(_ jointName: HandSkeleton.JointName, skeleton: HandSkeleton, anchor: HandAnchor) -> SIMD3<Float>? {
        let worldTransform = anchor.originFromAnchorTransform * skeleton.joint(jointName).anchorFromJointTransform
        return position(from: worldTransform)
    }

    func updateMountedHandPaddle(with pose: MountedHandPose, timestamp: TimeInterval, source: String) {
        guard paddleMode == .handController else { return }
        guard let paddle = paddleProxyEntity else { return }
        let needsNewNeutral = shouldMapMountedHandPose(pose, source: source) && mountedHandNeutralPalmPosition == nil
        let tablePose = mountedHandTablePose(from: pose, source: source)
        if needsNewNeutral {
            mountedHandHitArmedAt = timestamp + 0.70
            mountedHandPoseCountSinceNeutral = 0
            mountedHandHitArmedLogged = false
            mountedHandPaddleVelocity = .zero
            mountedHandPaddleAngularSpeed = 0
            previousMountedHandPaddlePosition = nil
            lastMountedHandPaddlePosition = nil
            lastMountedHandPaddleOrientation = nil
            lastMountedHandPaddleTime = nil
            lastMountedHandHitTime = timestamp
            appendHandTraceEvent(kind: "handHitArming", status: source, note: "neutral reset")
        }
        updateImmersiveHandVisuals(pose: tablePose, source: source)

        let dt = max(Float(timestamp - (lastMountedHandPaddleTime ?? timestamp)), 0.001)
        if let lastPosition = lastMountedHandPaddlePosition {
            mountedHandPaddleVelocity = (tablePose.position - lastPosition) / dt
        } else {
            mountedHandPaddleVelocity = .zero
        }
        if let lastOrientation = lastMountedHandPaddleOrientation {
            let delta = simd_normalize(tablePose.orientation * lastOrientation.inverse)
            let rawAngle = 2 * acos(clampFloat(delta.real, -1, 1))
            let shortestAngle = rawAngle > Float.pi ? (Float.pi * 2) - rawAngle : rawAngle
            mountedHandPaddleAngularSpeed = shortestAngle / dt
        } else {
            mountedHandPaddleAngularSpeed = 0
        }

        if length(mountedHandPaddleVelocity) > 35, lastMountedHandPaddlePosition != nil, dt < 0.08 {
            appendHandTraceEvent(kind: "handPoseRejected", status: handTrackingStatus, note: "jump speed \(String(format: "%.1f", length(mountedHandPaddleVelocity)))", throttle: 0.25)
            return
        }

        lastMountedHandPaddlePosition = tablePose.position
        lastMountedHandPaddleOrientation = tablePose.orientation
        lastMountedHandPaddleTime = timestamp
        mountedHandPoseCountSinceNeutral += 1
        if !mountedHandHitArmedLogged,
           mountedHandPoseCountSinceNeutral >= 12,
           timestamp >= mountedHandHitArmedAt {
            mountedHandHitArmedLogged = true
            appendHandTraceEvent(kind: "handHitArmed", status: source, note: "\(mountedHandPoseCountSinceNeutral) poses")
        }
        handPaddleMounted = true
        handTrackingSourceLabel = source
        let speed = length(mountedHandPaddleVelocity)
        handTrackingStatus = speed > 0.08 ? "\(source) \(String(format: "%.1f", speed)) m/s" : "\(source) mounted"

        if paddle.isEnabled {
            let positionBlend: Float = speed > 1.8 ? 0.90 : 0.78
            paddle.position = mix(paddle.position, tablePose.position, t: positionBlend)
            paddle.orientation = simd_slerp(paddle.orientation, tablePose.orientation, 0.78)
        } else {
            paddle.position = tablePose.position
            paddle.orientation = tablePose.orientation
        }
        previousMountedHandPaddlePosition = mountedHandPaddlePosition
        mountedHandPaddlePosition = tablePose.position
        mountedHandPaddleOrientation = paddle.orientation
        paddle.isEnabled = true
        leftIdlePaddleEntity?.isEnabled = false
        rightIdlePaddleEntity?.isEnabled = true
        paddleVisibleTime = 0.30
        updateHandDebugVisuals(tablePose.debugJoints)
        appendMountedHandTrace(rawPose: pose, mappedPose: tablePose, paddle: paddle, source: source, speed: speed)

        if timestamp - lastMountedHandPoseLogTime > 0.5 {
            lastMountedHandPoseLogTime = timestamp
            logRally("hand_pose source=\(source) x=\(String(format: "%.2f", tablePose.position.x)) y=\(String(format: "%.2f", tablePose.position.y)) z=\(String(format: "%.2f", tablePose.position.z)) speed=\(String(format: "%.2f", speed))")
        }
    }
}
#endif
