#if os(visionOS)
import RealityKit
import RealityKitContent
import UIKit
import simd

enum TableTennisPaddleFactory {
    // A scanned paddle placed in RealityKitContent as AuthoredPaddle replaces the
    // procedural visual parts.
    //
    // How to produce the scan (about 15 minutes, one time):
    // 1. On an iPhone, open the Reality Composer app (free on the App Store) and
    //    choose Object Capture. Any Object Capture app works the same way.
    // 2. Scan the real paddle on a plain surface in good light. Walk the full
    //    circle around it and flip it when prompted so both rubbers are captured.
    // 3. AirDrop the resulting .usdz to the Mac.
    // 4. Add it to Packages/RealityKitContent/Sources/RealityKitContent/
    //    RealityKitContent.rkassets/ named AuthoredPaddle (open the .rkassets in
    //    Reality Composer Pro and drag the file in, then rename the root prim).
    //
    // Required alignment for the asset: blade centered at the origin, handle down
    // -Y, striking face normal along Z, real-world size in meters. If the raw scan
    // is oriented differently, wrap it in a parent transform inside Reality
    // Composer Pro rather than editing this code.
    private static let authoredPaddleTemplate: Entity? =
        try? Entity.load(named: "AuthoredPaddle", in: realityKitContentBundle)

    static func makePaddle(
        name: String,
        frontColor: UIColor,
        backColor: UIColor,
        accentColor: UIColor,
        enablesManipulation: Bool,
        showsHitBox: Bool = true,
        visualOpacity: CGFloat = 1
    ) -> Entity {
        let root = Entity()
        root.name = name

        let opacity = max(0, min(1, visualOpacity))
        if opacity >= 0.999, let template = authoredPaddleTemplate {
            let authored = template.clone(recursive: true)
            authored.name = "\(name) authored paddle"
            root.addChild(authored)
            finishPaddle(root, name: name, enablesManipulation: enablesManipulation, showsHitBox: showsHitBox)
            return root
        }
        let rimMaterial: RealityKit.Material
        let frontMaterial: RealityKit.Material
        let backMaterial: RealityKit.Material
        let handleMaterial: RealityKit.Material
        let gripMaterial: RealityKit.Material
        if opacity >= 0.999 {
            rimMaterial = TableTennisRealisticMaterials.woodMaterial(base: UIColor(red: 0.46, green: 0.27, blue: 0.13, alpha: 1), roughness: 0.54)
            frontMaterial = TableTennisRealisticMaterials.paddleRubber(color: frontColor)
            backMaterial = TableTennisRealisticMaterials.paddleRubber(color: backColor)
            handleMaterial = TableTennisRealisticMaterials.woodMaterial(base: UIColor(red: 0.34, green: 0.20, blue: 0.10, alpha: 1), roughness: 0.74)
            gripMaterial = TableTennisRealisticMaterials.paddleRubber(color: accentColor)
        } else {
            rimMaterial = SimpleMaterial(color: UIColor(red: 0.46, green: 0.27, blue: 0.13, alpha: 1).withAlphaComponent(opacity), roughness: 0.54, isMetallic: false)
            frontMaterial = SimpleMaterial(color: frontColor.withAlphaComponent(opacity), roughness: 0.62, isMetallic: false)
            backMaterial = SimpleMaterial(color: backColor.withAlphaComponent(opacity), roughness: 0.68, isMetallic: false)
            handleMaterial = SimpleMaterial(color: UIColor(red: 0.34, green: 0.20, blue: 0.10, alpha: 1).withAlphaComponent(opacity), roughness: 0.74, isMetallic: false)
            gripMaterial = SimpleMaterial(color: accentColor.withAlphaComponent(opacity), roughness: 0.82, isMetallic: false)
        }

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

        finishPaddle(root, name: name, enablesManipulation: enablesManipulation, showsHitBox: showsHitBox)
        return root
    }

    private static func finishPaddle(_ root: Entity, name: String, enablesManipulation: Bool, showsHitBox: Bool) {
        if showsHitBox {
            addHeadHitBox(to: root, name: name)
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
    }

    static func setSolidPartsVisible(_ root: Entity, visible: Bool) {
        for child in root.children {
            guard !isHitBoxEntity(child) else { continue }
            child.isEnabled = visible
        }
    }

    static func setHitBoxVisible(_ root: Entity?, visible: Bool) {
        guard let root else { return }
        for child in root.children where isHitBoxEntity(child) {
            child.isEnabled = visible
        }
    }

    private static func isHitBoxEntity(_ entity: Entity) -> Bool {
        entity.name.contains("head hit box")
    }

    private static func addHeadHitBox(to root: Entity, name: String) {
        var material = SimpleMaterial(color: UIColor.systemCyan.withAlphaComponent(0.07), roughness: 0.12, isMetallic: false)
        material.faceCulling = .none

        let width: Float = 0.35
        let height: Float = 0.31
        let depth: Float = 0.075
        let dotRadius: Float = 0.0024

        func addDot(position: SIMD3<Float>) {
            let dot = ModelEntity(mesh: .generateSphere(radius: dotRadius), materials: [material])
            dot.name = "\(name) head hit box dot"
            dot.position = position
            root.addChild(dot)
        }

        func addEdge(from start: SIMD3<Float>, to end: SIMD3<Float>, dots: Int) {
            guard dots > 1 else {
                addDot(position: (start + end) * 0.5)
                return
            }
            for index in 0..<dots {
                let t = Float(index) / Float(dots - 1)
                addDot(position: start + (end - start) * t)
            }
        }

        let minX = -width * 0.5
        let maxX = width * 0.5
        let minY = -height * 0.5
        let maxY = height * 0.5
        let minZ = -depth * 0.5
        let maxZ = depth * 0.5

        for y in [minY, maxY] {
            for z in [minZ, maxZ] {
                addEdge(from: SIMD3<Float>(minX, y, z), to: SIMD3<Float>(maxX, y, z), dots: 8)
            }
        }
        for x in [minX, maxX] {
            for z in [minZ, maxZ] {
                addEdge(from: SIMD3<Float>(x, minY, z), to: SIMD3<Float>(x, maxY, z), dots: 7)
            }
        }
        for x in [minX, maxX] {
            for y in [minY, maxY] {
                addEdge(from: SIMD3<Float>(x, y, minZ), to: SIMD3<Float>(x, y, maxZ), dots: 4)
            }
        }
    }
}
#endif
