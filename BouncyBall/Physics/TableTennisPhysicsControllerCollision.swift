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

    // Between crossings of box planes the closest feature is fixed. Its
    // squared distance along the segment is quadratic, even at a corner.
    func tableContact(_ start: SIMD3<Float>, _ end: SIMD3<Float>, _ x: Float, _ z: Float) -> CollisionCandidate? {
        let top = configuration.tableSurfaceY
        let r = configuration.radius
        let lower = SIMD3<Float>(-x, top - 0.025, -z)
        let upper = SIMD3<Float>(x, top, z)
        if min(start.y, end.y) > top + r || max(start.y, end.y) < lower.y - r { return nil }
        let travel = end - start
        var cuts: [Float] = [0, 1]
        for axis in 0..<3 where travel[axis] != 0 {
            for limit in [lower[axis], upper[axis]] {
                let t = (limit - start[axis]) / travel[axis]
                if t > 0 && t < 1 { cuts.append(t) }
            }
        }
        cuts.sort()
        for (a, b) in zip(cuts, cuts.dropFirst()) where a < b {
            let middle = start + travel * ((a + b) / 2)
            let offset = middle - simd_clamp(middle, lower, upper)
            var rate = travel
            for axis in 0..<3 where offset[axis] == 0 { rate[axis] = 0 }
            let initial = offset - rate * ((b - a) / 2)
            let approach = -dot(initial, rate)
            guard approach > 0 else { continue }
            let c = length_squared(initial) - r*r
            let discriminant = approach*approach - length_squared(rate)*c
            guard discriminant > 0, c > -0.000001 else { continue }
            let dt = max(0, c / (approach + sqrt(discriminant)))
            guard dt <= b - a else { continue }
            let normal = normalize(initial + rate * dt)
            let kind: SurfaceKind = normal.y <= 0 ? .side : (normal.x == 0 && normal.z == 0 ? .table : .edge)
            return CollisionCandidate(fraction: a + dt, normal: normal, kind: kind)
        }
        return nil
    }

    func earliestCollision(from start: SIMD3<Float>, to end: SIMD3<Float>) -> CollisionCandidate? {
        var candidates: [CollisionCandidate] = []
        let radius = configuration.radius

        if let tableHalfLength = configuration.tableHalfLength,
           let tableHalfWidth = configuration.tableHalfWidth {
            if let hit = tableContact(start, end, tableHalfLength, tableHalfWidth) {
                candidates.append(hit)
            }

            if let floorY = configuration.floorY {
                let floorCenterY = floorY + radius
                if start.y > floorCenterY && end.y <= floorCenterY {
                    candidates.append(.init(
                        fraction: fraction(start: start.y, end: end.y, limit: floorCenterY),
                        normal: SIMD3<Float>(0, 1, 0),
                        kind: .floor
                    ))
                }
            }
        } else if start.y > radius && end.y <= radius {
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

        if let wallX = configuration.practiceWallX {
            let wallCenterX = wallX >= 0 ? wallX - radius : wallX + radius
            if wallX >= 0, start.x < wallCenterX, end.x >= wallCenterX {
                candidates.append(.init(
                    fraction: fraction(start: start.x, end: end.x, limit: wallCenterX),
                    normal: SIMD3<Float>(-1, 0, 0),
                    kind: .practiceWall
                ))
            } else if wallX < 0, start.x > wallCenterX, end.x <= wallCenterX {
                candidates.append(.init(
                    fraction: fraction(start: start.x, end: end.x, limit: wallCenterX),
                    normal: SIMD3<Float>(1, 0, 0),
                    kind: .practiceWall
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
