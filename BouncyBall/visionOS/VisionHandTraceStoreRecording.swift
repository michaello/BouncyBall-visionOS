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
        hitPosition: SIMD3<Float>? = nil,
        hitOrientation: simd_quatf? = nil,
        poseStream: String? = nil,
        hitPoseIsPredicted: Bool? = nil,
        rawToHitDistance: Float? = nil,
        rawToRenderDistance: Float? = nil,
        filterAlphaPosition: Float? = nil,
        filterAlphaRotation: Float? = nil,
        handSampleInterval: TimeInterval? = nil,
        tableWorldTransform: simd_float4x4? = nil,
        hitObbHalfExtents: SIMD3<Float>? = nil,
        palmPosition: SIMD3<Float>,
        velocity: SIMD3<Float>,
        speed: Float,
        angularSpeed: Float? = nil,
        faceNormal: SIMD3<Float>? = nil,
        sideAxis: SIMD3<Float>? = nil,
        fingerAxis: SIMD3<Float>? = nil,
        faceAxis: SIMD3<Float>? = nil,
        normalContinuityDot: Float? = nil,
        handTracked: Bool? = nil,
        handSampleTime: TimeInterval? = nil,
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
        joints: [VisionHandTraceJoint],
        guidedCapture: TableTennisExperienceModel.GuidedCaptureTraceMetadata? = nil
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
        record.handTracked = handTracked
        record.handSampleTime = handSampleTime
        record.mappedPaddlePosition = mappedPosition.map(VisionHandTraceVector3.init)
        record.mappedPaddleOrientation = mappedOrientation.map(VisionHandTraceQuaternion.init)
        record.hitPaddlePosition = hitPosition.map(VisionHandTraceVector3.init)
        record.hitPaddleOrientation = hitOrientation.map(VisionHandTraceQuaternion.init)
        record.paddleFaceNormal = faceNormal.map(VisionHandTraceVector3.init)
        record.palmSideAxis = sideAxis.map(VisionHandTraceVector3.init)
        record.palmFingerAxis = fingerAxis.map(VisionHandTraceVector3.init)
        record.palmFaceAxis = faceAxis.map(VisionHandTraceVector3.init)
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
        record.rawToRenderedDistance = distance(rawPosition, renderedPosition)
        record.rawToHitDistance = rawToHitDistance
        record.rawToRenderDistance = rawToRenderDistance
        if let mappedPosition {
            record.mappedToRenderedDistance = distance(mappedPosition, renderedPosition)
        }
        record.normalContinuityDot = normalContinuityDot
        record.poseStream = poseStream
        record.hitPoseIsPredicted = hitPoseIsPredicted
        record.handSampleInterval = handSampleInterval
        record.filterAlphaPosition = filterAlphaPosition
        record.filterAlphaRotation = filterAlphaRotation
        record.tableWorldTransform = tableWorldTransform.map(VisionHandTraceMatrix4x4.init)
        record.hitObbHalfExtents = hitObbHalfExtents.map(VisionHandTraceVector3.init)
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }

}
#endif
