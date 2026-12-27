#if os(visionOS)
import SwiftUI
import BouncyBallCore
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func startPhoneControllerBrowsing() {
        // Nearby phones must not override a scripted hand rally.
        guard !Self.runsValidationSuite, !ProcessInfo.processInfo.arguments.contains("--sim-hand-rally") else { return }
        phoneLogger.info("start browse requested")
        PaddleControllerDebugLog.append("vision browse requested mode=\(paddleMode.rawValue)")
        if phoneClient == nil {
            let client = BouncyPaddleClient()
            client.onStateChange = { [weak self] status in
                self?.phoneLogger.info("state \(status.label, privacy: .public)")
                PaddleControllerDebugLog.append("vision status \(status.label)")
                // Persist only a categorical status, never the Bonjour device name.
                let category = String(describing:status).prefix(while: { $0.isLetter })
                SessionRecorder.shared.event("controller_state",tags:["state":String(category)])
                if case .failed(let reason) = status, reason.contains("DefunctConnection") {
                    SessionRecorder.shared.event("discovery_defunct")
                }
                self?.controllerStatus = status
                switch status {
                case .failed(let reason), .waiting(let reason):
                    self?.controllerWarning = Self.shortPhoneControllerReason(reason)
                case .connected:
                    if self?.paddleMode != .phoneHeldController {
                        self?.setPaddleMode(.phoneController)
                    }
                    self?.selectedTab = .controller
                    self?.controllerWarning = nil
                    self?.sendPhoneLatencyProbe()
                default:
                    break
                }
            }
            client.onWarning = { [weak self] reason in
                PaddleControllerDebugLog.append("vision warning \(reason)")
                self?.controllerWarning = Self.shortPhoneControllerReason(reason)
            }
            client.onMessage = { [weak self] message in
                self?.handlePhoneMessage(message)
            }
            phoneClient = client
        }

        controllerStatus = .browsing
        controllerWarning = nil
        phoneClient?.startBrowsing()
    }

    func disconnectPhoneController() {
        PaddleControllerDebugLog.append("vision disconnect phone controller")
        phoneClient?.send(.controllerEvent(.disconnect))
        phoneClient?.disconnect()
        phoneClient = nil
        latestPhoneSample = nil
        neutralPhoneGravity = nil
        phoneMotionRunning = false
        controllerStatus = .disconnected
        controllerEnabled = false
        phoneHeldReady = false
        phoneHeldStatus = "Missing phone"
        phoneHeldSampleAgeMilliseconds = nil
        lastControllerSampleAgeMilliseconds = nil
        pendingLatencyProbes.removeAll()
        if paddleMode == .phoneController {
            paddleProxyEntity?.isEnabled = false
        }
    }

    func calibratePhoneController() {
        guard let latestPhoneSample else {
            controllerWarning = "Waiting for motion samples"
            controllerCalibrated = false
            PaddleControllerDebugLog.append("vision calibrate rejected because no motion sample")
            return
        }

        neutralPhoneAttitude = latestPhoneSample.attitudeQuaternion.simdValue
        neutralPhoneGravity = latestPhoneSample.gravity.simdValue
        controllerCalibrated = true
        controllerWarning = nil
        if paddleMode == .phoneHeldController {
            handPaddleMounted = false
            resetMountedHandTrackingState(resetSelectedHand: false)
            phoneHeldStatus = "Calibration set"
        }
        PaddleControllerDebugLog.append("vision phone calibrated mode=\(paddleMode.rawValue) sequence=\(latestPhoneSample.sequence)")
        phoneClient?.send(.controllerEvent(.calibrate))
    }

    func sendPhoneHitHaptic(speed: Float) {
        let normalized = max(0, min(1, speed / 5.5))
        phoneClient?.send(.hapticPulse(.init(intensity: 0.45 + normalized * 0.55)))
    }

    func handlePhoneMessage(_ message: BouncyPaddleMessage) {
        switch message {
        case .handshake(let handshake):
            phoneLogger.info("handshake \(handshake.deviceName, privacy: .public)")
            PaddleControllerDebugLog.append("vision received handshake \(handshake.deviceName)")
            controllerDeviceName = handshake.deviceName
            if paddleMode != .phoneHeldController {
                setPaddleMode(.phoneController)
            }
            sendHandshake()
            sendPhoneLatencyProbe()
        case .controllerState(let state):
            phoneLogger.info("controller state \(state.deviceName, privacy: .public) \(state.sampleRate, privacy: .public)Hz")
            PaddleControllerDebugLog.append("vision controller state \(state.deviceName) rate=\(String(format: "%.1f", state.sampleRate)) running=\(state.motionRunning)")
            controllerDeviceName = state.deviceName
            controllerSampleRate = state.sampleRate
            controllerBatteryState = state.batteryState
            phoneMotionRunning = state.motionRunning
            if state.motionRunning {
                if !paddleMode.usesPhoneMotion {
                    setPaddleMode(.phoneController)
                }
                controllerWarning = nil
            } else {
                controllerEnabled = false
                lastControllerSampleAgeMilliseconds = nil
                if paddleMode == .phoneController {
                    paddleProxyEntity?.isEnabled = false
                }
                controllerWarning = "Motion stopped on phone"
                if paddleMode == .phoneHeldController {
                    phoneHeldReady = false
                    phoneHeldStatus = "Phone motion stopped"
                }
            }
            controllerEnabled = state.motionRunning && paddleMode.usesPhoneMotion
        case .motionSample(let sample):
            phoneMotionRunning = true
            latestPhoneSample = sample
            lastControllerSequence = sample.sequence
            let delta = (Date().timeIntervalSinceReferenceDate-sample.timestamp)*1000
            SessionRecorder.shared.sample("phone_wall_delta_ms",delta)
            lastControllerSampleAgeMilliseconds = max(0, delta)
            controllerWarning = nil
            if neutralPhoneAttitude == nil {
                neutralPhoneAttitude = sample.attitudeQuaternion.simdValue
                neutralPhoneGravity = sample.gravity.simdValue
                controllerCalibrated = true
                rallyStatus = paddleMode == .phoneHeldController ? "Phone Held calibrated" : "Phone calibrated"
                lastContact = "Phone ready"
                if paddleMode == .phoneHeldController {
                    phoneHeldStatus = "Phone motion ready"
                }
                PaddleControllerDebugLog.append("vision auto calibrated first phone sample mode=\(paddleMode.rawValue) sequence=\(sample.sequence)")
            }
            if paddleMode.usesPhoneMotion {
                controllerEnabled = true
            }
        case .streamStarted(let descriptor):
            controllerDeviceName = descriptor.deviceName
            controllerSampleRate = descriptor.nominalSampleRate
            phoneMotionRunning = true
        case .motionBatch(let batch):
            for frame in batch.frames {
                handlePhoneMessage(.motionSample(frame.legacySample))
            }
        case .streamEnded:
            phoneMotionRunning = false
            latestPhoneSample = nil
            controllerEnabled = false
            controllerWarning = "Motion stream ended"
        case .command(let command):
            handlePhoneMessage(.controllerEvent(command.event))
        case .commandResult:
            break
        case .controllerEvent(let event):
            phoneLogger.info("command \(event.rawValue, privacy: .public)")
            PaddleControllerDebugLog.append("vision command \(event.rawValue)")
            switch event {
            case .calibrate:
                calibratePhoneController()
                rallyStatus = "Phone calibrated"
                lastContact = "Phone calibrated"
            case .serve:
                servePhonePracticeBall()
            case .reset:
                if paddleMode != .phoneHeldController {
                    setPaddleMode(.phoneController)
                }
                resetBall()
                rallyStatus = paddleMode == .phoneHeldController ? "Phone Held reset" : "Phone reset"
                lastContact = rallyStatus
            case .pause:
                togglePause()
                rallyStatus = paused ? "Phone paused" : "Phone resumed"
                lastContact = rallyStatus
            case .disconnect:
                disconnectPhoneController()
            }
            if event != .disconnect {
                phoneClient?.send(.controllerEvent(event))
            }
        case .latencyProbe(let probe):
            handlePhoneLatencyProbe(probe)
        case .hapticPulse:
            break
        }
    }

    func sendHandshake() {
        phoneClient?.send(.handshake(.init(
            role: .visionReceiver,
            deviceName: "Vision Simulator",
            sentTimestamp: Date().timeIntervalSinceReferenceDate,
            protocolVersion: BouncyPaddleProtocol.protocolVersion
        )))
    }

    func sendPhoneLatencyProbe() {
        let sequence = nextLatencyProbeSequence
        nextLatencyProbeSequence += 1
        let timestamp = Date().timeIntervalSinceReferenceDate
        pendingLatencyProbes[sequence] = timestamp
        lastLatencyProbeTime = timestamp
        phoneClient?.send(.latencyProbe(.init(sequence: sequence, sentTimestamp: timestamp, isReply: false)))
    }

    func handlePhoneLatencyProbe(_ probe: BouncyPaddleLatencyProbe) {
        if probe.isReply {
            guard let sentTimestamp = pendingLatencyProbes.removeValue(forKey: probe.sequence) else { return }
            let roundTrip = max(0, Date().timeIntervalSinceReferenceDate - sentTimestamp) * 1000
            SessionRecorder.shared.sample("phone_rtt_ms",roundTrip)
            controllerLatencyMilliseconds = roundTrip / 2
        } else {
            phoneClient?.send(.latencyProbe(.init(
                sequence: probe.sequence,
                sentTimestamp: probe.sentTimestamp,
                isReply: true
            )))
        }
    }

    static func shortPhoneControllerReason(_ reason: String) -> String {
        if reason.contains("DefunctConnection") {
            return "Phone disconnected. Browsing again."
        }
        return reason.replacingOccurrences(of: "The operation couldn't be completed. ", with: "")
    }
}
#endif
