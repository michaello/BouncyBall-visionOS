import Foundation
import RealityKit

@MainActor
enum RendererTrials {
    struct Frame: Codable {
        let view: String
        let tick: Int
        let eye, target, ball, paddle: SIMD3<Float>
        let lens: Float
        let rkMS, metalMS: Double
    }

    static func run(_ dest: URL, _ capture: Capture, _ table: Entity, _ ball: Entity,
                    _ paddle: Entity, _ floor: Entity) async throws {
        let metal = try MetalScene(entities:[table,ball,paddle,floor],ball:ball,paddle:paddle)
        let origin = paddle.position
        var frames = [Frame]()
        for (view,position,target,lens) in Materials.shots {
            capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/lens)
            for tick in -5..<60 {
                let phase = Float(tick)/60*2*Float.pi
                ball.position = SIMD3(0.39+0.64*sin(phase),0.7802+0.21*abs(sin(phase*2)),0.30)
                paddle.position = origin + SIMD3(0.16*sin(phase),0.12*abs(sin(phase)),0)
                let offset = SIMD3<Float>(0.004*Float(tick),0,0)
                let eye = position+offset
                let look = target+offset
                capture.camera.look(at:look,from:eye,relativeTo:nil)
                let save = [0,1,15,30,45].contains(tick)
                let suffix = "-\(view)-\(tick).png"
                let rkMS, metalMS: Double
                func metalTime() throws -> Double {
                    try metal.render(eye:eye,target:look,lens:lens,
                                     output:save ? dest.appendingPathComponent("metal"+suffix) : nil)
                }
                func realityTime() async throws -> Double {
                    if save { return try await capture.save(dest.appendingPathComponent("rk"+suffix)) }
                    return try await capture.render()
                }
                if tick.isMultiple(of:2) {
                    rkMS = try await realityTime()
                    metalMS = try metalTime()
                } else {
                    metalMS = try metalTime()
                    rkMS = try await realityTime()
                }
                frames.append(Frame(view:view,tick:tick,eye:eye,target:look,ball:ball.position,paddle:paddle.position,
                                    lens:lens,rkMS:rkMS,metalMS:metalMS))
            }
        }
        try JSONEncoder().encode(frames).write(to:dest.appendingPathComponent("frames.json"))
    }
}
