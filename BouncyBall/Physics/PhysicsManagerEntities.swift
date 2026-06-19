import RealityKit
import SwiftUI
import Combine
import OSLog
#if canImport(UIKit)
import UIKit
#endif

extension PhysicsManager {
    func addPhysicsBodyToBall(_ ball: Entity, physicsParams: PhysicsParams) {
        // Don't clamp restitution - let physics engine handle it naturally
        // Apple's sample uses 1.0 restitution without issues
        let restitution = physicsParams.restitution
        
        var physicsBody = PhysicsBodyComponent(
            massProperties: .init(mass: 0.1),
            material: .generate(
                staticFriction: physicsParams.staticFriction,
                dynamicFriction: physicsParams.dynamicFriction,
                restitution: restitution
            ),
            mode: .dynamic
        )
        
        // Use the provided damping values
        physicsBody.linearDamping = physicsParams.linearDamping
        physicsBody.angularDamping = physicsParams.angularDamping
        
        ball.components.set(physicsBody)
        
        let physicsMotion = PhysicsMotionComponent(
            linearVelocity: [0, 0, 0],
            angularVelocity: [0, 0, 0]
        )
        
        ball.components.set(physicsMotion)
    }
    
    func createBall(radius: Float, physicsParams: PhysicsParams, addPhysicsDelayed: Bool = false) -> Entity {
        let scaledRadius = radius * worldScale
        let collisionShape = ShapeResource.generateSphere(radius: scaledRadius)
        let ball = Entity()
        ball.name = "Physics Ball"
        
        ball.components.set(CollisionComponent(shapes: [collisionShape], mode: .default))
        
        if !addPhysicsDelayed {
            addPhysicsBodyToBall(ball, physicsParams: physicsParams)
        }
        
        return ball
    }
    
    func createBallVisual(radius: Float) -> ModelEntity {
        ModelEntity(
            mesh: .generateSphere(radius: radius),
            materials: [SimpleMaterial(color: .systemBlue, isMetallic: true)]
        )
    }

    func addFloatingLabel(_ text: String, to content: any RealityContentProtocol, at position: SIMD3<Float>) {
        let label = createFloatingLabel(text)
        label.position = labelPosition(for: position)
        content.add(label)
        ballLabelEntity = label
    }

    func createFloatingLabel(_ text: String) -> ModelEntity {
        let displayText = shortFloatingLabel(text)
        #if canImport(UIKit)
        let mesh = MeshResource.generateText(
            displayText,
            extrusionDepth: 0.001,
            font: .systemFont(ofSize: 0.012, weight: .semibold),
            containerFrame: CGRect(x: -0.08, y: -0.01, width: 0.16, height: 0.02),
            alignment: .center,
            lineBreakMode: .byTruncatingTail
        )
        #else
        let mesh = MeshResource.generateBox(width: 0.12, height: 0.02, depth: 0.001)
        #endif
        let material = SimpleMaterial(color: UIColor.white.withAlphaComponent(0.92), isMetallic: false)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.scale = SIMD3<Float>(repeating: 0.35)
        return entity
    }

    func shortFloatingLabel(_ text: String) -> String {
        text
            .replacingOccurrences(of: "Hybrid small box", with: "Box")
            .replacingOccurrences(of: "Hybrid walls h=", with: "H box ")
            .replacingOccurrences(of: "Hybrid h=", with: "H ")
            .replacingOccurrences(of: "RK pure h=", with: "RK ")
            .replacingOccurrences(of: "RK scale100 h=", with: "RK100 ")
    }

    func updateFloatingLabelPosition(_ position: SIMD3<Float>) {
        ballLabelEntity?.position = labelPosition(for: position)
    }

    func labelPosition(for ballPosition: SIMD3<Float>) -> SIMD3<Float> {
        ballPosition + SIMD3<Float>(-0.035, currentBallRadius + 0.035, 0)
    }

    func clearanceHeight(centerY: Float) -> Float {
        max(centerY - currentBallRadius, 0)
    }

    func customStopClearance() -> Float {
        customStopImpactSpeed * customStopImpactSpeed / (2 * 9.8)
    }

    func expectedVisibleBounceCount(dropClearance: Float, restitution: Float) -> Int {
        let stopClearance = customStopClearance()
        guard dropClearance >= stopClearance else { return 0 }
        guard restitution > 0 else { return 0 }
        guard restitution < 1 else { return 10_000 }

        let decay = restitution * restitution
        let rawBounceIndex = log(stopClearance / dropClearance) / log(decay)
        return max(0, Int(floor(rawBounceIndex)) + 1)
    }
}
