import CoreGraphics
import Foundation
import RealityKit
import TableTennisPresentation
import Metal
import simd

@available(macOS 27.0, *)
@MainActor enum Market {
    static func run(_ root: URL, _ path: URL, _ target: Capture, _ game: TableTennisSceneRenderer,
                    _ frames: [Frame]) async throws {
        let env=ProcessInfo.processInfo.environment
        let stage=Int(env["HK_STAGE"] ?? "9") ?? 9
        let mode=env["HK_PASS"] ?? "review"
        let service=try JSONDecoder().decode(Venue.self,from:Data(contentsOf:path.appendingPathComponent("scene.json")))
        let street=try await Street(service,path,market:stage>4)
        try await street.dressCourt(game.rootEntity)
        let folder=root.appendingPathComponent("hk0\(stage)")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let shaders=path.deletingLastPathComponent().appendingPathComponent("market")
        let market=stage == 4 ? nil : try await MarketStage(root,stage:stage,shaders:shaders)
        var sub:EventSubscription?
        if let market {
            target.renderer.entities.append(market.root)
            for lamp in street.lamps { market.root.addChild(lamp) }
            if stage==9, let rain = street.rain { market.root.addChild(rain.root) }
            sub=target.renderer.subscribe(to:GaussianSplatEvents.RenderingChanged.self,on:market.cloud) { event in
                print("Quality",event.renderingStatus,event.isRenderingLimited)
            }
        } else { target.renderer.entities.append(street.root) }
        defer { sub?.cancel() }
        target.camera.camera.fieldOfViewOrientation = .vertical
        func position(_ name:String,_ eye:V,_ at:V,_ fov:Float) {
            target.camera.camera.fieldOfViewInDegrees = fov
            target.camera.look(at:at,from:eye,relativeTo:nil)
        }
        func apply(_ tick:Int) async throws -> Double {
            let f=frames[tick]
            game.apply(.init(time:f.t,ball:.init(position:f.ball),leftPaddle:.init(position:f.paddle,orientation:f.rotation),rightPaddleVisible:false))
            if stage==9 || stage==4 { street.apply(Float(f.t)) }
            return try await market?.update(eye:target.camera.position,time:Float(f.t)) ?? 0
        }
        func settle(_ tick:Int) async throws {
            _ = try await apply(tick)
            for _ in 0..<7 { _ = try await target.render() }
        }
        if mode=="film" {
            let encoder=Process(),pipe=Pipe()
            encoder.executableURL=URL(fileURLWithPath:"/usr/bin/env")
            encoder.arguments=["ffmpeg","-hide_banner","-loglevel","error","-y","-f","rawvideo","-pixel_format","bgra","-video_size","1920x1080","-framerate","60","-i","pipe:0","-i",path.appendingPathComponent("ambience.wav").path,"-c:v","libx264","-threads","5","-crf","15","-preset","fast","-pix_fmt","yuv420p","-c:a","aac","-b:a","160k","-movflags","+faststart","-t","8",folder.appendingPathComponent("rally.mp4").path]
            encoder.standardInput=pipe
            try encoder.run()
            let stream=pipe.fileHandleForWriting
            do {
                for i in 0..<480 {
                    let alpha=0.5-0.5*cos(Float.pi*Float(i)/479)
                    let eye=V(-3.92+1.47*alpha,1.35+0.32*alpha,1.21-2.31*alpha)
                    position("track",eye,[1.6,1.69,-0.23+0.46*alpha],56)
                    if i==0 { try await settle(0) }
                    _ = try await apply(i*2)
                    _ = try await target.render()
                    try stream.write(contentsOf:target.pixels())
                }
                try stream.close()
            } catch { try? stream.close(); encoder.waitUntilExit(); throw error }
            encoder.waitUntilExit()
            guard encoder.terminationStatus==0 else { throw Invalid.input }
            return
        }
        let poses:[(String,V,V,Float)] = [
            ("front",[-2.7,1.59,0],[2,1.18,0],58),
            ("corner",[-3.19,1.28,-1.46],[1.27,1.71,0],57),
            ("low",[-3.55,0.51,-1.44],[1.4,1.22,0.28],61),
            ("left",[-2.7,1.59,-0.032],[2,1.18,-0.032],58),
            ("right",[-2.7,1.59,0.032],[2,1.18,0.032],58),
            ("lean",[-2.7,1.59,0.28],[2,1.18,0.28],58),
            ("high",[-3.48,1.76,0.56],[1.18,2.36,-0.19],62)]
        for (name,eye,at,fov) in poses {
            position(name,eye,at,fov)
            try await settle(600)
            _ = try await target.save(folder.appendingPathComponent(name+".png"))
            if name=="front",let market {
                market.cloud.isEnabled=false
                try await settle(600)
                _ = try await target.save(folder.appendingPathComponent("off.png"))
                market.cloud.isEnabled=true
            }
        }
        if let wet=market?.wet { print(try await wet.diagnostics()) }
        if mode=="review" { return }
        position("away",[-2.7,1.59,0],[-6,1.59,0],58)
        try await settle(600)
        position("return",poses[0].1,poses[0].2,58)
        try await settle(600)
        _ = try await target.save(folder.appendingPathComponent("return.png"))
        var log="tick,metal_ms,render_ms,elapsed_ms,allocated\n"
        let device=MTLCreateSystemDefaultDevice()!
        for tick in stride(from:0,to:7200,by:30) {
            let start=ProcessInfo.processInfo.systemUptime
            let metal=try await apply(tick)
            let render=try await target.render()
            let wall=(ProcessInfo.processInfo.systemUptime-start)*1000
            log+="\(tick),\(metal),\(render),\(wall),\(device.currentAllocatedSize)\n"
        }
        try log.write(to:folder.appendingPathComponent("times.csv"),atomically:true,encoding:.utf8)
        try await Evaluation.run(folder,target,game,street,frames,update:{ tick in _ = try await apply(tick) })
    }
}
