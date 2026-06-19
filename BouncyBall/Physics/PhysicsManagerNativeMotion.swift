import RealityKit
import SwiftUI
import Combine
import OSLog
#if canImport(UIKit)
import UIKit
#endif

extension PhysicsManager {
    func hitBall(force: Float) {
        if currentPhysicsMode == .hybridRealityKitTableTennis {
            let speed = max(0.8, min(force / 18.0, 4.5))
            hitBall(
                direction: SIMD3<Float>(0.85, 0.55, customHasWalls ? 0.35 : 0.12),
                speed: speed,
                spin: SIMD3<Float>(-18, 32, customHasWalls ? 22 : 8)
            )
            return
        }

        guard let ball = ballEntity,
              var physicsMotion = ball.components[PhysicsMotionComponent.self] else { return }
        
        let scaledForce = force * worldScale
        let randomAngle = Float.random(in: 0...(2 * .pi))
        let forceDirection = SIMD3<Float>(
            cos(randomAngle) * scaledForce,
            scaledForce * 0.5,
            sin(randomAngle) * scaledForce
        )
        
        physicsMotion.linearVelocity += forceDirection / 1000
        
        let spin = SIMD3<Float>(
            Float.random(in: -5...5),
            Float.random(in: -5...5),
            Float.random(in: -5...5)
        )
        physicsMotion.angularVelocity = spin
        
        ball.components.set(physicsMotion)
    }

    func hitBall(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>) {
        guard currentPhysicsMode == .hybridRealityKitTableTennis,
              var controller = tableTennisController else { return }

        controller.applyHandHit(direction: direction, speed: speed, spin: spin)
        tableTennisController = controller
        customVelocity = controller.velocity
        ballStopped = false
        restartHybridMotionIfNeeded()
        physicsLog("[\(laneName)] Hand hit: speed=\(String(format: "%.3f", speed))m/s direction=(\(String(format: "%.2f", direction.x)),\(String(format: "%.2f", direction.y)),\(String(format: "%.2f", direction.z))) spin=(\(String(format: "%.1f", spin.x)),\(String(format: "%.1f", spin.y)),\(String(format: "%.1f", spin.z)))")
    }
    
    func moveBall(to position: SIMD3<Float>) {
        guard let ball = ballEntity else { return }
        ball.position = position * worldScale
        
        if var physicsMotion = ball.components[PhysicsMotionComponent.self] {
            physicsMotion.linearVelocity = [0, 0, 0]
            physicsMotion.angularVelocity = [0, 0, 0]
            ball.components.set(physicsMotion)
        }
    }
    
    func removeBall(from content: any RealityContentProtocol) {
        if let ball = ballEntity {
            ball.removeFromParent()
            ballEntity = nil
        }
        if let visualBall = ballVisualEntity {
            visualBall.removeFromParent()
            ballVisualEntity = nil
        }
        if let label = ballLabelEntity {
            label.removeFromParent()
            ballLabelEntity = nil
        }
        collisionSubscription?.cancel()
        updateSubscription?.cancel()
        updateSubscription = nil
        
        // Clear tracking variables
        peakHeights.removeAll()
        currentBounceMaxHeight = 0
        isMovingUp = false
        motionElapsedTime = 0
        nextMotionLogTime = 1
        customPosition = .zero
        customVelocity = .zero
        customPeakHeight = 0
        customIsMovingUp = false
        customRestFrames = 0
        tableTennisController = nil
    }
    
}
