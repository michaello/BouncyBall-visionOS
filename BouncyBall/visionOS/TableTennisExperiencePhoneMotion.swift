#if os(visionOS)
import Foundation
import RealityKit
import simd

extension TableTennisExperienceModel {
    func updatePhoneController(now: TimeInterval) {
        guard let sample = latestPhoneSample else { return }

        if now - lastLatencyProbeTime > 1.0 {
            sendPhoneLatencyProbe()
        }
        guard phoneMotionRunning else {
            lastControllerSampleAgeMilliseconds = nil
            paddleProxyEntity?.isEnabled = false
            controllerWarning = "Motion stopped on phone"
            return
        }

        let age = max(0, now - sample.timestamp) * 1000
        lastControllerSampleAgeMilliseconds = age
        if age > 450 {
            controllerWarning = "Motion stream stale"
        }

        guard paddleMode == .phoneController else { return }
        guard age < 600 else {
            paddleProxyEntity?.isEnabled = false
            return
        }

        updatePhonePaddlePose(sample: sample)
    }

    func updatePhonePaddlePose(sample: BouncyPaddleMotionSample) {
        guard let paddle = paddleProxyEntity else { return }
        let delta = calibratedPhoneDelta(for: sample)
        let gravity = sample.gravity.simdValue
        let calibratedGravity = neutralPhoneGravity.map { gravity - $0 } ?? gravity
        let lateralAxis = shapedControllerAxis(calibratedGravity.x * 3.1)
        let depthAxis = shapedControllerAxis(-calibratedGravity.z * 3.0)
        let liftAxis = shapedControllerAxis(-calibratedGravity.y * 2.0)
        let lateralLimit = TableTennisMatchSimulation.tableWidth * 0.5 + 0.18
        let nearX = -TableTennisMatchSimulation.tableLength * 0.5 + 0.08
        let farX: Float = -0.42
        let lateral = lateralAxis * lateralLimit
        let baseX = nearX + ((depthAxis + 1) * 0.5) * (farX - nearX)
        let lift = liftAxis * 0.20
        let basePosition = SIMD3<Float>(
            baseX,
            TableTennisMatchSimulation.tableHeight + 0.23 + lift,
            lateral
        )

        let baseOrientation = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        paddle.position = mix(paddle.position, basePosition, t: 0.48)
        paddle.orientation = simd_slerp(paddle.orientation, simd_normalize(baseOrientation * delta), 0.36)
        paddle.isEnabled = true
        leftIdlePaddleEntity?.isEnabled = false
        rightIdlePaddleEntity?.isEnabled = true
        paddleVisibleTime = 0.2
        let now = Date().timeIntervalSinceReferenceDate
        if now - lastPhonePoseLogTime > 0.5 {
            lastPhonePoseLogTime = now
            logRally("phone_pose x=\(String(format: "%.2f", basePosition.x)) z=\(String(format: "%.2f", basePosition.z)) axes=(\(String(format: "%.2f", depthAxis)),\(String(format: "%.2f", lateralAxis))) latency=\(String(format: "%.1f", controllerLatencyMilliseconds ?? 0))")
        }
    }

    func detectPhonePaddleHit(now: TimeInterval) {
        guard controllerEnabled,
              controllerCalibrated,
              let sample = latestPhoneSample,
              let paddle = paddleProxyEntity,
              now - lastPhoneHitTime > 0.34 else { return }

        let delta = calibratedPhoneDelta(for: sample)
        let rotationRate = sample.rotationRate.simdValue
        let rotation = length(rotationRate)
        let acceleration = sample.userAcceleration.simdValue
        let calibratedAcceleration = delta.act(acceleration)
        let forwardAcceleration = max(max(0, -acceleration.z), max(0, calibratedAcceleration.x))
        let swingScore = forwardAcceleration + rotation * 0.16
        guard swingScore > 0.92 else { return }

        let ballToPaddle = simulation.position - paddle.position
        let distance = length(SIMD3<Float>(ballToPaddle.x * 0.85, ballToPaddle.y * 0.9, ballToPaddle.z * 1.15))
        let incoming = simulation.velocity.x < 0.55 || simulation.position.x < -0.45
        guard distance < 0.62, incoming else { return }

        lastPhoneHitTime = now
        let paddleAim = max(-1, min(paddle.position.z / (TableTennisMatchSimulation.tableWidth * 0.5 + 0.18), 1))
        let lift = max(0.24, min(0.34 + abs(calibratedAcceleration.y) * 0.16 + rotation * 0.025, 0.92))
        let lateral = max(-0.68, min(-paddleAim * 0.42 + calibratedAcceleration.z * 0.10 + rotationRate.y * 0.035, 0.68))
        let speed = max(1.9, min(2.2 + forwardAcceleration * 1.10 + rotation * 0.20, 5.8))
        applyHit(
            direction: SIMD3<Float>(1, lift, lateral),
            speed: speed,
            spin: SIMD3<Float>(-topSpin - rotation * 1.6, sideSpin + calibratedAcceleration.x * 10, 12 + rotationRate.y * 4),
            contactLabel: "Phone paddle"
        )
        logRally("phone_hit speed=\(String(format: "%.2f", speed)) spin=\(String(format: "%.2f", rotation)) distance=\(String(format: "%.2f", distance))")
    }

    func calibratedPhoneDelta(for sample: BouncyPaddleMotionSample) -> simd_quatf {
        let current = sample.attitudeQuaternion.simdValue
        guard let neutralPhoneAttitude else {
            return current
        }
        return simd_normalize(current * neutralPhoneAttitude.inverse)
    }

    func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        a + (b - a) * max(0, min(t, 1))
    }

    func mixFloat(_ a: Float, _ b: Float, t: Float) -> Float {
        a + (b - a) * max(0, min(t, 1))
    }

    func clampFloat(_ value: Float, _ lowerBound: Float, _ upperBound: Float) -> Float {
        max(lowerBound, min(value, upperBound))
    }

    func shapedControllerAxis(_ value: Float) -> Float {
        let clamped = max(-1, min(value, 1))
        let magnitude = pow(abs(clamped), 0.72)
        return clamped >= 0 ? magnitude : -magnitude
    }
}
#endif
