import Foundation
import BouncyBallCore
import simd

@MainActor
final class PracticeSession {
    enum Mode { case wall, bot }
    enum Input { case hand, button }
    static let wallX: Float = 0
    let mode: Mode
    private(set) var input: Input = .button
    private(set) var botZ: Float = 0
    private var game = LocalMatch(seed: 20261225)
    private var wall = WallDrill()
    private var hold = 0
    private(set) var impacts: [TableTennisPhysicsController.ContactEvent] = []
    private var needsFirstReturn = true
    private var pointsWithoutReturn = 0
    private var returnedThisPoint = false
    private(set) var waitingForSwing = false

    init(mode: Mode) { self.mode = mode }

    static func offline(handAllowed: Bool) -> PracticeSession {
        let practice = PracticeSession(mode: .bot)
        practice.setHandAccess(handAllowed)
        return practice
    }

    func setHandAccess(_ allowed: Bool) { input = allowed ? .hand : .button }

    var wallOrientation: simd_quatf { wall.orientation }

    var snapshot: LocalMatch.Snapshot {
        mode == .wall ? wall.snapshot : game.snapshot
    }

    var currentBall: TableTennisPhysicsController { mode == .wall ? wall.ball : game.ball }

    struct Impact {
        let elapsed: Float
        let velocity: SIMD3<Float>
        let spin: SIMD3<Float>
    }

    func restart() {
        game = LocalMatch(seed: 20261225)
        wall = WallDrill()
        hold = 0
        waitingForSwing = false
        needsFirstReturn = true
        pointsWithoutReturn = 0
        returnedThisPoint = false
        botZ = 0
    }

    @discardableResult
    func strike(lateral: Float, aim: Float, pace: Float) -> Bool {
        guard hold == 0, snapshot.winner == nil else { return false }
        switch mode {
        case .bot:
            guard game.strike(.left, lateral: lateral, aim: aim, pace: pace) else { return false }
            waitingForSwing = false
            needsFirstReturn = false
            returnedThisPoint = true
            pointsWithoutReturn = 0
            return true
        case .wall: return wall.strike(lateral: lateral, aim: aim, pace: pace)
        }
    }

    func applyWallHit(lateral: Float, velocity: SIMD3<Float>, spin: SIMD3<Float>) -> Bool {
        guard mode == .wall else { return false }
        return wall.hit(lateral:lateral,velocity:velocity,spin:spin)
    }

    @discardableResult
    func step(waitForSwing: Bool = false, feed: PracticeFeed? = nil,
              impact: Impact? = nil) -> LocalMatch.Snapshot {
        impacts = []
        // Pause the actual incoming trajectory after a legal bounce. Tracking and
        // collision detection keep running. Resume from the same physics state.
        waitingForSwing = waitForSwing && mode == .bot && (needsFirstReturn || pointsWithoutReturn >= 2)
            && game.match.rally.receiverReadySide == .left && game.ball.velocity.x < 0
            && game.ball.position.x <= -1.02 && game.match.winner == nil
        if waitingForSwing { return snapshot }
        if hold > 0 {
            hold -= 1
            return snapshot
        }
        var dt = LocalMatch.dt
        if let impact, (0...dt).contains(impact.elapsed), snapshot.ready == .left,
           currentBall.velocity.x < 0 {
            let accepted: Bool
            switch mode {
            case .wall:
                let z = wall.ball.position.z
                accepted = wall.hit(lateral:z,velocity:impact.velocity,spin:impact.spin,elapsed:impact.elapsed)
            case .bot:
                accepted = game.applyReturn(.left,velocity:impact.velocity,spin:impact.spin,elapsed:impact.elapsed)
                if accepted {
                    needsFirstReturn = false
                    returnedThisPoint = true
                    pointsWithoutReturn = 0
                }
            }
            if accepted { dt -= impact.elapsed }
        }
        let frame: LocalMatch.Snapshot
        switch mode {
        case .wall:
            frame = wall.step(dt:dt, feed:feed)
            impacts = wall.impacts
        case .bot:
            if game.needsServe { game.serve(feed:game.match.server == .right ? feed?.serve() : nil) }
            let ball = game.ball
            // Limited lateral travel leaves wide drives open to the player.
            let target = ball.velocity.x > 0 ? min(0.53, max(-0.53, ball.position.z)) : 0
            let stride = 1.1 * LocalMatch.dt
            botZ += min(stride, max(-stride, target - botZ))
            if game.match.rally.receiverReadySide == .right, ball.position.x > 0.82 {
                let aim: Float = game.match.rally.shotCount.isMultiple(of: 4) ? 0.14 : -0.14
                if let feed, abs(ball.position.z-botZ) <= 0.115,
                   let shot = feed.bot(from:ball.position) {
                    game.applyReturn(.right,velocity:shot.velocity,spin:shot.spin)
                } else {
                    game.strike(.right, lateral:botZ, aim:feed?.target.z ?? aim, pace:1.13)
                }
            }
            frame = game.step(dt:dt)
            impacts = game.impacts
        }
        if mode == .bot, frame.events.contains("settled") {
            if !returnedThisPoint { pointsWithoutReturn += 1 }
            returnedThisPoint = false
            hold = 102
        }
        return frame
    }

