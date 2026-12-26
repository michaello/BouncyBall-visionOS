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
            appendHandTraceEvent(
                kind: "handLost",
                status: handTrackingStatus,
                note: nil,
                throttle: 0.25,
                handTracked: false,
                handSampleTime: now
            )
            clearMountedHandPaddle(resetSelectedHand: false)
            hideHandDebugVisuals()
            return
        }

        guard let pose = mountedHandPose(from: anchor, sampleTime: now) else {
            guard activeMountedHandChirality == nil || activeMountedHandChirality == anchor.chirality else { return }
            handTrackingStatus = "\(handLabel) incomplete"
            appendHandTraceEvent(
                kind: "handIncomplete",
                status: handTrackingStatus,
                note: nil,
                throttle: 0.25,
                handTracked: true,
                handSampleTime: now
            )
            clearMountedHandPaddle(resetSelectedHand: false)
            hideHandDebugVisuals()
            return
        }

        if activeMountedHandChirality != anchor.chirality {
            selectMountedHand(anchor.chirality, label: handLabel, now: now)
        }

        updateMountedHandPaddle(with: pose, timestamp: now, source: handLabel)
    }

    func mountedHandPose(from anchor: HandAnchor, sampleTime: TimeInterval = Date().timeIntervalSinceReferenceDate) -> MountedHandPose? {
        guard let skeleton = anchor.handSkeleton else { return nil }
        guard let wrist = handJointPosition(.forearmWrist, skeleton: skeleton, anchor: anchor),
              let indexKnuckle = handJointPosition(.indexFingerKnuckle, skeleton: skeleton, anchor: anchor),
              let middleKnuckle = handJointPosition(.middleFingerKnuckle, skeleton: skeleton, anchor: anchor) else {
            return nil
        }

        let ringKnuckle = handJointPosition(.ringFingerKnuckle, skeleton: skeleton, anchor: anchor)
        let lateralReference = ringKnuckle ?? middleKnuckle
        let knuckleCenter = if let ringKnuckle {
            (indexKnuckle + middleKnuckle + ringKnuckle) / 3
        } else {
            (indexKnuckle + middleKnuckle) * 0.5
        }
        let palmPosition = if let ringKnuckle {
            (wrist + indexKnuckle + middleKnuckle + ringKnuckle) * 0.25
        } else {
            (wrist + indexKnuckle + middleKnuckle) / 3
        }

        var fingerAxis = normalizedOr(knuckleCenter - wrist, fallback: SIMD3<Float>(0, 1, 0))
        let rawSideAxis = anchor.chirality == .left
            ? indexKnuckle - lateralReference
            : lateralReference - indexKnuckle
        var sideAxis = normalizedOr(rawSideAxis - simd_dot(rawSideAxis, fingerAxis) * fingerAxis, fallback: SIMD3<Float>(1, 0, 0))
        var faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: SIMD3<Float>(0, 0, 1))
        sideAxis = normalizedOr(simd_cross(fingerAxis, faceAxis), fallback: sideAxis)
        faceAxis = normalizedOr(simd_cross(sideAxis, fingerAxis), fallback: faceAxis)
        fingerAxis = normalizedOr(simd_cross(faceAxis, sideAxis), fallback: fingerAxis)

        var faceNormal = -faceAxis
        var normalContinuityDot: Float? = 1
        if let normalReference = lastMountedHandWorldFaceNormal {
            let dotValue = simd_dot(faceNormal, normalReference)
            normalContinuityDot = dotValue
            if dotValue < 0 {
                sideAxis = -sideAxis
                faceAxis = -faceAxis
                faceNormal = -faceNormal
                normalContinuityDot = -dotValue
            }
        } else {
            let tableSpaceFaceNormal = mapMountedHandVectorToTable(faceNormal)
            if tableSpaceFaceNormal.x < 0 {
                sideAxis = -sideAxis
                faceAxis = -faceAxis
                faceNormal = -faceNormal
                normalContinuityDot = nil
            }
        }
        assertMountedHandFaceConvention(faceAxis: faceAxis, faceNormal: faceNormal)

        let paddlePosition = mountedPaddleCenterFromGrip(
            gripPosition: palmPosition,
            fingerAxis: fingerAxis,
            faceAxis: faceAxis,
            scale: immersiveHandPaddleScale
        )
        let orientation = orientationFromAxes(x: sideAxis, y: fingerAxis, z: faceAxis)

        var debugJoints: [HandSkeleton.JointName: SIMD3<Float>] = [:]
        for jointName in mountedHandJointNames {
            if let position = handJointPosition(jointName, skeleton: skeleton, anchor: anchor) {
                debugJoints[jointName] = position
            }
        }

        return MountedHandPose(
            position: paddlePosition,
            orientation: orientation,
            palmPosition: palmPosition,
            debugJoints: debugJoints,
            sideAxis: sideAxis,
            fingerAxis: fingerAxis,
            faceAxis: faceAxis,
            faceNormal: faceNormal,
            normalContinuityDot: normalContinuityDot,
            handTracked: true,
            handSampleTime: sampleTime
        )
    }

    func handJointPosition(_ jointName: HandSkeleton.JointName, skeleton: HandSkeleton, anchor: HandAnchor) -> SIMD3<Float>? {
        let worldTransform = anchor.originFromAnchorTransform * skeleton.joint(jointName).anchorFromJointTransform
        return position(from: worldTransform)
    }

    func updateMountedHandPaddle(with pose: MountedHandPose, timestamp: TimeInterval, source: String) {
        guard paddleMode.usesMountedHandInput else { return }
        guard let paddle = paddleProxyEntity else { return }
        let needsNewNeutral = shouldMapMountedHandPose(pose, source: source) && tableTransformCalibration.neutralPalmTablePosition == nil
        let rawTablePose = mountedHandTablePose(from: pose, source: source)
        if needsNewNeutral {
            mountedHandHitArmedAt = timestamp + 0.70
            mountedHandPoseCountSinceNeutral = 0
            mountedHandHitArmedLogged = false
            mountedHandPaddleVelocity = .zero
            mountedHandPaddleAngularSpeed = 0
            mountedHandHitObbHalfExtents = handPaddleHitObbHalfExtents()
            previousMountedHandPaddlePosition = nil
            previousMountedHandPaddleOrientation = nil
            lastMountedHandPaddlePosition = nil
            lastMountedHandPaddleOrientation = nil
            lastMountedHandPaddleTime = nil
            lastMountedHandHitTestBallPosition = nil
            mountedHandRenderPositionFilter.reset()
            mountedHandRenderOrientationFilter.reset()
            lastMountedHandHitTime = timestamp
            appendHandTraceEvent(kind: "handHitArming", status: source, note: "neutral reset")
        }
        let streams = mountedHandPoseStreams(rawWorldPose: pose, rawTablePose: rawTablePose, timestamp: timestamp)
        var hitPose = streams.hit
        var renderPose = streams.render
        hitPose.position = clampedPaddlePositionAboveTable(hitPose.position)
        renderPose.position = clampedPaddlePositionAboveTable(renderPose.position)
        updateImmersiveHandVisuals(pose: pose, source: source)

        let dt = max(Float(timestamp - (lastMountedHandPaddleTime ?? timestamp)), 0.001)
        if let lastPosition = lastMountedHandPaddlePosition {
            mountedHandPaddleVelocity = (hitPose.position - lastPosition) / dt
        } else {
            mountedHandPaddleVelocity = .zero
        }
        if let lastOrientation = lastMountedHandPaddleOrientation {
            let delta = simd_normalize(hitPose.orientation * lastOrientation.inverse)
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

        lastMountedHandPaddlePosition = hitPose.position
        lastMountedHandPaddleOrientation = hitPose.orientation
        if shouldMapMountedHandPose(pose, source: source) {
            lastMountedHandWorldFaceNormal = pose.faceNormal
            lastMountedHandTableFaceNormal = hitPose.faceNormal
        }
        lastMountedHandNormalContinuityDot = hitPose.normalContinuityDot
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

        if paddleMode == .phoneHeldController {
            updatePhoneHeldPaddlePose(hitPose: hitPose, renderPose: renderPose, timestamp: timestamp, source: source, handSpeed: speed)
            updateHandDebugVisuals(rawTablePose.debugJoints)
            appendMountedHandTrace(rawPose: pose, mappedPose: rawTablePose, streams: streams, paddle: paddle, source: source, speed: speed)
            if timestamp - lastMountedHandPoseLogTime > 0.5 {
                lastMountedHandPoseLogTime = timestamp
                logRally("phone_held_hand_pose source=\(source) x=\(String(format: "%.2f", hitPose.position.x)) y=\(String(format: "%.2f", hitPose.position.y)) z=\(String(format: "%.2f", hitPose.position.z)) speed=\(String(format: "%.2f", speed)) status=\(phoneHeldStatus)")
            }
            return
        }

        if paddle.isEnabled {
            paddle.position = renderPose.position
            paddle.orientation = renderPose.orientation
        } else {
            paddle.position = renderPose.position
            paddle.orientation = renderPose.orientation
        }
        previousMountedHandPaddlePosition = mountedHandPaddlePosition
        previousMountedHandPaddleOrientation = mountedHandPaddlePosition == nil ? nil : mountedHandPaddleOrientation
        mountedHandPaddlePosition = hitPose.position
        mountedHandPaddleOrientation = hitPose.orientation
        mountedHandPaddleFaceNormal = hitPose.faceNormal
        mountedHandHitObbHalfExtents = handPaddleHitObbHalfExtents()
        TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
        paddle.isEnabled = true
        leftIdlePaddleEntity?.isEnabled = false
        rightIdlePaddleEntity?.isEnabled = true
        paddleVisibleTime = 0.30
        updateHandDebugVisuals(rawTablePose.debugJoints)
        appendMountedHandTrace(rawPose: pose, mappedPose: rawTablePose, streams: streams, paddle: paddle, source: source, speed: speed)

        if timestamp - lastMountedHandPoseLogTime > 0.5 {
            lastMountedHandPoseLogTime = timestamp
            logRally("hand_pose source=\(source) x=\(String(format: "%.2f", hitPose.position.x)) y=\(String(format: "%.2f", hitPose.position.y)) z=\(String(format: "%.2f", hitPose.position.z)) speed=\(String(format: "%.2f", speed))")
        }
    }

    func mountedHandPoseStreams(rawWorldPose: MountedHandPose, rawTablePose: MountedHandPose, timestamp: TimeInterval) -> HandPoseStreams {
        let hitPose = predictedMountedHandTablePoseFallback(rawTablePose, timestamp: timestamp)
        var renderPosition = mountedHandRenderPositionFilter.update(rawTablePose.position, timestamp: timestamp)
        let renderLag = distance(rawTablePose.position, renderPosition)
        if renderLag > 0.18 {
            let catchUp = clampFloat((renderLag - 0.18) / 0.30, 0.25, 0.78)
            renderPosition = renderPosition + (rawTablePose.position - renderPosition) * catchUp
        }
        let renderOrientation = mountedHandRenderOrientationFilter.update(rawTablePose.orientation, timestamp: timestamp)
        let renderPose = mountedHandPose(
            basedOn: rawTablePose,
            position: renderPosition,
            orientation: renderOrientation
        )
        let sampleInterval = timestamp - (lastMountedHandPaddleTime ?? timestamp)
        return HandPoseStreams(
            raw: rawTablePose,
            hit: hitPose.pose,
            render: renderPose,
            rawWorld: rawWorldPose,
            hitPoseIsPredicted: hitPose.isPredicted,
            sampleInterval: sampleInterval,
            rawToHitDistance: distance(rawTablePose.position, hitPose.pose.position),
            rawToRenderDistance: distance(rawTablePose.position, renderPose.position),
            filterAlphaPosition: mountedHandRenderPositionFilter.lastAlpha,
            filterAlphaRotation: mountedHandRenderOrientationFilter.lastAlpha
        )
    }

    func predictedMountedHandTablePoseFallback(_ rawTablePose: MountedHandPose, timestamp: TimeInterval) -> (pose: MountedHandPose, isPredicted: Bool) {
        (rawTablePose, false)
    }

    func mountedHandPose(basedOn pose: MountedHandPose, position: SIMD3<Float>, orientation: simd_quatf) -> MountedHandPose {
        let sideAxis = orientation.act(SIMD3<Float>(1, 0, 0))
        let fingerAxis = orientation.act(SIMD3<Float>(0, 1, 0))
        let faceAxis = orientation.act(SIMD3<Float>(0, 0, 1))
        let faceNormal = orientation.act(SIMD3<Float>(0, 0, -1))
        return MountedHandPose(
            position: position,
            orientation: orientation,
            palmPosition: pose.palmPosition,
            debugJoints: pose.debugJoints,
            sideAxis: sideAxis,
            fingerAxis: fingerAxis,
            faceAxis: faceAxis,
            faceNormal: faceNormal,
            normalContinuityDot: pose.normalContinuityDot,
            handTracked: pose.handTracked,
            handSampleTime: pose.handSampleTime
        )
    }
}
#endif
