#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func cameraDepthDelta(
        from point: SIMD3<Float>,
        neutral: SIMD3<Float>,
        confidence: Float,
        depthAvailable: Bool
    ) -> Float {
        guard depthAvailable, point.z.isFinite, neutral.z.isFinite else {
            cameraDepthControlDelta *= 0.94
            if abs(cameraDepthControlDelta) < 0.006 {
                cameraDepthControlDelta = 0
            }
            return cameraDepthControlDelta
        }

        let rawDelta = neutral.z - point.z
        let deadband: Float = 0.045
        let centeredDelta: Float
        if abs(rawDelta) <= deadband {
            centeredDelta = 0
        } else {
            centeredDelta = rawDelta > 0 ? rawDelta - deadband : rawDelta + deadband
        }

        let confidenceFactor = clampFloat((confidence - 0.28) / 0.52, 0, 1)
        let forwardLimit: Float = 0.18 + confidenceFactor * 0.26
        let backwardLimit: Float = 0.09 + confidenceFactor * 0.07
        let target = clampFloat(centeredDelta * 1.35, -backwardLimit, forwardLimit)
        let maxStep = 0.012 + confidenceFactor * 0.026
        cameraDepthControlDelta += clampFloat(target - cameraDepthControlDelta, -maxStep, maxStep)
        if abs(cameraDepthControlDelta) < 0.006 {
            cameraDepthControlDelta = 0
        }
        return cameraDepthControlDelta
    }

    func cameraNeutralPoint(for rawPoint: SIMD3<Float>, sample: iPadCameraHandSample) -> SIMD3<Float> {
        if let neutralCameraPoint {
            return neutralCameraPoint
        }

        let stableDepthSample = inputMode == .cameraHand
            && sample.depthMeters != nil
            && sample.confidence >= 0.30
            && (sample.source.hasPrefix("Hand") || sample.source == "Wrist")
        guard stableDepthSample else {
            return SIMD3<Float>(0.5, 0.5, rawPoint.z)
        }

        let neutral = fixedCameraNeutralPoint(depth: rawPoint.z)
        neutralCameraPoint = neutral
        let note = String(format: "neutral=(%.3f,%.3f,%.3f) source=%@ confidence=%.2f", neutral.x, neutral.y, neutral.z, sample.source, sample.confidence)
        trackingLog.appendEvent(mode: inputMode.rawValue, kind: "cameraAutoNeutral", note: note)
        NSLog("[BouncyBallCamera] auto-neutral %@", note)
        return neutral
    }

    func fixedCameraNeutralPoint(depth: Float) -> SIMD3<Float> {
        SIMD3<Float>(0.5, 0.5, depth)
    }

    func cameraPaddleRotation(
        sample: iPadCameraHandSample,
        filteredVelocity: SIMD2<Float>
    ) -> (orientation: simd_quatf, yaw: Float, pitch: Float) {
        let knuckleVector = SIMD2<Float>(
            sample.indexKnuckleX - sample.middleKnuckleX,
            sample.indexKnuckleY - sample.middleKnuckleY
        )
        let yaw = clampFloat(atan2(knuckleVector.y, max(abs(knuckleVector.x), 0.001)) * 0.30, -0.80, 0.80)

        let knuckleCenter = SIMD2<Float>(
            (sample.indexKnuckleX + sample.middleKnuckleX) * 0.5,
            (sample.indexKnuckleY + sample.middleKnuckleY) * 0.5
        )
        let palmVector = knuckleCenter - SIMD2<Float>(sample.wristX, sample.wristY)
        let palmLength = length(palmVector)
        let posePitch: Float
        if palmLength > 0.015, sample.source != "Motion" {
            let palmDirection = palmVector / palmLength
            let palmAngle = atan2(palmDirection.y, palmDirection.x)
            posePitch = clampFloat((Float.pi * 0.5 - palmAngle) * 0.95, -1.05, 1.05)
        } else {
            posePitch = 0
        }

        let velocityPitch = clampFloat(-filteredVelocity.y * 0.24, -0.95, 0.95)
        let pitch = clampFloat(posePitch + velocityPitch, -1.42, 1.42)
        let base = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        let yawRotation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        let pitchRotation = simd_quatf(angle: pitch, axis: SIMD3<Float>(0, 0, 1))
        return (simd_normalize(pitchRotation * yawRotation * base), yaw, pitch)
    }
}
#endif
