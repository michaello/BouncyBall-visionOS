import Foundation
import UIKit

extension PhonePaddleControllerModel {
    func sendHandshake() {
        PaddleControllerDebugLog.append("phone send handshake")
        server.send(.handshake(.init(
            role: .phoneController,
            deviceName: deviceName,
            sentTimestamp: Date().timeIntervalSinceReferenceDate,
            protocolVersion: BouncyPaddleProtocol.protocolVersion
        )))
    }

    func sendLatencyProbe() {
        guard isConnected else { return }

        let sequence = nextLatencyProbeSequence
        nextLatencyProbeSequence += 1
        let timestamp = Date().timeIntervalSinceReferenceDate
        pendingLatencyProbes[sequence] = timestamp
        server.send(.latencyProbe(.init(sequence: sequence, sentTimestamp: timestamp, isReply: false)))
    }

    func sendControllerState() {
        server.send(.controllerState(.init(
            deviceName: deviceName,
            sampleRate: sampleRate,
            batteryState: batteryDescription,
            motionRunning: isMotionRunning
        )))
    }

    func handle(_ message: BouncyPaddleMessage) {
        switch message {
        case .handshake:
            PaddleControllerDebugLog.append("phone received handshake")
            networkWarning = nil
        case .controllerEvent(let event):
            PaddleControllerDebugLog.append("phone received command \(event.rawValue)")
            lastCommand = "\(event.rawValue.capitalized) applied"
        case .latencyProbe(let probe):
            handleLatencyProbe(probe)
        case .hapticPulse(let pulse):
            playHitHaptic(pulse)
        case .command(let command):
            handle(.controllerEvent(command.event))
        case .controllerState, .motionSample, .streamStarted, .motionBatch, .streamEnded,
             .commandResult:
            break
        }
    }

    func playHitHaptic(_ pulse: BouncyPaddleHapticPulse) {
        let intensity = CGFloat(max(0.2, min(1, pulse.intensity)))
        hitHapticGenerator.impactOccurred(intensity: intensity)
        hitHapticGenerator.prepare()
    }

    static func shortNetworkReason(_ reason: String) -> String {
        if reason.contains("DefunctConnection") {
            return "Simulator disconnected"
        }
        return reason.replacingOccurrences(of: "The operation couldn't be completed. ", with: "")
    }

    private func handleLatencyProbe(_ probe: BouncyPaddleLatencyProbe) {
        if probe.isReply {
            guard let sentTimestamp = pendingLatencyProbes.removeValue(forKey: probe.sequence) else { return }
            latencyMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sentTimestamp) * 500
        } else {
            server.send(.latencyProbe(.init(
                sequence: probe.sequence,
                sentTimestamp: probe.sentTimestamp,
                isReply: true
            )))
        }
    }

    private var batteryDescription: String? {
        let level = UIDevice.current.batteryLevel
        guard level >= 0 else { return nil }
        let percent = Int((level * 100).rounded())
        let state: String = switch UIDevice.current.batteryState {
        case .charging:
            "charging"
        case .full:
            "full"
        case .unplugged:
            "unplugged"
        case .unknown:
            "unknown"
        @unknown default:
            "unknown"
        }
        return "\(percent)% \(state)"
    }
}
