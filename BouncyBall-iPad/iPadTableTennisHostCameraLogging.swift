#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func logCameraController(now: TimeInterval, sample: iPadCameraHandSample?, position: SIMD3<Float>?) {
        guard now - lastCameraControllerLogTime >= 1 else { return }
        lastCameraControllerLogTime = now
        if let sample, let position {
            let trackingPoint = cameraPoint(from: sample)
            NSLog(
                "[BouncyBallCamera] controller source=%@ seq=%llu conf=%.2f point=(%.2f,%.2f) wrist=(%.2f,%.2f) track=(%.2f,%.2f) mapY=%.2f->%.2f velocity=(%.2f,%.2f) rot=(%.2f,%.2f) depth=(%.2f,%.2f,%.2f) paddle=(%.2f,%.2f,%.2f) ball=(%.2f,%.2f,%.2f) paused=%@",
                sample.source,
                sample.sequence,
                sample.confidence,
                sample.centerX,
                sample.centerY,
                sample.wristX,
                sample.wristY,
                trackingPoint.x,
                trackingPoint.y,
                max(0, min(trackingPoint.y, 1)),
                position.y,
                sample.velocityX,
                sample.velocityY,
                debugFrame?.yaw ?? 0,
                debugFrame?.pitch ?? 0,
                debugFrame?.neutralPoint.z ?? 0,
                debugFrame?.filteredPoint.z ?? 0,
                debugFrame?.depthDelta ?? 0,
                position.x,
                position.y,
                position.z,
                simulation.position.x,
                simulation.position.y,
                simulation.position.z,
                paused ? "true" : "false"
            )
        } else if let sample {
            NSLog(
                "[BouncyBallCamera] controller rejecting source=%@ seq=%llu conf=%.2f",
                sample.source,
                sample.sequence,
                sample.confidence
            )
        } else {
            trackingLog.appendEvent(mode: inputMode.rawValue, kind: "cameraNoSample", note: "controller no-sample")
            NSLog("[BouncyBallCamera] controller no-sample")
        }
    }

    func logCameraHitDecision(
        now: TimeInterval,
        sample: iPadCameraHandSample,
        velocity: Float,
        verticalSmash: Float,
        strikeScore: Float,
        distance: Float,
        maxDistance: Float,
        result: String
    ) {
        setCameraHitResult(result)
        let shouldPersist = result == "hit" || now - lastCameraHitDecisionLogTime >= 0.35
        guard shouldPersist else { return }
        lastCameraHitDecisionLogTime = now
        trackingLog.appendHit(
            mode: inputMode.rawValue,
            result: result,
            sample: sample,
            velocity: velocity,
            verticalSmash: verticalSmash,
            strikeScore: strikeScore,
            distance: distance,
            maxDistance: maxDistance,
            guidedCapture: guidedCaptureMetadata()
        )
        NSLog(
            "[BouncyBallCamera] hit %@ source=%@ seq=%llu conf=%.2f velocity=(%.2f,%.2f) speed=%.2f vertical=%.2f score=%.2f distance=%.2f maxDistance=%.2f ball=(%.2f,%.2f,%.2f) paused=%@",
            result,
            sample.source,
            sample.sequence,
            sample.confidence,
            sample.velocityX,
            sample.velocityY,
            velocity,
            verticalSmash,
            strikeScore,
            distance,
            maxDistance,
            simulation.position.x,
            simulation.position.y,
            simulation.position.z,
            paused ? "true" : "false"
        )
    }

    func setCameraHitResult(_ result: String) {
        lastCameraHitResult = result
        if var frame = debugFrame {
            frame.hitState = result
            debugFrame = frame
        }
    }

    func logDebugReplay(now: TimeInterval, frame: iPadCameraDebugFrame?) {
        guard inputMode == .debug, let frame, now - lastDebugReplayLogTime >= 0.5 else { return }
        lastDebugReplayLogTime = now
        NSLog(
            "[BouncyBallDebug] scenario=%@ source=%@ segment=%@ seq=%llu raw=(%.2f,%.2f,%.2f) limited=(%.2f,%.2f,%.2f) filtered=(%.2f,%.2f,%.2f) velocity=(%.2f,%.2f) rot=(%.2f,%.2f) depth=(%.2f,%.2f,%.2f) alpha=%.2f rawJump=%.2f renderStep=%.3f paddle=(%.2f,%.2f,%.2f) ball=(%.2f,%.2f,%.2f) hit=%@",
            frame.scenario,
            frame.source,
            frame.segment ?? "none",
            frame.sequence,
            frame.rawPoint.x,
            frame.rawPoint.y,
            frame.rawPoint.z,
            frame.limitedPoint.x,
            frame.limitedPoint.y,
            frame.limitedPoint.z,
            frame.filteredPoint.x,
            frame.filteredPoint.y,
            frame.filteredPoint.z,
            frame.velocity.x,
            frame.velocity.y,
            frame.yaw,
            frame.pitch,
            frame.neutralPoint.z,
            frame.filteredPoint.z,
            frame.depthDelta,
            frame.alpha,
            frame.jump,
            frame.renderedStep,
            frame.renderedPaddle.x,
            frame.renderedPaddle.y,
            frame.renderedPaddle.z,
            frame.ball.x,
            frame.ball.y,
            frame.ball.z,
            frame.hitState
        )
    }
}
#endif
