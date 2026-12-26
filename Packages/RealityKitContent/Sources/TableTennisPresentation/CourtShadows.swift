import CoreGraphics
import RealityKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Coordinates are metres relative to the playing surface.
@MainActor
public final class CourtShadows {
    public let root = Entity()
    private let ball = spot("Ball Contact Shadow")
    private let left = spot("Paddle Contact Shadow")
    private let right = spot("Opponent Contact Shadow")

    private static let material: UnlitMaterial = {
        var material = UnlitMaterial(color: .black)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                bytesPerRow: 512, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorSpace: space, colorComponents: [
                1,1,1,1, 0.82,0.82,0.82,1, 0.24,0.24,0.24,1, 0,0,0,1
              ], locations: [0,0.24,0.65,1], count: 4) else { return material }
        let center = CGPoint(x: 64, y: 64)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 64, options: [])
        if let image = context.makeImage(),
           let texture = try? TextureResource(image: image, options: .init(semantic: .raw)) {
            material.blending = .transparent(opacity: .init(scale: 1, texture: .init(texture)))
        }
        return material
    }()

    private static let plane = MeshResource.generatePlane(width: 1, depth: 1)
    private static func spot(_ name: String) -> ModelEntity {
        let entity = ModelEntity(mesh: plane, materials: [material])
        entity.name = name
        entity.isEnabled = false
        return entity
    }

    public init(foldingStand: Bool, mat: Bool = false) {
        root.name = "Court Shadows"
        for entity in [ball, left, right] { root.addChild(entity) }
        func shade(_ name: String, _ position: SIMD3<Float>, _ width: Float, _ depth: Float, _ opacity: Float) {
            let entity = Self.spot(name)
            entity.position = position
            entity.scale = [width, 1, depth]
            entity.components.set(OpacityComponent(opacity: opacity))
            entity.isEnabled = true
            root.addChild(entity)
        }
        shade("Net shade", [0.021, 0.003, 0], 0.125, 1.52, 0.54)
        let floor: Float = foldingStand ? -0.758 : -0.64
        if mat {
            // A volumetric window has no physical floor at the miniature's feet.
            let rubber = SimpleMaterial(color: .init(red: 0.25, green: 0.32, blue: 0.38, alpha: 1),
                                        roughness: 0.94, isMetallic: false)
            let base = ModelEntity(mesh: .generateBox(size: [2.81, 0.021, 1.81], cornerRadius: 0.009),
                                   materials: [rubber])
            base.name = "Court mat"
            base.position.y = floor - 0.014
            root.addChild(base)
        }
        shade("Table shade", [0.03, floor, 0.02], 2.74, 1.76, 0.74)
        let supports: [Float] = foldingStand ? [-1.12, -0.26, 0.26, 1.12] : [-0.98, 0.98]
        let lateral: Float = foldingStand ? 0.589 : 0.52
        for x in supports {
            for z in [-lateral, lateral] {
                shade("Foot contact", [x, floor + 0.002, z], 0.18, 0.145, 0.88)
                shade("Stand shade", [x + 0.075, floor + 0.001, z + 0.025], 0.40, 0.235, 0.58)
            }
        }
    }

    public func update(ball: SIMD3<Float>?, left: SIMD3<Float>?, right: SIMD3<Float>?) {
        project(self.ball, ball, diameter: 0.075)
        project(self.left, left, diameter: 0.26)
        project(self.right, right, diameter: 0.26)
    }

    private func project(_ entity: ModelEntity, _ point: SIMD3<Float>?, diameter: Float) {
        guard let point, point.y >= 0 else {
            entity.isEnabled = false
            return
        }
        let h = min(point.y, 1.2)
        let width = diameter + 0.26 * h
        let depth = width * 0.79
        let x = point.x + h * 0.21
        let z = point.z + h * 0.12
        // Shift and fade at the edge so no part of the plane hangs in air.
        let cx = min(1.37 - width / 2, max(-1.37 + width / 2, x))
        let cz = min(0.7625 - depth / 2, max(-0.7625 + depth / 2, z))
        let coverage = max(0, 1 - abs(x - cx) / width - abs(z - cz) / depth)
        entity.isEnabled = coverage > 0
        guard entity.isEnabled else { return }
        entity.position = [cx, 0.004, cz]
        entity.scale = [width, 1, depth]
        entity.components.set(OpacityComponent(opacity: coverage * 0.86 / (1 + 2.6 * h)))
    }
}
