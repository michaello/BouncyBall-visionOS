import simd

extension TableTennisPhysicsController {
    struct CollisionCandidate {
        var fraction: Float
        var normal: SIMD3<Float>
        var kind: SurfaceKind
    }

    func acceleration(for velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) -> SIMD3<Float> {
        let gravity = SIMD3<Float>(0, -9.8, 0)
        let speed = length(velocity)
        let drag = speed > 0 ? -velocity * configuration.dragFactor * speed : .zero
        let magnus = configuration.magnusFactor * cross(angularVelocity, velocity)
        return gravity + drag + magnus
    }

    func earliestCollision(from start: SIMD3<Float>, to end: SIMD3<Float>) -> CollisionCandidate? {
        var candidates: [CollisionCandidate] = []
        let radius = configuration.radius

        if start.y > radius && end.y <= radius {
            candidates.append(.init(
                fraction: fraction(start: start.y, end: end.y, limit: radius),
                normal: SIMD3<Float>(0, 1, 0),
                kind: .ground
            ))
        }

        if configuration.hasWalls {
            let maxCenter = configuration.wallHalfExtent - radius
            if start.x < maxCenter && end.x >= maxCenter {
                candidates.append(.init(
                    fraction: fraction(start: start.x, end: end.x, limit: maxCenter),
                    normal: SIMD3<Float>(-1, 0, 0),
                    kind: .wallX
                ))
            } else if start.x > -maxCenter && end.x <= -maxCenter {
                candidates.append(.init(
                    fraction: fraction(start: start.x, end: end.x, limit: -maxCenter),
                    normal: SIMD3<Float>(1, 0, 0),
                    kind: .wallX
                ))
            }

            if start.z < maxCenter && end.z >= maxCenter {
                candidates.append(.init(
                    fraction: fraction(start: start.z, end: end.z, limit: maxCenter),
                    normal: SIMD3<Float>(0, 0, -1),
                    kind: .wallZ
                ))
            } else if start.z > -maxCenter && end.z <= -maxCenter {
                candidates.append(.init(
                    fraction: fraction(start: start.z, end: end.z, limit: -maxCenter),
                    normal: SIMD3<Float>(0, 0, 1),
                    kind: .wallZ
                ))
            }
        }

        if configuration.hasNet {
            let rightFace = configuration.netCenterX + configuration.netHalfThickness + radius
            let leftFace = configuration.netCenterX - configuration.netHalfThickness - radius

            if start.x < leftFace && end.x >= leftFace {
                addNetCollision(start: start, end: end, limit: leftFace, normal: SIMD3<Float>(-1, 0, 0), candidates: &candidates)
            } else if start.x > rightFace && end.x <= rightFace {
                addNetCollision(start: start, end: end, limit: rightFace, normal: SIMD3<Float>(1, 0, 0), candidates: &candidates)
            }

            if start.x < configuration.netCenterX && end.x >= configuration.netCenterX {
                addNetCollision(start: start, end: end, limit: configuration.netCenterX, normal: SIMD3<Float>(-1, 0, 0), candidates: &candidates)
            } else if start.x > configuration.netCenterX && end.x <= configuration.netCenterX {
                addNetCollision(start: start, end: end, limit: configuration.netCenterX, normal: SIMD3<Float>(1, 0, 0), candidates: &candidates)
            }
        }

        return candidates.min { $0.fraction < $1.fraction }
    }

    func addNetCollision(start: SIMD3<Float>, end: SIMD3<Float>, limit: Float, normal: SIMD3<Float>, candidates: inout [CollisionCandidate]) {
        let hitFraction = fraction(start: start.x, end: end.x, limit: limit)
        let hitPoint = mix(start, end, t: hitFraction)
        let netTop = configuration.netBaseY + configuration.netHeight + configuration.radius
        let netBottom = configuration.netBaseY - configuration.radius
        let netHalfWidth = configuration.netHalfWidth + configuration.radius
        if hitPoint.y >= netBottom && hitPoint.y <= netTop && abs(hitPoint.z) <= netHalfWidth {
            candidates.append(.init(fraction: hitFraction, normal: normal, kind: .net))
        }
    }

    func fraction(start: Float, end: Float, limit: Float) -> Float {
        guard abs(end - start) > 0.000001 else { return 1 }
        return max(0, min((limit - start) / (end - start), 1))
    }

    func mix(_ start: SIMD3<Float>, _ end: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        start + (end - start) * t
    }
}
