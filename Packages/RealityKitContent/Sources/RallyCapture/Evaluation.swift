import Foundation
import RealityKit
import TableTennisPresentation
import simd

/// Sample the actual rendered ball against a paired exposure with only that entity hidden.
@MainActor enum Evaluation {
    struct Camera: Decodable {
        let id: String
        let eye, target: V
        let fov: Float
        let offset, stride: Int
    }
    struct Plan: Decodable {
        let witnesses: [Int]
        let cameras: [Camera]
        let contrast: Int
    }

    static func run(_ dir: URL, _ target: Capture, _ game: TableTennisSceneRenderer,
                    _ street: Street, _ frames: [Frame], update: (@MainActor (Int) async throws -> Void)? = nil) async throws {
        let plan = try JSONDecoder().decode(Plan.self, from: Data(contentsOf: dir.appendingPathComponent("cases.json")))
        guard let ball = game.rootEntity.findEntity(named: "Ball"),
              let hand = game.rootEntity.findEntity(named: "Left Paddle"),
              let blade = hand.findEntity(named: "AB Blade") else { throw Invalid.fallback }
        let bounds = blade.visualBounds(relativeTo: hand)
        // Catch authoring changes that would silently separate the rendered
        // grip, rubber and physics pivot.
        guard abs(bounds.extents.x - 2*PracticeBlade.half.x) < 0.0001,
              let grip = blade.findEntity(named:"Front_ergonomic_handle_scale"),
              abs(grip.visualBounds(relativeTo:hand).center.y + PracticeBlade.gripToCenter) < 0.0001
        else { throw Invalid.input }
        for name in ["Red_forehand_rubber","Black_backhand_rubber"] {
            guard let rubber = blade.findEntity(named:name) else { throw Invalid.input }
            let face = rubber.visualBounds(relativeTo:hand)
            guard distance(face.extents,PracticeBlade.rubber*2) < 0.0001,
                  abs(face.center.y-PracticeBlade.rubberY) < 0.0001,
                  abs(abs(face.center.z)+face.extents.z/2-PracticeBlade.half.z) < 0.0001
            else { throw Invalid.input }
        }
        let shape = ["width":bounds.extents.x,"bottom":bounds.min.y,"height":bounds.extents.y]
        try JSONEncoder().encode(shape).write(to: dir.appendingPathComponent("blade.json"))
        var trace = "view,tick,x,y,radius,visible,core,ms\n"
        for view in plan.cameras {
            target.camera.camera.fieldOfViewOrientation = .vertical
            target.camera.camera.fieldOfViewInDegrees = view.fov
            target.camera.look(at: view.target, from: view.eye, relativeTo: nil)
            let camera = target.camera.transformMatrix(relativeTo: nil).inverse
            let focal = 540 / tan(view.fov * .pi / 360)
            let ticks = view.stride == 0 ? plan.witnesses : Array(stride(from:view.offset, to:frames.count, by:view.stride))
            for _ in 0..<6 { _ = try await target.render() }
            for i in ticks {
                let f = frames[i]
                game.apply(.init(time:f.t,ball:.init(position:f.ball),
                                 leftPaddle:.init(position:f.paddle,orientation:f.rotation),rightPaddleVisible:false))
                if let update { try await update(i) } else { street.apply(Float(f.t)) }
                let ms = try await target.render()
                if plan.witnesses.contains(i) {
                    try Capture.writePNG(target.pixels(),1920,1080,dir.appendingPathComponent("\(view.id)-\(i).png"))
                }
                if view.stride == 0 && !["low","sideline"].contains(view.id) { continue }
                guard ball.isEnabled && hand.isEnabled else { throw Invalid.fallback }
                let q = camera * SIMD4<Float>(f.ball + [0,0.76,0],1)
                let x = 960 - focal * q.x/q.z, y = 540 + focal * q.y/q.z, radius = -focal * 0.02/q.z
                guard radius > 0 && radius < 40 else { throw Invalid.input }
                let foreground = target.patch(x:Int(x),y:Int(y))
                ball.isEnabled = false
                _ = try await target.render()
                let background = target.patch(x:Int(x),y:Int(y))
                ball.isEnabled = true
                var core = 0, visible = 0
                for row in 0..<Capture.side {
                    for col in 0..<Capture.side {
                        let dx = Float(Int(x) + col - Capture.side/2) + 0.5 - x
                        let dy = Float(Int(y) + row - Capture.side/2) + 0.5 - y
                        if dx*dx + dy*dy > radius*radius*0.64 { continue }
                        core += 1
                        let p = (row*Capture.side + col)*4
                        func luma(_ a: [UInt8]) -> Int {
                            (Int(a[p])*7 + Int(a[p+1])*72 + Int(a[p+2])*21)/100
                        }
                        if abs(luma(foreground)-luma(background)) >= plan.contrast { visible += 1 }
                    }
                }
                trace += "\(view.id),\(i),\(x),\(y),\(radius),\(visible),\(core),\(ms)\n"
            }
            print("evaluated",view.id,ticks.count)
        }
        try trace.write(to:dir.appendingPathComponent("visibility.csv"),atomically:true,encoding:.utf8)
    }
}
