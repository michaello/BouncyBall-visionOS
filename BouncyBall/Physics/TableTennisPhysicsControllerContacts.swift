import simd

extension TableTennisPhysicsController {
    mutating func resolveContact(normal: SIMD3<Float>, kind: SurfaceKind) -> ContactEvent {
        let surface = kind == .ground ? configuration.ground : configuration.wall
        let normalSpeed = dot(velocity, normal)
        let impactSpeed = max(0, -normalSpeed)
        let contact = ContactEvent(kind: kind, impactSpeed: impactSpeed, normal: normal)

        if impactSpeed < configuration.stopImpactSpeed && kind == .ground {
            velocity.y = 0
            velocity.x *= surface.rollingFriction
            velocity.z *= surface.rollingFriction
            angularVelocity *= surface.rollingFriction
            clampToSurface(normal: normal)
            isStopped = true
            return contact
        }

        if normalSpeed < 0 {
            let restitution = effectiveRestitution(surface: surface, impactSpeed: impactSpeed)
            velocity += -(1 + restitution) * normalSpeed * normal
        }

        applyTangentialContact(normal: normal, surface: surface)
        clampToSurface(normal: normal)
        return contact
    }

    func effectiveRestitution(surface: Surface, impactSpeed: Float) -> Float {
        guard impactSpeed < surface.lowImpactSpeed else {
            return surface.normalRestitution
        }
        let normalizedSpeed = max(0, min(impactSpeed / surface.lowImpactSpeed, 1))
        let retention = surface.lowImpactRetention + (1 - surface.lowImpactRetention) * normalizedSpeed
        return surface.normalRestitution * retention
    }

    mutating func applyTangentialContact(normal: SIMD3<Float>, surface: Surface) {
        let contactRadius = -normal * configuration.radius
        let contactVelocity = velocity + cross(angularVelocity, contactRadius)
        let tangentVelocity = contactVelocity - dot(contactVelocity, normal) * normal
        guard length(tangentVelocity) > 0.00001 else { return }

        let impulse = -configuration.mass * surface.tangentFriction * tangentVelocity
        velocity += impulse / configuration.mass
        angularVelocity += cross(contactRadius, impulse) / configuration.inertia

        if length(velocity) < configuration.stopLinearSpeed {
            angularVelocity *= surface.rollingFriction
        }
    }

    mutating func clampToSurface(normal: SIMD3<Float>) {
        let radius = configuration.radius
        if normal.y > 0 {
            position.y = max(position.y, radius)
        } else if normal.x < 0 {
            position.x = min(position.x, configuration.wallHalfExtent - radius)
        } else if normal.x > 0 {
            position.x = max(position.x, -configuration.wallHalfExtent + radius)
        } else if normal.z < 0 {
            position.z = min(position.z, configuration.wallHalfExtent - radius)
        } else if normal.z > 0 {
            position.z = max(position.z, -configuration.wallHalfExtent + radius)
        }
    }
}
