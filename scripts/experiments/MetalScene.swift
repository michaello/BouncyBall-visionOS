import AppKit
import ImageIO
import Metal
import RealityKit
import simd

/// Offscreen Metal comparator. Only the asset extraction step uses RealityKit.
/// One indexed draw per root, with the live root transform sampled each frame.
@MainActor
final class MetalScene {
    private typealias V = SIMD3<Float>
    private typealias M = simd_float4x4
    private struct Vertex {
        var p, n: V
        var colorMetal: SIMD4<Float>
        var roughness: Float
    }
    private struct Batch {
        let root: Entity
        let vertices, indices: MTLBuffer
        let count: Int
    }
    private enum Failure: Error { case unavailable, badMesh(String), unsupportedMaterial(String), encoding, image }
    private let queue: MTLCommandQueue
    private let color, depth, shadow: MTLTexture
    private let shade, caster: MTLRenderPipelineState
    private let test: MTLDepthStencilState
    private var batches: [Batch] = []

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float3 p, n; float4 colorMetal; float roughness; };
    struct Uniform { float4x4 camera, world, light; float4 eye; };
    struct Pixel {
        float4 clip [[position]];
        float4 shadow;
        float3 normal, view;
        float4 colorMetal;
        float roughness;
    };
    vertex float4 shadowMain(uint id [[vertex_id]], device const Vertex *v [[buffer(0)]],
                             constant Uniform &u [[buffer(1)]]) {
        return u.light * u.world * float4(v[id].p,1);
    }
    vertex Pixel mainVS(uint id [[vertex_id]], device const Vertex *v [[buffer(0)]],
                        constant Uniform &u [[buffer(1)]]) {
        Vertex a = v[id];
        float4 p = u.world * float4(a.p,1);
        return Pixel{u.camera*p, u.light*p, normalize((u.world*float4(a.n,0)).xyz),
                     u.eye.xyz-p.xyz, a.colorMetal, a.roughness};
    }
    fragment float4 mainFS(Pixel p [[stage_in]], depth2d<float> shadow [[texture(0)]]) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, compare_func::less_equal);
        float2 uv = p.shadow.xy*float2(0.5,-0.5)+0.5;
        float3 N = normalize(p.normal), V = normalize(p.view), L = normalize(float3(1.2,3.05,2));
        float3 H = normalize(V+L);
        float nl = saturate(dot(N,L)), nh = saturate(dot(N,H));
        float vis = all(uv >= 0.0f) && all(uv <= 1.0f) && p.shadow.z > 0.0f && p.shadow.z < 1.0f
            ? shadow.sample_compare(s,uv,p.shadow.z-0.00036) : 1.0f;
        float rough = max(0.07f,p.roughness);
        float gloss = pow(nh, max(2.f, 2.f/(rough*rough)-2.f));
        float3 base = p.colorMetal.xyz;
        float3 spec = mix(float3(0.04),base,p.colorMetal.w);
        float3 ambient = float3(0.26,0.29,0.34)*(0.75+0.25*N.y);
        float3 result = base*ambient + vis*nl*(base*(1-p.colorMetal.w)+spec*gloss);
        return float4(result,1);
    }
    """

    init(entities: [Entity], ball: Entity, paddle: Entity) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue(),
              entities.contains(where: { $0 === ball }), entities.contains(where: { $0 === paddle })
        else { throw Failure.unavailable }
        self.queue = queue
        func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
            descriptor.storageMode = format == .depth32Float ? .private : .shared
            descriptor.usage = [.renderTarget,.shaderRead]
            guard let result = gpu.makeTexture(descriptor:descriptor) else { throw Failure.unavailable }
            return result
        }
        color = try texture(.bgra8Unorm_srgb,720,540)
        depth = try texture(.depth32Float,720,540)
        shadow = try texture(.depth32Float,2048,2048)
        let library = try gpu.makeLibrary(source:Self.shader,options:nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.vertexFunction = library.makeFunction(name:"shadowMain")
        caster = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
        descriptor.vertexFunction = library.makeFunction(name:"mainVS")
        descriptor.fragmentFunction = library.makeFunction(name:"mainFS")
        shade = try gpu.makeRenderPipelineState(descriptor:descriptor)
        let z = MTLDepthStencilDescriptor()
        z.depthCompareFunction = .less
        z.isDepthWriteEnabled = true
        guard let test = gpu.makeDepthStencilState(descriptor:z) else { throw Failure.unavailable }
        self.test = test
        print("Metal device",gpu.name)
        for (index, root) in entities.enumerated() {
            var vertices = [Vertex]()
            var indices = [UInt32]()
            func append(_ entity: Entity) throws {
                guard entity.isEnabled else { return }
                if let model = entity.components[ModelComponent.self] {
                    let contents = model.mesh.contents
                    for instance in contents.instances {
                        guard let geometry = contents.models.first(where: { $0.id == instance.model })
                        else { throw Failure.badMesh(entity.name) }
                        let local = entity.transformMatrix(relativeTo:root) * instance.transform
                        let normal = local.inverse.transpose
                        for part in geometry.parts {
                            guard let tris = part.triangleIndices?.elements,
                                  let normals = part.normals?.elements,
                                  model.materials.indices.contains(part.materialIndex)
                            else { throw Failure.badMesh(entity.name) }
                            let source = model.materials[part.materialIndex]
                            let tint: NSColor
                            let roughness: Float
                            let metallic: Float
                            if let m = source as? PhysicallyBasedMaterial {
                                if m.baseColor.texture != nil && entity.name.contains("Top_leaf") {
                                    // Texture mean from maps.py, without fine grain or normal mapping.
                                    tint = NSColor(srgbRed:0.112,green:0.335,blue:0.522,alpha:1)
                                } else { tint = m.baseColor.tint }
                                roughness = m.roughness.texture == nil ? m.roughness.scale : 0.60
                                metallic = m.metallic.scale
                            } else if let m = source as? SimpleMaterial {
                                tint = m.color.tint
                                guard case .float(let r) = m.roughness, case .float(let k) = m.metallic
                                else { throw Failure.unsupportedMaterial(entity.name) }
                                roughness = r
                                metallic = k
                            } else { throw Failure.unsupportedMaterial(entity.name) }
                            guard let c = tint.usingColorSpace(.sRGB)
                            else { throw Failure.unsupportedMaterial(entity.name) }
                            func linear(_ n: CGFloat) -> Float {
                                Float(n <= 0.04045 ? n / 12.92 : pow((n+0.055)/1.055,2.4))
                            }
                            let color = SIMD4(linear(c.redComponent),linear(c.greenComponent),linear(c.blueComponent),metallic)
                            let positions = part.positions.elements
                            guard positions.count == normals.count, tris.count % 3 == 0,
                                  tris.allSatisfy({ Int($0) < positions.count }) else { throw Failure.badMesh(entity.name) }
                            let base = UInt32(vertices.count)
                            for (p,n) in zip(positions,normals) {
                                let q = local * SIMD4(p,1)
                                let t = normal * SIMD4(n,0)
                                vertices.append(Vertex(p:V(q.x,q.y,q.z),n:normalize(V(t.x,t.y,t.z)),
                                                       colorMetal:color,roughness:roughness))
                            }
                            indices += tris.map { base + $0 }
                        }
                    }
                }
                for child in entity.children { try append(child) }
            }
            try append(root)
            guard !indices.isEmpty, let vb = gpu.makeBuffer(bytes:vertices,length:MemoryLayout<Vertex>.stride*vertices.count),
                  let ib = gpu.makeBuffer(bytes:indices,length:MemoryLayout<UInt32>.stride*indices.count)
            else { throw Failure.badMesh(root.name) }
            batches.append(Batch(root:root,vertices:vb,indices:ib,count:indices.count))
            print("Metal root",index,root === ball ? "ball" : root === paddle ? "paddle" : root.name,
                  "vertices",vertices.count,"triangles",indices.count/3)
        }
    }

    private static func view(_ eye: V, _ target: V) -> M {
        let z = normalize(eye-target), x = normalize(cross(V(0,1,0),z)), y = cross(z,x)
        return M(rows:[SIMD4(x,-dot(x,eye)),SIMD4(y,-dot(y,eye)),SIMD4(z,-dot(z,eye)),[0,0,0,1]])
    }

    func render(eye: SIMD3<Float>, target: SIMD3<Float>, lens: Float, output: URL?) throws -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        let z: Float = 50 / (0.01 - 50)
        let projection = M(rows:[[lens/18,0,0,0],[0,lens/13.5,0,0],[0,0,z,z*0.01],[0,0,-1,0]])
        let camera = projection * Self.view(eye,target)
        let ortho = M(rows:[[0.33,0,0,0],[0,0.33,0,0],[0,0,-0.1,0],[0,0,0,1]])
        let light = ortho * Self.view([1.2,3.7,2],[0,0.65,0])
        guard let buffer = queue.makeCommandBuffer() else { throw Failure.encoding }
        for isShadow in [true,false] {
            let pass = MTLRenderPassDescriptor()
            pass.depthAttachment.texture = isShadow ? shadow : depth
            pass.depthAttachment.clearDepth = 1
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = isShadow ? .store : .dontCare
            if !isShadow {
                pass.colorAttachments[0].texture = color
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,1)
                pass.colorAttachments[0].storeAction = .store
            }
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor:pass) else { throw Failure.encoding }
            encoder.setRenderPipelineState(isShadow ? caster : shade)
            encoder.setDepthStencilState(test)
            if !isShadow { encoder.setFragmentTexture(shadow,index:0) }
            for batch in batches where batch.root.isEnabled {
                var params = (camera,batch.root.transformMatrix(relativeTo:nil),light,SIMD4(eye,1))
                encoder.setVertexBuffer(batch.vertices,offset:0,index:0)
                encoder.setVertexBytes(&params,length:MemoryLayout.size(ofValue:params),index:1)
                encoder.drawIndexedPrimitives(type:.triangle,indexCount:batch.count,indexType:.uint32,
                                              indexBuffer:batch.indices,indexBufferOffset:0)
            }
            encoder.endEncoding()
        }
        buffer.commit()
        buffer.waitUntilCompleted()
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
        if let error = buffer.error { throw error }
        if let output { try write(output) }
        return elapsed
    }

    private func write(_ url: URL) throws {
        let row = color.width*4
        var bytes = Data(count:row*color.height)
        bytes.withUnsafeMutableBytes {
            color.getBytes($0.baseAddress!,bytesPerRow:row,from:MTLRegionMake2D(0,0,color.width,color.height),mipmapLevel:0)
        }
        guard let profile = CGColorSpace(name:CGColorSpace.sRGB), let data = CGDataProvider(data:bytes as CFData),
              let image = CGImage(width:color.width,height:color.height,bitsPerComponent:8,bitsPerPixel:32,
                bytesPerRow:row,space:profile,bitmapInfo:.byteOrder32Little.union(.init(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue)),
                provider:data,decode:nil,shouldInterpolate:false,intent:.defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)
        else { throw Failure.image }
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure.image }
    }
}
