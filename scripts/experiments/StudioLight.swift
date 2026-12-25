import CoreGraphics
import RealityKit

@MainActor
enum StudioLight {
    static func environment(hall: Bool = false) async throws -> EnvironmentResource {
        let ctx = CGContext(data:nil,width:512,height:256,bitsPerComponent:8,bytesPerRow:2048,
            space:CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red:0.28,green:0.29,blue:0.32,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:512,height:256))
        ctx.setFillColor(red:0.49,green:0.53,blue:0.59,alpha:1)
        ctx.fill(CGRect(x:0,y:120,width:512,height:136))
        ctx.setFillColor(red:1,green:0.98,blue:0.92,alpha:1)
        for x in stride(from:10,to:512,by:hall ? 64 : 220) {
            ctx.fill(CGRect(x:x,y:164,width:hall ? 18 : 90,height:hall ? 14 : 36))
        }
        return try await EnvironmentResource(equirectangular:ctx.makeImage()!,options:.init())
    }
}
