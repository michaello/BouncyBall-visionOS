import simd
import Foundation

@main @MainActor
enum TrackedChecks {
    typealias V = SIMD3<Float>
    typealias Ball = TableTennisPhysicsController
    static let flat = simd_quatf(from:[0,0,-1],to:[1,0,0])
    static let dt = 1.0/120

    static func main() {
        geometry()
        targeting()
        fittedDrives()
        timing()
        limits()
        integrated()
        var drop = Ball(configuration:LocalMatch.court,position:[-1,0.32,0])
        for _ in 0..<80 { _ = drop.step(dt:LocalMatch.dt) }
        let peak = drop.peakHeights.dropFirst().first ?? 0
        precondition((0.22...0.24).contains(peak))
        print("30 cm table drop rebound",peak*100,"cm")
    }

    static func geometry() {
        var total = 0
        for i in -16...16 {
            for j in -16...16 {
                let x = Float(i)/16, y = Float(j)/16
                if x*x+y*y > 1 { continue }
                let center = V(-1,0.32,0)
                let ball = Ball(configuration:LocalMatch.court,
                    position:center + V(0,PracticeBlade.rubberY+y*PracticeBlade.rubber.y,x*PracticeBlade.rubber.x),
                    velocity:[-1,0,0])
                var hand = TimedPaddle()
                for k in -2...2 {
                    let t = Float(k)*0.01
                    hand.observe(time:1+Double(t),position:center+V(-0.036+t*4,0,0),orientation:flat,scale:0.65)
                }
                precondition(hand.contact(ball:ball,ending:1+dt,scale:0.65,assist:false,boost:false) != nil)
                total += 1
            }
        }
        let corner = V(0.079,0.083,0)
        precondition(distance(corner,PaddleSweep.nearestOnBlade(corner,half:TimedPaddle.half)) > 0.02)
        print("Direct rubber crossings:",total,"including perimeter, empty corner rejected")
    }

    static func targeting() {
        var fixed = 0, adapted = 0
        for scale: Float in [0.42,0.65,0.85,1] {
            for z: Float in [-0.25,-0.12,0,0.12,0.25] {
                for y: Float in [0.2,0.3,0.4] {
                    let blade = V(-1.32,y,z)
                    let drive = blade + V(0.08/scale,0,0)
                    for adaptive in [false,true] {
                        let session = PracticeSession(mode:.wall)
                        var last = session.snapshot
                        for tick in 0..<210 {
                            // Deliberately reverse the feed request after launch.
                            let target = tick == 0 ? blade : V(-1,0.65,0.6)
                            let f = session.step(feed:adaptive ? .init(blade:target,scale:scale) : nil)
                            if f.events.contains("settled") { break }
                            if f.ready == .left, PaddleSweep.contact(ballStart:last.position,ballEnd:f.position,
                                start:drive,end:drive,from:flat,to:flat,half:TimedPaddle.half,radius:0.02,oval:true) != nil {
                                if adaptive { adapted += 1 } else { fixed += 1 }
                                break
                            }
                            last = f
                        }
                    }
                }
            }
        }
        print("8 cm drive crossings: fixed",fixed,"targeted",adapted,"/ 60")
        precondition(fixed == 7 && adapted == 60)
    }

