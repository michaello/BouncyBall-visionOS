// Adapted from scripts/experiments/Capture.swift for the fixed 1080p trial.
import CoreGraphics
import Foundation
import ImageIO
import Metal
import RealityKit

/// Single-camera, sequential offscreen capture on a unified-memory Mac.
@MainActor
final class Capture {
    let renderer: RealityRenderer
    let camera = PerspectiveCamera()
    private let texture: MTLTexture
    private let output: RealityRenderer.CameraOutput

    init() throws {
        renderer = try RealityRenderer()
        renderer.entities.append(camera)
        renderer.activeCamera = camera
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0.015, green: 0.026, blue: 0.052, alpha: 1))
        renderer.extendedDynamicRangeOutput = false
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
            width: 1920, height: 1080, mipmapped: false)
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
        let w = texture.width, h = texture.height, stride = texture.width * 4
        let pixels = pixels()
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
        return elapsed
    }
}
