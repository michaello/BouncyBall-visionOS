import Foundation
import simd

extension PhysicsManager {
    func tableTennisAcceleration(for velocity: SIMD3<Float>) -> SIMD3<Float> {
        let gravity = SIMD3<Float>(0, -9.8, 0)
        let speed = length(velocity)
        guard speed > 0 else { return gravity }
        return gravity - velocity * tableTennisDragFactor * speed
    }

    func effectiveRestitution(baseRestitution: Float, impactSpeed: Float) -> Float {
        guard impactSpeed < tableTennisLowImpactSpeed else { return baseRestitution }
        let normalizedSpeed = max(0, min(impactSpeed / tableTennisLowImpactSpeed, 1))
        let retention = tableTennisLowImpactRetention + (1 - tableTennisLowImpactRetention) * normalizedSpeed
        return baseRestitution * retention
    }

    func resolveGroundCrossing(previousPosition: SIMD3<Float>, previousVelocity: SIMD3<Float>, acceleration: SIMD3<Float>, restitution: Float) {
        let a = 0.5 * acceleration.y
        let b = previousVelocity.y
        let c = previousPosition.y - currentBallRadius
        let discriminant = b * b - 4 * a * c
        var hitTime = customTimeStep

        if discriminant >= 0 {
            let sqrtDiscriminant = sqrt(discriminant)
            let denominator = 2 * a
            let firstRoot = (-b - sqrtDiscriminant) / denominator
            let secondRoot = (-b + sqrtDiscriminant) / denominator
            let roots = [firstRoot, secondRoot].filter { $0 >= 0 && $0 <= customTimeStep }
            if let root = roots.min() {
                hitTime = root
            }
        }

        let impactVelocityY = previousVelocity.y + acceleration.y * hitTime
        if abs(impactVelocityY) < customStopImpactSpeed {
            customPosition.y = currentBallRadius
            customVelocity.y = 0
            customVelocity.x = previousVelocity.x * customGroundFriction
            customVelocity.z = previousVelocity.z * customGroundFriction
            return
        }

        let remainingTime = customTimeStep - hitTime
        let reboundVelocityY = -impactVelocityY * effectiveRestitution(baseRestitution: restitution, impactSpeed: abs(impactVelocityY))
        let reboundAcceleration = tableTennisAcceleration(for: SIMD3<Float>(previousVelocity.x, reboundVelocityY, previousVelocity.z))
        customPosition.y = max(
            currentBallRadius,
            currentBallRadius + reboundVelocityY * remainingTime + 0.5 * reboundAcceleration.y * remainingTime * remainingTime
        )
        customVelocity.y = reboundVelocityY + reboundAcceleration.y * remainingTime
        customVelocity.x = previousVelocity.x * customTangentialRetention
        customVelocity.z = previousVelocity.z * customTangentialRetention
        bounceCount += 1
        customPeakHeight = currentBallRadius
        customIsMovingUp = true
    }

    func resolveGroundCollision(restitution: Float) {
        guard customPosition.y <= currentBallRadius else { return }

        customPosition.y = currentBallRadius
        if customVelocity.y < 0 {
            if abs(customVelocity.y) < customStopImpactSpeed {
                customVelocity.y = 0
                customVelocity.x *= customGroundFriction
                customVelocity.z *= customGroundFriction
                return
            }

            customVelocity.y = -customVelocity.y * effectiveRestitution(baseRestitution: restitution, impactSpeed: abs(customVelocity.y))
            customVelocity.x *= customTangentialRetention
            customVelocity.z *= customTangentialRetention
            bounceCount += 1
            customPeakHeight = currentBallRadius
            customIsMovingUp = true
        }
    }

    func resolveWallCollisions(restitution: Float) {
        resolveWall(axis: 0, limit: currentWallHalfExtent, restitution: restitution)
        resolveWall(axis: 2, limit: currentWallHalfExtent, restitution: restitution)
    }

    func resolveWall(axis: Int, limit: Float, restitution: Float) {
        let maxCenter = limit - currentBallRadius
        var coordinate = customPosition[axis]
        var velocity = customVelocity[axis]

        if coordinate > maxCenter {
            coordinate = maxCenter
            if velocity > 0 {
                velocity = -velocity * restitution
                applyTangentialRetention(excluding: axis)
            }
        } else if coordinate < -maxCenter {
            coordinate = -maxCenter
            if velocity < 0 {
                velocity = -velocity * restitution
                applyTangentialRetention(excluding: axis)
            }
        }

        customPosition[axis] = coordinate
        customVelocity[axis] = velocity
    }

    func applyTangentialRetention(excluding axis: Int) {
        for index in 0..<3 where index != axis {
            customVelocity[index] *= customTangentialRetention
        }
    }
}
