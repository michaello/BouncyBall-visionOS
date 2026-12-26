#if os(visionOS)
import RealityKit
import UIKit
import simd

// Procedural PBR materials for the table, paddles, ball, and net.
// Textures are generated in code once and cached, so no image assets are bundled.
enum TableTennisRealisticMaterials {
    static let tabletop: PhysicallyBasedMaterial = {
        var material = PhysicallyBasedMaterial()
        let tint = UIColor(red: 0.055, green: 0.31, blue: 0.24, alpha: 1)
        if let texture = try? makeTexture(scuffedTabletopColorImage(base: tint), semantic: .color) {
            material.baseColor = .init(tint: .white, texture: .init(texture))
        } else {
            material.baseColor = .init(tint: tint)
        }
        if let roughnessTexture = try? makeTexture(tabletopRoughnessImage(), semantic: .raw) {
            material.roughness = .init(texture: .init(roughnessTexture))
        } else {
            material.roughness = 0.40
        }
        material.metallic = 0.0
        material.clearcoat = 0.35
        material.clearcoatRoughness = 0.28
        return material
    }()

    static let tableWood: PhysicallyBasedMaterial = woodMaterial(
        base: UIColor(red: 0.30, green: 0.22, blue: 0.15, alpha: 1),
        roughness: 0.68
    )

