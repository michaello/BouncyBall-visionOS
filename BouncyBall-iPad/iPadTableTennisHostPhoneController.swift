#if !os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import os
import simd

extension iPadTableTennisHostModel {
    func handlePhoneMessage(_ message: BouncyPaddleMessage) {
        switch message {
        case .handshake(let handshake):
            controllerDeviceName = handshake.deviceName
            controllerLatencyMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - handshake.sentTimestamp) * 1000
            phoneClient?.send(.handshake(.init(
                role: .ipadReceiver,
                deviceName: UIDevice.current.name,
                sentTimestamp: Date().timeIntervalSinceReferenceDate,
                protocolVersion: BouncyPaddleProtocol.protocolVersion
            )))
        case .controllerState(let state):
            controllerDeviceName = state.deviceName
            controllerSampleRate = state.sampleRate > 0 ? state.sampleRate : controllerSampleRate
            if !state.motionRunning {
                controllerWarning = "Motion stopped on phone"
                controllerSampleAgeMilliseconds = nil
            }
        case .motionSample(let sample):
            if latestPhoneSample == nil || sample.sequence.isMultiple(of: 3000) {
                PaddleControllerDebugLog.append("iPad received motion sample \(sample.sequence)")
            }
            if let center = sample.sweepCenter, latestPhoneSample?.sweepCenter != center {
                neutralPhoneAttitude = center.simdValue
                if abs(cameraAzimuth) < 0.01 {
                    cameraAzimuth = -.pi / 2
                    updateCameraTransform()
                }
                status = "Range set"
                PaddleControllerDebugLog.append("iPad received calibrated sweep")
            }
            latestPhoneSample = sample
            controllerSampleAgeMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sample.timestamp) * 1000
            controllerWarning = nil
            if neutralPhoneAttitude == nil {
                neutralPhoneAttitude = sample.attitudeQuaternion.simdValue
                controllerCalibrated = true
            }
        case .controllerEvent(let event):
            switch event {
            case .calibrate:
                calibrateActiveInput()
            case .serve:
                serve()
            case .reset:
                resetBall()
            case .pause:
                togglePause()
            case .disconnect:
                disconnectPhone()
            }
        case .latencyProbe(let probe):
            handleLatencyProbe(probe)
        case .hapticPulse:
            break
        }
    }

    func updatePhoneController(now: TimeInterval) {
        guard inputMode == .phone else { return }
        guard let sample = latestPhoneSample else { return }

        if now - lastLatencyProbeTime > 1 {
            sendLatencyProbe()
        }

        let age = max(0, now - sample.timestamp) * 1000
        controllerSampleAgeMilliseconds = age
        if age > 450 {
            controllerWarning = "Motion stream stale"
            return
        }

        let delta = calibratedPhoneDelta(for: sample)
        let gravity = sample.gravity.simdValue
        let lateralAxis = sample.calibratedLateral ?? shapedAxis(gravity.x * 3.0)
        let depthAxis = shapedAxis(((sample.neutralGravity?.z ?? 0) - gravity.z) * 3.0)
        let liftAxis = shapedAxis(((sample.neutralGravity?.y ?? 0) - gravity.y) * 1.9)
        let position = SIMD3<Float>(
            -Self.tableLength * 0.5 + 0.08 + ((depthAxis + 1) * 0.5) * 0.72,
            0.20 + liftAxis * 0.18,
            lateralAxis * (Self.tableWidth * 0.5 + 0.16)
        )
        let orientation = simd_normalize(simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0)) * delta)
        movePaddle(to: position, orientation: orientation)
    }
}
#endif
