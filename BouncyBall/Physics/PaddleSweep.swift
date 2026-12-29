import simd

enum PaddleAssist: String, CaseIterable {
    case realistic, standard, arcade

    var physicsWeight: Float {
        switch self {
        case .realistic: 1
        case .standard: 0.45
        case .arcade: 0.12
        }
    }
}

enum PaddleSweep {
    typealias Vector = SIMD3<Float>

    // Nearest point on an extruded ellipse. Outside the rim the distance
    // multiplier is monotone, so the normal projection has a unique root.
    static func nearestOnBlade(_ local: Vector, half: Vector) -> Vector {
        var p = SIMD2(local.x, local.y)
        let axes = SIMD2(half.x,half.y)
        if length_squared(p/axes) > 1 {
            let r2 = axes*axes
            let weighted = p*axes
            var lambda: Float = 0
            for _ in 0..<10 {
                let denom = r2 + SIMD2(repeating:lambda)
                let x = weighted/denom
                let error = length_squared(x)-1
                if error <= 0.0000005 { break }
                lambda += error/(2*dot(x,x/denom))
            }
            p *= r2/(r2 + SIMD2(repeating:lambda))
        }
        return [p.x,p.y,min(half.z,max(-half.z,local.z))]
    }

    // Distance to the uninflated shape preserves rounded sphere contacts at
    // edges. Relative travel plus rotational arc bounds closure over a frame.
    static func contact(ballStart: Vector, ballEnd: Vector, start: Vector, end: Vector,
                        from: simd_quatf, to: simd_quatf, half: Vector, radius: Float, oval: Bool = false) -> Float? {
        let a = ballStart - start
        let b = ballEnd - end
        let travel = b - a
        let delta = simd_normalize(to * from.inverse)
        let angle = 2 * atan2(length(delta.imag), abs(delta.real))
        let bound = length(travel) + angle * length(half)
        guard bound > 0 else { return nil }
        func gap(_ t: Float) -> Float {
            let q = simd_normalize(simd_slerp(from, to, t))
            let local = q.inverse.act(a + t * travel)
            if oval { return length(local-nearestOnBlade(local,half:half))-radius }
            return length(simd_max(abs(local) - half, .zero)) - radius
        }
        let tolerance: Float = 0.0000001
        var distance = gap(0)
        guard distance > tolerance else { return nil } // persistent overlap
        var t: Float = 0
        for _ in 0..<96 {
            t += distance / bound
            if t > 1 + tolerance / bound { return nil }
            distance = gap(min(t, 1))
            if distance <= tolerance { return min(t, 1) }
        }
        // Shallow grazes can converge slowly. Prune intervals whose distance
        // at the midpoint exceeds their remaining possible motion.
        func search(_ lo: Float, _ hi: Float) -> Float? {
            let mid = (lo + hi) / 2
            let d = gap(mid)
            let reach = bound * (hi - lo) / 2
            if d > reach + tolerance { return nil }
            if reach <= tolerance || mid == hi || mid == lo { return d <= tolerance ? mid : nil }
            return search(lo, mid) ?? search(mid, hi)
        }
        return search(t, 1)
    }

    static func rebound(ballVelocity: Vector, ballSpin: Vector, paddleVelocity: Vector,
                        faceNormal: Vector, radius: Float) -> (velocity: Vector, angularVelocity: Vector) {
        let normal = normalize(faceNormal)
        let mass: Float = 0.0027
        let inertia = (2.0 / 3.0) * mass * radius * radius
        let relative = ballVelocity - paddleVelocity
        let approachSpeed = max(0, -dot(relative, normal))
        // rubber and sponge lose more energy the harder the hit: about 0.85 at 2 m/s
        // down to about 0.6 at 20 m/s
        let restitution = min(0.86, max(0.58, 0.88 - 0.014 * approachSpeed))
        let normalImpulse = mass * (1 + restitution) * approachSpeed

        let contactRadius = -normal * radius
        let contactRelative = relative + cross(ballSpin, contactRadius)
        let tangentVelocity = contactRelative - dot(contactRelative, normal) * normal
        let tangentSpeed = length(tangentVelocity)

        var velocityChange = (normalImpulse / mass) * normal
        var spinChange = SIMD3<Float>.zero
        if tangentSpeed > 0.0001 {
            // the contact point stops sliding and springs back a little (tangential
            // restitution 0.3). grip friction on the normal impulse caps how much the
            // rubber can bite. 0.4 comes from the hollow-sphere inertia factor 2/3
            let stickImpulse = mass * 0.4 * (1 + 0.3) * tangentSpeed
            let gripLimit = 0.8 * normalImpulse
            let impulse = -tangentVelocity / tangentSpeed * min(stickImpulse, gripLimit)
            velocityChange += impulse / mass
            spinChange = cross(contactRadius, impulse) / inertia
        }

        return (ballVelocity + velocityChange, ballSpin + spinChange)
    }
}
