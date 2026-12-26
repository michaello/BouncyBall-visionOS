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
            if handshake.role == .phoneController {
                latestPhoneSample = nil
                neutralPhoneAttitude = nil
                if inputMode == .phone && abs(cameraAzimuth) < 0.01 {
                    cameraAzimuth = -.pi / 2
                    updateCameraTransform()
                }
            }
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
                #if DEBUG
                let rotation = sample.paddleOrientation(reference: neutralPhoneAttitude)
                let down = rotation.act(sample.gravity.simdValue)
                let error = simd_length(down - SIMD3<Float>(0, -1, 0))
                PaddleControllerDebugLog.append("Paddle gravity alignment error \(error)")
                #endif
            }
            if let center = sample.sweepCenter, latestPhoneSample?.sweepCenter != center {
                neutralPhoneAttitude = center.simdValue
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
        case .streamStarted(let descriptor):
            controllerDeviceName = descriptor.deviceName
            controllerSampleRate = descriptor.nominalSampleRate
        case .motionBatch(let batch):
            for frame in batch.frames {
                handlePhoneMessage(.motionSample(frame.legacySample))
            }
        case .streamEnded:
            latestPhoneSample = nil
            controllerSampleAgeMilliseconds = nil
            controllerWarning = "Motion stream ended"
        case .command(let command):
            handlePhoneMessage(.controllerEvent(command.event))
        case .commandResult:
            break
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

        let orientation = sample.paddleOrientation(reference: neutralPhoneAttitude)
        let gravity = sample.gravity.simdValue
        let lateralAxis = sample.calibratedLateral ?? shapedAxis(gravity.x * 3.0)
        let depthAxis = shapedAxis(((sample.neutralGravity?.z ?? 0) - gravity.z) * 3.0)
        let liftAxis = shapedAxis(((sample.neutralGravity?.y ?? 0) - gravity.y) * 1.9)
        let position = SIMD3<Float>(
            -Self.tableLength * 0.5 + 0.08 + ((depthAxis + 1) * 0.5) * 0.72,
            max(0.20 + liftAxis * 0.18, 0.30 * orientation.act([0, 1, 0]).y),
            lateralAxis * (Self.tableWidth * 0.5 + 0.16)
        )
        movePaddle(to: position, orientation: orientation, orientationBlend: 1)
    }
}
#endif
