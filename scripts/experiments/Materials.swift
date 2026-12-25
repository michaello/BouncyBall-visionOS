import Foundation
import RealityKit
import AppKit

@main @MainActor
struct Materials {
    typealias V = SIMD3<Float>
    static let shots: [(String,V,V,Float)] = [
        ("elevated",[3.25,2.45,3.25],[0,0.62,0],50),
        ("player",[-2.45,2.41,2.75],[0,0.88,0],42),
        ("grazing",[-3.4,1.01,1.6],[0,0.72,0],43),
        ("net",[0.64,1.12,1.65],[0,0.795,0.69],52)
    ]

    static func find(_ root: Entity, _ name: String) -> [Entity] {
        var result = [Entity]()
        if root.name.contains(name), root.components[ModelComponent.self] != nil {
            result.append(root)
        }
        for child in root.children { result += find(child,name) }
        return result
    }

    static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        #if LIGHTING || SIZE || RENDERERS || PLAYER
        let dest = URL(fileURLWithPath: CommandLine.arguments[2])
        #endif
        let capture = try Capture()
        let environment = try await StudioLight.environment()
        capture.renderer.lighting.resource = environment
        capture.renderer.lighting.intensityExponent = 1
        let table = try await Entity(contentsOf: dir.appendingPathComponent("Mapped.usdc"))
        let tops = find(table, "Top_leaf")
        precondition(tops.count == 1, "Missing or duplicate top")
        let top = tops[0]
        capture.renderer.entities.append(table)
        let bounds = top.visualBounds(relativeTo: nil)
        print("Top", bounds.extents, bounds.max)
        precondition(abs(bounds.max.y-0.76) < 0.001 && abs(bounds.extents.x-2.74) < 0.001)
        let ball = ModelEntity(mesh:.generateSphere(radius:0.02),materials:[SimpleMaterial(color:.white,roughness:0.32,isMetallic:false)])
        ball.position = [0.39,0.7802,0.30]
        capture.renderer.entities.append(ball)
        let paddle = try await Entity(contentsOf: dir.appendingPathComponent("AuthoredPaddle.usdc"))
        paddle.scale = .init(repeating:0.48)
        paddle.position = [-0.78,0.793,0.36]
        paddle.orientation = simd_quatf(angle:-0.65,axis:[0,1,0]) * simd_quatf(angle:-1.34,axis:[1,0,0])
        capture.renderer.entities.append(paddle)
        let floor = ModelEntity(mesh:.generateBox(size:[9,0.01,9]),materials:[SimpleMaterial(color:.darkGray,roughness:0.62,isMetallic:false)])
        floor.position.y = -0.005
        capture.renderer.entities.append(floor)
        let light = DirectionalLight()
        light.light.intensity = 1600
        light.look(at:[0,0.65,0],from:[1.2,3.7,2],relativeTo:nil)
        light.shadow = DirectionalLightComponent.Shadow()
        capture.renderer.entities.append(light)

        func texture(_ name: String, _ semantic: TextureResource.Semantic) async throws -> TextureResource {
            try await TextureResource(contentsOf:dir.appendingPathComponent(name+".png"),
                                      withName:name,options:.init(semantic:semantic))
        }
        let albedo = try await texture("albedo",.color)
        let rough = try await texture("roughness",.raw)
        let normals = try await texture("normal",.normal)
        let occlusion = try await texture("occlusion",.raw)
        let blue = NSColor(srgbRed:0.112,green:0.335,blue:0.522,alpha:1)
        let basic = SimpleMaterial(color:blue,roughness:0.6,isMetallic:false)
        var pbr = PhysicallyBasedMaterial()
        pbr.baseColor = .init(tint:blue)
        pbr.roughness = 0.6
        pbr.clearcoat = 0.08
        pbr.clearcoatRoughness = 0.45
        var mapped = pbr
        mapped.baseColor = .init(texture:.init(albedo))
        mapped.roughness = .init(texture:.init(rough))
        mapped.normal = .init(texture:.init(normals))
        var baked = mapped
        baked.ambientOcclusion = .init(texture:.init(occlusion))
        #if PLAYER
        var component = top.components[ModelComponent.self]!
        component.materials = [pbr]
        top.components.set(component)
        try await PlayerView.run(dest,capture,ball,paddle)
        #elseif RENDERERS
        var component = top.components[ModelComponent.self]!
        component.materials = [pbr]
        top.components.set(component)
        try await RendererTrials.run(dest,capture,table,ball,paddle,floor)
        #elseif SIZE
        try await SizeTrials.run(dest, capture, table, ball, paddle, top, baked)
        #elseif LIGHTING
        try await Lighting.run(dir, dest, capture, light, ball, top, pbr, occlusion)
        #else
        var graph = try await ShaderGraphMaterial(named:"/Root/Laminate",from:URL(fileURLWithPath:CommandLine.arguments[2]))
        try graph.setParameter(name:"Finish",value:.float(0.54))
        let variants: [(String,any Material)] = [("basic",basic),("constant",pbr),("mapped",mapped),("baked",baked),("graph",graph)]
        var results = [String:Any]()
        for (name,material) in variants {
            var component = top.components[ModelComponent.self]!
            component.materials = [material]
            top.components.set(component)
            let bound = top.components[ModelComponent.self]!.materials[0]
            var slots = [String]()
            if let m = bound as? PhysicallyBasedMaterial {
                if m.baseColor.texture?.resource === albedo { slots.append("albedo") }
                if m.roughness.texture?.resource === rough { slots.append("roughness") }
                if m.normal.texture?.resource === normals { slots.append("normal") }
                if m.ambientOcclusion.texture?.resource === occlusion { slots.append("occlusion") }
                precondition(slots.count == (name=="constant" ? 0 : name=="mapped" ? 3 : 4))
            } else if let m = bound as? ShaderGraphMaterial {
                guard case .float(let finish) = m.getParameter(name:"Finish"), finish == 0.54 else { fatalError("graph binding") }
                slots = m.parameterNames
            } else { precondition(name=="basic" && bound is SimpleMaterial) }
            print(name, type(of:bound), slots)
            var times = [String:Double]()
            for (view,position,target,lens) in shots {
                capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/lens)
                for offset:Float in [0,0.004] {
                    capture.camera.look(at:target+[offset,0,0],from:position+[offset,0,0],relativeTo:nil)
                    let label = view + (offset == 0 ? "" : "-motion")
                    _ = try await capture.render()
                    times[label] = try await capture.save(dir.appendingPathComponent(name+"-"+label+".png"))
                }
            }
            results[name] = ["type":String(describing:type(of:bound)), "bindings":slots,"milliseconds":times]
        }
        try JSONSerialization.data(withJSONObject:results,options:[.prettyPrinted,.sortedKeys]).write(to:dir.appendingPathComponent("materials.json"))
        #endif
    }
}
