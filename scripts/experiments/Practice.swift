import simd
import Foundation
import BouncyBallCore

@main @MainActor
struct PracticeCheck {
    static func main() throws {
        for size in CourtPlacement.sizes {
            let court = CourtPlacement(percent:size)
            let near = SIMD3<Float>(-1.37,0,0)
            let world = court.center + court.rotation.act(near*court.scale)
            precondition(distance(world,[0,0.76,-0.52]) < 0.0001)
            precondition(distance(court.local(world),near) < 0.0001)
            print("size",size,"near",world)
        }
        var traces = [String: [LocalMatch.Snapshot]]()
        for mode in [PracticeSession.Mode.wall, .bot] {
            let key = mode == .wall ? "wall" : "bot"
            let session = PracticeSession(mode: mode)
            let initial = session.snapshot
            session.setHandAccess(true)
            precondition(session.input == .hand)
            session.setHandAccess(false)
            precondition(session.input == .button)
            var trace = [LocalMatch.Snapshot]()
            var hits = [String]()
            var count = 0
            var best = 0
            var firstReturn: Int?
            for _ in 0..<2400 {
                let f = session.step()
                if !f.events.isEmpty { trace.append(f) }
                for e in f.events {
                    if e == "hit-left" || e == "hit-right" || e == "practiceWall" {
                        precondition(hits.last != e)
                        hits.append(e)
                        if e == "hit-left" && firstReturn == nil { firstReturn = f.tick }
                        best = max(best, hits.count)
                    }
                }
                precondition(!CourtPlacement.assisted(f,pending:false))
                if CourtPlacement.assisted(f,pending:true) && best < 8 {
                    precondition(!session.strike(lateral: f.position.z + 0.2, aim: 0, pace: 1))
                    precondition(!session.strike(lateral: f.position.z, aim: .nan, pace: 1))
                    precondition(session.strike(lateral: f.position.z, aim: -f.position.z*0.6, pace: 1.05))
                    precondition(!session.strike(lateral: f.position.z, aim: -f.position.z*0.6, pace: 1.05))
                    count += 1
                }
                if f.events.contains("settled") {
                    hits.removeAll()
                    if best >= 8 && f.score.rightPoints > 0 { break }
                }
            }
            print(key, "contacts", best, "strikes", count, "score", session.snapshot.score)
            precondition(best >= 8 && count >= 4 && session.snapshot.score.rightPoints > 0)
            precondition((firstReturn ?? Int.max) < 3600)
            if mode == .wall { precondition(session.snapshot.score.leftPoints >= 4) }
            precondition(trace.first?.events.contains(where: { $0.hasPrefix("serve-") }) == true)
            if mode == .bot {
                for _ in 0..<102 { precondition(session.step().events.isEmpty) }
            } else {
                let p = session.snapshot.position
                precondition(p.x < -1.37 || abs(p.z) > 0.7625 || p.y < 0)
            }
            let next = session.step()
            precondition(next.events.contains(where: { $0.hasPrefix("serve-") }))
            session.restart()
            precondition(session.snapshot == initial)
            precondition(session.step() == trace.first)
            traces[key] = trace
        }
        let fallback = PracticeSession.offline(handAllowed: false)
        precondition(fallback.input == .button && fallback.mode == .bot)
        precondition(fallback.step().tick == 1)
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        try JSONEncoder().encode(traces).write(to: output)
        print("Restart, denied hand access and offline feed passed")
    }
}
