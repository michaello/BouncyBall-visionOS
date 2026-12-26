#if !os(visionOS)
import Foundation
import BouncyBallCore
import RealityKit
import TableTennisPresentation
import simd
import UIKit

extension iPadTableTennisHostModel {
    func selectGameMode(_ mode: TableTennisGameMode) {
        if isReplayingGame {
            endGameReplay()
        }
        captureGameReplayFrame(force: true)
        finishCurrentGameReplay(outcome: "Abandoned")
        gameplay.selectMode(mode)
        gameplayProofPracticeSwingStartedAt = nil
        gameplayProofPracticeContactPosition = nil
        practiceWallRallyPhase = .inactive
        simulation.replaceConfiguration(activeTablePhysicsConfiguration)
        updatePresentationTargetSurface()
        let usesPhoneFraming = UIDevice.current.userInterfaceIdiom == .phone
        cameraAzimuth = mode.isPlayground || usesPhoneFraming ? -0.62 : 0
        cameraElevation = mode.isPlayground || usesPhoneFraming ? 0.27 : 0.32
        cameraOrbitDistance = usesPhoneFraming ? 6.1 : 3.62
        updateCameraTransform()
        leftScore = 0
        rightScore = 0
        if mode == .arcadeMatch {
            inputMode = UIDevice.current.userInterfaceIdiom == .phone && watchRelay != nil ? .phone : .twoPlayer
        } else if UIDevice.current.userInterfaceIdiom == .phone && watchRelay != nil {
            inputMode = .phone
        } else {
            inputMode = .manual
        }
        status = mode.displayName
        serve()
        beginGameReplayRecording()
        captureGameReplayFrame(force: true)
    }

