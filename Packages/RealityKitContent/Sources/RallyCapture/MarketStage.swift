import CoreGraphics
import Foundation
import RealityKit
#if os(macOS)
import AppKit
private typealias MarketColor = NSColor
#else
import UIKit
private typealias MarketColor = UIColor
#endif
import Metal
import simd

@available(macOS 27.0, visionOS 27.0, *)
@MainActor final class MarketStage {
    static func splats(_ url: URL) throws -> Entity {
        typealias GS = GaussianSplatResource
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count % 56 == 0 && !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let capacity = (data.count + 15) & ~15
        let buffer = try LowLevelBuffer(descriptor: .init(capacity:capacity, sizeMultiple:16))
        buffer.replaceUnsafeMutableBytes { dst in data.copyBytes(to: dst) }
        buffer.bytesUsed = capacity
        func attr(_ offset: Int, _ format: MTLAttributeFormat) -> GS.BufferDescriptor {
            .init(buffer:buffer,format:format,stride:56,offset:offset)
        }
        let source = try GS.BufferResource(count:data.count/56,position:attr(0,.float3),
            scale:attr(12,.float3),rotation:attr(24,.float4),opacity:attr(40,.float),
            sphericalHarmonics:(attr(44,.float3),.zero))
        let resource = GS(source)
        resource.scaleActivation = .identity
        resource.opacityActivation = .identity
        resource.colorSpace = CGColorSpace(name:CGColorSpace.sRGB)!
        let cloud = Entity()
        cloud.components.set(GaussianSplatComponent(resource))
        cloud.orientation = simd_quatf(angle:.pi,axis:[1,0,0])
        cloud.position = [0.49,0,-2.47]
        return cloud
    }

    let root = Entity()
    let cloud: Entity
    let wet: WetRay?
    private var lastEye = SIMD3<Float>.zero
    private var lastTime: Float = -1
    private var mist: [(Entity,SIMD3<Float>,Float)] = []

    init(_ directory: URL, stage: Int, shaders: URL) async throws {
        let scan = stage == 5 ? "full" : stage == 9 ? "night" : "hybrid"
        cloud = try Self.splats(directory.appendingPathComponent("scan/"+scan+".bin"))
        root.addChild(cloud)
        wet = stage >= 8 ? try WetRay(directory:shaders) : nil
        if stage >= 6 { try await pavement(directory, stage) }
        if stage == 9 { try await neon(directory) }
    }

