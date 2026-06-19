#if !os(visionOS)
import Foundation
import RealityKit
import simd

extension iPadTableTennisHostModel {
    func detectPhoneHit(now: TimeInterval) {
        guard controllerCalibrated,
              let sample = latestPhoneSample,
              let paddle = paddleEntity,
              now - lastPhoneHitTime > 0.30 else { return }

        let rotation = length(sample.rotationRate.simdValue)
        let acceleration = sample.userAcceleration.simdValue
        let delta = calibratedPhoneDelta(for: sample)
        let calibratedAcceleration = delta.act(acceleration)
        let swingScore = max(0, -acceleration.z) + max(0, calibratedAcceleration.x) + rotation * 0.16
        guard swingScore > 0.88, incomingBallIsPlayable(near: paddle.position, maxDistance: 0.62) else { return }

        lastPhoneHitTime = now
        let speed = max(1.8, min(2.2 + swingScore * 1.25, 5.8))
        applyHit(
            direction: SIMD3<Float>(1, 0.34 + min(rotation * 0.025, 0.28), -paddle.position.z * 0.34 + calibratedAcceleration.z * 0.08),
            speed: speed,
            spin: SIMD3<Float>(-26 - rotation * 1.4, calibratedAcceleration.x * 8, 10 + rotation),
            label: "Phone paddle"
        )
    }
}
#endif
