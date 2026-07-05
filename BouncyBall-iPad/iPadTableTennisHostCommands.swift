#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func calibrateActiveInput() {
        switch inputMode {
        case .twoPlayer:
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
            status = "2P calibrated"
        case .debug:
            neutralCameraPoint = nil
            resetDebugReplay()
            status = "Debug calibrated"
        case .phone:
            guard let latestPhoneSample else {
                controllerWarning = "Waiting for motion samples"
                controllerCalibrated = false
                return
            }
            neutralPhoneAttitude = latestPhoneSample.attitudeQuaternion.simdValue
            controllerCalibrated = true
            controllerWarning = nil
            phoneClient?.send(.controllerEvent(.calibrate))
            status = "Phone calibrated"
        case .cameraHand:
            guard let sample = cameraInput.latestSample else {
                cameraInput.warning = "Waiting for hand"
                return
            }
            let point = cameraPoint(from: sample)
            neutralCameraPoint = fixedCameraNeutralPoint(depth: point.z)
            cameraDepthControlDelta = 0
            cameraFilter.reset()
            cameraInput.warning = nil
            status = "Camera calibrated"
        case .manual:
            status = "Manual ready"
        }
    }

    func serve() {
        if inputMode == .twoPlayer {
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
            return
        }
        projectedShotSucceeds = nil
        paused = false
        let z = Float.random(in: -0.18...0.18)
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: SIMD3<Float>(0.95, activeBallRadius + 0.28, z),
            velocity: scaledLaunchVelocity(SIMD3<Float>(-1.85, 0.18, Float.random(in: -0.12...0.12))),
            angularVelocity: SIMD3<Float>(-18, Float.random(in: -4...4), 5)
        )
        status = "Serve"
        lastContact = "Serve"
        syncBall()
    }

    func resetBall() {
        projectedShotSucceeds = nil
        paused = true
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: SIMD3<Float>(0.82, activeBallRadius + 0.24, 0),
            velocity: .zero,
            angularVelocity: .zero
        )
        bounceCount = 0
        contactCount = 0
        status = "Ready"
        lastContact = "Reset"
        syncBall()
        movePaddle(to: SIMD3<Float>(-1.0, 0.28, 0), orientation: simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0)))
        moveOpponentPaddle(to: SIMD3<Float>(1.0, 0.28, 0), orientation: simd_quatf(angle: -Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0)))
    }

    func togglePause() {
        paused.toggle()
        status = paused ? "Paused" : "Running"
    }

    func manualHit() {
        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastManualHitTime > 0.25 else { return }
        lastManualHitTime = now
        applyHit(direction: SIMD3<Float>(1, 0.38, -simulation.position.z * 0.25), speed: 2.9, spin: SIMD3<Float>(-28, 7, 10), label: "Manual")
    }

    func toggleDebugReplay() {
        debugReplayRunning.toggle()
        status = debugReplayRunning ? "Debug replay" : "Debug paused"
    }

    func nextDebugScenario() {
        let cases = iPadCameraDebugScenario.allCases
        guard let index = cases.firstIndex(of: debugScenario) else {
            debugScenario = .vertical
            return
        }
        debugScenario = cases[(index + 1) % cases.count]
    }

    func previousDebugScenario() {
        let cases = iPadCameraDebugScenario.allCases
        guard let index = cases.firstIndex(of: debugScenario) else {
            debugScenario = .vertical
            return
        }
        debugScenario = cases[(index + cases.count - 1) % cases.count]
    }

    func resetDebugReplay() {
        debugReplayElapsed = 0
        debugReplaySequence = 1
        resetCameraTrackingState()
        lastCameraHitResult = "none"
        if inputMode == .debug {
            paused = true
            resetBall()
            status = debugReplayRunning ? "Debug replay" : "Debug paused"
        }
    }

    var currentGuidedCaptureStep: GuidedCaptureStep {
        let index = max(0, min(guidedCaptureStepIndex, guidedCaptureSteps.count - 1))
        return guidedCaptureSteps[index]
    }

    var guidedCaptureProgressLabel: String {
        "\(min(guidedCaptureStepIndex + 1, guidedCaptureSteps.count))/\(guidedCaptureSteps.count)"
    }

    var guidedCaptureInstruction: String {
        currentGuidedCaptureStep.instruction
    }

    func beginGuidedCaptureSession() {
        guidedCaptureSessionId = UUID().uuidString
        guidedCapturePhase = .ready
        guidedCaptureStepIndex = 0
        guidedCaptureStepStartedAt = nil
        guidedCaptureRecordedStepCount = 0
        guidedCaptureLastResult = "Ready"
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedSessionStart", note: guidedCaptureInstruction, guidedCapture: guidedCaptureMetadata())
    }

    func startGuidedCaptureRecording() {
        if guidedCaptureSessionId == nil || guidedCapturePhase == .idle || guidedCapturePhase == .complete {
            beginGuidedCaptureSession()
        }
        guard guidedCapturePhase != .recording else { return }
        guidedCapturePhase = .recording
        guidedCaptureStepStartedAt = Date().timeIntervalSinceReferenceDate
        guidedCaptureLastResult = "Recording"
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedStepStart", note: guidedCaptureInstruction, guidedCapture: guidedCaptureMetadata())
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
            stopGuidedCaptureRecording()
        }
        guidedCapturePhase = .ready
        guidedCaptureStepStartedAt = nil
        guidedCaptureLastResult = "Repeat ready"
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedStepRepeat", note: guidedCaptureInstruction, guidedCapture: guidedCaptureMetadata())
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
            trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedSessionComplete", note: "\(guidedCaptureRecordedStepCount) recorded steps", guidedCapture: guidedCaptureMetadata())
            return
        }
        guidedCaptureStepIndex += 1
        guidedCapturePhase = .ready
        guidedCaptureStepStartedAt = nil
        guidedCaptureLastResult = "Ready"
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedStepReady", note: guidedCaptureInstruction, guidedCapture: guidedCaptureMetadata())
    }

    func endGuidedCaptureSession() {
        guard guidedCaptureSessionId != nil else { return }
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedSessionEnd", note: "\(guidedCaptureRecordedStepCount) recorded steps", guidedCapture: guidedCaptureMetadata())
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
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "guidedStepStop", note: guidedCaptureLastResult, guidedCapture: guidedCaptureMetadata())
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