    /// Fold the far half upright. The score counts board contacts and missed returns.
    @MainActor
    private struct WallDrill {
        static var court: TableTennisPhysicsController.Configuration {
            var court = LocalMatch.court
            court.hasNet = false
            court.practiceWallX = PracticeSession.wallX
            return court
        }

        private(set) var ball = TableTennisPhysicsController(configuration: court, position: [-0.08,0.36,0])
        private var reducer = GameplayReducer(mode: .freeWall)
        private var misses = 0
        private(set) var impacts: [TableTennisPhysicsController.ContactEvent] = []
        private var tick = 0
        private var ready = false
        private var needsFeed = true
        private var events: [String] = []

        init() { reducer.reduce(.sessionStarted) }

        var orientation: simd_quatf { ball.orientation }

        var snapshot: LocalMatch.Snapshot {
            guard case .freeWall(let drill) = reducer.state.modeState else { preconditionFailure() }
            return .init(tick: tick, point: misses, position: ball.position, velocity: ball.velocity,
                         spin: ball.angularVelocity, events: events,
                         score: .init(leftPoints: drill.wallReturns, rightPoints: misses),
                         server: .right, winner: nil, ready: ready ? .left : nil,
                         phase: needsFeed ? .betweenPoints : .playing)
        }

        mutating func strike(lateral: Float, aim: Float, pace: Float) -> Bool {
            let p = ball.position
            guard ready, lateral.isFinite, aim.isFinite, pace.isFinite,
                  abs(p.z - lateral) <= 0.115, p.x >= -1.65, ball.velocity.x < 0 else { return false }
            // Only the button and scripted controls use the planned return.
            let time = min(1.30, max(0.78, pace)) * (0.32 - p.x * 0.24)
            let velocity = SIMD3<Float>((0.72 - p.x) / time,
                (0.02 - p.y) / time + 4.9 * time,
                (min(0.43, max(-0.43, aim)) - p.z) / time)
            return hit(lateral:lateral,velocity:velocity,spin:.zero)
        }

        mutating func hit(lateral: Float, velocity: SIMD3<Float>, spin: SIMD3<Float>, elapsed: Float = 0) -> Bool {
            guard ready, ball.velocity.x < 0, lateral.isFinite,
                  abs(ball.position.z-lateral) <= 0.115, length_squared(velocity).isFinite,
                  length_squared(spin).isFinite else { return false }
            if elapsed > 0 { _ = ball.step(dt:elapsed) }
            ball.setPostHitState(velocity:velocity,spin:spin)
            ready = false
            reducer.reduce(.paddleHit(.init(hitter:.left, speed:Double(length(velocity)),
                spin:.init(x:Double(spin.x),y:Double(spin.y),z:Double(spin.z)))))
            events.append("hit-left")
            return true
        }

        mutating func step(dt: Float, feed: PracticeFeed?) -> LocalMatch.Snapshot {
            defer { events.removeAll(keepingCapacity: true) }
            if needsFeed {
                needsFeed = false
                if let shot = feed?.wall() {
                    ball = .init(configuration:Self.court,position:shot.position,velocity:shot.velocity)
                } else {
                    ball = .init(configuration:Self.court,position:[-0.08,0.36,0],velocity:[-1.85,0.25,0])
                }
                events.append("serve-right")
            }
            tick += 1
            let changes = dt > 0 ? ball.step(dt:dt) : TableTennisPhysicsController.StepEvents()
            impacts = changes.contacts
            let court = ball.configuration
            let length = court.tableHalfLength ?? 1.37
            let width = court.tableHalfWidth ?? 0.7625
            let p = ball.position
            // A free drill has no two-bounce rule. Keep integrating through
            // any number of table contacts in both directions, including rolls.
            var missed = changes.didStop || p.x < -length-court.radius ||
                abs(p.z) > width+court.radius || p.y < court.tableSurfaceY-court.radius
            for contact in changes.contacts {
                switch contact.kind {
                case .practiceWall:
                    guard abs(p.z) <= width, (0...length).contains(p.y) else {
                        missed = true
                        continue
                    }
                    reducer.reduce(.wallReturned)
                    ready = ball.velocity.x < 0
                case .table, .edge:
                    if ball.velocity.x < 0 { ready = true }
                default: missed = true
                }
                events.append(contact.kind.rawValue)
            }
            if missed {
                ready = false
                misses += 1
                reducer.reduce(.ballDead(.settled))
                needsFeed = true
                events.append("settled")
            }
            return snapshot
        }
    }
}
