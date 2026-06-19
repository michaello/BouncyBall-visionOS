import RealityKit
import SwiftUI
import Combine
import OSLog
#if canImport(UIKit)
import UIKit
#endif

extension PhysicsManager {
    func setupPhysicsScene(
        _ content: any RealityContentProtocol,
        groundRestitution: Float = 0.9,
        hasWalls: Bool = false,
        wallHalfExtent: Float = 0.45,
        wallHeight: Float = 0.04
    ) {
        currentWallHalfExtent = wallHalfExtent
        currentWallHeight = wallHeight
        var physicsSimulation = PhysicsSimulationComponent()
        physicsSimulation.gravity = .init(x: 0.0, y: -9.8 * worldScale, z: 0.0)
        
        // Increase solver iterations for better physics accuracy (Apple's recommendation)
        physicsSimulation.solverIterations.positionIterations = 20
        physicsSimulation.solverIterations.velocityIterations = 20
        
        let physicsRoot = Entity()
        physicsRoot.components.set(physicsSimulation)
        physicsRoot.transform.scale = SIMD3<Float>(repeating: 1.0)
        physicsRoot.name = "Physics Root"
        
        content.add(physicsRoot)
        self.physicsRoot = physicsRoot
        
        let groundWidth: Float = 5.0 * worldScale
        let groundHeight: Float = 0.02 * worldScale
        let groundDepth: Float = 5.0 * worldScale
        
        let ground = Entity()
        ground.name = "Physics Ground"
        ground.position = [0, -0.01 * worldScale, 0]
        
        // Create collision shape explicitly with scaled dimensions
        let groundShape = ShapeResource.generateBox(width: groundWidth, height: groundHeight, depth: groundDepth)
        ground.components.set(CollisionComponent(shapes: [groundShape], isStatic: true))
        
        let groundPhysics = PhysicsBodyComponent(
            massProperties: .default,
            material: .generate(staticFriction: 0.0, dynamicFriction: 0.0, restitution: groundRestitution),
            mode: .static
        )
        ground.components.set(groundPhysics)
        
        ground.setParent(physicsRoot)
        
        let visibleGround = ModelEntity(
            mesh: .generateBox(width: 5.0, height: 0.02, depth: 5.0),
            materials: [SimpleMaterial(color: UIColor.systemGray3, isMetallic: false)]
        )
        visibleGround.position = [0, -0.01, 0]
        content.add(visibleGround)
        
        if hasWalls {
            addVisibleWalls(to: content)
        }
        
        let light = DirectionalLight()
        light.light.intensity = 5000
        light.orientation = simd_quatf(angle: -.pi / 4, axis: [1, 0, 0])
        content.add(light)
    }

    func addVisibleWalls(to content: any RealityContentProtocol) {
        let material = SimpleMaterial(color: UIColor.systemGray.withAlphaComponent(0.18), isMetallic: false)
        let thickness: Float = 0.01
        let height: Float = currentWallHeight
        let span = currentWallHalfExtent * 2
        let centerY = height / 2
        
        let left = ModelEntity(mesh: .generateBox(width: thickness, height: height, depth: span), materials: [material])
        left.position = [-currentWallHalfExtent, centerY, 0]
        content.add(left)
        
        let right = ModelEntity(mesh: .generateBox(width: thickness, height: height, depth: span), materials: [material])
        right.position = [currentWallHalfExtent, centerY, 0]
        content.add(right)
        
        let back = ModelEntity(mesh: .generateBox(width: span, height: height, depth: thickness), materials: [material])
        back.position = [0, centerY, -currentWallHalfExtent]
        content.add(back)
        
        let front = ModelEntity(mesh: .generateBox(width: span, height: height, depth: thickness), materials: [material])
        front.position = [0, centerY, currentWallHalfExtent]
        content.add(front)
    }

    func physicsLog(_ message: String) {
        print(message)
        logger.info("\(message, privacy: .public)")
    }
}
