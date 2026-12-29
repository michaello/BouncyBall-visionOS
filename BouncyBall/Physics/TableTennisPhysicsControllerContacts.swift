import simd

extension TableTennisPhysicsController {
    mutating func resolveContact(normal: SIMD3<Float>, kind: SurfaceKind) -> ContactEvent {
        let surface = surface(for: kind)
        let normalSpeed = dot(velocity, normal)
        let impactSpeed = max(0, -normalSpeed)
        let contact = ContactEvent(kind: kind, position: position - normal * configuration.radius, impactSpeed: impactSpeed, normal: normal)

        if kind == .net {
            resolveNetContact(normal: normal, impactSpeed: impactSpeed)
            return contact
        }

        if impactSpeed < configuration.stopImpactSpeed && kind == .ground {
            velocity.y = 0
            velocity.x *= surface.rollingFriction
            velocity.z *= surface.rollingFriction
            angularVelocity *= surface.rollingFriction
            clampToSurface(normal: normal, kind: kind)
            isStopped = true
            return contact
        }

        if kind.isHorizontalSurface && impactSpeed < configuration.rollingImpactSpeed {
            if normalSpeed < 0 {
                velocity -= normalSpeed * normal
            }
            applyTangentialContact(normal: normal, surface: surface, impactSpeed: max(impactSpeed, 0.35))
            velocity.y = 0
            clampToSurface(normal: normal, kind: kind)
            supportedSurface = kind
            return contact
        }

        if normalSpeed < 0 {
            let restitution = effectiveRestitution(surface: surface, impactSpeed: impactSpeed)
            velocity += -(1 + restitution) * normalSpeed * normal
        }

        supportedSurface = nil
        applyTangentialContact(normal: normal, surface: surface, impactSpeed: impactSpeed)
        clampToSurface(normal: normal, kind: kind)
        return contact
    }

    func surface(for kind: SurfaceKind) -> Surface {
        switch kind {
        case .ground:
            configuration.ground
        case .table, .edge, .side:
            configuration.table
        case .floor:
            configuration.floor
        case .wallX, .wallZ, .practiceWall:
            configuration.wall
        case .net:
            configuration.net
        }
    }

    mutating func resolveNetContact(normal: SIMD3<Float>, impactSpeed: Float) {
        guard impactSpeed > 0.0001 else {
            clampToSurface(normal: normal, kind: .net)
            return
        }

        let incomingVelocity = velocity
        let travelDirection: Float = abs(incomingVelocity.x) > 0.0001 ? (incomingVelocity.x >= 0 ? 1 : -1) : -normal.x
        let sideOffset = configuration.netHalfThickness + configuration.radius + 0.001
        let netTopY = configuration.netBaseY + configuration.netHeight
        let speed01 = clampedNetValue(impactSpeed / 3.2)
        let height01 = clampedNetValue((position.y - configuration.netBaseY) / max(configuration.netHeight, 0.001))
        let tapeBlend = clampedNetValue((position.y - (netTopY - configuration.radius * 0.55)) / (configuration.radius * 1.25))
        let grazingTop = tapeBlend > 0.20
        let rollingOverTape = tapeBlend > 0.55 || (grazingTop && incomingVelocity.y > -0.75 && impactSpeed < 2.65)

        // deterministic wobble in -1...1 standing in for where on the round tape the ball lands
        let tapeWobble = sin(position.z * 137.0 + incomingVelocity.x * 61.0)

        if rollingOverTape {
            let forwardRetention = netBlend(0.16, 0.36, t: tapeBlend) * netBlend(0.92, 0.70, t: speed01)
            let forwardSpeed = min(max(abs(incomingVelocity.x) * forwardRetention, 0.18), 0.92)
            velocity.x = travelDirection * forwardSpeed
            let tapeLift = -incomingVelocity.y * netBlend(0.10, 0.22, t: tapeBlend) + netBlend(0.015, 0.075, t: tapeBlend)
            velocity.y = max(min(tapeLift + tapeWobble * 0.05, 0.18), -0.10)
            velocity.z = incomingVelocity.z * 0.5 + tapeWobble * 0.04
            position.x = configuration.netCenterX + travelDirection * sideOffset
        } else {
            let reboundRetention = netBlend(0.095, 0.045, t: height01) * netBlend(0.85, 0.65, t: speed01)
            let reboundSpeed = min(max(impactSpeed * reboundRetention, 0.035), netBlend(0.20, 0.10, t: height01))
            velocity.x = -travelDirection * reboundSpeed
            velocity.y = min(incomingVelocity.y * 0.26 - netBlend(0.20, 0.13, t: height01), -0.14)
            position.x = configuration.netCenterX - travelDirection * sideOffset
        }

        if !rollingOverTape {
            velocity.z = incomingVelocity.z * netBlend(0.42, 0.24, t: speed01)
        }

        // a tape graze barely touches the ball so spin survives. the mesh wraps around
        // the ball and strips most of it
        angularVelocity *= rollingOverTape ? netBlend(0.75, 0.55, t: speed01) : netBlend(0.30, 0.16, t: speed01)
        supportedSurface = nil
        restFrames = 0
        isStopped = false
        isMovingUp = velocity.y > 0
        currentPeakCenterY = position.y
    }

    func clampedNetValue(_ value: Float) -> Float {
        min(max(value, 0), 1)
    }

    func netBlend(_ a: Float, _ b: Float, t: Float) -> Float {
        a + (b - a) * clampedNetValue(t)
    }

