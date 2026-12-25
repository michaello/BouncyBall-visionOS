#if os(visionOS)
import Foundation
import simd

extension TableTennisExperienceModel {
    struct PaddleRebound {
        var velocity: SIMD3<Float>
        var angularVelocity: SIMD3<Float>
    }

    // impulse rebound of the ball off a moving rubber paddle face. the normal bounce
    // returns less energy the harder the impact, and the rubber grips the ball
    // sideways which is what turns a brushing swing into spin
    func paddleRebound(
        ballVelocity: SIMD3<Float>,
        ballSpin: SIMD3<Float>,
        paddleVelocity: SIMD3<Float>,
        faceNormal: SIMD3<Float>
    ) -> PaddleRebound {
        let normal = normalizedOr(faceNormal, fallback: SIMD3<Float>(1, 0, 0))
        let result = PaddleSweep.rebound(ballVelocity: ballVelocity, ballSpin: ballSpin,
                                          paddleVelocity: paddleVelocity, faceNormal: normal,
                                          radius: activeBallRadius)
        return PaddleRebound(velocity: result.velocity, angularVelocity: result.angularVelocity)
    }

    func tableClearingVelocity(from position: SIMD3<Float>, to target: SIMD3<Float>, flightTime: Float, netClearance: Float) -> SIMD3<Float> {
        let safeFlightTime = max(flightTime, 0.12)
        var velocity = ballisticVelocity(from: position, to: target, flightTime: safeFlightTime)
        let neededCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + activeBallRadius + netClearance
        let timeToNet = abs(position.x) / max(abs(velocity.x), 0.001)
        if timeToNet > 0, timeToNet < safeFlightTime {
            let predictedYAtNet = position.y + velocity.y * timeToNet - 0.5 * 9.8 * timeToNet * timeToNet
            if predictedYAtNet < neededCenterY {
                velocity.y = (neededCenterY - position.y + 0.5 * 9.8 * timeToNet * timeToNet) / timeToNet
            }
        }
        return velocity
    }

    func distanceFromPoint(_ point: SIMD3<Float>, toSegmentStart start: SIMD3<Float>, end: SIMD3<Float>) -> Float {
        let segment = end - start
        let lengthSquared = dot(segment, segment)
        guard lengthSquared > 0.000001 else { return length(point - end) }
        let t = clampFloat(dot(point - start, segment) / lengthSquared, 0, 1)
        let closest = start + segment * t
        return length(point - closest)
    }

    func handPaddleHitObbHalfExtents() -> SIMD3<Float> {
        let inflation = activeBallRadius + 0.018
        return SIMD3<Float>(
            0.35 * tableStrikePaddleScale * 0.5 + inflation,
            0.31 * tableStrikePaddleScale * 0.5 + inflation,
            0.038 * tableStrikePaddleScale + inflation
        )
    }

    func sweptHandPaddleObbDistance(
        ballStart: SIMD3<Float>,
        ballEnd: SIMD3<Float>,
        previousPosition: SIMD3<Float>,
        previousOrientation: simd_quatf,
        currentPosition: SIMD3<Float>,
        currentOrientation: simd_quatf,
        halfExtents: SIMD3<Float>
    ) -> (overlaps: Bool, distance: Float) {
        let centerTravel = distance(previousPosition, currentPosition)
        let ballTravel = distance(ballStart, ballEnd)
        let broadDistance = distanceFromPoint(ballEnd, toSegmentStart: previousPosition, end: currentPosition)
        let broadLimit = length(halfExtents) + centerTravel + ballTravel + 0.025
        guard broadDistance <= broadLimit else {
            return (false, broadDistance)
        }

        var minimumDistance = Float.greatestFiniteMagnitude
        let sampleCount = 9
        for index in 0..<sampleCount {
            let t = Float(index) / Float(sampleCount - 1)
            let center = previousPosition + (currentPosition - previousPosition) * t
            let orientation = simd_normalize(simd_slerp(previousOrientation, currentOrientation, t))
            let ball = ballStart + (ballEnd - ballStart) * t
            let localBall = orientation.inverse.act(ball - center)
            let outside = SIMD3<Float>(
                max(abs(localBall.x) - halfExtents.x, 0),
                max(abs(localBall.y) - halfExtents.y, 0),
                max(abs(localBall.z) - halfExtents.z, 0)
            )
            let localDistance = length(outside)
            minimumDistance = min(minimumDistance, localDistance)
            if localDistance <= 0.0001 {
                return (true, 0)
            }
        }

        return (false, minimumDistance)
    }
}
#endif
