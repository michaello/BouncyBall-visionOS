import Foundation
import Metal
import RealityKit
import simd

/// One reflected ray per pavement texel. The acceleration structure holds
/// occluding geometry and light proxies, since splats have no triangle surface.
@available(macOS 27.0, visionOS 27.0, *)
@MainActor final class WetRay {
    let texture: TextureResource
    private let map: LowLevelTexture
    private let queue: any MTLCommandQueue
    private let scene: any MTLAccelerationStructure
    private let panels: any MTLBuffer
    private let bounce: any MTLTexture
    private let trace, filter: any MTLComputePipelineState
    private let triangleCount: Int
    private var lastGPU = 0.0
    #if os(visionOS)
    private static let width = 512, height = 256
    #else
    private static let width = 1024, height = 512
    #endif
    private enum Fault: Error { case unavailable, allocation, kernels, command, output }

    private(set) var inFlight = false

    init(directory: URL) async throws {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsRaytracing,
              let queue = device.makeCommandQueue() else { throw Fault.unavailable }
        self.queue = queue
        let source = try String(contentsOf: directory.appendingPathComponent("Wet.metal"), encoding: .utf8)
        let library = try await device.makeLibrary(source: source, options: nil)
        guard let ray = library.makeFunction(name: "streetRays"),
              let blur = library.makeFunction(name: "filterStreet") else { throw Fault.kernels }
        trace = try await device.makeComputePipelineState(function: ray)
        filter = try await device.makeComputePipelineState(function: blur)
        let proxies = Self.geometry()
        triangleCount = proxies.positions.count / 3
        guard let vertices = proxies.positions.withUnsafeBytes({ ptr in
            device.makeBuffer(bytes: ptr.baseAddress!, length: ptr.count, options: .storageModeShared)
        }), let panels = proxies.pigments.withUnsafeBytes({ ptr in
            device.makeBuffer(bytes: ptr.baseAddress!, length: ptr.count, options: .storageModeShared)
        }) else { throw Fault.allocation }
        self.panels = panels
        let geometry = MTLAccelerationStructureTriangleGeometryDescriptor()
        geometry.vertexBuffer = vertices
        geometry.vertexStride = MemoryLayout<SIMD3<Float>>.stride
        geometry.vertexFormat = .float3
        geometry.triangleCount = triangleCount
        let descriptor = MTLPrimitiveAccelerationStructureDescriptor()
        descriptor.geometryDescriptors = [geometry]
        let sizes = device.accelerationStructureSizes(descriptor: descriptor)
        guard let structure = device.makeAccelerationStructure(size: sizes.accelerationStructureSize),
              let scratch = device.makeBuffer(length: max(sizes.buildScratchBufferSize, 16), options: .storageModePrivate),
              let cb = queue.makeCommandBuffer(),
              let builder = cb.makeAccelerationStructureCommandEncoder() else { throw Fault.allocation }
        builder.build(accelerationStructure: structure, descriptor: descriptor, scratchBuffer: scratch, scratchBufferOffset: 0)
        builder.endEncoding()
        _ = try await Self.submit(cb)
        scene = structure
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Self.width,
                                                           height: Self.height, mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.shaderRead,.shaderWrite]
        guard let raw = device.makeTexture(descriptor: desc) else { throw Fault.allocation }
        bounce = raw
        let low = try LowLevelTexture(descriptor:.init(pixelFormat:.rgba16Float,
            width:Self.width,height:Self.height,textureUsage:[.shaderRead,.shaderWrite]))
        map=low
        texture = try await TextureResource(from:low)
    }

    private func encode(eye: SIMD3<Float>, time: Float) throws -> any MTLCommandBuffer {
        guard let cb = queue.makeCommandBuffer() else { throw Fault.command }
        let target = map.replace(using:cb)
        let grid = MTLSize(width: Self.width,height: Self.height,depth: 1)
        let tile = MTLSize(width: 16,height: 8,depth: 1)
        guard let rays = cb.makeComputeCommandEncoder() else { throw Fault.command }
        rays.setComputePipelineState(trace)
        rays.setAccelerationStructure(scene, bufferIndex: 0)
        rays.setBuffer(panels, offset: 0, index: 1)
        var camera = SIMD4<Float>(eye,time)
        rays.setBytes(&camera, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
        rays.setTexture(bounce, index: 0)
        rays.dispatchThreads(grid, threadsPerThreadgroup: tile)
        rays.endEncoding()
        guard let resolve = cb.makeComputeCommandEncoder() else { throw Fault.command }
        resolve.setComputePipelineState(filter)
        resolve.setTexture(bounce, index: 0)
        resolve.setTexture(target, index: 1)
        resolve.dispatchThreads(grid, threadsPerThreadgroup: tile)
        resolve.endEncoding()
        return cb
    }

    private nonisolated static func result(_ cb: any MTLCommandBuffer) -> Result<Double,Error> {
        if let error = cb.error { return .failure(error) }
        guard cb.status == .completed else { return .failure(Fault.command) }
        return .success((cb.gpuEndTime-cb.gpuStartTime)*1000)
    }

    /// Live rendering shares one intermediate texture. While the GPU owns it,
    /// keep the previous reflection and skip the refresh instead of queuing work.
    func enqueue(eye: SIMD3<Float>, time: Float,
                 completed: @escaping @MainActor @Sendable (Result<Double,Error>) -> Void) throws -> Bool {
        guard !inFlight else { return false }
        let cb = try encode(eye:eye,time:time)
        inFlight = true
        cb.addCompletedHandler { [weak self] buffer in
            let timing = Self.result(buffer)
            Task { @MainActor in
                self?.inFlight = false
                if case let .success(ms) = timing { self?.lastGPU = ms }
                completed(timing)
            }
        }
        cb.commit()
        return true
    }

    // Warm-up and deterministic captures need a complete texture. Suspending
    // releases the main actor while Metal finishes building or rendering.
    func update(eye: SIMD3<Float>, time: Float) async throws -> Double {
        guard !inFlight else { throw Fault.command }
        inFlight = true
        defer { inFlight = false }
        lastGPU = try await Self.submit(encode(eye:eye,time:time))
        return lastGPU
    }

    private static func submit(_ cb: any MTLCommandBuffer) async throws -> Double {
        try await withCheckedThrowingContinuation { resume in
            cb.addCompletedHandler { buffer in resume.resume(with:Self.result(buffer)) }
            cb.commit()
        }
    }

    /// Read back the actual emission texture only on demand, outside measured frames.
    func diagnostics() async throws -> String {
        guard !inFlight else { throw Fault.command }
        let w = Self.width, h = Self.height
        guard let memory = queue.device.makeBuffer(length:w*h*8,options:.storageModeShared),
              let cb=queue.makeCommandBuffer(), let blit=cb.makeBlitCommandEncoder() else { throw Fault.command }
        blit.copy(from:map.read(),sourceSlice:0,sourceLevel:0,sourceOrigin:.init(x:0,y:0,z:0),
                  sourceSize:.init(width:w,height:h,depth:1),to:memory,destinationOffset:0,
                  destinationBytesPerRow:w*8,destinationBytesPerImage:w*h*8)
        blit.endEncoding()
        _ = try await Self.submit(cb)
        let data = memory.contents().bindMemory(to: SIMD4<Float16>.self, capacity: w*h)
        var lit = 0, peak: Float = 0, mass: Double = 0, moment: Double = 0
        for i in 0..<(w*h) {
            let pixel = data[i]
            let value = Float(max(pixel.x,pixel.y,pixel.z))
            guard value.isFinite && pixel.w == 1 else { throw Fault.output }
            if value > 0.001 { lit += 1 }
            peak = max(peak,value)
            mass += Double(value)
            moment += Double(value)*Double(i % w)
        }
        guard lit > 0 else { throw Fault.output }
        return "wet triangles=\(triangleCount) rays=\(w*h) lit=\(lit) peak=\(peak) brightness=\(mass/Double(w*h)) centroidX=\(moment/mass) gpu_ms=\(lastGPU)"
    }

    private struct Proxies {
        typealias V = SIMD3<Float>
        var positions: [V] = []
        var pigments: [SIMD4<Float>] = []
        mutating func panel(_ center: V, _ u: V, _ v: V, _ color: V = .zero, style: Float = 0) {
            let a = center - (u+v)*0.5
            positions += [a,a+u,a+v, a+u+v,a+v,a+u]
            pigments.append(SIMD4<Float>(color,style))
        }
        mutating func box(_ center: V, _ extent: V) {
            let x = V(extent.x,0,0), y = V(0,extent.y,0), z = V(0,0,extent.z)
            for s: Float in [-0.5,0.5] {
                panel(center+x*s,y,z)
                panel(center+y*s,x,z)
                panel(center+z*s,x,y)
            }
        }
    }

    private static func geometry() -> Proxies {
        var g = Proxies()
        g.box([0,0.741,0],[2.74,0.038,1.525])
        for x: Float in [-0.91,0.91] {
            for z: Float in [-0.56,0.56] { g.box([x,0.36,z],[0.048,0.72,0.048]) }
        }
        let crimson: SIMD3<Float> = [4.7,0.11,0.043]
        let amber: SIMD3<Float> = [3.9,1.29,0.18]
        let jade: SIMD3<Float> = [0.082,1.92,1.24]
        let tungsten: SIMD3<Float> = [3.4,2.46,1.08]
        let palette = [crimson,tungsten,amber,crimson,jade,amber,tungsten]
        for z: Float in [-1,1] {
            for i in 0..<7 {
                let x = Float(i-2)*2.24 + z*0.29
                let s = max(0,min(1,(4-x)/4.8))
                let offset:Float = z > 0 ? 1.51*s*s*(3-2*s) : 0
                let hue = palette[(i+(z>0 ? 2 : 0)) % palette.count]
                let high = Float((i*7)%3)*0.23
                // Dark counters and uprights block light from stalls behind them.
                g.box([x,0.44,z*2.99+offset],[1.69,0.88,0.41])
                g.box([x+0.82,1.21,z*2.86+offset],[0.046,2.42,0.055])
                g.panel([x,2.64+high,z*3.05+offset],[1.97,0,0],[0,0.55,0],hue,style: 1)
                g.panel([x,2.27+high,z*2.83+offset],[1.63,0,0],[0,0.069,0],tungsten)
                g.panel([x,1.42,z*3.39+offset],[1.78,0,0],[0,0.98,0],hue*0.22,style: 1)
                if i % 2 == 0 {
                    g.panel([x+0.71,3.12,z*2.54+offset],[0,0,0.55],[0,1.76,0],hue,style: 2)
                    g.panel([x+0.71,3.12,z*2.265+offset],[0.18,0,0],[0,1.76,0],hue*0.71,style: 2)
                }
            }
        }
        return g
    }
}
