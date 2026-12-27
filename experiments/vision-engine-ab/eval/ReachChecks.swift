import Foundation
import simd
import BouncyBallCore

/// Replay the live bot session, including the real serve, bounce, scoring and return windows.
@main @MainActor
enum ReachChecks {
    static let hz = 120.0

    static func main() {
        let crossing = stationary()
        heldFeed()
        let gaps: [Float] = [0.18, 0.33, 0.50, 0.80, 1.20]
        var passed = 0
        for (label, offset) in [("early", -30), ("center", 0), ("late", 18)] {
            for gap in gaps {
                let tick = swing(peak: crossing + offset, gap: gap)
                precondition(tick != nil, "Missed \(label) swing at gap \(gap)")
                passed += 1
            }
            print("\(label) peak tick \(crossing + offset): \(gaps.count) guided hits, all strict misses")
        }
        for side: Float in [-1, 1] {
            precondition(swing(peak: crossing, gap: 0.5, direction: [0, 0, side]) != nil,
                         "Lateral stroke missed")
            passed += 1
        }
        precondition(swing(peak: crossing, gap: 0.5, distance: 0.05, speed: 0.5) != nil,
                     "Short forward stroke missed")
        passed += 1
        precondition(swing(peak: crossing, gap: 0.5, direction: [0, 1, 0]) == nil, "Lift returned a ball")
        precondition(swing(peak: crossing, gap: 0.5, direction: [-1, 0, 0]) == nil, "Retreat returned a ball")
        precondition(swing(peak: crossing - 80, gap: 0.5) == nil, "Expired motion returned a ball")
        for actualGap: Float in [1.6773, 2.1864] {
            precondition(swing(peak: crossing, gap: actualGap / 0.65) == nil, "Out-of-court return")
        }
        print("Rejected both out-of-court headset gaps")
        expiry()
        print("Passed: \(passed) guided returns including both lateral directions and 5 cm forward, 3 negative cases, 0 button inputs")
    }

    static func expiry() {
        var assist = SwingAssist()
        // The last moving sample occurs at exactly 1 s. Continue receiving still anchors.
        for step in 100...170 {
            let t = Double(step) / hz
            let x = Float(max(-0.11, min(0, t - 1)))
            assist.observe(time: t, position: [x, 0, 0])
        }
        precondition(assist.shouldReturn(time: 1.42, incoming: true, x: -0.82, velocityX: -1.4))
        precondition(!assist.shouldReturn(time: 1.421, incoming: true, x: -0.82, velocityX: -1.4),
                     "Stationary anchors extended the 420 ms stroke window")
        print("Expiry: accepted at 420 ms, rejected at 421 ms")
    }

    static func heldFeed() {
        let practice = PracticeSession.offline(handAllowed:true)
        for _ in 0..<600 {
            let frame = practice.step(waitForSwing:true)
            precondition(frame.point == 0)
            if practice.waitingForSwing { break }
        }
        let held = practice.snapshot
        precondition(practice.waitingForSwing && held.ready == .left && held.position.x <= -1.02)
        for _ in 0..<15_600 {
            let frame = practice.step(waitForSwing:true)
            precondition(frame == held && frame.events.isEmpty)
        }
        var assist = SwingAssist()
        var hit = false
        for index in 0...40 {
            let time = Double(index)/hz
            let hand = SIMD3<Float>(Float(min(time*0.5,0.05)),0,0)
            assist.observe(time:time,position:hand)
            let guide = assist.guide(time:time,incoming:true,ball:held.position,velocityX:held.velocity.x,
                                     blade:held.position+[-0.36,0.1,0.6]+hand,scale:0.65)
            if guide.hit {
                precondition(practice.strike(lateral:held.position.z,aim:0,pace:1.05))
                hit = true
                break
            }
        }
        let next = practice.step(waitForSwing:true)
        precondition(hit && !practice.waitingForSwing && next.events.contains("hit-left") && next.velocity.x > 0)
        for _ in 0..<1600 {
            _ = practice.step(waitForSwing:true)
            if practice.waitingForSwing { break }
        }
        precondition(practice.waitingForSwing)
        let tick = practice.snapshot.tick
        precondition(practice.step(waitForSwing:false).tick > tick)
        print("130 s idle held without score, 5 cm stroke resumed play, two misses rearmed, opt-out resumed")
    }

    static func stationary() -> Int {
        let practice = PracticeSession.offline(handAllowed: true)
        var assist = SwingAssist()
        var settled = 0, hits = 0, games = 0, crossing = 0
        for step in 1...15_000 {
            let f = practice.step()
            let t = Double(step) / hz
            assist.observe(time: t, position: [-1.22, 0.27, 0])
            precondition(!assist.shouldReturn(time: t, incoming: f.ready == .left,
                                              x: f.position.x, velocityX: f.velocity.x),
                         "Rest triggered a return at step \(step)")
            if crossing == 0, f.velocity.x < 0, f.position.x <= -0.82 { crossing = step }
            if f.events.contains("hit-left") { hits += 1 }
            if f.events.contains("settled") { settled += 1 }
            if f.winner != nil {
                games += 1
                practice.restart()
            }
            if settled == 21 { break }
        }
        print("Idle: \(settled) settled points, \(games) games, \(hits) player hits")
        precondition(settled == 21 && games == 3 && hits == 0 && crossing > 100)
        return crossing
    }

    /// Stroke speed and distance are in physical units. Lateral gap is in game metres.
    static func swing(peak: Int, gap: Float, direction: SIMD3<Float> = [1, 0, 0],
                      distance: Double = 0.11, speed: Double = 1) -> Int? {
        let practice = PracticeSession.offline(handAllowed: true)
        var assist = SwingAssist()
        for step in 1...500 {
            let f = practice.step()
            let t = Double(step) / hz
            let advance = Float(min(distance, max(0, distance + speed * Double(step - peak) / hz)))
            // Physical palm motion, then the corresponding blade in a 65% court.
            let hand = SIMD3<Float>(-1.33, 0.27, gap) + direction * advance
            assist.observe(time: t, position: hand)
            if f.events.contains("settled") { return nil }
            let blade = SIMD3<Float>(-1.33,0.27,f.position.z + gap) + direction * (advance / 0.65)
            let guided = assist.guide(time:t, incoming:f.ready == .left, ball:f.position,
                                      velocityX:f.velocity.x, blade:blade, scale:0.65)
            if guided.hit {
                precondition(length(guided.position - f.position) <= 0.0441)
                precondition(f.ready == .left && f.velocity.x < 0 && f.position.x < -0.74)
                let z = f.position.z
                let aim = max(-0.5, min(0.5, -z * 0.6))
                precondition(!practice.strike(lateral: blade.z, aim: aim, pace: 1.05),
                             "Strict strike accepted out-of-reach paddle")
                guard practice.strike(lateral: z, aim: aim, pace: 1.05) else { continue }
                assist.consume()
                precondition(!assist.shouldReturn(time: t, incoming: true, x: f.position.x,
                                                  velocityX: f.velocity.x), "Swing was reused")
                let returned = practice.step()
                precondition(returned.events.contains("hit-left") && returned.velocity.x > 0)
                return step
            }
        }
        preconditionFailure("Unfinished point after 500 steps")
    }
}