    func applyWatchCommand(_ command: BouncyPaddleCommand) {
        switch command.event {
        case .calibrate:
            if inputMode != .phone { inputMode = .phone }
            calibrateActiveInput()
        case .serve:
            serve()
        case .reset:
            resetBall()
        case .pause:
            togglePause()
        case .disconnect:
            watchRelay?.handleLifecycle(.inactive)
        }
    }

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
            if UIDevice.current.userInterfaceIdiom == .phone {
                _ = watchRelay?.calibrateLatest()
            }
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
        gameplayDeadBallReported = false
        nextGameplayFeedAt = nil
        if inputMode == .twoPlayer {
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
            return
        }
        projectedShotSucceeds = nil
        paused = false
        if gameplay.selectedMode == .servePractice {
            startServePracticeAttempt()
            return
        }
        if gameplay.usesPracticeWall {
            startPracticeWallAttempt()
            return
        }
        let z = Float.random(in: -0.18...0.18)
        let position = SIMD3<Float>(0.95, activeBallRadius + 0.28, z)
        let spin = SIMD3<Float>(-18, Float.random(in: -4...4), 5)
        let plan = TableTennisRallyPlanner.planPlayableFeed(
            configuration: activeTablePhysicsConfiguration,
            from: position,
            spin: spin,
            forwardX: -1,
            targetZ: Float.random(in: -0.24...0.24),
            receiverPlaneX: -1.10
        )
        let velocity = plan?.velocity ?? SIMD3<Float>(-2.35, 1.25, -z * 0.25)
        if gameplay.selectedMode == .arcadeMatch {
            recordGameplayFeed(from: .right, velocity: velocity, spin: spin)
        }
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: position,
            velocity: velocity,
            angularVelocity: spin
        )
        status = gameplay.selectedMode == .arcadeMatch ? "AI feed" : "Practice feed"
        lastContact = status
        syncBall()
    }

    func startPracticeWallAttempt() {
        let now = Date().timeIntervalSinceReferenceDate
        let target = gameplay.snapshot.activeTargets.first
        let aim = practiceWallAim(for: target)
        let startZ = min(max(aim.z * 0.28, -0.12), 0.12)
        let start = SIMD3<Float>(-1.08, activeBallRadius + 0.24, startZ)
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: start,
            velocity: SIMD3<Float>(0.08, 2.0, 0),
            angularVelocity: SIMD3<Float>(0, 1, 0)
        )
        practiceWallRallyPhase = .tossed(startedAt: now)
        gameplayProofPracticeSwingStartedAt = nil
        gameplayProofPracticeContactPosition = nil
        let readyOrientation = simd_quatf(angle: Float.pi * 0.46, axis: SIMD3<Float>(0, 1, 0))
        movePaddle(
            to: SIMD3<Float>(-1.18, 0.24, startZ),
            orientation: readyOrientation,
            positionBlend: 1,
            orientationBlend: 1
        )
        status = "Player toss"
        lastContact = "Ready to hit wall"
        syncBall()
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "practicePlayerToss",
            note: String(
                format: "target=%@ start=(%.3f,%.3f,%.3f) aim=(%.3f,%.3f)",
                target?.id ?? "free-wall",
                start.x,
                start.y,
                start.z,
                aim.y,
                aim.z
            ),
            ballPosition: start
        )
    }

    func startServePracticeAttempt() {
        let target = gameplay.snapshot.activeTargets.first
        let serve = TableTennisRallyPlanner.legalPracticeServe(
            targetX: Float(target?.center.x ?? 1.08),
            targetZ: Float(target?.center.z ?? 0.38)
        )
        _ = gameplay.send(.serveStarted(server: .left))
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: SIMD3<Float>(-1.02, activeBallRadius + 0.32, 0),
            velocity: serve.velocity,
            angularVelocity: serve.spin
        )
        status = "Serve target"
        lastContact = status
        syncBall()
    }

    func recordGameplayFeed(from side: CourtSide, velocity: SIMD3<Float>, spin: SIMD3<Float>) {
        let speed = length(velocity)
        _ = gameplay.send(.paddleHit(.init(
            hitter: side,
            speed: Double(speed),
            spin: .init(x: Double(spin.x), y: Double(spin.y), z: Double(spin.z)),
            paddleVelocity: .init(x: Double(velocity.x), y: Double(velocity.y), z: Double(velocity.z))
        )))
        presentationRenderer?.handle(.serve(position: simulation.position, time: Date().timeIntervalSinceReferenceDate))
    }

    func resetBall() {
        gameplayDeadBallReported = false
        nextGameplayFeedAt = nil
        practiceWallRallyPhase = .inactive
        gameplayProofPracticeSwingStartedAt = nil
        gameplayProofPracticeContactPosition = nil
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
        if gameplay.usesPracticeWall {
            let paddlePosition = paddleEntity?.position ?? SIMD3<Float>(-1.10, 0.36, 0)
            guard incomingBallIsPlayable(near: paddlePosition, maxDistance: 0.52),
                  performPracticeWallReturn(now: now, label: "Player wall return") else {
                status = "Track the feed, then hit"
                return
            }
            return
        }
        applyHit(direction: SIMD3<Float>(1, 0.38, -simulation.position.z * 0.25), speed: 2.9, spin: SIMD3<Float>(-28, 7, 10), label: "Manual")
    }

    func updatePracticeWallRally(now: TimeInterval) {
        guard gameplay.usesPracticeWall else { return }

        if let swingStartedAt = gameplayProofPracticeSwingStartedAt {
            let elapsed = Float(now - swingStartedAt)
            if elapsed < 0.46, let contact = gameplayProofPracticeContactPosition {
                let progress = min(max(elapsed / 0.46, 0), 1)
                let followThrough = SIMD3<Float>(
                    min(contact.x + 0.04 + progress * 0.20, -0.82),
                    min(max(contact.y + 0.02 + progress * 0.05, 0.16), 0.58),
                    min(max(contact.z, -0.58), 0.58)
                )
                let orientation = simd_quatf(
                    angle: Float.pi * (0.40 + progress * 0.24),
                    axis: SIMD3<Float>(0, 1, 0)
                )
                movePaddle(to: followThrough, orientation: orientation, positionBlend: 0.34, orientationBlend: 0.42)
            } else {
                gameplayProofPracticeSwingStartedAt = nil
                gameplayProofPracticeContactPosition = nil
                let readyOrientation = simd_quatf(angle: Float.pi * 0.46, axis: SIMD3<Float>(0, 1, 0))
                movePaddle(
                    to: SIMD3<Float>(-1.16, 0.26, 0),
                    orientation: readyOrientation,
                    positionBlend: 0.32,
                    orientationBlend: 0.30
                )
            }
            return
        }

        let isPlayerToss: Bool
        let tossStartedAt: TimeInterval?
        let isWallReturn: Bool
        switch practiceWallRallyPhase {
        case .tossed(let startedAt):
            isPlayerToss = simulation.position.x < -0.92 && abs(simulation.velocity.x) < 0.22
            tossStartedAt = startedAt
            isWallReturn = false
        case .inbound:
            isPlayerToss = false
            tossStartedAt = nil
            isWallReturn = simulation.velocity.x < -0.20
        case .restarting(let restartAt):
            if now >= restartAt {
                startPracticeWallAttempt()
            }
            return
        case .inactive, .outbound:
            return
        }

        if inputMode == .manual || Self.launchesGameplayProofTour, isPlayerToss {
            let trackedPosition = SIMD3<Float>(
                -1.17,
                min(max(simulation.position.y - 0.015, 0.18), 0.50),
                min(max(simulation.position.z, -0.52), 0.52)
            )
            let backswing = simd_quatf(angle: Float.pi * 0.40, axis: SIMD3<Float>(0, 1, 0))
            movePaddle(to: trackedPosition, orientation: backswing, positionBlend: 0.30, orientationBlend: 0.34)
        } else if inputMode == .manual || Self.launchesGameplayProofTour,
                  isWallReturn,
                  simulation.position.x < 0.45 {
            let trackedPosition = SIMD3<Float>(
                -1.12,
                min(max(simulation.position.y, 0.12), 0.58),
                min(max(simulation.position.z, -0.58), 0.58)
            )
            let backswing = simd_quatf(angle: Float.pi * 0.42, axis: SIMD3<Float>(0, 1, 0))
            movePaddle(to: trackedPosition, orientation: backswing, positionBlend: 0.24, orientationBlend: 0.28)
        }

        if isWallReturn,
           simulation.position.x < -1.42 || abs(simulation.position.z) > 0.76 {
            restartPracticeWallRally(now: now, reason: "Wall return missed paddle")
            return
        }

        guard Self.launchesGameplayProofTour else { return }
        let tossElapsed = now - (tossStartedAt ?? now)
        let tossReady = isPlayerToss && tossElapsed >= 0.35 && simulation.velocity.y <= 0.30
        let returnReady = isWallReturn && simulation.position.x <= -0.96
        guard tossReady || returnReady,
              (0.08...0.62).contains(simulation.position.y),
              abs(simulation.position.z) <= 0.62 else { return }

        let contactPosition = SIMD3<Float>(
            simulation.position.x - 0.025,
            simulation.position.y,
            simulation.position.z
        )
        let strikeOrientation = simd_quatf(angle: Float.pi * 0.56, axis: SIMD3<Float>(0, 1, 0))
        movePaddle(to: contactPosition, orientation: strikeOrientation, positionBlend: 1, orientationBlend: 1)
        if !performPracticeWallReturn(now: now, label: "Player target return") {
            restartPracticeWallRally(now: now, reason: "No reachable wall plan")
        }
    }

    func restartPracticeWallRally(now: TimeInterval, reason: String) {
        let restartAt = now + 0.55
        practiceWallRallyPhase = .restarting(at: restartAt)
        nextGameplayFeedAt = nil
        status = reason
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "practiceWallRallyRestart",
            note: "reason=\(reason) restartIn=0.55",
            ballPosition: simulation.position
        )
    }

    @discardableResult
    func performPracticeWallReturn(now: TimeInterval, label: String) -> Bool {
        guard gameplay.usesPracticeWall else { return false }
        let target = gameplay.snapshot.activeTargets.first
        let aim = practiceWallAim(for: target)
        let spin = SIMD3<Float>(-22, 2, 7)
        guard let plan = TableTennisRallyPlanner.planPracticeWallShot(
            configuration: activeTablePhysicsConfiguration,
            from: simulation.position,
            spin: spin,
            targetWallY: aim.y,
            targetWallZ: aim.z
        ) else {
            trackingLog.appendEvent(
                mode: inputMode.rawValue,
                kind: "practiceReturnPlanFailed",
                note: String(
                    format: "start=(%.3f,%.3f,%.3f) target=%@ aim=(%.3f,%.3f)",
                    simulation.position.x,
                    simulation.position.y,
                    simulation.position.z,
                    target?.id ?? "free-wall",
                    aim.y,
                    aim.z
                ),
                ballPosition: simulation.position
            )
            return false
        }

        let contactPosition = simulation.position
        let strikeOrientation = simd_quatf(angle: Float.pi * 0.56, axis: SIMD3<Float>(0, 1, 0))
        movePaddle(
            to: SIMD3<Float>(contactPosition.x - 0.025, contactPosition.y, contactPosition.z),
            orientation: strikeOrientation,
            positionBlend: 1,
            orientationBlend: 1
        )
        simulation.setPostHitState(velocity: plan.velocity, spin: plan.spin)
        practiceWallRallyPhase = .outbound
        nextGameplayFeedAt = nil
        gameplayDeadBallReported = false
        let speed = length(plan.velocity)
        let gameplaySpin = BouncyBallCore.Vector3(
            x: Double(plan.spin.x),
            y: Double(plan.spin.y),
            z: Double(plan.spin.z)
        )
        let paddleVelocity = BouncyBallCore.Vector3(
            x: Double(plan.velocity.x),
            y: Double(plan.velocity.y),
            z: Double(plan.velocity.z)
        )
        let metrics = ShotMetrics(
            hitter: .left,
            speed: Double(speed),
            spin: gameplaySpin,
            paddleVelocity: paddleVelocity,
            intendedLanding: target?.center
        )
        _ = gameplay.send(.paddleHit(metrics))
        presentationRenderer?.handle(.paddleHit(position: contactPosition, intensity: min(max(speed / 5.5, 0.25), 1), time: now))
        watchRelay?.sendHaptic(intensity: min(max(speed / 5.5, 0.25), 1))
        paused = false
        lastContact = label
        status = "Return toward target"
        gameplayProofPracticeContactPosition = contactPosition
        gameplayProofPracticeSwingStartedAt = now
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "practicePlayerReturn",
            note: String(
                format: "target=%@ start=(%.3f,%.3f,%.3f) velocity=(%.3f,%.3f,%.3f) speed=%.3f aim=(%.3f,%.3f) wall=(%.3f,%.3f) error=%.3f clearance=%.3f flight=%.3f",
                target?.id ?? "free-wall",
                contactPosition.x,
                contactPosition.y,
                contactPosition.z,
                plan.velocity.x,
                plan.velocity.y,
                plan.velocity.z,
                speed,
                aim.y,
                aim.z,
                plan.wallContact.y,
                plan.wallContact.z,
                plan.targetError,
                plan.netClearance,
                plan.flightTime
            ),
            ballPosition: contactPosition
        )
        return true
    }

    @discardableResult
    func shapePracticeWallRebound(now: TimeInterval) -> Bool {
        guard gameplay.usesPracticeWall else { return false }
        let contactPosition = simulation.position
        let returnZ = min(max(contactPosition.z * 0.25, -0.24), 0.24)
        let returnSpin = SIMD3<Float>(18, -2, -6)
        guard let plan = TableTennisRallyPlanner.planCourtShot(
            configuration: activeTablePhysicsConfiguration,
            from: contactPosition,
            spin: returnSpin,
            forwardX: -1,
            targetZ: returnZ,
            receiverPlaneX: -0.96,
            arrivalHeightRange: 0.10...0.62,
            minNetClearance: 0.055,
            preferredDepth: 0.82,
            paceScale: 0.90
        ), let arrival = plan.arrivalPosition else {
            trackingLog.appendEvent(
                mode: inputMode.rawValue,
                kind: "practiceWallReboundPlanFailed",
                note: String(
                    format: "wall=(%.3f,%.3f,%.3f)",
                    contactPosition.x,
                    contactPosition.y,
                    contactPosition.z
                ),
                ballPosition: contactPosition
            )
            return false
        }

        simulation.setPostHitState(velocity: plan.velocity, spin: plan.spin)
        gameplayDeadBallReported = false
        practiceWallRallyPhase = .inbound
        nextGameplayFeedAt = nil
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "practiceWallRebound",
            note: String(
                format: "start=(%.3f,%.3f,%.3f) velocity=(%.3f,%.3f,%.3f) landing=(%.3f,%.3f) arrival=(%.3f,%.3f,%.3f) clearance=%.3f",
                contactPosition.x,
                contactPosition.y,
                contactPosition.z,
                plan.velocity.x,
                plan.velocity.y,
                plan.velocity.z,
                plan.landing.x,
                plan.landing.z,
                arrival.x,
                arrival.y,
                arrival.z,
                plan.netClearance
            ),
            ballPosition: contactPosition
        )
        return true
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
