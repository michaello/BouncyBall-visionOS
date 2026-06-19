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
            applyTangentialContact(normal: normal, surface: surface)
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
        applyTangentialContact(normal: normal, surface: surface)
        clampToSurface(normal: normal, kind: kind)
        return ContactEvent(kind: kind, impactSpeed: impactSpeed)
    }

    mutating func resolveNetContact(normal: SIMD3<Float>, impactSpeed: Float) -> ContactEvent {
        guard impactSpeed > 0.0001 else {
            return ContactEvent(kind: .net, impactSpeed: impactSpeed)
        }

        let sideOffset = Self.ballRadius + 0.001
        let topGrazeCenterY = Self.tableHeight + Self.netHeight + Self.ballRadius * 0.15
        let grazedTopTape = position.y >= topGrazeCenterY
        let incomingVerticalSpeed = velocity.y
        let incomingLateralSpeed = velocity.z

        if grazedTopTape {
            let passRetention: Float = impactSpeed < 1.8 ? 0.22 : 0.14
            velocity.x = -normal.x * impactSpeed * passRetention
            velocity.y = min(incomingVerticalSpeed * 0.18 - 0.06, 0.04)
            velocity.z = incomingLateralSpeed * 0.45
            position.x = -normal.x * sideOffset
        } else {
            velocity.x = normal.x * impactSpeed * 0.04
            velocity.y = min(incomingVerticalSpeed * 0.22, -0.16)
            velocity.z = incomingLateralSpeed * 0.28
            position.x = normal.x * sideOffset
        }

        angularVelocity *= 0.32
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

    mutating func applyTangentialContact(normal: SIMD3<Float>, surface: Surface) {
        let contactRadius = -normal * Self.ballRadius
        let contactVelocity = velocity + cross(angularVelocity, contactRadius)
        let tangentVelocity = contactVelocity - dot(contactVelocity, normal) * normal
        guard length(tangentVelocity) > 0.00001 else { return }

        let impulse = -mass * surface.tangentFriction * tangentVelocity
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
            position.x = min(position.x, -Self.ballRadius)
        } else if normal.x > 0 {
            position.x = max(position.x, Self.ballRadius)
        }
    }

    func supportCenterY(for kind: ContactKind) -> Float {
        kind == .table ? Self.tableHeight + Self.ballRadius : Self.ballRadius
    }
}
#endif
