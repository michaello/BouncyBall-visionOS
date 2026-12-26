#if os(visionOS)
import Foundation
import RealityKit
import simd

extension TableTennisExperienceModel {
    func updatePhoneController(now: TimeInterval) {
        guard let sample = latestPhoneSample else {
            if paddleMode.usesPhoneMotion {
                lastControllerSampleAgeMilliseconds = nil
                phoneHeldSampleAgeMilliseconds = nil
                if paddleMode == .phoneHeldController {
                    setPhoneHeldNotReady("Missing phone", warning: "Phone disconnected")
                }
            }
            return
        }

        if now - lastLatencyProbeTime > 1.0 {
            sendPhoneLatencyProbe()
        }
        guard phoneMotionRunning else {
            lastControllerSampleAgeMilliseconds = nil
            phoneHeldSampleAgeMilliseconds = nil
            if paddleMode == .phoneController {
                paddleProxyEntity?.isEnabled = false
            }
            controllerWarning = "Motion stopped on phone"
            if paddleMode == .phoneHeldController {
                setPhoneHeldNotReady("Phone motion stopped", warning: "Motion stopped on phone")
            }
            return
        }

        let age = max(0, now - sample.timestamp) * 1000
        lastControllerSampleAgeMilliseconds = age
        if paddleMode == .phoneHeldController {
            phoneHeldSampleAgeMilliseconds = age
        }
        if age > 450 {
            controllerWarning = "Motion stream stale"
        }

        if paddleMode == .phoneHeldController {
            updatePhoneHeldReadiness(now: now)
            return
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
        let calibratedGravity = (sample.neutralGravity?.simdValue ?? neutralPhoneGravity).map { gravity - $0 } ?? gravity
        let lateralAxis = sample.calibratedLateral ?? shapedControllerAxis(calibratedGravity.x * 3.1)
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

        let baseOrientation = simd_quatf(angle: -Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        paddle.position = mix(paddle.position, basePosition, t: 0.48)
        paddle.orientation = simd_slerp(paddle.orientation, simd_normalize(baseOrientation * delta), 0.36)
        TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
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

    func updatePhoneHeldReadiness(now: TimeInterval) {
        guard paddleMode == .phoneHeldController else {
            phoneHeldReady = false
            return
        }

        guard latestPhoneSample != nil else {
            setPhoneHeldNotReady("Missing phone", warning: "Phone disconnected")
            return
        }
        guard phoneMotionRunning else {
            setPhoneHeldNotReady("Phone motion stopped", warning: "Motion stopped on phone")
            return
        }
        guard let sample = latestPhoneSample else {
            setPhoneHeldNotReady("Missing phone", warning: "Phone disconnected")
            return
        }

        let age = max(0, now - sample.timestamp) * 1000
        phoneHeldSampleAgeMilliseconds = age
        lastControllerSampleAgeMilliseconds = age
        guard age < 600 else {
            setPhoneHeldNotReady("Motion stale \(Int(age))ms", warning: "Motion stream stale")
            return
        }
        guard controllerCalibrated else {
            setPhoneHeldNotReady("Calibration needed", warning: "Calibrate phone")
            return
        }
        guard handPaddleMounted,
              let lastHandTime = lastMountedHandPaddleTime,
              now - lastHandTime < 0.35 else {
            setPhoneHeldNotReady("Missing hand", warning: "Hand tracking unavailable")
            return
        }

        let wasReady = phoneHeldReady
        phoneHeldReady = true
        if age > 450 {
            phoneHeldStatus = "Motion delayed \(Int(age))ms"
            controllerWarning = "Motion stream stale"
        } else {
            phoneHeldStatus = "Ready"
            controllerWarning = nil
        }
        if !wasReady {
            PaddleControllerDebugLog.append("phoneHeld ready age=\(String(format: "%.0f", age))ms")
        }
    }

    func updatePhoneHeldPaddlePose(hitPose: MountedHandPose, renderPose: MountedHandPose, timestamp: TimeInterval, source: String, handSpeed: Float) {
        guard paddleMode == .phoneHeldController else { return }
        guard let paddle = paddleProxyEntity else { return }
        updatePhoneHeldReadiness(now: timestamp)
        let orientation: simd_quatf
        let faceNormal: SIMD3<Float>
        if phoneHeldReady, let sample = latestPhoneSample {
            orientation = phoneHeldPaddleOrientation(sample: sample)
            faceNormal = orientation.act(SIMD3<Float>(0, 0, -1))
        } else {
            orientation = hitPose.orientation
            faceNormal = hitPose.faceNormal
        }

        if paddle.isEnabled {
            paddle.position = renderPose.position
            paddle.orientation = simd_slerp(paddle.orientation, orientation, 0.52)
        } else {
            paddle.position = renderPose.position
            paddle.orientation = orientation
        }

        previousMountedHandPaddlePosition = mountedHandPaddlePosition
        previousMountedHandPaddleOrientation = mountedHandPaddlePosition == nil ? nil : mountedHandPaddleOrientation
        mountedHandPaddlePosition = hitPose.position
        mountedHandPaddleOrientation = orientation
        mountedHandPaddleFaceNormal = faceNormal
        mountedHandHitObbHalfExtents = handPaddleHitObbHalfExtents()
        TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
        paddle.isEnabled = true
        leftIdlePaddleEntity?.isEnabled = false
        rightIdlePaddleEntity?.isEnabled = true
        paddleVisibleTime = 0.30
        if phoneHeldReady, (phoneHeldSampleAgeMilliseconds ?? 0) <= 450 {
            phoneHeldStatus = "Ready"
        }

        let now = Date().timeIntervalSinceReferenceDate
        if now - lastPhoneHeldPoseLogTime > 0.5 {
            lastPhoneHeldPoseLogTime = now
            let age = phoneHeldSampleAgeMilliseconds ?? 0
            logRally("phone_held_pose source=\(source) x=\(String(format: "%.2f", hitPose.position.x)) y=\(String(format: "%.2f", hitPose.position.y)) z=\(String(format: "%.2f", hitPose.position.z)) handSpeed=\(String(format: "%.2f", handSpeed)) age=\(String(format: "%.0f", age))ms")
        }
    }

    func detectPhoneHeldPaddleHit(now: TimeInterval) {
        updatePhoneHeldReadiness(now: now)
        guard paddleMode == .phoneHeldController,
              phoneHeldReady,
              controllerEnabled,
              controllerCalibrated,
              let sample = latestPhoneSample,
              let paddlePosition = mountedHandPaddlePosition,
              now - lastPhoneHeldHitTime > 0.32 else { return }

        let sampleAge = max(0, now - sample.timestamp) * 1000
        guard sampleAge < 600 else {
            setPhoneHeldNotReady("Motion stale \(Int(sampleAge))ms", warning: "Motion stream stale")
            return
        }

        let previousPosition = previousMountedHandPaddlePosition ?? paddlePosition
        let previousOrientation = previousMountedHandPaddleOrientation ?? mountedHandPaddleOrientation
        let obbHalfExtents = mountedHandHitObbHalfExtents == .zero ? handPaddleHitObbHalfExtents() : mountedHandHitObbHalfExtents
        let ballStart = lastMountedHandHitTestBallPosition ?? simulation.position
        let obbContact = sweptHandPaddleObbDistance(
            ballStart: ballStart,
            ballEnd: simulation.position,
            previousPosition: previousPosition,
            previousOrientation: previousOrientation,
            currentPosition: paddlePosition,
            currentOrientation: mountedHandPaddleOrientation,
            halfExtents: obbHalfExtents
        )
        let distance = obbContact.distance
        lastMountedHandHitTestBallPosition = simulation.position
        phoneHeldLastHitDistance = distance
        guard obbContact.overlaps else { return }

        let directionX: Float = simulation.position.x <= 0 ? 1 : -1
        let incoming = directionX > 0 ? (simulation.velocity.x < 0.75 || simulation.position.x < -0.38) : (simulation.velocity.x > -0.75 || simulation.position.x > 0.38)
        guard incoming else { return }

        let delta = calibratedPhoneDelta(for: sample)
        let rotationRate = sample.rotationRate.simdValue
        let rotation = length(rotationRate)
        let acceleration = sample.userAcceleration.simdValue
        let calibratedAcceleration = delta.act(acceleration)
        let forwardAcceleration = max(max(0, -acceleration.z), max(0, calibratedAcceleration.x))
        let verticalSmash = max(0, -calibratedAcceleration.y)
        let handSpeed = length(mountedHandPaddleVelocity)
        let paddleStep = length(paddlePosition - previousPosition)
        let swingScore = clampFloat(handSpeed * 0.56 + forwardAcceleration * 1.02 + verticalSmash * 0.22 + rotation * 0.18, 0, 6)
        phoneHeldSwingScore = swingScore
        guard swingScore > 0.96 && (paddleStep > 0.005 || rotation > 1.1 || forwardAcceleration > 0.65) else { return }

        let energy01 = clampFloat((swingScore - 0.96) / 4.4, 0, 1)
        let targetX = directionX > 0 ? mixFloat(0.56, 1.14, t: energy01) : mixFloat(-0.56, -1.14, t: energy01)
        let targetZ = clampFloat(
            paddlePosition.z * 0.54 + mountedHandPaddleVelocity.z * 0.036 + calibratedAcceleration.z * 0.045 + rotationRate.y * 0.018,
            -0.62,
            0.62
        )
        let target = SIMD3<Float>(
            targetX,
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            targetZ
        )
        let flightTime = mixFloat(0.58, 0.34, t: energy01)
        let hitVelocity = tableClearingVelocity(
            from: simulation.position,
            to: target,
            flightTime: flightTime,
            netClearance: mixFloat(0.040, 0.074, t: energy01)
        )
        let hitSpeed = clampFloat(length(hitVelocity), 1.9, 6.2)
        let rawSpin = SIMD3<Float>(
            -topSpin * 0.42 - swingScore * 4.8 - rotation * 0.9,
            sideSpin * 0.34 + calibratedAcceleration.x * 7.0 + rotationRate.z * 1.6,
            directionX * (7.0 + swingScore * 1.3) + rotationRate.y * 1.2
        )
        let hitSpin = clampVectorMagnitude(rawSpin, maxLength: 95)

        lastPhoneHeldHitTime = now
        lastMountedHandHitTime = now
        lastAutoHitter = .left
        expectedLandingSide = .right
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        lastAutoHitTime = now
        rallyShotCount += 1
        rallyStatus = "Phone Held hit"
        appendMountedHandHitTrace(
            direction: hitVelocity,
            spin: hitSpin,
            hitSpeed: hitSpeed,
            distance: distance,
            swingEnergy: swingScore,
            paddleStep: paddleStep
        )
        applyHit(
            direction: hitVelocity,
            speed: hitSpeed,
            spin: hitSpin,
            contactLabel: "Phone Held",
            showsPaddleProxy: false
        )
        injectBotInterceptAfterHumanHit(now: now)
        sendPhoneHitHaptic(speed: hitSpeed)
        appendHandTraceEvent(
            kind: "phoneHeldHitApplied",
            status: "Phone Held",
            note: String(format: "score %.2f hand %.2f rot %.2f accel %.2f age %.0fms", swingScore, handSpeed, rotation, forwardAcceleration, sampleAge),
            sequence: handTraceSequence,
            paddlePosition: mountedHandPaddlePosition,
            paddleVelocity: mountedHandPaddleVelocity,
            paddleAngularSpeed: mountedHandPaddleAngularSpeed,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            hitDistance: distance,
            swingEnergy: swingScore,
            paddleStep: paddleStep,
            isArmed: true
        )
        logRally("phone_held_hit speed=\(String(format: "%.2f", hitSpeed)) score=\(String(format: "%.2f", swingScore)) distance=\(String(format: "%.2f", distance)) hand=\(String(format: "%.2f", handSpeed)) rot=\(String(format: "%.2f", rotation)) age=\(String(format: "%.0f", sampleAge))ms")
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
        sendPhoneHitHaptic(speed: speed)
        logRally("phone_hit speed=\(String(format: "%.2f", speed)) spin=\(String(format: "%.2f", rotation)) distance=\(String(format: "%.2f", distance))")
    }

    func calibratedPhoneDelta(for sample: BouncyPaddleMotionSample) -> simd_quatf {
        let current = sample.attitudeQuaternion.simdValue
        guard let neutralPhoneAttitude = sample.sweepCenter?.simdValue ?? neutralPhoneAttitude else {
            return current
        }
        return simd_normalize(current * neutralPhoneAttitude.inverse)
    }

    func phoneHeldPaddleOrientation(sample: BouncyPaddleMotionSample) -> simd_quatf {
        let phoneDelta = calibratedPhoneDelta(for: sample)
        let tablePaddleAlignment = simd_quatf(angle: -Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        return simd_normalize(tablePaddleAlignment * phoneDelta)
    }

    func setPhoneHeldNotReady(_ status: String, warning: String?) {
        let changed = phoneHeldReady || phoneHeldStatus != status
        phoneHeldReady = false
        phoneHeldStatus = status
        phoneHeldSwingScore = 0
        if let warning {
            controllerWarning = warning
        }
        if changed {
            PaddleControllerDebugLog.append("phoneHeld not ready status=\(status) warning=\(warning ?? "none")")
        }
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

    func clampVectorMagnitude(_ vector: SIMD3<Float>, maxLength: Float) -> SIMD3<Float> {
        let magnitude = length(vector)
        guard magnitude > maxLength, magnitude > 0.0001 else { return vector }
        return vector / magnitude * maxLength
    }
}
#endif
