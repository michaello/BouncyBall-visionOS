import simd

extension TableTennisPhysicsController {
    mutating func integrateOrientation(dt: Float) {
        let spin = length(angularVelocity)
        guard spin > 0.0001 else { return }
        // air rubbing on the spinning surface bleeds spin. faster flight bleeds it faster,
        // about 15 percent per second at 10 m/s
        angularVelocity *= max(0, 1 - 0.015 * length(velocity) * dt)
        let delta = simd_quatf(angle: spin * dt, axis: normalize(angularVelocity))
        orientation = simd_normalize(delta * orientation)
    }

    mutating func updateApex(events: inout StepEvents) {
        if velocity.y > 0 {
            currentPeakCenterY = max(currentPeakCenterY, position.y)
            isMovingUp = true
            return
        }

        if isMovingUp {
            isMovingUp = false
            let clearance = max(currentPeakCenterY - configuration.radius, 0)
            peakHeights.append(clearance)
            events.apexes.append(clearance)
            currentPeakCenterY = position.y
        }
    }

    mutating func updateRestState(events: inout StepEvents) {
        let horizontalSpeed = length(SIMD2<Float>(velocity.x, velocity.z))
        let supportY = supportedSurface.map { supportCenterY(for: $0) } ?? ((configuration.floorY ?? 0) + configuration.radius)
        let resting = position.y <= supportY + 0.002 &&
            abs(velocity.y) < configuration.stopLinearSpeed &&
            horizontalSpeed < configuration.stopLinearSpeed &&
            length(angularVelocity) < configuration.stopAngularSpeed

        restFrames = resting ? restFrames + 1 : 0
        if restFrames >= configuration.settleFrameCount {
            events.didStop = true
            isStopped = true
        }
    }
}
