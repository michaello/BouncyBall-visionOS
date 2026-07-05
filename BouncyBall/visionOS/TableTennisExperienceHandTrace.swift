#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func appendMountedHandTrace(rawPose: MountedHandPose, mappedPose: MountedHandPose, streams: HandPoseStreams, paddle: Entity, source: String, speed: Float) {
        guard handTraceRecordingEnabled else { return }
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
            hitPosition: streams.hit.position,
            hitOrientation: streams.hit.orientation,
            poseStream: "raw-hit-render",
            hitPoseIsPredicted: streams.hitPoseIsPredicted,
            rawToHitDistance: streams.rawToHitDistance,
            rawToRenderDistance: streams.rawToRenderDistance,
            filterAlphaPosition: streams.filterAlphaPosition,
            filterAlphaRotation: streams.filterAlphaRotation,
            handSampleInterval: streams.sampleInterval,
            tableWorldTransform: tableTransformCalibration.worldFromTable,
            hitObbHalfExtents: mountedHandHitObbHalfExtents,
            palmPosition: rawPose.palmPosition,
            velocity: mountedHandPaddleVelocity,
            speed: speed,
            angularSpeed: mountedHandPaddleAngularSpeed,
            faceNormal: streams.hit.faceNormal,
            sideAxis: streams.hit.sideAxis,
            fingerAxis: streams.hit.fingerAxis,
            faceAxis: streams.hit.faceAxis,
            normalContinuityDot: streams.hit.normalContinuityDot,
            handTracked: rawPose.handTracked,
            handSampleTime: rawPose.handSampleTime,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            distanceToBall: length(simulation.position - streams.hit.position),
            paddleStep: length(streams.hit.position - (previousMountedHandPaddlePosition ?? streams.hit.position)),
            swingEnergy: speed + min(mountedHandPaddleAngularSpeed * 0.115, 2.8) * 0.62,
            expectedLandingSide: expectedLandingSide?.label,
            receiverReadySide: receiverReadySide?.label,
            lastHitterSide: lastAutoHitter?.label,
            rallyState: rallyStatus,
            isPaused: paused,
            isArmed: mountedHandPoseCountSinceNeutral >= 12 && Date().timeIntervalSinceReferenceDate >= mountedHandHitArmedAt,
            joints: joints,
            guidedCapture: guidedCaptureMetadata()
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
            isPaused: paused,
            guidedCapture: guidedCaptureMetadata()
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
        isArmed: Bool? = nil,
        handTracked: Bool? = nil,
        handSampleTime: TimeInterval? = nil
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
            isArmed: isArmed,
            handTracked: handTracked,
            handSampleTime: handSampleTime,
            guidedCapture: guidedCaptureMetadata()
        )
        handTraceWrittenEventCount += 1
        if handTraceWrittenEventCount < 5 || handTraceWrittenEventCount % 5 == 0 {
            handTraceEventCount = handTraceWrittenEventCount
        }
    }

    func updateHandTraceReplay(now: TimeInterval) {
        guard handTraceReplayEnabled, !handTraceReplayFrames.isEmpty else { return }
        guard paddleMode.usesMountedHandInput else { return }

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
            debugJoints: handTraceDebugJoints(from: frame.joints),
            sideAxis: frame.sideAxis ?? SIMD3<Float>(1, 0, 0),
            fingerAxis: frame.fingerAxis ?? SIMD3<Float>(0, 1, 0),
            faceAxis: frame.faceAxis ?? SIMD3<Float>(0, 0, 1),
            faceNormal: frame.faceNormal ?? frame.rawPaddleOrientation.act(SIMD3<Float>(0, 0, -1)),
            normalContinuityDot: frame.normalContinuityDot,
            handTracked: frame.handTracked,
            handSampleTime: frame.handSampleTime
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

    var currentGuidedCaptureStep: GuidedCaptureStep {
        let steps = guidedCaptureSteps
        let index = max(0, min(guidedCaptureStepIndex, steps.count - 1))
        return steps[index]
    }

    var guidedCaptureProgressLabel: String {
        "\(min(guidedCaptureStepIndex + 1, guidedCaptureSteps.count))/\(guidedCaptureSteps.count)"
    }

    var guidedCaptureInstruction: String {
        currentGuidedCaptureStep.instruction
    }

    var guidedCapturePrimaryTitle: String {
        switch guidedCapturePhase {
        case .idle:
            "Start Guided Test"
        case .ready:
            "Record This Step"
        case .recording:
            guidedCaptureStepIndex + 1 >= guidedCaptureSteps.count ? "Finish Test" : "Done - Record Next"
        case .complete:
            "Start New Test"
        }
    }

    var guidedCapturePrimaryIcon: String {
        switch guidedCapturePhase {
        case .idle, .complete:
            "figure.wave"
        case .ready:
            "record.circle"
        case .recording:
            guidedCaptureStepIndex + 1 >= guidedCaptureSteps.count ? "checkmark.circle.fill" : "arrow.forward.circle.fill"
        }
    }

    var guidedCaptureStatusMessage: String {
        switch guidedCapturePhase {
        case .idle:
            "Press Start Guided Test. The first recording starts immediately."
        case .ready:
            "Press Record This Step once. Recording continues step by step after each Done tap."
        case .recording:
            "Recording now. Do the movement, then press Done to start the next step immediately."
        case .complete:
            "Capture complete. The trace is ready for analysis."
        }
    }

    func startGuidedTroubleshooting() {
        paddleMode = .handController
        showDiagnostics = false
        selectedTab = .diagnostics
        if guidedCapturePhase == .idle || guidedCapturePhase == .complete {
            startGuidedCaptureRecording()
        }
    }

    func performGuidedCapturePrimaryAction() {
        switch guidedCapturePhase {
        case .idle, .complete:
            startGuidedCaptureRecording()
        case .ready:
            startGuidedCaptureRecording()
        case .recording:
            advanceGuidedCaptureStep()
        }
    }

    func beginGuidedCaptureSession() {
        handTraceRecordingEnabled = true
        guidedCaptureSessionId = UUID().uuidString
        guidedCapturePhase = .recording
        guidedCaptureStepIndex = 0
        guidedCaptureStepStartedAt = Date().timeIntervalSinceReferenceDate
        guidedCaptureRecordedStepCount = 0
        guidedCaptureLastResult = "Recording"
        appendHandTraceEvent(kind: "guidedSessionStart", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
        appendHandTraceEvent(kind: "guidedStepStart", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
    }

    func startGuidedCaptureRecording() {
        if guidedCaptureSessionId == nil || guidedCapturePhase == .idle || guidedCapturePhase == .complete {
            beginGuidedCaptureSession()
            return
        }
        guard guidedCapturePhase != .recording else { return }
        guidedCapturePhase = .recording
        guidedCaptureStepStartedAt = Date().timeIntervalSinceReferenceDate
        guidedCaptureLastResult = "Recording"
        appendHandTraceEvent(kind: "guidedStepStart", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
    }

    func stopGuidedCaptureRecording() {
        guard guidedCapturePhase == .recording else { return }
        let now = Date().timeIntervalSinceReferenceDate
        finishCurrentGuidedCaptureStep(now: now)
        guidedCapturePhase = .ready
        guidedCaptureStepStartedAt = nil
    }

    func repeatGuidedCaptureStep() {
        if guidedCapturePhase == .recording {
            appendHandTraceEvent(kind: "guidedStepRepeatDiscard", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
        }
        guidedCapturePhase = .recording
        guidedCaptureStepStartedAt = Date().timeIntervalSinceReferenceDate
        guidedCaptureLastResult = "Recording repeat"
        appendHandTraceEvent(kind: "guidedStepRepeat", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
        appendHandTraceEvent(kind: "guidedStepStart", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
    }

    func advanceGuidedCaptureStep() {
        let now = Date().timeIntervalSinceReferenceDate
        if guidedCapturePhase == .recording {
            finishCurrentGuidedCaptureStep(now: now)
        }
        if guidedCaptureStepIndex + 1 >= guidedCaptureSteps.count {
            guidedCapturePhase = .complete
            guidedCaptureStepStartedAt = nil
            guidedCaptureLastResult = "Session complete"
            appendHandTraceEvent(kind: "guidedSessionComplete", status: currentGuidedCaptureStep.name, note: "\(guidedCaptureRecordedStepCount) recorded steps")
            return
        }
        guidedCaptureStepIndex += 1
        guidedCapturePhase = .recording
        guidedCaptureStepStartedAt = now
        guidedCaptureLastResult = "Recording"
        appendHandTraceEvent(kind: "guidedStepStart", status: currentGuidedCaptureStep.name, note: guidedCaptureInstruction)
    }

    func endGuidedCaptureSession() {
        guard guidedCaptureSessionId != nil else { return }
        appendHandTraceEvent(kind: "guidedSessionEnd", status: currentGuidedCaptureStep.name, note: "\(guidedCaptureRecordedStepCount) recorded steps")
        guidedCaptureSessionId = nil
        guidedCapturePhase = .idle
        guidedCaptureStepIndex = 0
        guidedCaptureStepStartedAt = nil
        guidedCaptureLastResult = "Not analyzed"
        guidedCaptureRecordedStepCount = 0
    }

    private func finishCurrentGuidedCaptureStep(now: TimeInterval) {
        let elapsed = guidedCaptureMetadata(now: now)?.instructionElapsed ?? 0
        guidedCaptureRecordedStepCount += 1
        guidedCaptureLastResult = String(format: "Recorded %.1fs", elapsed)
        appendHandTraceEvent(kind: "guidedStepStop", status: currentGuidedCaptureStep.name, note: guidedCaptureLastResult)
    }

    func guidedCaptureMetadata(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> GuidedCaptureTraceMetadata? {
        guard let sessionId = guidedCaptureSessionId, guidedCapturePhase != .idle else { return nil }
        let step = currentGuidedCaptureStep
        let elapsed = guidedCaptureStepStartedAt.map { max(0, now - $0) } ?? 0
        return GuidedCaptureTraceMetadata(
            sessionId: sessionId,
            stepId: step.id,
            stepName: step.name,
            phase: guidedCapturePhase.rawValue,
            stepIndex: guidedCaptureStepIndex,
            stepCount: guidedCaptureSteps.count,
            expectedPrimaryAxis: step.expectedPrimaryAxis,
            expectedDirection: step.expectedDirection,
            expectedBehavior: step.expectedBehavior,
            instructionElapsed: elapsed
        )
    }
}
#endif
