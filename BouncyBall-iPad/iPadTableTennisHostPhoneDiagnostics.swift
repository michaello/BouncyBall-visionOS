#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func sendLatencyProbe() {
        let sequence = nextLatencyProbeSequence
        nextLatencyProbeSequence += 1
        let timestamp = Date().timeIntervalSinceReferenceDate
        pendingLatencyProbes[sequence] = timestamp
        lastLatencyProbeTime = timestamp
        phoneClient?.send(.latencyProbe(.init(sequence: sequence, sentTimestamp: timestamp, isReply: false)))
    }

    func handleLatencyProbe(_ probe: BouncyPaddleLatencyProbe) {
        if probe.isReply {
            guard let sentTimestamp = pendingLatencyProbes.removeValue(forKey: probe.sequence) else { return }
            controllerLatencyMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sentTimestamp) * 500
        } else {
            phoneClient?.send(.latencyProbe(.init(sequence: probe.sequence, sentTimestamp: probe.sentTimestamp, isReply: true)))
        }
    }

    func calibratedPhoneDelta(for sample: BouncyPaddleMotionSample) -> simd_quatf {
        let current = sample.attitudeQuaternion.simdValue
        guard let neutralPhoneAttitude else { return current }
        return simd_normalize(current * neutralPhoneAttitude.inverse)
    }

    static func shortNetworkReason(_ reason: String) -> String {
        if reason.contains("DefunctConnection") {
            return "Phone disconnected"
        }
        return reason.replacingOccurrences(of: "The operation couldn't be completed. ", with: "")
    }
}
#endif
