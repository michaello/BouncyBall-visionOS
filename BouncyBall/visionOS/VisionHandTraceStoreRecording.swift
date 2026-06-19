#if os(visionOS)
import Foundation
import simd

extension VisionHandTraceStore {
    func appendHandPose(
        mode: String,
        source: String,
        sequence: UInt64,
        rawPosition: SIMD3<Float>,
        rawOrientation: simd_quatf,
        renderedPosition: SIMD3<Float>,
        renderedOrientation: simd_quatf,
        mappedPosition: SIMD3<Float>? = nil,
        mappedOrientation: simd_quatf? = nil,
        palmPosition: SIMD3<Float>,
        velocity: SIMD3<Float>,
        speed: Float,
        angularSpeed: Float? = nil,
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>? = nil,
        ballAngularVelocity: SIMD3<Float>? = nil,
        distanceToBall: Float? = nil,
        paddleStep: Float? = nil,
        swingEnergy: Float? = nil,
        expectedLandingSide: String? = nil,
        receiverReadySide: String? = nil,
        lastHitterSide: String? = nil,
        rallyState: String? = nil,
        isPaused: Bool? = nil,
        isArmed: Bool? = nil,
        joints: [VisionHandTraceJoint]
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = VisionHandTraceRecord(
            kind: "handPose",
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            source: source,
            sequence: sequence,
            status: nil,
            rawPaddlePosition: VisionHandTraceVector3(rawPosition),
            rawPaddleOrientation: VisionHandTraceQuaternion(rawOrientation),
            renderedPaddlePosition: VisionHandTraceVector3(renderedPosition),
            renderedPaddleOrientation: VisionHandTraceQuaternion(renderedOrientation),
            palmPosition: VisionHandTraceVector3(palmPosition),
            velocity: VisionHandTraceVector3(velocity),
            speed: speed,
            ballPosition: VisionHandTraceVector3(ballPosition),
            hitDirection: nil,
            hitSpin: nil,
            hitSpeed: nil,
            hitDistance: nil,
            joints: joints,
            note: nil
        )
        record.mappedPaddlePosition = mappedPosition.map(VisionHandTraceVector3.init)
        record.mappedPaddleOrientation = mappedOrientation.map(VisionHandTraceQuaternion.init)
        record.ballVelocity = ballVelocity.map(VisionHandTraceVector3.init)
        record.ballAngularVelocity = ballAngularVelocity.map(VisionHandTraceVector3.init)
        record.paddleAngularSpeed = angularSpeed
        record.swingEnergy = swingEnergy
        record.paddleStep = paddleStep
        record.hitDistance = distanceToBall
        record.expectedLandingSide = expectedLandingSide
        record.receiverReadySide = receiverReadySide
        record.lastHitterSide = lastHitterSide
        record.rallyState = rallyState
        record.isPaused = isPaused
        record.isArmed = isArmed
        append(record)
    }

}
#endif