    static let netPostMetal: PhysicallyBasedMaterial = {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: 0.88, alpha: 1))
        material.roughness = 0.34
        material.metallic = 0.85
        return material
    }()

    static let netWeave: PhysicallyBasedMaterial = {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(red: 0.03, green: 0.035, blue: 0.04, alpha: 1))
        material.roughness = 0.55
        material.metallic = 0.0
        material.faceCulling = .none
        if let texture = try? makeTexture(weaveOpacityImage(), semantic: .raw) {
            material.blending = .transparent(opacity: .init(texture: .init(texture)))
            material.opacityThreshold = 0.30
        } else {
            material.blending = .transparent(opacity: 0.72)
        }
        return material
    }()

    static let ball: PhysicallyBasedMaterial = {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(red: 0.93, green: 0.92, blue: 0.89, alpha: 1))
        material.roughness = 0.32
        material.metallic = 0.0
        material.clearcoat = 0.15
        material.clearcoatRoughness = 0.50
        return material
    }()

    static func paddleRubber(color: UIColor) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let texture = try? makeTexture(wornRubberColorImage(base: color), semantic: .color) {
            material.baseColor = .init(tint: .white, texture: .init(texture))
        } else {
            material.baseColor = .init(tint: color)
        }
        if let normalTexture = rubberPimpleNormalTexture {
            material.normal = .init(texture: .init(normalTexture))
        }
        material.roughness = 0.40
        material.metallic = 0.0
        material.sheen = .init(tint: color.withAlphaComponent(0.35))
        return material
    }

    static func woodMaterial(base: UIColor, roughness: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let texture = try? makeTexture(woodGrainImage(base: base), semantic: .color) {
            material.baseColor = .init(tint: .white, texture: .init(texture))
        } else {
            material.baseColor = .init(tint: base)
        }
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = 0.0
        return material
    }

    private static let rubberPimpleNormalTexture: TextureResource? = {
        try? makeTexture(pimpleNormalImage(), semantic: .normal)
    }()

    private static func makeTexture(_ image: CGImage, semantic: TextureResource.Semantic) throws -> TextureResource {
        try TextureResource.generate(
            from: image,
            options: .init(semantic: semantic, mipmapsMode: .allocateAndGenerateAll)
        )
    }

    // Base color with soft brightness variation, for painted wood and rubber surfaces.
    private static func noiseTexture(base: UIColor, variation: CGFloat, scale: Int) -> CGImage {
        let size = 256
        return drawImage(size: size) { context in
            base.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            var state: UInt32 = 0x51D5A11
            let cell = max(1, scale)
            for y in stride(from: 0, to: size, by: cell) {
                for x in stride(from: 0, to: size, by: cell) {
                    state = state &* 1_664_525 &+ 1_013_904_223
                    let unit = CGFloat(state % 1000) / 1000.0
                    let delta = (unit - 0.5) * 2 * variation
                    base.adjustedBrightness(by: delta).setFill()
                    context.fill(CGRect(x: x, y: y, width: cell, height: cell))
                }
            }
        }
    }

    // Tabletop paint with faint scuff streaks and a few ball marks, so the
    // surface is not perfectly uniform.
    private static func scuffedTabletopColorImage(base: UIColor) -> CGImage {
        let size = 256
        let baseImage = noiseTexture(base: base, variation: 0.045, scale: 3)
        return drawImage(size: size) { context in
            context.draw(baseImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            var state: UInt32 = 0x5C0FF5
            for _ in 0..<22 {
                state = state &* 1_664_525 &+ 1_013_904_223
                let x = CGFloat(state % 256)
                state = state &* 1_664_525 &+ 1_013_904_223
                let y = CGFloat(state % 256)
                state = state &* 1_664_525 &+ 1_013_904_223
                let length = 14 + CGFloat(state % 40)
                state = state &* 1_664_525 &+ 1_013_904_223
                let angle = CGFloat(state % 628) / 100.0
                base.adjustedBrightness(by: 0.05).withAlphaComponent(0.32).setStroke()
                context.setLineWidth(1)
                context.move(to: CGPoint(x: x, y: y))
                context.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
                context.strokePath()
            }
            for _ in 0..<8 {
                state = state &* 1_664_525 &+ 1_013_904_223
                let x = CGFloat(state % 256)
                state = state &* 1_664_525 &+ 1_013_904_223
                let y = CGFloat(state % 256)
                UIColor.white.withAlphaComponent(0.05).setFill()
                context.fillEllipse(in: CGRect(x: x, y: y, width: 5, height: 5))
            }
        }
    }

    // Grayscale roughness map. Mid gray keeps the lacquer sheen, brighter
    // streaks read as dull scuffed spots under the clearcoat.
    private static func tabletopRoughnessImage() -> CGImage {
        let size = 256
        return drawImage(size: size) { context in
            UIColor(white: 0.40, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            var state: UInt32 = 0xD1FF
            for _ in 0..<22 {
                state = state &* 1_664_525 &+ 1_013_904_223
                let x = CGFloat(state % 256)
                state = state &* 1_664_525 &+ 1_013_904_223
                let y = CGFloat(state % 256)
                state = state &* 1_664_525 &+ 1_013_904_223
                let length = 14 + CGFloat(state % 40)
                state = state &* 1_664_525 &+ 1_013_904_223
                let angle = CGFloat(state % 628) / 100.0
                UIColor(white: 0.72, alpha: 0.8).setStroke()
                context.setLineWidth(2)
                context.move(to: CGPoint(x: x, y: y))
                context.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
                context.strokePath()
            }
        }
    }

    // Rubber base color with a lighter worn zone in the middle, where the ball
    // strikes most on a real paddle.
    private static func wornRubberColorImage(base: UIColor) -> CGImage {
        let size = 256
        let baseImage = noiseTexture(base: base, variation: 0.03, scale: 2)
        return drawImage(size: size) { context in
            context.draw(baseImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            for step in 0..<5 {
                let inset = CGFloat(48 + step * 14)
                base.adjustedBrightness(by: 0.06).withAlphaComponent(0.10).setFill()
                context.fillEllipse(in: CGRect(x: inset, y: inset, width: 256 - inset * 2, height: 256 - inset * 2))
            }
        }
    }

    private static func woodGrainImage(base: UIColor) -> CGImage {
        let size = 256
        return drawImage(size: size) { context in
            base.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            var state: UInt32 = 0xB0A710
            for column in 0..<size {
                let wave = sin(Double(column) * 0.19) * 0.5 + sin(Double(column) * 0.045) * 0.5
                state = state &* 1_664_525 &+ 1_013_904_223
                let jitter = (Double(state % 1000) / 1000.0 - 0.5) * 0.35
                let delta = CGFloat((wave + jitter) * 0.055)
                base.adjustedBrightness(by: delta).setFill()
                context.fill(CGRect(x: column, y: 0, width: 1, height: size))
            }
        }
    }

    // Grayscale opacity mask with a diamond net pattern. White = cord, black = hole.
    private static func weaveOpacityImage() -> CGImage {
        let size = 256
        let pitch = 16
        let cord = 5
        return drawImage(size: size) { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            UIColor.white.setStroke()
            context.setLineWidth(CGFloat(cord))
            for offset in stride(from: -size, to: size * 2, by: pitch) {
                context.move(to: CGPoint(x: offset, y: 0))
                context.addLine(to: CGPoint(x: offset + size, y: size))
                context.move(to: CGPoint(x: offset + size, y: 0))
                context.addLine(to: CGPoint(x: offset, y: size))
            }
            context.strokePath()
        }
    }

    // Normal map for the rubber pimple grid, built from a dot height field.
    private static func pimpleNormalImage() -> CGImage {
        let size = 256
        let pitch = 12
        let radius = 4.0
        var height = [Double](repeating: 0, count: size * size)
        for centerY in stride(from: pitch / 2, to: size, by: pitch) {
            for centerX in stride(from: pitch / 2, to: size, by: pitch) {
                for y in max(0, centerY - 5)...min(size - 1, centerY + 5) {
                    for x in max(0, centerX - 5)...min(size - 1, centerX + 5) {
                        let dx = Double(x - centerX)
                        let dy = Double(y - centerY)
                        let distance = (dx * dx + dy * dy).squareRoot()
                        if distance < radius {
                            let dome = cos(distance / radius * .pi / 2)
                            height[y * size + x] = max(height[y * size + x], dome)
                        }
                    }
                }
            }
        }
        return drawImage(size: size) { context in
            for y in 0..<size {
                for x in 0..<size {
                    let left = height[y * size + max(0, x - 1)]
                    let right = height[y * size + min(size - 1, x + 1)]
                    let down = height[max(0, y - 1) * size + x]
                    let up = height[min(size - 1, y + 1) * size + x]
                    var normal = SIMD3<Double>((left - right) * 1.6, (down - up) * 1.6, 1)
                    normal = normal / (normal.x * normal.x + normal.y * normal.y + normal.z * normal.z).squareRoot()
                    UIColor(
                        red: CGFloat(normal.x * 0.5 + 0.5),
                        green: CGFloat(normal.y * 0.5 + 0.5),
                        blue: CGFloat(normal.z * 0.5 + 0.5),
                        alpha: 1
                    ).setFill()
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    private static func drawImage(size: Int, draw: (CGContext) -> Void) -> CGImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { rendererContext in
            draw(rendererContext.cgContext)
        }.cgImage!
    }
}

private extension UIColor {
    func adjustedBrightness(by delta: CGFloat) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return UIColor(
            red: min(1, max(0, red + delta)),
            green: min(1, max(0, green + delta)),
            blue: min(1, max(0, blue + delta)),
            alpha: alpha
        )
    }
}
#endif
