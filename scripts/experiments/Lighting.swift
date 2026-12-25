import Foundation
import RealityKit

@MainActor
enum Lighting {
    static func run(_ source: URL, _ dest: URL, _ capture: Capture, _ light: DirectionalLight, _ ball: Entity,
                    _ top: Entity, _ constant: PhysicallyBasedMaterial, _ occlusion: TextureResource) async throws {
        let atlas = try await Atlas.texture(from: source.appendingPathComponent("occlusion.png"))
        let spot = Entity()
        spot.look(at:[0,0.65,0],from:[1.2,3.7,2],relativeTo:nil)
        var soft = SpotLightComponent.Shadow()
        soft.lightSize = 0.18
        soft.quality = .high
        spot.components.set(soft)
        spot.components.set(SpotLightComponent.SurroundingsLight())
        capture.renderer.entities.append(spot)
        var report = [String:Any]()
        let modes = ["default","environment","ao","atlas","dynamic","combined","advanced","fallback"]
        for (room,lux,exposure) in [("bright",Float(1700),Float(1)),("dim",300,-1.5),("hall",2300,0.4)] {
            let environment = try await StudioLight.environment(hall:room=="hall")
            for mode in modes {
                let label = room+"-"+mode
                let shadows = ["dynamic","combined","advanced"].contains(mode)
                light.light.intensity = mode == "advanced" ? lux*0.45 : lux
                light.shadow = shadows ? DirectionalLightComponent.Shadow() : nil
                spot.isEnabled = mode == "advanced"
                spot.components.set(SpotLightComponent(color:.white, intensity:lux*7, innerAngleInDegrees:22,
                                                       outerAngleInDegrees:42, attenuationRadius:7))
                capture.renderer.lighting.resource = ["default","dynamic"].contains(mode) ? nil : environment
                capture.renderer.lighting.intensityExponent = exposure
                top.components.remove(LightmapComponent.self)
                var surface = constant
                if ["ao","combined","advanced","fallback"].contains(mode) {
                    surface.ambientOcclusion = .init(texture:.init(occlusion))
                }
                var component = top.components[ModelComponent.self]!
                component.materials = [surface]
                top.components.set(component)
                if mode == "atlas" { try Atlas.install(on:top,texture:atlas) }
                if mode == "fallback" {
                    do {
                        try Atlas.install(on:top,texture:occlusion)
                        fatalError("Accepted plain 2D atlas")
                    } catch {
                        print("Fallback to AO slot",error)
                        precondition(top.components[LightmapComponent.self] == nil)
                    }
                }
                var times = [String:Double]()
                for (view,position,target,lens) in Materials.shots {
                    if mode=="fallback" && view != "player" { continue }
                    capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/lens)
                    for offset:Float in [0,0.004] {
                        capture.camera.look(at:target+[offset,0,0],from:position+[offset,0,0],relativeTo:nil)
                        let suffix = view + (offset==0 ? "" : "-motion")
                        _ = try await capture.render()
                        times[suffix] = try await capture.save(dest.appendingPathComponent(label+"-"+suffix+".png"))
                        if view=="player" && offset==0 {
                            ball.components.set(DynamicLightShadowComponent(castsShadow:false))
                            _ = try await capture.render()
                            _ = try await capture.save(dest.appendingPathComponent(label+"-empty.png"))
                            ball.components.set(DynamicLightShadowComponent(castsShadow:true))
                        }
                    }
                }
                report[label] = ["milliseconds":times,"lux":lux,"exponent":exposure,"shadow":shadows,
                                 "spot":spot.isEnabled,"atlas":top.components[LightmapComponent.self] != nil,
                                 "aoSlot":surface.ambientOcclusion.texture != nil]
                print(label,times["player"]!)
            }
        }
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys])
            .write(to:dest.appendingPathComponent("lighting.json"))
    }
}
