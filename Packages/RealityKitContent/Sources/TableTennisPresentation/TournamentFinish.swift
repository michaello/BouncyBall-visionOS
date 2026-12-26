import CoreGraphics
import Foundation
import RealityKit
#if os(macOS)
import AppKit
private typealias FinishColor = NSColor
#else
import UIKit
private typealias FinishColor = UIColor
#endif

/// Presentation-only details in the horizontal, metre-based table frame.
@MainActor
public enum TournamentFinish {
    private static func enamel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, metal: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: FinishColor(red:r,green:g,blue:b,alpha:1))
        m.roughness = .init(floatLiteral:0.44)
        m.metallic = .init(floatLiteral:metal)
        return m
    }

    private static let surface: PhysicallyBasedMaterial? = {
        let w = 2048, h = 1152
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
            space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = c.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        // Bake broad, diffuse studio illumination and cloth occlusion into the
        // albedo. The much narrower moving highlights come from the room probe.
        let field = CGRect(x:0,y:0,width:w,height:h)
        c.setFillColor(red:0.014,green:0.16,blue:0.36,alpha:1)
        c.fill(field)
        func wash(_ x: CGFloat,_ y: CGFloat,_ a: CGFloat,_ b: CGFloat,_ r: CGFloat,_ g: CGFloat,_ blue: CGFloat,_ alpha: CGFloat) {
            let ramp = CGGradient(colorSpace:space, colorComponents:[r,g,blue,alpha,r,g,blue,0],
                                  locations:[0,1],count:2)!
            c.saveGState()
            c.translateBy(x:x,y:y)
            c.scaleBy(x:a,y:b)
            c.drawRadialGradient(ramp,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
            c.restoreGState()
        }
        wash(560,940,1460,1120,0.03,0.46,0.88,0.67)
        wash(1770,600,860,1310,0.07,0.41,0.85,0.53)
        wash(1500,960,490,1270,0.47,0.76,1,0.29)
        wash(114,60,900,860,0,0.05,0.18,0.44)
        wash(1032,576,134,2100,0.01,0.07,0.17,0.62)
        wash(1024,576,18,2800,0,0.03,0.09,0.55)
        for y: CGFloat in [0,1152] { wash(1024,y,140,85,0,0,0.03,0.67) }
        // Occlusion close to the net and a soft transverse pool of light.
        let shade = CGGradient(colorSpace:space, colorComponents:[
            0.01,0.04,0.12,0, 0.01,0.04,0.12,0.56, 0.01,0.04,0.12,0.16, 0.01,0.04,0.12,0
        ], locations:[0,0.25,0.55,1], count:4)!
        c.drawLinearGradient(shade,start:CGPoint(x:917,y:0),end:CGPoint(x:1060,y:0),options:[])
        let highlights = CGGradient(colorSpace:space, colorComponents:[
            0.48,0.71,1,0, 0.48,0.71,1,0.18, 0.48,0.71,1,0.12, 0.48,0.71,1,0
        ], locations:[0,0.32,0.70,1], count:4)!
        c.drawLinearGradient(highlights,start:CGPoint(x:900,y:790),end:CGPoint(x:880,y:1060),options:[])
        // Keep the paint on the same surface at grazing angles.
        let xLine = CGFloat(w)*0.020/2.74, zLine = CGFloat(h)*0.020/1.525
        c.setFillColor(red:0.94,green:0.975,blue:1,alpha:0.98)
        c.fill([CGRect(x:0,y:0,width:xLine,height:1152),CGRect(x:2048-xLine,y:0,width:xLine,height:1152),
                CGRect(x:0,y:0,width:2048,height:zLine),CGRect(x:0,y:1152-zLine,width:2048,height:zLine),
                CGRect(x:0,y:574.87,width:2048,height:2.26)])
        var seed: UInt32 = 2387
        for offset in stride(from:0,to:w*h*4,by:4) {
            seed = seed &* 1664525 &+ 1013904223
            let noise = Int(seed >> 28)-7
            for i in 0..<3 { pixels[offset+i] = UInt8(clamping:Int(pixels[offset+i])+noise) }
        }
        guard let image = c.makeImage(), let map = try? TextureResource(image:image,
            options:.init(semantic:.color)) else { return nil }
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(texture:.init(map))
        m.roughness = 0.60
        m.specular = 0.10
        m.clearcoat = 0.01
        m.clearcoatRoughness = 0.48
        return m
    }()

    public static func apply(to table: Entity, in parent: Entity, height: Float) {
        guard let surface else { return }
        let details = Entity()
        details.name = "Tournament finish"
        details.position.y = height
        parent.addChild(details)
        let top = ModelEntity(mesh:.generatePlane(width:2.74,depth:1.525),materials:[surface])
        top.name = "Satin playing surface"
        top.position.y = 0.00045
        details.addChild(top)
        let frame = enamel(0.72,0.76,0.81,metal:0.34)
        let ink = enamel(0.042,0.072,0.12,metal:0.22)
        let nickel = enamel(0.79,0.85,0.90,metal:0.62)
        let teal = enamel(0.03,0.78,0.81)
        let tape = enamel(0.98,0.98,0.94)
        func coat(_ node: Entity) {
            let name = node.name
            if name.hasPrefix("Paint_") { node.isEnabled = false }
            if var model = node.components[ModelComponent.self] {
                let material: PhysicallyBasedMaterial?
                switch name {
                case "Frame_leg","Frame_lift","Frame_leg_tie","Frame_tension","Frame_truck": material = frame
                case "Band_long","Band_end","Post_tube","Frame_end_apron","Frame_side_apron": material = ink
                case "Net_tape": material = tape
                case "Frame_release","Wheel_brake": material = teal
                default: material = nil
                }
                if let material {
                    model.materials = [material]
                    node.components.set(model)
                }
            }
            for child in node.children { coat(child) }
        }
        coat(table)
        func rail(_ pos: SIMD3<Float>,_ size: SIMD3<Float>,_ material: PhysicallyBasedMaterial) {
            let part = ModelEntity(mesh:.generateBox(size:size,cornerRadius:0.001),materials:[material])
            part.position = pos
            details.addChild(part)
        }
        for side: Float in [-1,1] {
            // Recessed end apron and fasteners. Leave the rubber edge visible.
            for z: Float in [-0.57, 0.57] {
                rail([1.373*side,-0.038,z],[0.003,0.013,0.013],nickel)
                rail([1.375*side,-0.038,z],[0.002,0.006,0.006],ink)
            }
            rail([1.369*side,-0.038,0],[0.005,0.060,1.519],ink)
            rail([1.372*side,-0.060,0],[0.002,0.004,1.508],nickel)
            rail([0,-0.011,0.762*side],[2.738,0.019,0.003],ink)
            rail([1.371*side,-0.014,0],[0.003,0.016,1.524],ink)
            for corner: Float in [-1,1] {
                rail([1.368*side,-0.038,0.738*corner],[0.016,0.063,0.045],nickel)
                rail([1.373*side,-0.036,0.67*corner],[0.003,0.034,0.015],teal)
                rail([1.373*side,-0.036,0.646*corner],[0.003,0.034,0.007],teal)
                rail([1.345*corner,-0.04,0.762*side],[0.036,0.056,0.006],ink)
            }
            rail([0,-0.013,0.812*side],[0.052,0.044,0.052],ink)
            rail([0,0.075,0.916*side],[0.023,0.149,0.023],ink)
            rail([0,0.144,0.916*side],[0.024,0.010,0.024],teal)
        }
    }
}
