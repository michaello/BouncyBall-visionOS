import Foundation
import BouncyBallCore
import simd

/// Shared match in table coordinates. Only the host advances physics or scores.
struct LocalMatch {
    typealias V = SIMD3<Float>
    static let dt: Float = 1 / 120
    static let court = TableTennisPhysicsController.Configuration.tableTennis(
        radius: 0.02, hasWalls: false, wallHalfExtent: 2, hasNet: true,
        netHalfWidth: 0.915, tableHalfLength: 1.37, tableHalfWidth: 0.7625, floorY: -0.76)

    struct Snapshot: Codable, Equatable {
        var tick, point: Int
        var position, velocity, spin: V
        var events: [String]
        var score: MatchScore
        var server: CourtSide
        var winner, ready: CourtSide?
        var phase: SessionPhase
    }

    private var reducer: GameplayReducer
    private var random: SeededRandomNumberGenerator
    private(set) var ball = TableTennisPhysicsController(configuration: court, position: [-1.02,0.34,0])
    private(set) var tick = 0
    private(set) var impacts: [TableTennisPhysicsController.ContactEvent] = []
    private(set) var point = 0
    private var events: [String] = []
    private var lastServe = -1

    var match: ArcadeMatchState {
        guard case .arcadeMatch(let state) = reducer.state.modeState else { preconditionFailure() }
        return state
    }

    var snapshot: Snapshot {
        Snapshot(tick:tick,point:point,position:ball.position,velocity:ball.velocity,spin:ball.angularVelocity,
                 events:events,score:match.score,server:match.server,winner:match.winner,
                 ready:match.rally.receiverReadySide,phase:reducer.state.phase)
    }

    init(seed: UInt64, limit: Int = 7) {
        random = SeededRandomNumberGenerator(seed:seed)
        reducer = GameplayReducer(mode:.arcadeMatch,seed:seed,
            matchConfiguration:.init(pointsToWin:limit,winBy:2,bestOfGames:1))
        reducer.reduce(.sessionStarted)
    }

    var needsServe: Bool { match.winner == nil && (lastServe < 0 || reducer.state.phase == .betweenPoints) }

    mutating func serve(feed: (position: V, velocity: V, spin: V)? = nil) {
        guard needsServe else { return }
        let sign: Float = match.server == .left ? 1 : -1
        let aim: Float = random.nextInt(upperBound:2)==0 ? -0.38 : 0.38
        let shot = TableTennisRallyPlanner.legalPracticeServe(targetX:0.4,targetZ:aim)
        let facing = V(sign,1,sign)
        if let feed, match.server == .right {
            ball = .init(configuration:Self.court,position:feed.position,
                         velocity:feed.velocity,angularVelocity:feed.spin)
        } else {
            ball = .init(configuration:Self.court,position:V(-1.02,0.34,0)*facing,
                         velocity:shot.velocity*facing,angularVelocity:shot.spin*facing)
        }
        lastServe = tick
        events.append("serve-"+match.server.rawValue)
        reducer.reduce(.serveStarted(server:match.server))
    }

    /// Strike inside the return window after a legal bounce. A submitted
    /// shot must reach the ball laterally. Aim and pace affect its trajectory.
    @discardableResult
    mutating func strike(_ side: CourtSide, lateral: Float, aim: Float, pace: Float) -> Bool {
        let sign: Float = side == .left ? 1 : -1
        guard lateral.isFinite, aim.isFinite, pace.isFinite,
              match.rally.receiverReadySide == side, ball.velocity.x*sign < 0,
              abs(ball.position.z-lateral) <= 0.115, abs(ball.position.x)<=1.65,
              ball.position.y>=0.02, ball.position.y<=1.12 else { return false }
        let spin = V(-14*sign,aim*8,-18*sign)
        guard let plan = TableTennisRallyPlanner.planCourtShot(configuration:Self.court,from:ball.position,
            spin:spin,forwardX:sign,targetZ:min(0.58,max(-0.58,aim)),receiverPlaneX:sign*1.10,
            paceScale:min(1.3,max(0.78,pace))) else { return false }
        return applyReturn(side,velocity:plan.velocity,spin:spin)
    }

    // Tracked practice supplies its own rubber impulse. The normal match reducer
    // still owns scoring and requires a legal bounce on the receiver's side.
    @discardableResult
    mutating func applyReturn(_ side: CourtSide, velocity: V, spin: V, elapsed: Float = 0) -> Bool {
        guard match.rally.receiverReadySide == side, !needsServe,
              length_squared(velocity).isFinite, length_squared(spin).isFinite else { return false }
        if elapsed > 0 { _ = ball.step(dt:elapsed) }
        ball.setPostHitState(velocity:velocity,spin:spin)
        reducer.reduce(.paddleHit(.init(hitter:side,speed:Double(length(velocity)),
            spin:.init(x:Double(spin.x),y:Double(spin.y),z:Double(spin.z)))))
        events.append("hit-"+side.rawValue)
        return true
    }

    mutating func step(dt: Float = Self.dt) -> Snapshot {
        impacts = []
        defer { events.removeAll(keepingCapacity:true) }
        guard match.winner == nil, !needsServe else { return snapshot }
        tick += 1
        let before = ball.position
        let changes = dt > 0 ? ball.step(dt:dt) : TableTennisPhysicsController.StepEvents()
        impacts = changes.contacts
        if (before.x<0) != (ball.position.x<0) {
            let t = -before.x/(ball.position.x-before.x)
            let clearance = before.y+(ball.position.y-before.y)*t-0.1725
            reducer.reduce(.netCrossed(clearance:Double(clearance)))
            events.append("cross")
        }
        for contact in changes.contacts {
            let surface: SemanticSurface
            switch contact.kind {
            case .ground,.table,.edge: surface = .table
            case .floor: surface = .floor
            case .side,.wallX,.wallZ,.practiceWall: surface = .sideWall
            case .net: surface = .net
            }
            events.append(contact.kind.rawValue)
            reducer.reduce(.contact(.init(surface:surface,
                point:.init(x:Double(ball.position.x),z:Double(ball.position.z)),impactSpeed:Double(contact.impactSpeed))))
            if reducer.state.phase != .playing { break }
        }
        if reducer.state.phase == .playing && changes.didStop { reducer.reduce(.ballDead(.settled)) }
        let settled = match.score.leftPoints + match.score.rightPoints
        if settled != point {
            point = settled
            events.append("settled")
        }
        return snapshot
    }
}
