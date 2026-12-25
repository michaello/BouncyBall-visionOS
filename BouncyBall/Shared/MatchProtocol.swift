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
    private var history = [LocalMatch]()
    private var replayedHit = false
    private var settlementWait = 0
    // 150 ms RTT, one retransmission and 20 ms combined jitter at 120 Hz.
    static let historyTicks = 40

    init(seed: UInt64, limit: Int = 7) { game = LocalMatch(seed:seed,limit:limit) }

    mutating func join(_ identity: UUID) -> MatchPacket? {
        guard player == nil || player == identity else { return nil }
        player = identity
        connected = true
        return .start(session,game.snapshot,lastSequence)
    }

    mutating func suspend() { connected = false }

    mutating func receive(_ stroke: StrokeInput, rewind: Bool = true) -> Bool {
        guard connected, stroke.sequence > lastSequence, stroke.timestamp.isFinite,
              stroke.timestamp >= lastTimestamp, stroke.point == game.point,
              stroke.tick >= max(0,game.tick-Self.historyTicks), stroke.tick <= game.tick else { return false }
        lastSequence = stroke.sequence
        lastTimestamp = stroke.timestamp
        if rewind && stroke.tick < game.tick {
            // Never undo a settled point or any other accepted stroke.
            guard var past = history.last(where: { $0.tick == stroke.tick }),
                  past.point == game.point,
                  past.strike(.right,lateral:stroke.lateral,aim:stroke.aim,pace:stroke.pace) else { return false }
            while past.tick < game.tick {
                let frame = past.step()
                guard frame.point == game.point, !past.needsServe else { return false }
            }
            game = past
            replayedHit = true
        } else if !game.strike(.right,lateral:stroke.lateral,aim:stroke.aim,pace:stroke.pace) {
            return false
        }
        history.removeAll(keepingCapacity:true)
        return true
    }

    @discardableResult
    mutating func localStroke(lateral: Float, aim: Float, pace: Float) -> Bool {
        guard connected && game.strike(.left,lateral:lateral,aim:aim,pace:pace) else { return false }
        history.removeAll(keepingCapacity:true)
        return true
    }

    /// Keep the last playable state while a right-side stroke can still
    /// arrive. Never publish a tentative score or a repeated contact.
    mutating func advanceForNetwork() -> LocalMatch.Snapshot? {
        guard connected else { return nil }
        if game.match.rally.receiverReadySide == .right && settlementWait < Self.historyTicks {
            var candidate = game
            if candidate.step().point != game.point {
                settlementWait += 1
                return nil
            }
        }
        settlementWait = 0
        return advance()
    }

    mutating func advance() -> LocalMatch.Snapshot {
        guard connected else { return game.snapshot }
        if game.needsServe { game.serve() }
        history.append(game)
        if history.count>Self.historyTicks { history.removeFirst() }
        var frame = game.step()
        if replayedHit {
            frame.events.insert("hit-right",at:0)
            replayedHit = false
        }
        return frame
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
