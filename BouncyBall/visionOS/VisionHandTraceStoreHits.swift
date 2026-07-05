#if os(visionOS)
import Foundation
import simd

extension VisionHandTraceStore {
    func appendHit(
        mode: String,
        source: String,
        sequence: UInt64,
        paddlePosition: SIMD3<Float>,
        paddleVelocity: SIMD3<Float>,
        paddleAngularSpeed: Float? = nil,
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>? = nil,
        ballAngularVelocity: SIMD3<Float>? = nil,
        direction: SIMD3<Float>,
        spin: SIMD3<Float>,
        speed: Float,
        distance: Float,
        swingEnergy: Float? = nil,
        paddleStep: Float? = nil,
        expectedLandingSide: String? = nil,
        receiverReadySide: String? = nil,
        lastHitterSide: String? = nil,
        rallyState: String? = nil,
        isPaused: Bool? = nil,
        guidedCapture: TableTennisExperienceModel.GuidedCaptureTraceMetadata? = nil
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = VisionHandTraceRecord(
            kind: "handHit",
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            source: source,
            sequence: sequence,
            status: nil,
            rawPaddlePosition: VisionHandTraceVector3(paddlePosition),
            rawPaddleOrientation: nil,
            renderedPaddlePosition: nil,
            renderedPaddleOrientation: nil,
            palmPosition: nil,
            velocity: VisionHandTraceVector3(paddleVelocity),
            speed: length(paddleVelocity),
            ballPosition: VisionHandTraceVector3(ballPosition),
            hitDirection: VisionHandTraceVector3(direction),
            hitSpin: VisionHandTraceVector3(spin),
            hitSpeed: speed,
            hitDistance: distance,
            joints: nil,
            note: nil
        )
        record.ballVelocity = ballVelocity.map(VisionHandTraceVector3.init)
        record.ballAngularVelocity = ballAngularVelocity.map(VisionHandTraceVector3.init)
        record.paddleAngularSpeed = paddleAngularSpeed
        record.swingEnergy = swingEnergy
        record.paddleStep = paddleStep
        record.expectedLandingSide = expectedLandingSide
        record.receiverReadySide = receiverReadySide
        record.lastHitterSide = lastHitterSide
        record.rallyState = rallyState
        record.isPaused = isPaused
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }
}
#endif
