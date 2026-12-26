#if !os(visionOS)
import Foundation
import SwiftUI
import UIKit
import simd

@MainActor
@Observable
final class PhonePaddleReceiverModel {
    var status: BouncyPaddleConnectionStatus = .idle
    var controllerDeviceName = "No iPhone"
    var sampleRate: Double = 0
    var sampleAgeMilliseconds: Double?
    var latencyMilliseconds: Double?
    var calibrated = false
    var warning: String?
    var lastSequence: UInt64 = 0
    var hitCounter = 0
    var commandCounter = 0
    var lastCommand: BouncyPaddleControllerEvent?
    var lastHitForce: Float = 45

    private let client = BouncyPaddleClient()
    private var latestSample: BouncyPaddleMotionSample?
    private var neutralAttitude: simd_quatf?
    private var lastRateTimestamp = Date().timeIntervalSinceReferenceDate
    private var lastRateSequence: UInt64 = 0
    private var lastHitTime: TimeInterval = 0
    private var motionRunning = false
    private var rateTimer: Timer?

    init() {
        client.onStateChange = { [weak self] status in
            self?.status = status
            switch status {
            case .failed(let reason), .waiting(let reason):
                self?.warning = Self.shortNetworkReason(reason)
            case .connected:
                self?.warning = nil
            default:
                break
            }
        }
        client.onWarning = { [weak self] reason in
            self?.warning = Self.shortNetworkReason(reason)
        }
        client.onMessage = { [weak self] message in
            self?.handle(message)
        }
    }

    func startBrowsing() {
        client.startBrowsing()
        status = .browsing
        warning = nil
        rateTimer?.invalidate()
        rateTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.updateSampleRate()
                self?.updateSampleAge()
            }
        }
    }

    func disconnect() {
        client.disconnect()
        rateTimer?.invalidate()
        rateTimer = nil
        status = .disconnected
        latestSample = nil
        sampleAgeMilliseconds = nil
        motionRunning = false
    }

    func calibrate() {
        guard let latestSample else {
            warning = "Waiting for motion samples"
            calibrated = false
            return
        }
        neutralAttitude = latestSample.attitudeQuaternion.simdValue
        calibrated = true
        warning = nil
    }

    private func handle(_ message: BouncyPaddleMessage) {
        switch message {
        case .handshake(let handshake):
            controllerDeviceName = handshake.deviceName
            latencyMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - handshake.sentTimestamp) * 1000
        case .controllerState(let state):
            controllerDeviceName = state.deviceName
            sampleRate = state.sampleRate > 0 ? state.sampleRate : sampleRate
            motionRunning = state.motionRunning
            if state.motionRunning {
                warning = nil
            } else {
                sampleAgeMilliseconds = nil
                warning = "Motion stopped on phone"
            }
        case .motionSample(let sample):
            motionRunning = true
            latestSample = sample
            lastSequence = sample.sequence
            sampleAgeMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sample.timestamp) * 1000
            warning = nil
            detectSwing(sample)
        case .streamStarted(let descriptor):
            controllerDeviceName = descriptor.deviceName
            sampleRate = descriptor.nominalSampleRate
            motionRunning = true
        case .motionBatch(let batch):
            for frame in batch.frames {
                handle(.motionSample(frame.legacySample))
            }
        case .streamEnded:
            motionRunning = false
            latestSample = nil
            sampleAgeMilliseconds = nil
            warning = "Motion stream ended"
        case .command(let command):
            handle(.controllerEvent(command.event))
        case .commandResult:
            break
        case .controllerEvent(let event):
            if event == .calibrate {
                calibrate()
            } else {
                lastCommand = event
                commandCounter += 1
            }
        case .latencyProbe(let probe):
            if !probe.isReply {
                client.send(.latencyProbe(.init(
                    sequence: probe.sequence,
                    sentTimestamp: probe.sentTimestamp,
                    isReply: true
                )))
            }
        case .hapticPulse:
            break
        }
    }

    private func updateSampleRate() {
        let now = Date().timeIntervalSinceReferenceDate
        let elapsed = max(now - lastRateTimestamp, 0.001)
        let count = lastSequence - lastRateSequence
        sampleRate = Double(count) / elapsed
        lastRateTimestamp = now
        lastRateSequence = lastSequence
    }

    private func updateSampleAge() {
        guard let latestSample else { return }
        guard motionRunning else {
            sampleAgeMilliseconds = nil
            warning = "Motion stopped on phone"
            return
        }
        let age = max(0, Date().timeIntervalSinceReferenceDate - latestSample.timestamp) * 1000
        sampleAgeMilliseconds = age
        if age > 450 {
            warning = "Motion stream stale"
        }
    }

    private func detectSwing(_ sample: BouncyPaddleMotionSample) {
        let now = Date().timeIntervalSinceReferenceDate
        guard calibrated, now - lastHitTime > 0.34 else { return }

        let delta = calibratedDelta(for: sample)
        let acceleration = sample.userAcceleration.simdValue
        let calibratedAcceleration = delta.act(acceleration)
        let rotation = length(sample.rotationRate.simdValue)
        let forwardAcceleration = max(max(0, -acceleration.z), max(0, calibratedAcceleration.x))
        let swingScore = forwardAcceleration + rotation * 0.16
        guard swingScore > 0.92 else { return }

        lastHitTime = now
        lastHitForce = max(18, min(34 + forwardAcceleration * 25 + rotation * 4.0, 98))
        hitCounter += 1
    }

    private func calibratedDelta(for sample: BouncyPaddleMotionSample) -> simd_quatf {
        let current = sample.attitudeQuaternion.simdValue
        guard let neutralAttitude else {
            return current
        }
        return simd_normalize(current * neutralAttitude.inverse)
    }

    private static func shortNetworkReason(_ reason: String) -> String {
        if reason.contains("DefunctConnection") {
            return "Peer disconnected. Browsing again."
        }
        return reason.replacingOccurrences(of: "The operation couldn't be completed. ", with: "")
    }
}

#endif
