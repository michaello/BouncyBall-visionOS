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
        let showcase = args.count == 4 && args[3] == "--showcase"
        let probe = args.count == 4 && args[3] == "--probe"
        let cinema = args.count == 4 && args[3] == "--cinema"
        let film = cinema || (args.count == 4 && args[3] == "--film")
        let evaluating = args.count == 4 && args[3] == "--eval"
        let market = args.count == 4 && args[3] == "--market"
        let preview = market || evaluating || probe || film || showcase || (args.count == 4 && args[3] == "--preview")
        guard args.count == 3 || preview else { throw Invalid.input }
        let run = URL(fileURLWithPath: args[1], isDirectory: true)
        let path = URL(fileURLWithPath: args[2], isDirectory: true)
        let out = run.appendingPathComponent(showcase ? "showcase" : preview ? "preview" : "realitykit")
        let court = run.appendingPathComponent("references/Court-A")
        for folder in [out,court] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let decoder = JSONDecoder()
        let scene = try decoder.decode(Venue.self, from: Data(contentsOf: path.appendingPathComponent("scene.json")))
        if probe {
            let district = try await Street(scene, path)
            try await Capture.lightProbe(district, into: path.appendingPathComponent("street-probe.png"))
            return
        }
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
        let blade = try await Street.installBlade(on:player)
        print("Paddle dimensions (m)",blade.visualBounds(relativeTo: player).extents)
        game.rootEntity.position.y = config.tableHeight
        // Offscreen rendering has no room probe. Keep this court rig identical in all passes.
        guard let key = game.rootEntity.findEntity(named: "Presentation Key Light"),
              let fill = game.rootEntity.findEntity(named: "Presentation Fill Light") else { throw Invalid.input }
        key.components[SpotLightComponent.self]?.intensity = 15000
        fill.components[DirectionalLightComponent.self]?.intensity = 1450
        let target = try Capture(width: cinema ? 3840 : 1920, height: cinema ? 2160 : 1080)
        target.renderer.entities.append(game.rootEntity)
        if #available(macOS 27.0, *) { target.renderer.audioListener = target.camera }
        if market {
            guard #available(macOS 27.0, *) else { throw Invalid.input }
            try await Market.run(run, path, target, game, frames)
            return
        }
        var street: Street?
        var log = "phase,camera,tick,wall_ms,metal_allocated_bytes\n"
        var projections = "camera,x,y,z,u,v\n"
        var edits = "task,first_frame_ms\n"
        let device = MTLCreateSystemDefaultDevice()!
        print("GPU", device.name)
        for phase in (preview ? ["C"] : ["A","B","C","D"]) {
            if phase == "B" || preview {
                let venue = try await Street(scene, path)
                target.renderer.entities.append(venue.root)
                try await venue.dressCourt(game.rootEntity)
                street = venue
            }
            let dynamic = phase == "C" || phase == "D"
            street?.motion.isEnabled = dynamic
            if phase == "C" && !preview { street?.audio?.play() }
            if phase == "D" {
                // Restrict real-time light count while keeping all emissive geometry.
                for e in street!.lamps.dropFirst(2) { e.isEnabled = false }
            }
            if evaluating, let street {
                try await Evaluation.run(run,target,game,street,frames)
                return
            }
            if film, let street {
                try await record(target, game, street, frames, path, run, cinema)
                return
            }
            let angles: [Venue.View] = [
                .init(id:"crosscourt",eye:[-3.2,1.33,1.54],target:[1.13,1.67,0.08],fov:49),
                .init(id:"serve",eye:[-2.55,1.32,-0.51],target:[0.38,1.32,-0.04],fov:54),
                .init(id:"alley",eye:[-4.36,1.18,0.86],target:[3,2.06,-0.22],fov:52),
                .init(id:"corner",eye:[-2.55,1.63,-2.1],target:[0.73,1.55,-0.3],fov:58),
                .init(id:"repair",eye:[1.92,1.52,1.67],target:[4.12,1.46,4.25],fov:55),
                .init(id:"stall",eye:[1.45,1.49,-1.51],target:[4.05,1.61,-4.38],fov:52)
            ]
            for view in (showcase ? angles : scene.cameras) {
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
                let ticks = showcase ? [600,3600,6600] : preview ? [3600] : Array(stride(from: 0, to: frames.count, by: 30))
                for tick in ticks {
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
        if preview { return }
        guard let street, let light = street.lamps.first else { throw Invalid.edit }
        if street.isBaked {
            // Individual signs are part of the baked atlas. Never count a no-op as an edit.
            print("Storefront time unavailable for baked atlas")
        } else {
            guard !street.storefront.children.isEmpty else { throw Invalid.edit }
            let start = ProcessInfo.processInfo.systemUptime
            street.storefront.position.y += 0.2
            _ = try await target.render()
            let next = ProcessInfo.processInfo.systemUptime
            edits += "raise_sign_20cm,\((next-start)*1000)\n"
        }
        let next = ProcessInfo.processInfo.systemUptime
        light.components[PointLightComponent.self]?.intensity *= 0.8
        _ = try await target.render()
        edits += "dim_light_20pct,\((ProcessInfo.processInfo.systemUptime-next)*1000)\n"
        try edits.write(to: out.appendingPathComponent("edits.csv"), atomically: true, encoding: .utf8)
    }

    // Native geometry, one uninterrupted camera move, every second tick of the actual rally.
    private static func record(_ capture: Capture, _ game: TableTennisSceneRenderer,
                               _ street: Street, _ frames: [Frame], _ venue: URL, _ run: URL, _ cinema: Bool) async throws {
        let pipe = Pipe()
        let encoder = Process()
        encoder.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        encoder.arguments = [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "rawvideo", "-pixel_format", "bgra", "-video_size", cinema ? "3840x2160" : "1920x1080",
            "-framerate", "60", "-i", "pipe:0", "-i", venue.appendingPathComponent("ambience.wav").path,
            "-c:v", "libx264", "-threads", "8", "-crf", "16", "-preset", "fast", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", "-t", "8",
            run.appendingPathComponent(cinema ? "Mong-Kok-4K.mp4" : "Mong-Kok.mp4").path
        ]
        encoder.standardInput = pipe
        try encoder.run()
        let stream = pipe.fileHandleForWriting
        do {
            capture.camera.camera.fieldOfViewOrientation = .vertical
            for i in 0..<480 {
                let t = Float(i)/479
                let sweep = 0.5 - 0.5*cos(t * .pi)
                let eye = V(-4.16 + 1.63*sweep, 1.19 + 0.42*sweep, 1.45 - 3.36*sweep)
                let aim = V(2.28 - 1.61*sweep, 1.88 - 0.4*sweep, 0.04 - 0.29*sweep)
                capture.camera.camera.fieldOfViewInDegrees = 50 + 6*sweep
                capture.camera.look(at: aim, from: eye, relativeTo: nil)
                let f = frames[2*i]
                game.apply(.init(time: f.t, ball: .init(position: f.ball),
                    leftPaddle: .init(position: f.paddle, orientation: f.rotation), rightPaddleVisible: false))
                street.apply(Float(f.t))
                if i == 0 {
                    for _ in 0..<6 { _ = try await capture.render() }
                }
                _ = try await capture.render()
                try stream.write(contentsOf: capture.pixels())
            }
            try stream.close()
        } catch {
            try? stream.close()
            encoder.waitUntilExit()
            throw error
        }
        encoder.waitUntilExit()
        guard encoder.terminationStatus == 0 else { throw Invalid.input }
    }
}
