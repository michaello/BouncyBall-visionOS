import Combine
import Foundation
import RealityKit
import simd

extension PhysicsManager {
    func startCustomMotion() {
        updateSubscription?.cancel()
        customVelocity = customHasWalls ? SIMD3<Float>(1.2, 0, 0.35) : .zero
        customPeakHeight = customPosition.y
        customIsMovingUp = false
        bounceCount = 0
        peakHeights = [clearanceHeight(centerY: customPosition.y)]
        physicsLog("[\(laneName)] Bounce #0 (initial drop): height = \(String(format: "%.3f", peakHeights[0]))m")
        
        updateSubscription = Timer.publish(every: TimeInterval(customTimeStep), on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.stepCustomMotion()
            }
    }

    func stepCustomMotion() {
        guard let ball = ballEntity,
              let params = currentPhysicsParams,
              !ballStopped else { return }
        
        let previousPosition = customPosition
        let previousVelocity = customVelocity
        let acceleration = tableTennisAcceleration(for: previousVelocity)

        customPosition += previousVelocity * customTimeStep + 0.5 * acceleration * customTimeStep * customTimeStep
        customVelocity += acceleration * customTimeStep

        if previousPosition.y > currentBallRadius && customPosition.y <= currentBallRadius {
            resolveGroundCrossing(previousPosition: previousPosition, previousVelocity: previousVelocity, acceleration: acceleration, restitution: params.restitution)
        } else {
            resolveGroundCollision(restitution: params.restitution)
        }
        if customHasWalls {
            resolveWallCollisions(restitution: params.restitution)
        }
        
        ball.position = customPosition
        updateFloatingLabelPosition(customPosition)
        motionElapsedTime += TimeInterval(customTimeStep)
        
        if motionElapsedTime >= nextMotionLogTime {
            let speed = length(customVelocity)
            physicsLog("[\(laneName)] t=\(String(format: "%.0f", motionElapsedTime))s y=\(String(format: "%.3f", customPosition.y))m vy=\(String(format: "%.3f", customVelocity.y))m/s speed=\(String(format: "%.3f", speed))m/s bounces=\(bounceCount)")
            nextMotionLogTime += 1
        }
        
        trackCustomApex()
        checkCustomStop()
    }

    func trackCustomApex() {
        if customVelocity.y > 0 {
            customPeakHeight = max(customPeakHeight, customPosition.y)
            customIsMovingUp = true
            return
        }
        
        if customIsMovingUp {
            customIsMovingUp = false
            let currentClearance = clearanceHeight(centerY: customPeakHeight)
            peakHeights.append(currentClearance)
            let previousHeight = peakHeights[max(peakHeights.count - 2, 0)]
            let restitution = currentPhysicsParams?.restitution ?? 1.0
            let expectedHeight = previousHeight * restitution * restitution
            let ratio = expectedHeight > 0 ? currentClearance / expectedHeight : 0
            physicsLog("[\(laneName)] Bounce #\(bounceCount): height = \(String(format: "%.3f", currentClearance))m (expected \(String(format: "%.3f", expectedHeight))m, ratio \(String(format: "%.2f", ratio)))")
        }
    }

    func checkCustomStop() {
        let horizontalSpeed = sqrt(customVelocity.x * customVelocity.x + customVelocity.z * customVelocity.z)
        let isResting = customPosition.y <= currentBallRadius + 0.002 &&
            abs(customVelocity.y) < 0.04 &&
            horizontalSpeed < 0.03
        
        customRestFrames = isResting ? customRestFrames + 1 : 0
        if customRestFrames >= 30 {
            ballStopped = true
            finalizeCustomStop()
        }
    }

    func finalizeCustomStop() {
        let heightsStr = peakHeights.map { String(format: "%.3f", $0) }.joined(separator: ", ")
        physicsLog("[\(laneName)] STOPPED after \(bounceCount) bounces")
        physicsLog("  All peak heights (m): [\(heightsStr)]")
        physicsLog("  Final velocity: \(String(format: "%.3f", length(customVelocity)))m/s")
        updateSubscription?.cancel()
        updateSubscription = nil
    }
}
