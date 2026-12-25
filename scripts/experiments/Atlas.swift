import CoreGraphics
import Foundation
import ImageIO
import RealityKit

@available(macOS 27.0, *)
@MainActor
enum Atlas {
    enum Failure: Error { case missingMesh, invalidBinding, invalidImage }

    static func texture(from url: URL) async throws -> TextureResource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.invalidImage }
        return try await texture(image: image)
    }

    // AO is linear scalar data. Preserve the red channel and image row order
    // for Metal, with a single 2D array slice even for one atlas.
    static func texture(image: CGImage) async throws -> TextureResource {
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: 4*w, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.invalidImage }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.invalidImage }
        let red = Data((0..<(w*h)).map { pixels[$0 * 4] })
        return try await TextureResource(dimensions: .dimensions(width: w, height: h, length: 1),
            format: .raw(pixelFormat: .r8Unorm),
            contents: .init(mipmapLevels: [.mip(slices: [.slice(data: red, bytesPerRow: w)])]))
    }

    static func install(on top: Entity, texture: TextureResource) throws {
        guard let model = top.components[ModelComponent.self] else { throw Failure.missingMesh }
        let count = model.mesh.contents.models.reduce(0) { $0 + $1.parts.count }
        var reference = LightmapResource.AtlasReference()
        reference.atlasTextureIndex = 0
        reference.atlasTextureSlice = 0
        reference.uvOffset = .zero
        reference.uvScale = .one
        let part = try LightmapResource.MeshPartLightmapDescriptor(
            bakeDescriptor: .ambientOcclusion(.init(sourceAtlasReference: reference)))
        let entity = try LightmapResource.EntityLightmapDescriptor(perPartData: Array(repeating:part,count:count))
        let resource = try LightmapResource(atlasTextures:[texture],perEntityData:[entity])
        var component = LightmapComponent(resource:resource)
        component.entityIndexInLightmapResource = [top:0]
        top.components.set(component)
        guard let bound = top.components[LightmapComponent.self],
              bound.lightmap.bakeTypes.contains(.ambientOcclusion),
              bound.entityIndexInLightmapResource[top] == 0 else { throw Failure.invalidBinding }
    }
}
