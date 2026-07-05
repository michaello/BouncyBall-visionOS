#if os(visionOS)
import simd

extension TableTennisMatchSimulation {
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
            let clearance = clearanceAboveNearestSurface(centerY: currentPeakCenterY)
            peakHeights.append(clearance)
            events.apexes.append(clearance)
            currentPeakCenterY = position.y
        }
    }

    mutating func updateRestState(events: inout StepEvents) {
        let horizontalSpeed = length(SIMD2<Float>(velocity.x, velocity.z))
        let onFloor = position.y <= activeBallRadius + 0.002
        let resting = onFloor &&
            abs(velocity.y) < stopLinearSpeed &&
            horizontalSpeed < stopLinearSpeed &&
            length(angularVelocity) < stopAngularSpeed

        restFrames = resting ? restFrames + 1 : 0
        if restFrames >= settleFrameCount {
            events.didStop = true
            isStopped = true
        }
    }

    func clearanceAboveNearestSurface(centerY: Float) -> Float {
        let surfaceY = centerY > Self.tableHeight ? Self.tableHeight : 0
        return max(centerY - surfaceY - activeBallRadius, 0)
    }
}
#endif
