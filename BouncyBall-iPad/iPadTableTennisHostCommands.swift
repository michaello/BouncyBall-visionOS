#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func calibrateActiveInput() {
        switch inputMode {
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
        paused = false
        let z = Float.random(in: -0.18...0.18)
        simulation = TableTennisPhysicsController(
            configuration: .tableTennis(radius: Self.ballRadius, hasWalls: false, wallHalfExtent: 1.6),
            position: SIMD3<Float>(0.95, Self.ballRadius + 0.28, z),
            velocity: SIMD3<Float>(-1.85, 0.18, Float.random(in: -0.12...0.12)),
            angularVelocity: SIMD3<Float>(-18, Float.random(in: -4...4), 5)
        )
        status = "Serve"
        lastContact = "Serve"
        syncBall()
    }

    func resetBall() {
        paused = true
        simulation = TableTennisPhysicsController(
            configuration: .tableTennis(radius: Self.ballRadius, hasWalls: false, wallHalfExtent: 1.6),
            position: SIMD3<Float>(0.82, Self.ballRadius + 0.24, 0),
            velocity: .zero,
            angularVelocity: .zero
        )
        bounceCount = 0
        contactCount = 0
        status = "Ready"
        lastContact = "Reset"
        syncBall()
        movePaddle(to: SIMD3<Float>(-1.0, 0.28, 0), orientation: simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0)))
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
}
#endif
