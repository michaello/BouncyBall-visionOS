import Foundation
import BouncyBallCore
import simd

struct StrokeInput: Codable {
    var sequence, tick, point: Int
    var timestamp: Double
    var lateral, aim, pace: Float
}

enum MatchPacket: Codable {
    case join(UUID)
    case start(UUID, LocalMatch.Snapshot, Int)
    case stroke(StrokeInput)
    case state(LocalMatch.Snapshot)
    case acknowledge(Int)
    case finished(LocalMatch.Snapshot)
    case complete(Int)

    var data: Data { get throws { try JSONEncoder().encode(self) } }
    static func decode(_ data: Data) throws -> Self { try JSONDecoder().decode(Self.self,from:data) }
}

struct MatchAuthority {
    let session = UUID()
    private(set) var player: UUID?
    private(set) var lastSequence = 0
    private(set) var lastTimestamp = -Double.infinity
    private(set) var game: LocalMatch
    private(set) var connected = false

    init(seed: UInt64, limit: Int = 7) { game = LocalMatch(seed:seed,limit:limit) }

    mutating func join(_ identity: UUID) -> MatchPacket? {
        guard player == nil || player == identity else { return nil }
        player = identity
        connected = true
        return .start(session,game.snapshot,lastSequence)
    }

    mutating func suspend() { connected = false }

    mutating func receive(_ stroke: StrokeInput) -> Bool {
        guard connected, stroke.sequence > lastSequence, stroke.timestamp.isFinite,
              stroke.timestamp >= lastTimestamp, stroke.point == game.point,
              stroke.tick >= game.tick-24, stroke.tick <= game.tick else { return false }
        lastSequence = stroke.sequence
        lastTimestamp = stroke.timestamp
        return game.strike(.right,lateral:stroke.lateral,aim:stroke.aim,pace:stroke.pace)
    }

    @discardableResult
    mutating func localStroke(lateral: Float, aim: Float, pace: Float) -> Bool {
        connected && game.strike(.left,lateral:lateral,aim:aim,pace:pace)
    }

    mutating func advance() -> LocalMatch.Snapshot {
        guard connected else { return game.snapshot }
        if game.needsServe { game.serve() }
        return game.step()
    }
}

struct MatchReplica {
    let player = UUID()
    private(set) var session: UUID?
    private(set) var sequence = 0
    private(set) var authoritative: LocalMatch.Snapshot?
    private(set) var predicted: TableTennisPhysicsController?
    private(set) var predictionTick = 0
    private(set) var correction: Float = 0

    mutating func start(_ id: UUID, _ state: LocalMatch.Snapshot, _ acknowledged: Int) {
        session = id
        sequence = acknowledged
        authoritative = nil
        predicted = nil
        _ = reconcile(state)
    }

    mutating func stroke(lateral: Float, aim: Float, pace: Float, now: Double) -> StrokeInput? {
        guard let state = authoritative, state.ready == .right else { return nil }
        sequence += 1
        return StrokeInput(sequence:sequence,tick:state.tick,point:state.point,timestamp:now,
                           lateral:lateral,aim:aim,pace:pace)
    }

    mutating func predict(through tick: Int) {
        guard let current = authoritative else { return }
        while predictionTick < min(tick,current.tick+24) {
            _ = predicted?.step(dt:LocalMatch.dt)
            predictionTick += 1
        }
    }

    mutating func reconcile(_ state: LocalMatch.Snapshot) -> Bool {
        if let current = authoritative, state.tick <= current.tick || state.point < current.point { return false }
        predict(through:state.tick)
        correction = predicted.map { distance($0.position,state.position) } ?? 0
        predicted = .init(configuration:LocalMatch.court,position:state.position,
                          velocity:state.velocity,angularVelocity:state.spin)
        predictionTick = state.tick
        authoritative = state
        return true
    }
}
