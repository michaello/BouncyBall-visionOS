#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func appendMountedHandTrace(rawPose: MountedHandPose, mappedPose: MountedHandPose, paddle: Entity, source: String, speed: Float) {
        handTraceSequence += 1
        let joints = rawPose.debugJoints
            .map { VisionHandTraceJoint(name: String(describing: $0.key), position: $0.value) }
            .sorted { $0.name < $1.name }
        handTraceStore.appendHandPose(
            mode: paddleMode.rawValue,
            source: source,
            sequence: handTraceSequence,
            rawPosition: rawPose.position,
            rawOrientation: rawPose.orientation,
            renderedPosition: paddle.position,
            renderedOrientation: paddle.orientation,
            mappedPosition: mappedPose.position,
            mappedOrientation: mappedPose.orientation,
            palmPosition: rawPose.palmPosition,
            velocity: mountedHandPaddleVelocity,
            speed: speed,
            angularSpeed: mountedHandPaddleAngularSpeed,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            distanceToBall: length(simulation.position - mappedPose.position),
            paddleStep: length(mappedPose.position - (previousMountedHandPaddlePosition ?? mappedPose.position)),
            swingEnergy: speed + min(mountedHandPaddleAngularSpeed * 0.115, 2.8) * 0.62,
            expectedLandingSide: expectedLandingSide?.label,
            receiverReadySide: receiverReadySide?.label,
            lastHitterSide: lastAutoHitter?.label,
            rallyState: rallyStatus,
            isPaused: paused,
            isArmed: mountedHandPoseCountSinceNeutral >= 12 && Date().timeIntervalSinceReferenceDate >= mountedHandHitArmedAt,
            joints: joints
        )
        handTraceWrittenSampleCount += 1
        if handTraceWrittenSampleCount < 5 || handTraceWrittenSampleCount % 15 == 0 {
            handTraceSampleCount = handTraceWrittenSampleCount
        }
    }

    func appendMountedHandHitTrace(direction: SIMD3<Float>, spin: SIMD3<Float>, hitSpeed: Float, distance: Float, swingEnergy: Float, paddleStep: Float) {
        guard let paddlePosition = mountedHandPaddlePosition else { return }
        handTraceStore.appendHit(
            mode: paddleMode.rawValue,
            source: handTrackingSourceLabel,
            sequence: handTraceSequence,
            paddlePosition: paddlePosition,
            paddleVelocity: mountedHandPaddleVelocity,
            paddleAngularSpeed: mountedHandPaddleAngularSpeed,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            direction: direction,
            spin: spin,
            speed: hitSpeed,
            distance: distance,
            swingEnergy: swingEnergy,
            paddleStep: paddleStep,
            expectedLandingSide: expectedLandingSide?.label,
            receiverReadySide: receiverReadySide?.label,
            lastHitterSide: lastAutoHitter?.label,
            rallyState: rallyStatus,
            isPaused: paused
        )
        handTraceWrittenEventCount += 1
        handTraceEventCount = handTraceWrittenEventCount
    }

    func appendHandTraceEvent(
        kind: String,
        status: String?,
        note: String?,
        throttle: TimeInterval = 0,
        sequence: UInt64? = nil,
        paddlePosition: SIMD3<Float>? = nil,
        paddleVelocity: SIMD3<Float>? = nil,
        paddleAngularSpeed: Float? = nil,
        ballPosition: SIMD3<Float>? = nil,
        ballVelocity: SIMD3<Float>? = nil,
        ballAngularVelocity: SIMD3<Float>? = nil,
        hitDistance: Float? = nil,
        swingEnergy: Float? = nil,
        paddleStep: Float? = nil,
        hitRejectReason: String? = nil,
        isArmed: Bool? = nil
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        if throttle > 0, now - lastHandTraceEventTime < throttle {
            return
        }
        lastHandTraceEventTime = now
        handTraceStore.appendEvent(
            mode: paddleMode.rawValue,
            kind: kind,
            status: status,
            note: note,
            sequence: sequence,
            paddlePosition: paddlePosition,
            paddleVelocity: paddleVelocity,
            paddleAngularSpeed: paddleAngularSpeed,
            ballPosition: ballPosition,
            ballVelocity: ballVelocity,
            ballAngularVelocity: ballAngularVelocity,
            hitDistance: hitDistance,
            swingEnergy: swingEnergy,
            paddleStep: paddleStep,
            hitRejectReason: hitRejectReason,
            expectedLandingSide: expectedLandingSide?.label,
            receiverReadySide: receiverReadySide?.label,
            lastHitterSide: lastAutoHitter?.label,
            rallyState: rallyStatus,
            isPaused: paused,
            isArmed: isArmed
        )
        handTraceWrittenEventCount += 1
        if handTraceWrittenEventCount < 5 || handTraceWrittenEventCount % 5 == 0 {
            handTraceEventCount = handTraceWrittenEventCount
        }
    }

    func updateHandTraceReplay(now: TimeInterval) {
        guard handTraceReplayEnabled, !handTraceReplayFrames.isEmpty else { return }
        guard paddleMode == .handController else { return }

        if handTraceReplayStartTime == nil {
            handTraceReplayStartTime = now
            handTraceReplayIndex = 0
        }

        let duration = max(handTraceReplayFrames.last?.time ?? 0, 0.001)
        let elapsed = (now - (handTraceReplayStartTime ?? now)).truncatingRemainder(dividingBy: duration)
        if handTraceReplayIndex >= handTraceReplayFrames.count || handTraceReplayFrames[handTraceReplayIndex].time > elapsed {
            handTraceReplayIndex = 0
        }
        while handTraceReplayIndex + 1 < handTraceReplayFrames.count,
              handTraceReplayFrames[handTraceReplayIndex + 1].time <= elapsed {
            handTraceReplayIndex += 1
        }

        let frame = handTraceReplayFrames[handTraceReplayIndex]
        let pose = MountedHandPose(
            position: frame.rawPaddlePosition,
            orientation: frame.rawPaddleOrientation,
            palmPosition: frame.palmPosition,
            debugJoints: handTraceDebugJoints(from: frame.joints)
        )
        updateMountedHandPaddle(with: pose, timestamp: now, source: "Trace replay")
    }

    func handTraceDebugJoints(from traceJoints: [String: SIMD3<Float>]) -> [HandSkeleton.JointName: SIMD3<Float>] {
        let names = Dictionary(uniqueKeysWithValues: mountedHandJointNames.map { (String(describing: $0), $0) })
        var joints: [HandSkeleton.JointName: SIMD3<Float>] = [:]
        for (name, position) in traceJoints {
            if let jointName = names[name] {
                joints[jointName] = position
            }
        }
        return joints
    }
}
#endif
