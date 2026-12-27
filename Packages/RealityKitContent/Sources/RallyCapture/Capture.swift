// Adapted from scripts/experiments/Capture.swift for the fixed 1080p trial.
import CoreGraphics
import Foundation
import ImageIO
import Metal
import RealityKit
import simd

/// Single-camera, sequential offscreen capture on a unified-memory Mac.
@MainActor
final class Capture {
    let renderer: RealityRenderer
    let camera = PerspectiveCamera()
    private let texture: MTLTexture
    private let output: RealityRenderer.CameraOutput

    init(width: Int = 1920, height: Int = 1080) throws {
        renderer = try RealityRenderer()
        renderer.entities.append(camera)
        renderer.activeCamera = camera
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0.015, green: 0.026, blue: 0.052, alpha: 1))
        renderer.extendedDynamicRangeOutput = false
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
            width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: descriptor) else {
            throw CaptureError.textureUnavailable
        }
        texture = target
        output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: target))
    }

    enum CaptureError: Error {
        case textureUnavailable, pngWriteFailed
    }

    /// Wall time through RealityKit GPU completion. Excludes readback and PNG encoding.
    func render() async throws -> Double {
        try await withCheckedThrowingContinuation { continuation in
            let start = DispatchTime.now().uptimeNanoseconds
            do {
                try renderer.updateAndRender(deltaTime: 1.0 / 90, cameraOutput: output, onComplete: { _ in
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    continuation.resume(returning: Double(elapsed) / 1_000_000)
                })
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    static let side = 80
    func patch(x: Int, y: Int) -> [UInt8] {
        let w = Self.side
        var bytes = [UInt8](repeating: 0, count: w*w*4)
        let left = x-w/2, top = y-w/2
        let u = max(0,left), v = max(0,top)
        let rw = min(texture.width,left+w)-u, rh = min(texture.height,top+w)-v
        if rw > 0 && rh > 0 {
            bytes.withUnsafeMutableBytes { dst in
                let start = dst.baseAddress!.advanced(by: ((v-top)*w + u-left)*4)
                texture.getBytes(start,bytesPerRow:w*4,from:MTLRegionMake2D(u,v,rw,rh),mipmapLevel:0)
            }
        }
        return bytes
    }

    func pixels() -> Data {
        let w = texture.width, h = texture.height, stride = texture.width * 4
        var pixels = Data(count: stride * h)
        pixels.withUnsafeMutableBytes { bytes in
            texture.getBytes(bytes.baseAddress!, bytesPerRow: stride, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        return pixels
    }

    func save(_ path: URL) async throws -> Double {
        let elapsed = try await render()
        try Self.writePNG(pixels(), texture.width, texture.height, path)
        return elapsed
    }

    static func writePNG(_ pixels: Data, _ w: Int, _ h: Int, _ path: URL) throws {
        let stride = w * 4
        let layout = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        guard let color = CGColorSpace(name: CGColorSpace.sRGB),
              let source = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: stride, space: color, bitmapInfo: layout, provider: source,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil)
        else { throw CaptureError.pngWriteFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.pngWriteFailed }
    }
}

// Capture the actual street from the center of the court, without the gear.
// Produce a lighting texture once during authoring, never a visible sky plane.
extension Capture {
    static func lightProbe(_ street: Street, into url: URL) async throws {
        let side = 768
        let shot = try Capture(width: side, height: side)
        shot.renderer.entities.append(street.root)
        street.motion.isEnabled = false
        shot.camera.position = [0,1.06,0]
        shot.camera.camera.fieldOfViewInDegrees = 90
        let axes: [V] = [[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]]
        var buffers = [[UInt8]]()
        var transforms = [simd_float3x3]()
        for axis in axes {
            let q = simd_quatf(from: [0,0,-1], to: axis)
            shot.camera.orientation = q
            for _ in 0..<4 { _ = try await shot.render() }
            buffers.append(Array(shot.pixels()))
            transforms.append(simd_float3x3(q.inverse))
        }
        let width = 2048, height = width / 2
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let phi = (0.5 - (Float(y)+0.5)/Float(height)) * Float.pi
            for x in 0..<width {
                let theta = ((Float(x)+0.5)/Float(width)-0.5) * 2 * Float.pi
                let ray = V(cos(phi)*sin(theta), sin(phi), -cos(phi)*cos(theta))
                let a = abs(ray.x), b = abs(ray.y), c = abs(ray.z)
                let face = a > b && a > c ? 0 : b > c ? 1 : 2
                let index = 2 * face + (ray[face] < 0 ? 1 : 0)
                let local = transforms[index] * ray
                let u = Int((0.5 - 0.5*local.x/local.z)*Float(side))
                let v = Int((0.5 + 0.5*local.y/local.z)*Float(side))
                let source = (min(side-1,max(0,v))*side + min(side-1,max(0,u))) * 4
                for k in 0..<3 { bytes[4*(y*width+x)+k] = buffers[index][source+k] }
            }
        }
        try writePNG(Data(bytes),width,height,url)
    }
}
