#if os(visionOS)
import UIKit
import RealityKit
import simd

typealias V = SIMD3<Float>
struct Venue: Decodable {
    struct View: Decodable {
        let id: String
        let eye, target: V
        let fov: Float
    }
    struct Box: Decodable {
        let id, phase: String
        let center, size, color: V
        let glow, roughness: Float
    }
    struct Light: Decodable {
        let center, color: V
        let intensity: Float
    }
    let boxes: [Box]
    let lights: [Light]
    let cameras: [View]
}

extension UIColor {
    convenience init(rgb c: V) {
        self.init(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }
}

// One mesh per material keeps the scene independent of the cost of thousands of entities.
private struct Surface: Hashable {
    let color: V
    let glow, roughness: Float
    let road, isEditable: Bool
    init(_ b: Venue.Box) {
        color = b.color
        glow = b.glow
        roughness = b.roughness
        road = b.id == "road"
        isEditable = b.id.hasPrefix("sign01-")
    }

    @MainActor func material(_ wet: TextureResource) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(rgb: color))
        m.roughness = .init(floatLiteral: roughness)
        if road {
            m.baseColor = .init(tint: .white, texture: .init(wet))
            m.clearcoat = 0.75
            m.clearcoatRoughness = 0.1
            m.emissiveColor = .init(color: .white, texture: .init(wet))
            m.emissiveIntensity = 0.5
        } else if glow > 0 {
            m.emissiveColor = .init(color: UIColor(rgb: color))
            m.emissiveIntensity = glow
        }
        return m
    }
}

private struct Batch {
    var vertices: [V] = [], normals: [V] = []
    var indices: [UInt32] = []
    var uv: [SIMD2<Float>] = []
    mutating func add(_ b: Venue.Box) {
        for axis in 0..<3 {
            for side: Float in [-1, 1] {
                var n = V.zero, u = V.zero, v = V.zero
                n[axis] = side
                u[(axis + 1) % 3] = side
                v[(axis + 2) % 3] = 1
                let i = UInt32(vertices.count)
                for corner in [n-u-v,n+u-v,n+u+v,n-u+v] {
                    let p = b.center + corner * b.size * 0.5
                    vertices.append(p)
                    normals.append(n)
                    uv.append([p.x / 20 + 0.5, 0.5 - p.z / 9])
                }
                indices += [i,i+1,i+2,i,i+2,i+3]
            }
        }
    }
    @MainActor func model(_ material: PhysicallyBasedMaterial) throws -> ModelEntity {
        var mesh = MeshDescriptor()
        mesh.positions = MeshBuffer(vertices)
        mesh.normals = MeshBuffer(normals)
        mesh.textureCoordinates = MeshBuffer(uv)
        mesh.primitives = .triangles(indices)
        return ModelEntity(mesh: try .generate(from: [mesh]), materials: [material])
    }
}

@MainActor final class Street {
    let root = Entity(), motion = Entity(), source = Entity()
    var movers: [(Venue.Box, Entity)] = []
    var lamps: [Entity] = []
    let storefront = Entity()
    var audio: AudioPlaybackController?

    init(_ scene: Venue, _ path: URL) async throws {
        let wet = try await TextureResource(contentsOf: path.appendingPathComponent("wet.png"))
        root.addChild(motion)
        root.addChild(storefront)
        let groups = Dictionary(grouping: scene.boxes.filter { $0.phase == "B" }, by: Surface.init)
        for (surface, group) in groups.sorted(by: { $0.value[0].id < $1.value[0].id }) {
            var batch = Batch()
            for b in group { batch.add(b) }
            let model = try batch.model(surface.material(wet))
            (surface.isEditable ? storefront : root).addChild(model)
        }
        for b in scene.boxes where b.phase == "C" {
            var m = Surface(b).material(wet)
            if b.id.hasPrefix("steam") { m.blending = .transparent(opacity: 0.22) }
            let entity = ModelEntity(mesh: .generateBox(size: b.size), materials: [m])
            motion.addChild(entity)
            movers.append((b,entity))
        }
        for light in scene.lights.prefix(5) {
            let e = Entity()
            e.position = light.center
            e.components.set(PointLightComponent(color: UIColor(rgb: light.color),
                intensity: light.intensity, attenuationRadius: 8))
            root.addChild(e)
            lamps.append(e)
        }
        source.position = [2,2,-3]
        source.components.set(SpatialAudioComponent())
        motion.addChild(source)
        let sample = try await AudioFileResource(contentsOf: path.appendingPathComponent("ambience.wav"),
                                                configuration: .init(shouldLoop: true))
        audio = source.prepareAudio(sample)
        print("street boxes=\(scene.boxes.count) batches=\(groups.count) dynamic=\(movers.count) lights=\(lamps.count)")
    }

    func apply(_ t: Float) {
        for (b,e) in movers {
            var p = b.center
            if b.id.hasPrefix("rain") {
                p.y = 0.1 + (p.y - 0.1 + 1000 - 7.6*t).truncatingRemainder(dividingBy: 5)
            } else if b.id.hasPrefix("steam") {
                p.y += 0.32 * sin(t + p.x)
            } else if b.id.hasPrefix("taxi") {
                p.z += 6 * sin(t * 0.42)
            }
            e.position = p
        }
    }
}
#endif
