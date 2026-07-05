#if os(visionOS)
import simd

extension TableTennisMatchSimulation {
    struct CollisionCandidate {
        var fraction: Float
        var normal: SIMD3<Float>
        var kind: ContactKind
    }

    func acceleration(for velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) -> SIMD3<Float> {
        let gravity = SIMD3<Float>(0, -9.8, 0)
        let speed = length(velocity)
        let drag = speed > 0 ? -velocity * dragFactor * speed : .zero
        let magnus = magnusFactor * cross(angularVelocity, velocity)
        return gravity + drag + magnus
    }

    func earliestCollision(from start: SIMD3<Float>, to end: SIMD3<Float>) -> CollisionCandidate? {
        var candidates: [CollisionCandidate] = []

        let tableY = Self.tableHeight + activeBallRadius
        if start.y > tableY && end.y <= tableY {
            let hitFraction = fraction(start: start.y, end: end.y, limit: tableY)
            let hitPoint = mix(start, end, t: hitFraction)
            if isOverTable(hitPoint) {
                candidates.append(.init(fraction: hitFraction, normal: SIMD3<Float>(0, 1, 0), kind: .table))
            }
        }

        if start.y > activeBallRadius && end.y <= activeBallRadius {
            candidates.append(.init(
                fraction: fraction(start: start.y, end: end.y, limit: activeBallRadius),
                normal: SIMD3<Float>(0, 1, 0),
                kind: .floor
            ))
        }

        if start.x < -activeBallRadius && end.x >= -activeBallRadius {
            addNetCollision(start: start, end: end, limit: -activeBallRadius, normal: SIMD3<Float>(-1, 0, 0), candidates: &candidates)
        } else if start.x > activeBallRadius && end.x <= activeBallRadius {
            addNetCollision(start: start, end: end, limit: activeBallRadius, normal: SIMD3<Float>(1, 0, 0), candidates: &candidates)
        }

        if start.x < 0 && end.x >= 0 {
            addNetCollision(start: start, end: end, limit: 0, normal: SIMD3<Float>(-1, 0, 0), candidates: &candidates)
        } else if start.x > 0 && end.x <= 0 {
            addNetCollision(start: start, end: end, limit: 0, normal: SIMD3<Float>(1, 0, 0), candidates: &candidates)
        }

        return candidates.min { $0.fraction < $1.fraction }
    }

    func addNetCollision(start: SIMD3<Float>, end: SIMD3<Float>, limit: Float, normal: SIMD3<Float>, candidates: inout [CollisionCandidate]) {
        let hitFraction = fraction(start: start.x, end: end.x, limit: limit)
        let hitPoint = mix(start, end, t: hitFraction)
        let netTop = Self.tableHeight + Self.netHeight + activeBallRadius
        let netBottom = Self.tableHeight - activeBallRadius
        let netWidth = Self.tableWidth * 0.5 + activeBallRadius
        if hitPoint.y >= netBottom && hitPoint.y <= netTop && abs(hitPoint.z) <= netWidth {
            candidates.append(.init(fraction: hitFraction, normal: normal, kind: .net))
        }
    }

    func isOverTable(_ point: SIMD3<Float>) -> Bool {
        abs(point.x) <= Self.tableLength * 0.5 + activeBallRadius &&
            abs(point.z) <= Self.tableWidth * 0.5 + activeBallRadius
    }

    func fraction(start: Float, end: Float, limit: Float) -> Float {
        guard abs(end - start) > 0.000001 else { return 1 }
        return max(0, min((limit - start) / (end - start), 1))
    }

    func mix(_ start: SIMD3<Float>, _ end: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        start + (end - start) * t
    }
}
#endif
