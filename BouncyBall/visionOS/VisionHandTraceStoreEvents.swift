#if os(visionOS)
import Foundation
import simd

extension VisionHandTraceStore {
    func appendEvent(
        mode: String,
        kind: String,
        status: String? = nil,
        note: String? = nil,
        sequence: UInt64? = nil,
        paddlePosition: SIMD3<Float>? = nil,
        paddleVelocity: SIMD3<Float>? = nil,
        paddleAngularSpeed: Float? = nil,
        ballPosition: SIMD3<Float>? = nil,
        ballVelocity: SIMD3<Float>? = nil,
        ballAngularVelocity: SIMD3<Float>? = nil,
        hitDistance: Float? = nil,
        swingEnergy: Float? = nil,
        paddleStep: Float? = nil,
        hitRejectReason: String? = nil,
        expectedLandingSide: String? = nil,
        receiverReadySide: String? = nil,
        lastHitterSide: String? = nil,
        rallyState: String? = nil,
        isPaused: Bool? = nil,
        isArmed: Bool? = nil,
        handTracked: Bool? = nil,
        handSampleTime: TimeInterval? = nil,
        guidedCapture: TableTennisExperienceModel.GuidedCaptureTraceMetadata? = nil
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = VisionHandTraceRecord(
            kind: kind,
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            source: nil,
            sequence: sequence,
            status: status,
            rawPaddlePosition: paddlePosition.map(VisionHandTraceVector3.init),
            rawPaddleOrientation: nil,
            renderedPaddlePosition: nil,
            renderedPaddleOrientation: nil,
            palmPosition: nil,
            velocity: paddleVelocity.map(VisionHandTraceVector3.init),
            speed: paddleVelocity.map { length($0) },
            ballPosition: ballPosition.map(VisionHandTraceVector3.init),
            hitDirection: nil,
            hitSpin: nil,
            hitSpeed: nil,
            hitDistance: hitDistance,
            joints: nil,
            note: note
        )
        record.handTracked = handTracked
        record.handSampleTime = handSampleTime
        record.ballVelocity = ballVelocity.map(VisionHandTraceVector3.init)
        record.ballAngularVelocity = ballAngularVelocity.map(VisionHandTraceVector3.init)
        record.paddleAngularSpeed = paddleAngularSpeed
        record.swingEnergy = swingEnergy
        record.paddleStep = paddleStep
        record.hitRejectReason = hitRejectReason
        record.expectedLandingSide = expectedLandingSide
        record.receiverReadySide = receiverReadySide
        record.lastHitterSide = lastHitterSide
        record.rallyState = rallyState
        record.isPaused = isPaused
        record.isArmed = isArmed
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }
}
#endif
