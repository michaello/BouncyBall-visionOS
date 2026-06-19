#if os(visionOS)
import RealityKit
import UIKit
import simd

enum TableTennisPaddleFactory {
    static func makePaddle(name: String, frontColor: UIColor, backColor: UIColor, accentColor: UIColor, enablesManipulation: Bool) -> Entity {
        let root = Entity()
        root.name = name

        let rimMaterial = SimpleMaterial(color: UIColor(red: 0.50, green: 0.31, blue: 0.16, alpha: 1), roughness: 0.48, isMetallic: false)
        let frontMaterial = SimpleMaterial(color: frontColor, roughness: 0.30, isMetallic: false)
        let backMaterial = SimpleMaterial(color: backColor, roughness: 0.32, isMetallic: false)
        let handleMaterial = SimpleMaterial(color: UIColor(red: 0.42, green: 0.24, blue: 0.12, alpha: 1), roughness: 0.58, isMetallic: false)
        let gripMaterial = SimpleMaterial(color: accentColor, roughness: 0.72, isMetallic: false)

        let bladeCore = ModelEntity(mesh: .generateSphere(radius: 1), materials: [rimMaterial])
        bladeCore.name = "\(name) blade core"
        bladeCore.scale = SIMD3<Float>(0.168, 0.148, 0.014)
        root.addChild(bladeCore)

        let frontRubber = ModelEntity(mesh: .generateSphere(radius: 1), materials: [frontMaterial])
        frontRubber.name = "\(name) front rubber"
        frontRubber.scale = SIMD3<Float>(0.154, 0.136, 0.004)
        frontRubber.position.z = -0.013
        root.addChild(frontRubber)

        let backRubber = ModelEntity(mesh: .generateSphere(radius: 1), materials: [backMaterial])
        backRubber.name = "\(name) back rubber"
        backRubber.scale = SIMD3<Float>(0.154, 0.136, 0.004)
        backRubber.position.z = 0.013
        root.addChild(backRubber)

        let throat = ModelEntity(mesh: .generateBox(width: 0.075, height: 0.070, depth: 0.034), materials: [rimMaterial])
        throat.name = "\(name) throat"
        throat.position = SIMD3<Float>(0, -0.135, 0)
        root.addChild(throat)

        let handle = ModelEntity(mesh: .generateBox(width: 0.060, height: 0.205, depth: 0.036), materials: [handleMaterial])
        handle.name = "\(name) handle"
        handle.position = SIMD3<Float>(0, -0.250, 0)
        root.addChild(handle)

        for offset in [-0.055, 0.0, 0.055] {
            let band = ModelEntity(mesh: .generateBox(width: 0.066, height: 0.014, depth: 0.039), materials: [gripMaterial])
            band.name = "\(name) grip band"
            band.position = SIMD3<Float>(0, -0.250 + Float(offset), -0.001)
            root.addChild(band)
        }

        root.components.set(CollisionComponent(shapes: [
            .generateBox(width: 0.35, height: 0.50, depth: 0.06)
        ]))
        root.components.set(InputTargetComponent())
        root.components.set(HoverEffectComponent())

        if enablesManipulation {
            ManipulationComponent.configureEntity(root)
            root.components[ManipulationComponent.self]?.releaseBehavior = .stay
        }

        return root
    }
}
#endif
