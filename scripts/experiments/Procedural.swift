import Foundation
import RealityKit
import TableTennisPresentation

@main @MainActor
struct Procedural {
    struct Part: Codable {
        let name: String
        let points: [SIMD3<Float>]
        let indices: [UInt32]
    }

    static func main() throws {
        let scene = TableTennisSceneRenderer(configuration: .init(prefersAuthoredTable: false))
        let root = scene.rootEntity
        precondition(root.findEntity(named: "Authored Table") == nil)
        var parts = [Part]()
        for name in ["Procedural Table", "Static Net"] {
            guard let item = root.findEntity(named: name), item.isEnabled else { fatalError(name) }
            for entity in item.children where entity.isEnabled {
                guard let model = entity.components[ModelComponent.self] else { fatalError(entity.name) }
                for mesh in model.mesh.contents.models {
                    for part in mesh.parts {
                        let points = part.positions.elements.map {
                            let v = root.convert(position: $0, from: entity)
                            return SIMD3<Float>(v.x, -v.z, v.y + 0.76)
                        }
                        let indices = part.triangleIndices!.elements
                        parts.append(Part(name: entity.name, points: points, indices: indices))
                    }
                }
            }
        }
        print(parts.map(\.name))
        precondition(parts.filter { $0.name == "Table Top" }.count == 1)
        try JSONEncoder().encode(parts).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
