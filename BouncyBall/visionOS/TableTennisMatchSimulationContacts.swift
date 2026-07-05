#if os(visionOS)
import simd

extension TableTennisMatchSimulation {
    mutating func resolveContact(normal: SIMD3<Float>, kind: ContactKind) -> ContactEvent {
        let normalSpeed = dot(velocity, normal)
        let impactSpeed = max(0, -normalSpeed)

        if kind == .net {
            return resolveNetContact(normal: normal, impactSpeed: impactSpeed)
        }

        let surface: Surface = switch kind {
        case .table: tableSurface
        case .floor: floorSurface
        case .net: netSurface
        }

        if kind != .net && impactSpeed < rollingImpactSpeed {
            if normalSpeed < 0 {
                velocity -= normalSpeed * normal
            }
            // low-speed settle contact. use a floor on the impact speed so friction can
            // still convert leftover spin into rolling motion
            applyTangentialContact(normal: normal, surface: surface, impactSpeed: max(impactSpeed, 0.35))
            velocity.y = 0
            clampToSurface(normal: normal, kind: kind)
            supportedSurface = kind
            return ContactEvent(kind: kind, impactSpeed: impactSpeed)
        }

        if normalSpeed < 0 {
            let restitution = effectiveRestitution(surface: surface, impactSpeed: impactSpeed)
            velocity += -(1 + restitution) * normalSpeed * normal
        }

        supportedSurface = nil
        applyTangentialContact(normal: normal, surface: surface, impactSpeed: impactSpeed)
        clampToSurface(normal: normal, kind: kind)
        return ContactEvent(kind: kind, impactSpeed: impactSpeed)
    }

    mutating func resolveNetContact(normal: SIMD3<Float>, impactSpeed: Float) -> ContactEvent {
        guard impactSpeed > 0.0001 else {
            return ContactEvent(kind: .net, impactSpeed: impactSpeed)
        }

        let incomingVelocity = velocity
        let travelDirection: Float = abs(incomingVelocity.x) > 0.0001 ? (incomingVelocity.x >= 0 ? 1 : -1) : -normal.x
        let sideOffset = activeBallRadius + 0.001
        let netBaseY = Self.tableHeight
        let netTopY = Self.tableHeight + Self.netHeight
        let speed01 = clampedNetValue(impactSpeed / 3.2)
        let height01 = clampedNetValue((position.y - netBaseY) / max(Self.netHeight, 0.001))
        let tapeBlend = clampedNetValue((position.y - (netTopY - activeBallRadius * 0.55)) / (activeBallRadius * 1.25))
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
            position.x = travelDirection * sideOffset
        } else {
            let reboundRetention = netBlend(0.095, 0.045, t: height01) * netBlend(0.85, 0.65, t: speed01)
            let reboundSpeed = min(max(impactSpeed * reboundRetention, 0.035), netBlend(0.20, 0.10, t: height01))
            velocity.x = -travelDirection * reboundSpeed
            velocity.y = min(incomingVelocity.y * 0.26 - netBlend(0.20, 0.13, t: height01), -0.14)
            position.x = -travelDirection * sideOffset
        }

        if !rollingOverTape {
            velocity.z = incomingVelocity.z * netBlend(0.42, 0.24, t: speed01)
        }

        // a tape graze barely touches the ball so spin survives. the mesh wraps around
        // the ball and strips most of it
        angularVelocity *= rollingOverTape ? netBlend(0.75, 0.55, t: speed01) : netBlend(0.30, 0.16, t: speed01)
        supportedSurface = nil
        restFrames = 0
        isMovingUp = velocity.y > 0
        currentPeakCenterY = position.y
        return ContactEvent(kind: .net, impactSpeed: impactSpeed)
    }

    mutating func stepSupportedMotion(kind: ContactKind, dt: Float) -> StepEvents {
        var events = StepEvents()
        let surface: Surface = kind == .table ? tableSurface : floorSurface

        position.x += velocity.x * dt
        position.z += velocity.z * dt
        position.y = supportCenterY(for: kind)

        velocity.x *= surface.rollingFriction
        velocity.z *= surface.rollingFriction
        velocity.y = 0
        angularVelocity *= surface.rollingFriction

        integrateOrientation(dt: dt)

        if kind == .table && !isOverTable(position) {
            supportedSurface = nil
            restFrames = 0
            velocity.y = -0.02
            return events
        }

        let horizontalSpeed = length(SIMD2<Float>(velocity.x, velocity.z))
        let resting = horizontalSpeed < stopLinearSpeed && length(angularVelocity) < stopAngularSpeed
        restFrames = resting ? restFrames + 1 : 0

        if restFrames >= settleFrameCount {
            velocity = .zero
            angularVelocity = .zero
            isStopped = true
            events.didStop = true
        }

        return events
    }

    func effectiveRestitution(surface: Surface, impactSpeed: Float) -> Float {
        guard impactSpeed < surface.lowImpactSpeed else {
            return surface.normalRestitution
        }
        let normalizedSpeed = max(0, min(impactSpeed / surface.lowImpactSpeed, 1))
        let retention = surface.lowImpactRetention + (1 - surface.lowImpactRetention) * normalizedSpeed
        return surface.normalRestitution * retention
    }

    func clampedNetValue(_ value: Float) -> Float {
        min(max(value, 0), 1)
    }

    func netBlend(_ a: Float, _ b: Float, t: Float) -> Float {
        a + (b - a) * clampedNetValue(t)
    }

    mutating func applyTangentialContact(normal: SIMD3<Float>, surface: Surface, impactSpeed: Float) {
        let contactRadius = -normal * activeBallRadius
        let contactVelocity = velocity + cross(angularVelocity, contactRadius)
        let tangentVelocity = contactVelocity - dot(contactVelocity, normal) * normal
        let tangentSpeed = length(tangentVelocity)
        guard tangentSpeed > 0.00001 else { return }

        // Coulomb friction: the tangential impulse cannot exceed tangentFriction times the
        // normal impulse. When less impulse is enough, the contact point stops sliding and
        // the ball leaves rolling. This is what makes topspin kick forward off the table.
        let restitution = effectiveRestitution(surface: surface, impactSpeed: impactSpeed)
        let normalImpulse = mass * (1 + restitution) * impactSpeed
        let frictionLimit = surface.tangentFriction * normalImpulse
        // impulse that fully stops the contact point sliding. 0.4 comes from the
        // hollow-sphere inertiaFactor 2/3: 1 / (1 + 1 / inertiaFactor)
        let stickImpulse = mass * 0.4 * tangentSpeed
        let impulse = -tangentVelocity / tangentSpeed * min(stickImpulse, frictionLimit)
        velocity += impulse / mass
        angularVelocity += cross(contactRadius, impulse) / inertia

        if length(velocity) < stopLinearSpeed {
            angularVelocity *= surface.rollingFriction
        }
    }

    mutating func clampToSurface(normal: SIMD3<Float>, kind: ContactKind) {
        if normal.y > 0 {
            position.y = max(position.y, supportCenterY(for: kind))
        } else if normal.x < 0 {
            position.x = min(position.x, -activeBallRadius)
        } else if normal.x > 0 {
            position.x = max(position.x, activeBallRadius)
        }
    }

    func supportCenterY(for kind: ContactKind) -> Float {
        kind == .table ? Self.tableHeight + activeBallRadius : activeBallRadius
    }
}
#endif
