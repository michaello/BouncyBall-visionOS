#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func startPhoneControllerBrowsing() {
        print("[PhonePaddle] start browse requested")
        if phoneClient == nil {
            let client = BouncyPaddleClient()
            client.onStateChange = { [weak self] status in
                print("[PhonePaddle] state \(status.label)")
                self?.controllerStatus = status
                switch status {
                case .failed(let reason), .waiting(let reason):
                    self?.controllerWarning = Self.shortPhoneControllerReason(reason)
                case .connected:
                    self?.setPaddleMode(.phoneController)
                    self?.selectedTab = .controller
                    self?.controllerWarning = nil
                    self?.sendPhoneLatencyProbe()
                default:
                    break
                }
            }
            client.onWarning = { [weak self] reason in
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
        phoneClient?.send(.controllerEvent(.disconnect))
        phoneClient?.disconnect()
        phoneClient = nil
        latestPhoneSample = nil
        neutralPhoneGravity = nil
        phoneMotionRunning = false
        controllerStatus = .disconnected
        controllerEnabled = false
        lastControllerSampleAgeMilliseconds = nil
        pendingLatencyProbes.removeAll()
        paddleProxyEntity?.isEnabled = false
    }

    func calibratePhoneController() {
        guard let latestPhoneSample else {
            controllerWarning = "Waiting for motion samples"
            controllerCalibrated = false
            return
        }

        neutralPhoneAttitude = latestPhoneSample.attitudeQuaternion.simdValue
        neutralPhoneGravity = latestPhoneSample.gravity.simdValue
        controllerCalibrated = true
        controllerWarning = nil
        phoneClient?.send(.controllerEvent(.calibrate))
    }

    func handlePhoneMessage(_ message: BouncyPaddleMessage) {
        switch message {
        case .handshake(let handshake):
            print("[PhonePaddle] handshake \(handshake.deviceName)")
            controllerDeviceName = handshake.deviceName
            setPaddleMode(.phoneController)
            sendHandshake()
            sendPhoneLatencyProbe()
        case .controllerState(let state):
            print("[PhonePaddle] controller state \(state.deviceName) \(state.sampleRate)Hz")
            controllerDeviceName = state.deviceName
            controllerSampleRate = state.sampleRate
            controllerBatteryState = state.batteryState
            phoneMotionRunning = state.motionRunning
            if state.motionRunning {
                setPaddleMode(.phoneController)
                controllerWarning = nil
            } else {
                controllerEnabled = false
                lastControllerSampleAgeMilliseconds = nil
                paddleProxyEntity?.isEnabled = false
                controllerWarning = "Motion stopped on phone"
            }
            controllerEnabled = state.motionRunning && paddleMode == .phoneController
        case .motionSample(let sample):
            phoneMotionRunning = true
            latestPhoneSample = sample
            lastControllerSequence = sample.sequence
            lastControllerSampleAgeMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sample.timestamp) * 1000
            controllerWarning = nil
            if neutralPhoneAttitude == nil {
                neutralPhoneAttitude = sample.attitudeQuaternion.simdValue
                neutralPhoneGravity = sample.gravity.simdValue
                controllerCalibrated = true
                rallyStatus = "Phone calibrated"
                lastContact = "Phone ready"
            }
            if paddleMode == .phoneController {
                controllerEnabled = true
            }
        case .controllerEvent(let event):
            print("[PhonePaddle] command \(event.rawValue)")
            switch event {
            case .calibrate:
                calibratePhoneController()
                rallyStatus = "Phone calibrated"
                lastContact = "Phone calibrated"
            case .serve:
                servePhonePracticeBall()
            case .reset:
                setPaddleMode(.phoneController)
                resetBall()
                rallyStatus = "Phone reset"
                lastContact = "Phone reset"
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
            controllerLatencyMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sentTimestamp) * 500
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