    static func fittedDrives() {
        var count = 0
        for size in [42,65,85,100] {
            for depth: Float in [0.26,0.30,0.34,0.38,0.46,0.52] {
                for side: Float in [-1,1] {
                    var court = CourtPlacement(percent:size,offset:0.16)
                    let palm = V(side*0.15,0.94,-depth)
                    let before = court.paddle(grip:palm,direction:[0,1,0])
                    _ = court.fitReach(blade:before)
                    let rest = court.paddle(grip:palm,direction:[0,1,0])
                    let feed = PracticeFeed(blade:rest,scale:court.scale)
                    // Find when the feed passes the strike plane. Replay an
                    // ordinary 1 m/s hand drive with no interception assistance.
                    let reference = PracticeSession(mode:.wall)
                    var arrival: Double?
                    for tick in 1...210 {
                        let f = reference.step(feed:feed)
                        if f.position.x <= feed.target.x { arrival = Double(tick)*dt; break }
                    }
                    let distance = (feed.target.x-rest.x-0.02-PracticeBlade.half.z)*court.scale
                    // The near-edge clamp leaves 30 mm on the table. Subtract actual contact depth.
                    let maxDrive = 0.08 + (0.03 - LocalMatch.court.radius - PracticeBlade.half.z)*court.scale
                    precondition((0.04...(maxDrive+0.0001)).contains(distance))
                    let begin = arrival! - Double(distance)
                    let game = PracticeSession(mode:.wall)
                    var hand = TimedPaddle()
                    var sample = 0
                    var accepted = false
                    for tick in 1...210 {
                        let end = Double(tick)*dt
                        while Double(sample)/100 + 0.025 <= end + TimedPaddle.delay {
                            let t = Double(sample)/100
                            let grip = palm - V(0,0,Float(max(0,t-begin)))
                            let blade = court.paddle(grip:grip,direction:[0,1,0])
                            hand.observe(time:t,position:blade,orientation:flat,scale:court.scale)
                            sample += 1
                        }
                        let hit = game.snapshot.ready == .left ? hand.contact(ball:game.currentBall,
                            ending:end,scale:court.scale,assist:false,boost:false) : nil
                        let f = game.step(feed:feed,impact:hit?.impact)
                        if let hit {
                            precondition(f.events.contains("hit-left") && hit.correction == 0)
                            precondition(abs(hit.stroke.velocity.x-1) < 0.001)
                            accepted = true
                            break
                        }
                        if f.events.contains("settled") { break }
                    }
                    precondition(accepted,"Fitted drive missed")
                    count += 1
                }
            }
        }
        print("Fitted drives:",count,"/ 48 direct hits without edge assist or boost")
    }

    static func timing() {
        var worst: Float = 0
        var hits = 0
        let ball = Ball(configuration:LocalMatch.court,position:[-1,0.32,0],velocity:[-1,0,0])
        for run in 0..<1000 {
            let scale: Float = [0.42,0.65,0.85,1][run%4]
            let speed: Float = [0.4,1.4,2.4,4.6,7.2][run%5]
            let expected = Float(dt) * (0.05 + Float(run%93)*0.0097)
            let end = 40_000.0 + dt
            var hitBall = ball
            _ = hitBall.step(dt:expected)
            var hand = TimedPaddle()
            let delivery = 0.020 + Double(run%11)*0.001
            let now = end + TimedPaddle.delay + Double(run%4)*dt
            for j in -4...8 {
                let t = 40_000 + Double(j)/100 + Double(run%13)*0.00076
                guard t+delivery <= now else { continue }
                let x = hitBall.position.x - 0.02 - PracticeBlade.half.z + (Float(t-40_000)-expected)*speed/scale
                hand.observe(time:t,position:[x,0.32,0],orientation:flat,scale:scale)
            }
            let time = now - Double(run%4)*dt - TimedPaddle.delay
            guard let hit = hand.contact(ball:ball,ending:time,scale:scale,assist:true,boost:false)
            else { preconditionFailure("Missed swept contact at run \\(run)") }
            worst = max(worst,abs(hit.impact.elapsed-expected)*1000)
            precondition(hit.correction == 0 && abs(hit.stroke.velocity.x-speed) < 0.0001)
            hits += 1
        }
        print("Timestamp replay:",hits,"/ 1000, maximum timing error",worst,"ms")
        precondition(worst < 0.1)
    }

