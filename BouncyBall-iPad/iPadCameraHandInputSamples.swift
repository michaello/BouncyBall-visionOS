#if !os(visionOS)
import Foundation

extension iPadCameraHandInputModel {
    func apply(_ sample: iPadCameraHandSample?) {
        guard isRunning else { return }

        guard let sample else {
            let age = latestSample.map { max(0, Date().timeIntervalSinceReferenceDate - $0.timestamp) * 1000 } ?? .infinity
            if age < Self.sampleHoldMilliseconds {
                handVisible = true
                sampleAgeMilliseconds = age
                return
            }
            confidence = 0
            status = "Searching"
            latestSample = nil
            sampleAgeMilliseconds = nil
            return
        }

        latestSample = sample
        sampleCounter = sample.sequence
        confidence = sample.confidence
        depthAvailable = sample.depthAvailable
        handVisible = sample.confidence >= 0.12
        sampleAgeMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - sample.timestamp) * 1000
        status = handVisible ? "\(sample.source) \(Int((sample.confidence * 100).rounded()))%" : "Low confidence"
        logAppliedSample(sample)
    }

    func logAppliedSample(_ sample: iPadCameraHandSample) {
        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastApplyLogTime >= 1 else { return }
        lastApplyLogTime = now
        NSLog(
            "[BouncyBallCamera] apply source=%@ seq=%llu conf=%.2f point=(%.2f,%.2f) wrist=(%.2f,%.2f) velocity=(%.2f,%.2f) depth=%@",
            sample.source,
            sample.sequence,
            sample.confidence,
            sample.centerX,
            sample.centerY,
            sample.wristX,
            sample.wristY,
            sample.velocityX,
            sample.velocityY,
            sample.depthMeters.map { String(format: "%.2f", $0) } ?? "nil"
        )
    }
}
#endif
