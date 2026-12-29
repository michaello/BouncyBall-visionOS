import RealityKit
import simd
#if os(macOS)
import AppKit
private typealias RainColor = NSColor
#else
import UIKit
private typealias RainColor = UIColor
#endif

@MainActor public final class StreetRain {
    public typealias V = SIMD3<Float>
    public let root = Entity()
    private var updates: [(Float) -> Void] = []
    public private(set) var count = 0

    /// The sign of Swift's remainder follows its dividend. Floor keeps the
    /// whole loop above the street even several minutes after startup.
    public static func position(_ initial: V, time: Float) -> V {
        let phase = initial.y - 0.1 - 7.6*time
        let y = 0.1 + (phase - 5*floor(phase/5))
        return [initial.x,y,initial.z+(initial.y-y)*0.11]
    }

    public init(drops: [(Int,V)]) throws {
        var d = MeshDescriptor()
        let points: [V] = [[0,0.5,0],[-0.5,-0.21,0],[0,-0.5,0],[0.5,-0.21,0],
                           [0,0.5,0],[0,-0.21,-0.5],[0,-0.5,0],[0,-0.21,0.5]]
        d.positions = MeshBuffer(points)
        d.primitives = .triangles([0,1,2,0,2,3,4,5,6,4,6,7])
        let mesh = try MeshResource.generate(from:[d])
        var buckets = [[(V,simd_float4x4)]](repeating:[],count:8)
        for (index,p) in drops {
            let u = Float((index*73)%97)/97
            let transform = Transform(scale:[0.002+0.002*u,0.053+u*0.076,0.002+0.002*u],
                rotation:simd_quatf(angle:0.13+0.07*u,axis:normalize(V(0.8,0,0.6))),translation:.zero)
            buckets[(p.z < 0 ? 0:4)+Int(4*u)].append((p,transform.matrix))
        }
        for (key,group) in buckets.enumerated() where !group.isEmpty {
            let c: V = key < 4 ? [0.66,0.85,1] : [1,0.75,0.84]
            var material = UnlitMaterial(applyPostProcessToneMap:false)
            material.color = .init(tint:RainColor(red:CGFloat(c.x),green:CGFloat(c.y),blue:CGFloat(c.z),alpha:1))
            material.blending = .transparent(opacity:.init(floatLiteral:0.12+0.25*(Float(key%4)+0.5)/4))
            material.faceCulling = .none
            material.writesDepth = false
            count += group.count
            if #available(macOS 26, visionOS 26, iOS 26, *),
               let data = try? LowLevelInstanceData(instanceCount:group.count),
               let instances = try? MeshInstancesComponent(mesh:mesh,instances:data) {
                let batch = ModelEntity(mesh:mesh,materials:[material])
                batch.components.set(instances)
                root.addChild(batch)
                updates.append { t in
                    data.replaceMutableTransforms { matrices in
                        for (i,drop) in group.enumerated() {
                            var m = drop.1
                            m.columns.3 = SIMD4(Self.position(drop.0,time:t),1)
                            matrices[i] = m
                        }
                    }
                }
            } else {
                for (p,transform) in group {
                    let drop = ModelEntity(mesh:mesh,materials:[material])
                    drop.transform = Transform(matrix:transform)
                    root.addChild(drop)
                    updates.append { drop.position = Self.position(p,time:$0) }
                }
            }
        }
        apply(0)
    }

    public func apply(_ time: Float) {
        for update in updates { update(time) }
    }
}