    static func limits() {
        let ball = Ball(configuration:LocalMatch.court,position:[-1,0.32,0],velocity:[-1,0,0])
        func moving(_ side: Float) -> TimedPaddle {
            var hand = TimedPaddle()
            for j in -2...2 {
                let t = Double(j)/100
                hand.observe(time:1+t,position:[-1.036+Float(t),0.32,side],orientation:flat,scale:1)
            }
            return hand
        }
        func hit(_ hand: TimedPaddle,_ assist: Bool = true) -> TimedPaddle.Contact? {
            hand.contact(ball:ball,ending:1+dt,scale:1,assist:assist,boost:false)
        }
        let direct = hit(moving(0),false)!
        let assisted = hit(moving(0.106))!
        precondition(hit(moving(0.106),false) == nil && abs(assisted.correction-0.026) < 0.0001)
        precondition(distance(direct.impact.velocity,assisted.impact.velocity) < 0.0001)
        precondition(distance(direct.impact.spin,assisted.impact.spin) < 0.0001)
        for gap: Float in [0.113,0.36,0.90] { precondition(hit(moving(gap)) == nil) }
        var lost = moving(0)
        lost.observe(time:1.06,position:[-1,0.32,0],orientation:flat,scale:1)
        precondition(hit(lost) == nil)
        lost = moving(0)
        lost.observe(time:1.03,position:[.nan,0,0],orientation:flat,scale:1)
        precondition(hit(lost) == nil && lost.feed(now:1.04,scale:1) == nil)
        var reverse = TimedPaddle()
        for (t,x) in [(-0.001,-1.043),(0.004,-1.028),(0.009,-1.043)] {
            reverse.observe(time:1+t,position:[Float(x),0.32,0],orientation:flat,scale:1)
        }
        precondition(abs(hit(reverse)!.stroke.velocity.x-3) < 0.001)
        var turn = TimedPaddle()
        for i in -1...2 {
            let t = Float(i)/100
            let q = simd_quatf(angle:(t-0.004)*10,axis:[0,1,0]) * flat
            turn.observe(time:1+Double(t),position:[-1.032,0.32,-0.05],orientation:q,scale:1)
        }
        let wrist = hit(turn)!
        precondition(abs(wrist.stroke.velocity.x-0.5) < 0.005 && abs(wrist.angularSpeed-10) < 0.01)
        print("Passed 3 cm edge cap, unaltered impulse, gaps, reversal and wrist rotation")
    }

    static func integrated() {
        for mode in [PracticeSession.Mode.wall,.bot] {
            let session = PracticeSession(mode:mode)
            let blade = V(-1.25,0.28,0.22)
            let scale: Float = 0.65
            var hand = TimedPaddle()
            for i in -5...0 {
                hand.observe(time:10+Double(i)/100,position:blade,orientation:flat,scale:scale)
            }
            let feed = hand.feed(now:10.02,scale:scale)!
            precondition(hand.feed(now:10.2,scale:scale) == nil)
            var hits = 0
            for tick in 1...550 {
                let before = session.snapshot
                let start = 10 + Double(tick-1)*dt
                let ball = session.currentBall
                let x = ball.position.x
                if before.ready == .left && x <= feed.target.x + 0.01 && hits == 0 {
                    hand = .init()
                    for i in -1...1 {
                        let t = Float(i)/100
                        let center = ball.position + V(-0.035+t*2,0,0)
                        hand.observe(time:start+Double(t),position:center,orientation:flat,scale:scale)
                    }
                }
                let contact = before.ready == .left ? hand.contact(ball:ball,ending:start+dt,scale:scale,assist:true,boost:false) : nil
                let f = session.step(feed:feed,impact:contact?.impact)
                if let contact {
                    precondition(f.events.contains("hit-left") && f.ready != .left && f.tick == before.tick+1)
                    var oracle = ball
                    _ = oracle.step(dt:contact.impact.elapsed)
                    oracle.setPostHitState(velocity:contact.impact.velocity,spin:contact.impact.spin)
                    _ = oracle.step(dt:LocalMatch.dt-contact.impact.elapsed)
                    precondition(distance(oracle.position,f.position) < 0.000001 && oracle.velocity == f.velocity)
                    precondition(distance(contact.position,f.position) > 0.001)
                    hits += 1
                } else { precondition(!f.events.contains("hit-left")) }
                if hits > 0 && (f.events.contains("settled") || f.events.contains("practiceWall")) { break }
            }
            precondition(hits == 1,"No legal intercept in \\(mode)")
        }
        print("Practice session: single hit, exact remaining step and score path for both modes")
    }
}
