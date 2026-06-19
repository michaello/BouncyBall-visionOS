import Foundation
import RealityKit

extension PhysicsManager {
    func setupCollisionDetection(for ball: Entity, in content: any RealityContentProtocol) {
        collisionSubscription?.cancel()

        collisionSubscription = content.subscribe(
            to: CollisionEvents.Began.self,
            on: ball
        ) { [weak self] event in
            guard let self = self,
                  self.ballEntity != nil else { return }

            let currentTime = Date()
            if currentTime.timeIntervalSince(self.lastCollisionTime) > self.collisionDebounceThreshold {
                self.bounceCount += 1
                self.lastCollisionTime = currentTime
                self.applyNativeBounceCorrectionIfNeeded()
                self.recordNativeBounceHeightIfNeeded()
                self.isMovingUp = true
            }
        }
    }

    private func applyNativeBounceCorrectionIfNeeded() {
        let restitution = currentPhysicsParams?.restitution ?? 0.9
        guard currentPhysicsMode == .nativeRealityKit && bounceCount > 1 && peakHeights.count >= 2 else { return }
        let currentHeight = clearanceHeight(centerY: currentBounceMaxHeight / worldScale)
        let previousHeight = peakHeights[peakHeights.count - 1]
        let expectedHeight = previousHeight * restitution * restitution
        let ratio = currentHeight / expectedHeight

        physicsLog("Bounce #\(bounceCount): h=\(String(format: "%.3f", currentHeight))m, ratio=\(String(format: "%.2f", ratio))")
        guard ratio > 1.05 else { return }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            guard let ball = self.ballEntity,
                  var motion = ball.components[PhysicsMotionComponent.self] else { return }

            let targetRatio = restitution * restitution
            let dampening = sqrt(targetRatio / ratio)
            guard abs(motion.linearVelocity.y) > 0.1 * self.worldScale else { return }

            motion.linearVelocity.y *= dampening
            ball.components.set(motion)
            self.physicsLog("Dampened velocity by \(String(format: "%.3f", dampening)) to correct ratio from \(String(format: "%.2f", ratio)) to target \(String(format: "%.2f", targetRatio))")
        }
    }

    private func recordNativeBounceHeightIfNeeded() {
        if bounceCount > 1 && currentBounceMaxHeight > 0 {
            let heightInMeters = clearanceHeight(centerY: currentBounceMaxHeight / worldScale)
            peakHeights.append(heightInMeters)

            recentHeightTrend.append(heightInMeters)
            if recentHeightTrend.count > 5 {
                recentHeightTrend.removeFirst()
            }

            let previousHeight = peakHeights[peakHeights.count - 2]
            let e = currentPhysicsParams?.restitution ?? 1.0
            let expectedHeight = previousHeight * e * e
            let ratio = heightInMeters / expectedHeight

            physicsLog("[\(laneName)] Bounce #\(bounceCount - 1): height = \(String(format: "%.3f", heightInMeters))m (expected \(String(format: "%.3f", expectedHeight))m, ratio \(String(format: "%.2f", ratio)))")

            if heightInMeters < 0.005 {
                physicsLog("[\(laneName)] Stopping - bounce height below 5mm threshold")
                ballStopped = true
                finalizeStop()
            }

            currentBounceMaxHeight = 0
        } else if bounceCount == 1 {
            physicsLog("[\(laneName)] Bounce #0 (initial drop): height = \(String(format: "%.3f", peakHeights.first ?? 0))m")
        }
    }
}
