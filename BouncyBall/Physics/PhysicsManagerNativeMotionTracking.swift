import RealityKit
import SwiftUI
import Combine

extension PhysicsManager {
    func applyMaintainingImpulse(currentHeight: Float) {
        guard self.ballEntity != nil else { return }

        if currentHeight < 0.25 {
            Task { @MainActor in
                guard let ball = self.ballEntity,
                      var motion = ball.components[PhysicsMotionComponent.self] else { return }

                if motion.linearVelocity.y > 0 {
                    let targetHeight = currentHeight * 0.70
                    let currentVelocity = abs(motion.linearVelocity.y) / self.worldScale
                    let targetVelocity = sqrt(2 * 9.8 * targetHeight)

                    if currentVelocity > targetVelocity {
                        let dampening = targetVelocity / currentVelocity
                        motion.linearVelocity.y *= dampening
                        ball.components.set(motion)
                        self.physicsLog("[\(self.laneName)] Forced decay at bounce #\(self.bounceCount): h=\(String(format: "%.3f", currentHeight))m, dampening=\(String(format: "%.3f", dampening)) to target 70% height")
                    }
                }
            }
        }
    }

    func finalizeStop() {
        if self.currentBounceMaxHeight > 0 {
            self.peakHeights.append(self.clearanceHeight(centerY: self.currentBounceMaxHeight / self.worldScale))
        }

        let heightsStr = self.peakHeights.map { String(format: "%.3f", $0) }.joined(separator: ", ")

        physicsLog("[\(self.laneName)] STOPPED after \(self.bounceCount) bounces")
        physicsLog("  All peak heights (m): [\(heightsStr)]")

        if let ball = self.ballEntity,
           let motion = ball.components[PhysicsMotionComponent.self] {
            let velocity = motion.linearVelocity
            let speed = sqrt(velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z)
            physicsLog("  Final velocity: \(String(format: "%.3f", speed / self.worldScale))m/s")
        }

        self.updateSubscription?.cancel()
        self.updateSubscription = nil
    }

    func startMotionDetection() {
        updateSubscription?.cancel()

        updateSubscription = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.updateNativeMotionSample()
            }
    }

    private func updateNativeMotionSample() {
        guard let ball = self.ballEntity,
              let motion = ball.components[PhysicsMotionComponent.self],
              !self.ballStopped else { return }

        let velocity = motion.linearVelocity
        let speed = sqrt(velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z)
        let position = ball.position.y
        motionElapsedTime += 0.1
        logNativeMotionSample(position: position, velocity: velocity, speed: speed)

        if let visualBall = ballVisualEntity {
            visualBall.position = ball.position / worldScale
            visualBall.transform.rotation = ball.transform.rotation
            updateFloatingLabelPosition(visualBall.position)
        }

        updateNativeRestState(position: position, speed: speed, velocityY: velocity.y)
    }

    private func logNativeMotionSample(position: Float, velocity: SIMD3<Float>, speed: Float) {
        guard motionElapsedTime >= nextMotionLogTime else { return }
        physicsLog("[\(laneName)] t=\(String(format: "%.0f", motionElapsedTime))s y=\(String(format: "%.3f", position / worldScale))m vy=\(String(format: "%.3f", velocity.y / worldScale))m/s speed=\(String(format: "%.3f", speed / worldScale))m/s bounces=\(bounceCount)")
        nextMotionLogTime += 1
    }

    private func updateNativeRestState(position: Float, speed: Float, velocityY: Float) {
        let speedThreshold = max(0.01 * worldScale, 0.1)
        let positionThreshold = max(0.002 * worldScale, 0.02)
        let restingHeight = currentBallRadius * worldScale

        if speed < speedThreshold && abs(position - restingHeight) < positionThreshold {
            noMovementTimer += 0.1
            if noMovementTimer >= stopThreshold {
                ballStopped = true
                finalizeStop()
            }
            return
        }

        noMovementTimer = 0

        if isMovingUp && position > currentBounceMaxHeight {
            currentBounceMaxHeight = position
        }

        if velocityY < -0.1 * worldScale && isMovingUp {
            isMovingUp = false
        }

        if position > lastPeakHeight {
            lastPeakHeight = position
        }
    }
}