    func effectiveRestitution(surface: Surface, impactSpeed: Float) -> Float {
        guard impactSpeed < surface.lowImpactSpeed else {
            return surface.normalRestitution
        }
        let normalizedSpeed = max(0, min(impactSpeed / surface.lowImpactSpeed, 1))
        let retention = surface.lowImpactRetention + (1 - surface.lowImpactRetention) * normalizedSpeed
        return surface.normalRestitution * retention
    }

    mutating func applyTangentialContact(normal: SIMD3<Float>, surface: Surface, impactSpeed: Float) {
        let contactRadius = -normal * configuration.radius
        let contactVelocity = velocity + cross(angularVelocity, contactRadius)
        let tangentVelocity = contactVelocity - dot(contactVelocity, normal) * normal
        let tangentSpeed = length(tangentVelocity)
        guard tangentSpeed > 0.00001 else { return }

        // Coulomb friction: the tangential impulse cannot exceed tangentFriction times the
        // normal impulse. When less impulse is enough, the contact point stops sliding and
        // the ball leaves rolling. This is what makes topspin kick forward off the table.
        let restitution = effectiveRestitution(surface: surface, impactSpeed: impactSpeed)
        let normalImpulse = configuration.mass * (1 + restitution) * impactSpeed
        let frictionLimit = surface.tangentFriction * normalImpulse
        // impulse that fully stops the contact point sliding. 0.4 comes from the
        // hollow-sphere inertiaFactor 2/3: 1 / (1 + 1 / inertiaFactor)
        let stickImpulse = configuration.mass * 0.4 * tangentSpeed
        let impulse = -tangentVelocity / tangentSpeed * min(stickImpulse, frictionLimit)
        velocity += impulse / configuration.mass
        angularVelocity += cross(contactRadius, impulse) / configuration.inertia

        if length(velocity) < configuration.stopLinearSpeed {
            angularVelocity *= surface.rollingFriction
        }
    }

    mutating func clampToSurface(normal: SIMD3<Float>, kind: SurfaceKind) {
        let radius = configuration.radius
        if kind == .edge || kind == .side,
           let x = configuration.tableHalfLength, let z = configuration.tableHalfWidth {
            let top = configuration.tableSurfaceY
            let closest = simd_clamp(position, SIMD3(-x, top - 0.025, -z), SIMD3(x, top, z))
            position = closest + normal * (radius + 0.000001)
        } else if kind == .net {
            let offset = configuration.netHalfThickness + radius + 0.001
            position.x = configuration.netCenterX + normal.x * offset
        } else if normal.y > 0 {
            position.y = max(position.y, supportCenterY(for: kind))
        } else if normal.x < 0 {
            let limit = kind == .practiceWall
                ? (configuration.practiceWallX ?? configuration.wallHalfExtent) - radius
                : configuration.wallHalfExtent - radius
            position.x = min(position.x, limit)
        } else if normal.x > 0 {
            let limit = kind == .practiceWall
                ? (configuration.practiceWallX ?? -configuration.wallHalfExtent) + radius
                : -configuration.wallHalfExtent + radius
            position.x = max(position.x, limit)
        } else if normal.z < 0 {
            position.z = min(position.z, configuration.wallHalfExtent - radius)
        } else if normal.z > 0 {
            position.z = max(position.z, -configuration.wallHalfExtent + radius)
        }
    }

    mutating func stepSupportedMotion(kind: SurfaceKind, dt: Float) -> StepEvents {
        var events = StepEvents()
        let surface = surface(for: kind)

        let start = position
        position.x += velocity.x * dt
        position.z += velocity.z * dt
        position.y = supportCenterY(for: kind)
        // A rolling ball still meets the folded board at the end of the half-table.
        if kind == .table, configuration.practiceWallX != nil,
           let hit = earliestCollision(from:start,to:position), hit.kind == .practiceWall {
            position = start + (position-start)*hit.fraction
            events.contacts.append(resolveContact(normal:hit.normal,kind:hit.kind))
            integrateOrientation(dt:dt)
            return events
        }
        velocity.x *= surface.rollingFriction
        velocity.z *= surface.rollingFriction
        velocity.y = 0
        angularVelocity *= surface.rollingFriction
        integrateOrientation(dt: dt)

        if kind == .table && !isOverBoundedTable(position) {
            supportedSurface = nil
            restFrames = 0
            velocity.y = -0.02
            return events
        }

        let horizontalSpeed = length(SIMD2<Float>(velocity.x, velocity.z))
        let resting = horizontalSpeed < configuration.stopLinearSpeed && length(angularVelocity) < configuration.stopAngularSpeed
        restFrames = resting ? restFrames + 1 : 0
        if restFrames >= configuration.settleFrameCount {
            velocity = .zero
            angularVelocity = .zero
            isStopped = true
            events.didStop = true
        }
        return events
    }

    func supportCenterY(for kind: SurfaceKind) -> Float {
        switch kind {
        case .table, .edge, .side:
            configuration.tableSurfaceY + configuration.radius
        case .floor:
            (configuration.floorY ?? 0) + configuration.radius
        default:
            configuration.radius
        }
    }

    func isOverBoundedTable(_ point: SIMD3<Float>) -> Bool {
        guard let halfLength = configuration.tableHalfLength,
              let halfWidth = configuration.tableHalfWidth else { return false }
        return abs(point.x) <= halfLength &&
            abs(point.z) <= halfWidth
    }
}

private extension TableTennisPhysicsController.SurfaceKind {
    var isHorizontalSurface: Bool {
        self == .table || self == .floor
    }
}
