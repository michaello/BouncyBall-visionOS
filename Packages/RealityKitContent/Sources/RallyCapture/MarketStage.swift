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
    static func splats(_ url: URL, every step: Int = 1) throws -> Entity {
        typealias GS = GaussianSplatResource
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count % 56 == 0 && !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let count = data.count / 56 / step
        let capacity = (count * 56 + 15) & ~15
        let buffer = try LowLevelBuffer(descriptor: .init(capacity:capacity, sizeMultiple:16))
        buffer.replaceUnsafeMutableBytes { dst in
            if step == 1 { _ = data.copyBytes(to: dst); return }
            data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                for i in 0..<count {
                    let start = i * step * 56
                    UnsafeMutableRawBufferPointer(rebasing: dst[i*56..<(i+1)*56])
                        .copyMemory(from: UnsafeRawBufferPointer(rebasing: src[start..<start+56]))
                }
            }
        }
        buffer.bytesUsed = capacity
        func attr(_ offset: Int, _ format: MTLAttributeFormat) -> GS.BufferDescriptor {
            .init(buffer:buffer,format:format,stride:56,offset:offset)
        }
        let source = try GS.BufferResource(count:count,position:attr(0,.float3),
            scale:attr(12,.float3),rotation:attr(24,.float4),opacity:attr(40,.float),
            sphericalHarmonics:(attr(44,.float3),.zero))
        let resource = GS(source)
        resource.scaleActivation = .identity
        resource.opacityActivation = .identity
        resource.colorSpace = CGColorSpace(name:CGColorSpace.sRGB)!
        let cloud = Entity()
        cloud.name = "Temple Street cloud"
        cloud.components.set(GaussianSplatComponent(resource))
        cloud.orientation = simd_quatf(angle:.pi,axis:[1,0,0])
        cloud.position = [0.49,0,-2.47]
        return cloud
    }

    let root = Entity()
    let cloud: Entity
    let splatCount: Int
    private(set) var wet: WetRay?
    private var reflection: Entity?
    private let report: ((String,Error) -> Void)?
    private var lastEye = SIMD3<Float>.zero
    private var lastTime: Float = -1
    private var mist: [(Entity,SIMD3<Float>,Float)] = []

    init(_ directory: URL, stage: Int, shaders: URL,
         report: ((String,Error) -> Void)? = nil) async throws {
        self.report = report
        let scan = stage == 5 ? "full" : stage == 9 ? "night" : "hybrid"
        let input=directory.appendingPathComponent("scan/"+scan+".bin")
        let count = (try input.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)/56
        // Benchmark captures remain strict. On device isolate optional pass failures.
        // The paired headset accepted 239,079 splats and rejected 478,159.
        var step = report == nil ? 1 : max(1, (count+239999)/240000)
        while true {
            do {
                cloud = try Self.splats(input,every:step)
                splatCount = count / step
                break
            } catch {
                guard let report, step < 8, count >= 8 else { throw error }
                report("cloud_1_in_" + String(step), error)
                step *= 2
            }
        }
        root.addChild(cloud)
        if stage >= 8 {
            do { wet = try await WetRay(directory:shaders) }
            catch { guard let report else { throw error }; report("reflection_init",error) }
        }
        if stage >= 6 {
            do { try await pavement(directory, stage) }
            catch {
                guard let report else { throw error }
                report("pavement",error)
                wet = nil
                root.addChild(ModelEntity(mesh:.generatePlane(width:12,depth:6),
                    materials:[SimpleMaterial(color:MarketColor(white:0.16,alpha:1),isMetallic:false)]))
            }
        }
        if stage == 9 {
            do { try await neon(directory) }
            catch { guard let report else { throw error }; report("neon",error) }
        }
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
            reflection = layer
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
    private func animateMist(_ time: Float) {
        for (e,base,phase) in mist {
            let t = (time*0.33+phase).truncatingRemainder(dividingBy:1)
            e.position = base + [sin(t*5+phase)*0.15,t*1.18,cos(t*3+phase)*0.18]
            e.scale = [0.52+t*0.68,0.41+t*0.94,1]
            e.components.set(OpacityComponent(opacity:sin(t*Float.pi)))
        }
    }

    private func disableReflections(_ error: Error) {
        report?("reflection_update",error)
        wet = nil
        reflection?.removeFromParent()
        reflection = nil
    }

    @discardableResult
    func updateLive(eye: SIMD3<Float>, time: Float,
                    timing: @escaping @MainActor @Sendable (Double) -> Void) -> Bool {
        animateMist(time)
        guard let wet else { return false }
        do {
            return try wet.enqueue(eye:eye,time:time) { [weak self] result in
                switch result {
                case let .success(ms): timing(ms)
                case let .failure(error): self?.disableReflections(error)
                }
            }
        } catch {
            disableReflections(error)
            return false
        }
    }

    func update(eye: SIMD3<Float>, time: Float) async throws -> Double {
        animateMist(time)
        guard let wet, lastEye != eye || lastTime != time else { return 0 }
        do {
            let elapsed = try await wet.update(eye:eye,time:time)
            lastEye = eye
            lastTime = time
            return elapsed
        } catch {
            guard report != nil else { throw error }
            disableReflections(error)
            return 0
        }
    }
}
