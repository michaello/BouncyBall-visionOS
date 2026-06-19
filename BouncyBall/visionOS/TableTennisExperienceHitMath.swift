#if os(visionOS)
import Foundation
import simd

extension TableTennisExperienceModel {
    func tableClearingVelocity(from position: SIMD3<Float>, to target: SIMD3<Float>, flightTime: Float, netClearance: Float) -> SIMD3<Float> {
        let safeFlightTime = max(flightTime, 0.12)
        var velocity = ballisticVelocity(from: position, to: target, flightTime: safeFlightTime)
        let neededCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + TableTennisMatchSimulation.ballRadius + netClearance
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
}
#endif
