import Foundation
import simd
import BouncyBallCore

struct Sample: Encodable {
    let tick: Int
    let t: Double
    let ball, spin, velocity: SIMD3<Float>
    var paddle: SIMD3<Float>
    let rotation: SIMD4<Float>
    let events: [String]
}

@main struct Fixture {
    @MainActor static func main() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var game = LocalMatch(seed: 20261225)
        // Solve the match first. Only the display arm may anticipate the known
        // contact times. Ball positions and gameplay events stay deterministic.
        var frames = [Sample]()
        var hits: [(Int,SIMD3<Float>)] = []
        let ready = AssistedStroke.ready
        var shots = 0
        for i in 0..<7200 {
            var events: [String] = []
            if game.match.winner != nil || (game.needsServe && i > 0) {
                events.append("reset")
                if game.match.winner != nil { game = LocalMatch(seed: UInt64(20261225+i)) }
            }
            if game.needsServe { game.serve() }
            let p = game.ball.position
            let lateral = p.z
            if p.x < -0.79, game.match.rally.receiverReadySide == .left {
                if i < 6600 && game.strike(.left,lateral:lateral,aim:shots%2==0 ? 0.57 : -0.55,pace:1.18) {
                    hits.append((i, p - [0.024,0,0]))
                    shots += 1
                }
            } else if p.x > 0.79 {
                game.strike(.right,lateral:lateral,aim:shots%3==1 ? -0.52 : 0.29,pace:1.1)
            }
            let f = game.step()
            let r = simd_quatf(angle: Float.pi/2 + 0.1*sin(Float(i)*0.04), axis: [0,1,0])
            frames.append(Sample(tick:i,t:Double(i)/120,ball:f.position,spin:f.spin,
                                 velocity:f.velocity,paddle:ready,rotation:r.vector,events:events+f.events))
        }
        for (tick,point) in hits {
            let span = AssistedStroke.duration
            for step in -span...span where frames.indices.contains(tick+step) {
                frames[tick+step].paddle = AssistedStroke.path(through:point,offset:Float(step))
            }
        }
        for frame in frames {
            print(String(decoding:try encoder.encode(frame),as:UTF8.self))
        }
    }
}