    private func pavement(_ directory: URL, _ stage: Int) async throws {
        let base = directory.appendingPathComponent("materials")
        let texture = try await TextureResource(contentsOf:base.appendingPathComponent(stage == 6 ? "direct.jpg" : "path.jpg"),options:.init(semantic:.color))
        let normal = try await TextureResource(contentsOf:base.appendingPathComponent("normal.jpg"),options:.init(semantic:.normal))
        let rough = try await TextureResource(contentsOf:base.appendingPathComponent("rough.jpg"),options:.init(semantic:.raw))
        var ground = MeshDescriptor(name:"Rain glazed aggregate")
        let z:Float = 2.69
        // Feather the join into the scan without changing the level playing surface.
        var vertices:[SIMD3<Float>] = [], uv:[SIMD2<Float>] = [], indices:[UInt32] = []
        for x: Float in [-6,-5,-3.65,3.65,5,6] {
            let depth:Float = -0.20*pow(max(0,abs(x)-3.65)/2.35,2)
            let n=UInt32(vertices.count)
            for a in [-z,Float(3.0)] {
                vertices.append([x,depth,a])
                uv.append([0.5+x/12,0.5+a/6])
            }
            if n>0 { indices += [n-2,n-1,n+1,n-2,n+1,n] }
        }
        ground.positions = .init(vertices)
        ground.normals = .init(Array(repeating:SIMD3<Float>(0,1,0),count:vertices.count))
        ground.primitives = .triangles(indices)
        ground.textureCoordinates = .init(uv)
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint:.white,texture:.init(texture))
        m.normal = .init(texture:.init(normal))
        m.roughness = .init(texture:.init(rough))
        m.clearcoat = 0.22
        m.clearcoatRoughness = 0.24
        m.specular = 0.22
        let mesh = try MeshResource.generate(from:[ground])
        root.addChild(ModelEntity(mesh:mesh,materials:[m]))
        var desc=UnlitMaterial.Program.Descriptor()
        desc.blendMode = .add
        let program=await UnlitMaterial.Program(descriptor:desc)
        var diffuse = UnlitMaterial(program:program)
        diffuse.color = .init(tint:.white,texture:.init(texture))
        diffuse.blending = .transparent(opacity:0.72)
        diffuse.writesDepth = false
        let bounce=ModelEntity(mesh:mesh,materials:[diffuse])
        bounce.position.y = 0.0008
        root.addChild(bounce)
        if let wet {
            var spec = UnlitMaterial(program:program)
            spec.color = .init(tint:.white,texture:.init(wet.texture))
            spec.blending = .transparent(opacity:1.0)
            spec.writesDepth=false
            let layer=ModelEntity(mesh:mesh,materials:[spec])
            layer.position.y = 0.0018
            root.addChild(layer)
        }
    }

    private func neon(_ dir: URL) async throws {
        let base = dir.appendingPathComponent("materials")
        let fog = try await TextureResource(contentsOf:base.appendingPathComponent("mist.png"),options:.init(semantic:.color))
        let colors:[SIMD3<Float>] = [[1,0.14,0.055],[0.04,0.95,1],[1,0.46,0.07],[1,0.09,0.21],[0.22,0.64,1]]
        typealias Vec = SIMD3<Float>
        func glow(_ pos:Vec, _ c:Vec, _ size:SIMD2<Float>, _ strength: Float) -> ModelEntity {
            var m = UnlitMaterial(applyPostProcessToneMap:false)
            m.color = .init(tint:MarketColor(red:CGFloat(c.x),green:CGFloat(c.y),blue:CGFloat(c.z),alpha:1),texture:.init(fog))
            m.blending = .transparent(opacity:.init(floatLiteral:strength))
            m.writesDepth = false
            m.faceCulling = .none
            let e = ModelEntity(mesh:.generatePlane(width:size.x,height:size.y),materials:[m])
            e.position = pos
            e.orientation = simd_quatf(angle:-Float.pi/2,axis:[0,1,0])
            root.addChild(e)
            return e
        }
        var textures:[TextureResource] = []
        for j in 0..<5 {
            textures.append(try await TextureResource(contentsOf:base.appendingPathComponent("sign\(j).png"),options:.init(semantic:.color)))
        }
        var dark = PhysicallyBasedMaterial()
        dark.baseColor.tint = MarketColor(white:0.12,alpha:1)
        dark.metallic = 0.56
        for i in 0..<12 {
            let side: Float = i%2 == 0 ? -1 : 1
            let j = i%5, c = colors[j]
            let x = Float(i)*2.53+1.32
            let height:Float = 2.97+Float(i%3)*0.15
            let pos = Vec(x,height,side*1.98)
            let box = ModelEntity(mesh:.generateBox(size:[0.119,1.49,0.41],cornerRadius:0.022),materials:[dark])
            box.position = pos
            root.addChild(box)
            for dy: Float in [-0.56,0.56] {
                let bracket = ModelEntity(mesh:.generateBox(size:[0.044,0.041,0.62]),materials:[dark])
                bracket.position = pos + [0,dy,side*0.49]
                root.addChild(bracket)
            }
            var m=UnlitMaterial(applyPostProcessToneMap:false)
            m.color = .init(tint:.white,texture:.init(textures[j]))
            let board = ModelEntity(mesh:.generatePlane(width:0.374,height:1.458),materials:[m])
            board.orientation = simd_quatf(angle:-Float.pi/2,axis:[0,1,0])
            board.position = pos - [0.062,0,0]
            root.addChild(board)
            _ = glow(pos-[0.075,0,0],c,[1.35,2.47],0.19)
            _ = glow(pos-[0.083,0,0],c,[2.63,3.66],0.062)
            for j in 0..<3 {
                let origin = Vec(x+0.64,1.02,1.91*side)
                let e = glow(origin,Vec(0.76,0.86,0.90),[1.12,1.54],0.126)
                mist.append((e,origin,Float(i*11+j)*0.319))
            }
        }
    }
    func update(eye: SIMD3<Float>, time: Float) throws -> Double {
        for (e,base,phase) in mist {
            let t = (time*0.33+phase).truncatingRemainder(dividingBy:1)
            e.position = base + [sin(t*5+phase)*0.15,t*1.18,cos(t*3+phase)*0.18]
            e.scale = [0.52+t*0.68,0.41+t*0.94,1]
            e.components.set(OpacityComponent(opacity:sin(t*Float.pi)))
        }
        guard let wet, lastEye != eye || lastTime != time else { return 0 }
        let elapsed = try wet.update(eye:eye,time:time)
        lastEye=eye
        lastTime=time
        return elapsed
    }
}
