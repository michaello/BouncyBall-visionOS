import Foundation
import Metal
import RealityKit
import RealityKitContent
import TableTennisPresentation
import simd

struct Frame: Decodable {
    let tick: Int
    let t: Double
    let ball, paddle: V
    let rotation: SIMD4<Float>
}
enum Invalid: Error { case input, fallback, edit }

@MainActor @main struct Trial {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { throw Invalid.input }
        let run = URL(fileURLWithPath: args[1], isDirectory: true)
        let path = URL(fileURLWithPath: args[2], isDirectory: true)
        let out = run.appendingPathComponent("realitykit")
        let court = run.appendingPathComponent("references/Court-A")
        for folder in [out,court] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let decoder = JSONDecoder()
        let scene = try decoder.decode(Venue.self, from: Data(contentsOf: path.appendingPathComponent("scene.json")))
        let frames = try Data(contentsOf: run.appendingPathComponent("rally.jsonl")).split(separator: 10).map {
            try decoder.decode(Frame.self, from: Data($0))
        }
        guard frames.count == 7200, scene.cameras.count == 3,
              frames.enumerated().allSatisfy({ $0.offset == $0.element.tick }) else { throw Invalid.input }

        var config = TableTennisPresentationConfiguration.desktopPreview
        config.tableAsset = .folding
        config.targetSurface = .hidden
        config.showsRobot = false
        let game = TableTennisSceneRenderer(configuration: config)
        guard game.diagnosticsSnapshot().assetSource == .authored,
              let player = game.rootEntity.findEntity(named: "Left Paddle") else { throw Invalid.fallback }
        let blade = try await Entity(named: "AuthoredPaddle", in: realityKitContentBundle)
        player.children.removeAll()
        player.addChild(blade)
        blade.scale *= 0.16 / blade.visualBounds(relativeTo: player).extents.x
        print("Paddle dimensions (m)",blade.visualBounds(relativeTo: player).extents)
        game.rootEntity.position.y = config.tableHeight
        // Offscreen rendering has no room probe. Keep this court rig identical in all passes.
        guard let key = game.rootEntity.findEntity(named: "Presentation Key Light"),
              let fill = game.rootEntity.findEntity(named: "Presentation Fill Light") else { throw Invalid.input }
        key.components[SpotLightComponent.self]?.intensity = 15000
        fill.components[DirectionalLightComponent.self]?.intensity = 1450
        let target = try Capture()
        target.renderer.entities.append(game.rootEntity)
        if #available(macOS 27.0, *) { target.renderer.audioListener = target.camera }
        var street: Street?
        var log = "phase,camera,tick,wall_ms,metal_allocated_bytes\n"
        var projections = "camera,x,y,z,u,v\n"
        var edits = "task,first_frame_ms\n"
        let device = MTLCreateSystemDefaultDevice()!
        print("GPU", device.name)
        for phase in ["A","B","C","D"] {
            if phase == "B" {
                let venue = try await Street(scene, path)
                target.renderer.entities.append(venue.root)
                street = venue
            }
            let dynamic = phase == "C" || phase == "D"
            street?.motion.isEnabled = dynamic
            if phase == "C" { street?.audio?.play() }
            if phase == "D" {
                // Restrict real-time light count while keeping all emissive geometry.
                for e in street!.lamps.dropFirst(2) { e.isEnabled = false }
            }
            for view in scene.cameras {
                target.camera.camera.fieldOfViewInDegrees = view.fov
                target.camera.camera.fieldOfViewOrientation = .vertical
                target.camera.look(at: view.target, from: view.eye, relativeTo: nil)
                if phase == "A" {
                    let inverse = target.camera.transformMatrix(relativeTo: nil).inverse
                    let focal = 540 / tan(target.camera.camera.fieldOfViewInDegrees * .pi / 360)
                    for world: V in [[-1.37,0.76,0.7625],[1.37,0.76,-0.7625],[0,0.9125,0],[3,2,1]] {
                        let q = inverse * SIMD4<Float>(world,1)
                        let x = 960 - focal * q.x / q.z
                        let y = 540 + focal * q.y / q.z
                        projections += "\(view.id),\(world.x),\(world.y),\(world.z),\(x),\(y)\n"
                    }
                    try projections.write(to: out.appendingPathComponent("projection.csv"), atomically: true, encoding: .utf8)
                }
                for _ in 0..<5 { _ = try await target.render() }
                for tick in stride(from: 0, to: frames.count, by: 30) {
                    let f = frames[tick]
                    let start = ProcessInfo.processInfo.systemUptime
                    game.apply(.init(time: f.t, ball: .init(position: f.ball),
                        leftPaddle: .init(position: f.paddle, orientation: f.rotation), rightPaddleVisible: false))
                    if dynamic { street?.apply(Float(f.t)) }
                    if [600,3600,6600].contains(tick) {
                        let file = "\(view.id)-\(tick/120).png"
                        let url = out.appendingPathComponent("\(phase)-\(file)")
                        _ = try await target.save(url)
                        if phase == "A" {
                            let ref = court.appendingPathComponent(file)
                            if !FileManager.default.fileExists(atPath: ref.path) {
                                try FileManager.default.copyItem(at: url, to: ref)
                            }
                        }
                    } else {
                        _ = try await target.render()
                        let ms = (ProcessInfo.processInfo.systemUptime - start) * 1_000
                        log += "\(phase),\(view.id),\(tick),\(ms),\(device.currentAllocatedSize)\n"
                    }
                }
                print("completed", phase, view.id)
                try log.write(to: out.appendingPathComponent("trace.csv"), atomically: true, encoding: .utf8)
            }
        }
        guard let street, !street.storefront.children.isEmpty, let light = street.lamps.first else { throw Invalid.edit }
        let start = ProcessInfo.processInfo.systemUptime
        street.storefront.position.y += 0.2
        _ = try await target.render()
        let next = ProcessInfo.processInfo.systemUptime
        edits += "raise_sign_20cm,\((next-start)*1000)\n"
        light.components[PointLightComponent.self]?.intensity *= 0.8
        _ = try await target.render()
        edits += "dim_light_20pct,\((ProcessInfo.processInfo.systemUptime-next)*1000)\n"
        try edits.write(to: out.appendingPathComponent("edits.csv"), atomically: true, encoding: .utf8)
    }
}
