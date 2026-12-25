#if DEBUG || os(macOS)
import Foundation
import BouncyBallCore

struct MatchFixture: Codable {
    struct Stroke: Codable {
        let tick: Int
        let side: CourtSide
        let lateral, aim, pace: Float
    }
    let seed: UInt64
    var strokes = [Stroke]()
    var frames = [LocalMatch.Snapshot]()

    static func replay(seed: UInt64) -> Self {
        var result = Self(seed:seed)
        var match = LocalMatch(seed:seed)
        var inputs = SeededRandomNumberGenerator(seed:seed ^ 8471)
        var remaining = 0
        for _ in 0..<16000 {
            if match.needsServe {
                match.serve()
                remaining = inputs.nextInt(upperBound:4)
            }
            if remaining>0, let side = match.match.rally.receiverReadySide, abs(match.ball.position.x)>0.84 {
                let stroke = Stroke(tick:match.tick,side:side,lateral:match.ball.position.z,
                    aim:Float(inputs.next(in:-0.32...0.32)),pace:Float(inputs.next(in:0.9...1.15)))
                if match.strike(side,lateral:stroke.lateral,aim:stroke.aim,pace:stroke.pace) {
                    result.strokes.append(stroke)
                    remaining -= 1
                } else { remaining = 0 }
            }
            let state = match.step()
            result.frames.append(state)
            if state.winner != nil { break }
        }
        return result
    }

    static func requestedReplay() {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["REVIVAL_REPLAY_SEED"], let seed = UInt64(raw),
              let token = env["REVIVAL_TOKEN"], !token.isEmpty,
              token.allSatisfy({ $0.isLetter || $0.isNumber || $0=="-" }) else { return }
        do {
            let result = replay(seed:seed)
            try JSONEncoder().encode(result).write(to:URL.documentsDirectory.appendingPathComponent("revival-"+token+".json"),options:.atomic)
        } catch { print("Replay export failed",error) }
    }
}
#endif
