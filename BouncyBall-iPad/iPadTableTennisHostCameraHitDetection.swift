#if !os(visionOS)
import Foundation
import RealityKit
import simd

extension iPadTableTennisHostModel {
    func detectCameraHit(now: TimeInterval) {
        guard let sample = latestCameraControlSample ?? cameraInput.latestSample,
              let paddle = paddleEntity,
              sample.confidence > 0.10 else { return }
        guard now - sample.timestamp <= 0.24 else {
            setCameraHitResult("reject-stale")
            return
        }

        let cooldown = now - lastCameraHitTime
        guard cooldown > 0.18 else { return }

        let metrics = cameraHitMetrics(sample: sample, paddlePosition: paddle.position)
        guard sample.source.hasPrefix("Replay") || sample.confidence >= metrics.minimumConfidence else {
            logCameraHitMetricsDecision(now: now, sample: sample, metrics: metrics, result: "reject-confidence")
            return
        }

        if shouldStartCameraSmash(sample: sample, metrics: metrics) {
            lastCameraHitTime = now
            startCameraSmashFromPaddle(
                paddle: paddle,
                sample: sample,
                lateralVelocity: metrics.lateralVelocity,
                verticalSmash: metrics.verticalSmash,
                strikeScore: metrics.strikeScore
            )
            logCameraHitMetricsDecision(now: now, sample: sample, metrics: metrics, result: paused ? "hit-paused-smash" : "hit-reset-smash")
            return
        }

        guard metrics.strikeScore > 0.48, metrics.playable else {
            let reason = metrics.strikeScore <= 0.48 ? "slow" : "far"
            logCameraHitMetricsDecision(now: now, sample: sample, metrics: metrics, result: "reject-\(reason)")
            return
        }

        lastCameraHitTime = now
        let lateral = max(-0.65, min(-paddle.position.z * 0.42 + metrics.lateralVelocity * 0.10, 0.65))
        let lift = max(0.18, min(0.28 + metrics.verticalSmash * 0.13, 0.88))
        let speed = max(2.2, min(2.35 + metrics.strikeScore * 1.28, 6.4))
        logCameraHitMetricsDecision(now: now, sample: sample, metrics: metrics, result: "hit")
        applyHit(
            direction: SIMD3<Float>(1, lift, lateral),
            speed: speed,
            spin: SIMD3<Float>(-24 - metrics.strikeScore * 2.8, metrics.lateralVelocity * 8, 12 + metrics.verticalSmash * 1.2),
            label: metrics.verticalSmash > 1.05 ? "Camera smash" : "Camera hand"
        )
    }

    func startCameraSmashFromPaddle(
        paddle: Entity,
        sample: iPadCameraHandSample,
        lateralVelocity: Float,
        verticalSmash: Float,
        strikeScore: Float
    ) {
        let startPosition = SIMD3<Float>(
            max(-Self.tableLength * 0.5 + Self.ballRadius + 0.05, min(paddle.position.x + 0.18, -0.72)),
            max(Self.ballRadius + 0.06, min(paddle.position.y, 0.62)),
            max(-Self.tableWidth * 0.45, min(paddle.position.z, Self.tableWidth * 0.45))
        )
        simulation = TableTennisPhysicsController(
            configuration: .tableTennis(radius: Self.ballRadius, hasWalls: false, wallHalfExtent: 1.6),
            position: startPosition,
            velocity: .zero,
            angularVelocity: .zero
        )
        let lateral = max(-0.62, min(-paddle.position.z * 0.34 + lateralVelocity * 0.10, 0.62))
        let lift = max(0.18, min(0.24 + verticalSmash * 0.12, 0.76))
        let speed = max(2.6, min(2.65 + strikeScore * 1.15, 6.2))
        applyHit(
            direction: SIMD3<Float>(1, lift, lateral),
            speed: speed,
            spin: SIMD3<Float>(-26 - strikeScore * 2.2, lateralVelocity * 8, 14 + verticalSmash),
            label: "Camera smash"
        )
        syncBall()
    }

    private func cameraHitMetrics(sample: iPadCameraHandSample, paddlePosition: SIMD3<Float>) -> iPadCameraHitMetrics {
        let lateralVelocity = sample.velocityX
        let verticalVelocity = -sample.velocityY
        let velocity = length(SIMD2<Float>(lateralVelocity, verticalVelocity))
        let verticalSmash = abs(verticalVelocity)
        let strikeScore = velocity + verticalSmash * 0.45
        let maxDistance: Float = verticalSmash > 1.05 ? 1.12 : 0.82
        let distance = ballDistance(to: paddlePosition)
        let minimumConfidence: Float = sample.source.hasPrefix("Hand") ? 0.36 : (sample.source == "Wrist" ? 0.28 : 0.42)
        let playable = distance < maxDistance && (simulation.velocity.x < 0.65 || simulation.position.x < -0.25 || verticalSmash > 1.25)
        return iPadCameraHitMetrics(
            lateralVelocity: lateralVelocity,
            velocity: velocity,
            verticalSmash: verticalSmash,
            strikeScore: strikeScore,
            maxDistance: maxDistance,
            distance: distance,
            minimumConfidence: minimumConfidence,
            playable: playable
        )
    }

    private func shouldStartCameraSmash(sample: iPadCameraHandSample, metrics: iPadCameraHitMetrics) -> Bool {
        let ballOutOfPlay = metrics.distance > 2.2
            || simulation.position.x > Self.tableLength * 0.62
            || simulation.position.x < -Self.tableLength * 0.72
            || simulation.position.y < -0.25
        let resetStrikeThreshold: Float = sample.source == "Motion" ? 1.05 : 0.65
        let resetVerticalThreshold: Float = sample.source == "Motion" ? 0.55 : 0.25
        return (paused || ballOutOfPlay) &&
            metrics.strikeScore > resetStrikeThreshold &&
            metrics.verticalSmash > resetVerticalThreshold
    }

    private func logCameraHitMetricsDecision(
        now: TimeInterval,
        sample: iPadCameraHandSample,
        metrics: iPadCameraHitMetrics,
        result: String
    ) {
        logCameraHitDecision(
            now: now,
            sample: sample,
            velocity: metrics.velocity,
            verticalSmash: metrics.verticalSmash,
            strikeScore: metrics.strikeScore,
            distance: metrics.distance,
            maxDistance: metrics.maxDistance,
            result: result
        )
    }
}

private struct iPadCameraHitMetrics {
    var lateralVelocity: Float
    var velocity: Float
    var verticalSmash: Float
    var strikeScore: Float
    var maxDistance: Float
    var distance: Float
    var minimumConfidence: Float
    var playable: Bool
}
#endif
