import BouncyBallCore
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

    func resetProbes() {
        if !pendingLatencyProbes.isEmpty {
            SessionRecorder.shared.event("network.probes_abandoned", ["count": Double(pendingLatencyProbes.count)])
            pendingLatencyProbes.removeAll()
        }
        latencyMilliseconds = nil
    }

    func sendLatencyProbe() {
        guard isConnected else { return }

        let sequence = nextLatencyProbeSequence
        nextLatencyProbeSequence += 1
        let timestamp = Date().timeIntervalSinceReferenceDate
        // Keep wall time on the wire. Measure round trips on our monotonic clock.
        let now = ProcessInfo.processInfo.systemUptime
        for (key, sent) in pendingLatencyProbes where now - sent >= 5 {
            pendingLatencyProbes.removeValue(forKey: key)
            SessionRecorder.shared.sample("network.probe_timeout", 1)
        }
        SessionRecorder.shared.sample("network.probe_sent", 1)
        pendingLatencyProbes[sequence] = now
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
        case .handshake(let handshake):
            SessionRecorder.shared.event("network.handshake", ["protocol": Double(handshake.protocolVersion)])
            PaddleControllerDebugLog.append("phone received handshake")
            networkWarning = nil
        case .controllerEvent(let event):
            SessionRecorder.shared.event("controller.received", tags: ["action": event.rawValue])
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
        SessionRecorder.shared.sample("controller.haptic", 1)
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
            guard let sent = pendingLatencyProbes.removeValue(forKey: probe.sequence) else {
                SessionRecorder.shared.sample("network.unmatched_reply", 1)
                return
            }
            let roundTrip = max(0, ProcessInfo.processInfo.systemUptime - sent) * 1000
            SessionRecorder.shared.sample("network.rtt_ms", roundTrip)
            latencyMilliseconds = roundTrip / 2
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
