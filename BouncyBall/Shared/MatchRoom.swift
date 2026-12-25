import Foundation
import BouncyBallCore

/// A real-time host owns the match clock and pauses it across disconnections.
@MainActor
final class MatchRoom {
    private let transport = MatchTransport()
    private var authority: MatchAuthority
    private var clock: Task<Void,Never>?
    private var nextServe = 0.0
    var onState: ((LocalMatch.Snapshot)->Void)?
    var onStatus: ((String)->Void)?
    var onStroke: ((StrokeInput,Bool)->Void)?
    var snapshot: LocalMatch.Snapshot { authority.game.snapshot }
    var connected: Bool { authority.connected }
    var port: UInt16? { transport.port }

    init(seed: UInt64, limit: Int = 7) {
        authority = MatchAuthority(seed:seed,limit:limit)
    }

    func start(name: String) throws {
        transport.report = { [weak self] text in self?.onStatus?(text) }
        transport.disconnected = { [weak self] in
            self?.authority.suspend()
            self?.onStatus?("Waiting to reconnect")
        }
        transport.received = { [weak self] data in
            guard let self else { return }
            do {
                switch try MatchPacket.decode(data) {
                case .join(let player):
                    guard let response = authority.join(player) else {
                        onStatus?("Room already occupied")
                        return
                    }
                    send(response)
                    onStatus?("Connected")
                    nextServe = ProcessInfo.processInfo.systemUptime+1
                case .stroke(let input):
                    let accepted = authority.receive(input)
                    onStroke?(input,accepted)
                default: break
                }
            } catch { onStatus?("Invalid match data") }
        }
        try transport.host(name:name)
        clock = Task { [weak self] in
            var last = ProcessInfo.processInfo.systemUptime
            var bank = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(4))
                guard let self, !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                bank += min(now-last,0.1)
                last = now
                while bank>=1.0/120 {
                    bank -= 1.0/120
                    if connected { advance(now) }
                }
            }
        }
    }

    private func send(_ packet: MatchPacket) {
        do { transport.send(try packet.data) }
        catch { onStatus?("Could not encode match state") }
    }

    private func advance(_ now: Double) {
        guard snapshot.winner == nil, now>=nextServe, let frame = authority.advanceForNetwork() else { return }
        if frame.events.contains("settled") { nextServe = now+0.85 }
        if frame.tick%4==0 || !frame.events.isEmpty {
            send(.state(frame))
            if frame.winner != nil { send(.finished(frame)) }
        }
        onState?(frame)
    }

    @discardableResult
    func strike(lateral: Float, aim: Float, pace: Float) -> Bool {
        authority.localStroke(lateral:lateral,aim:aim,pace:pace)
    }

    func stop() {
        clock?.cancel()
        clock = nil
        transport.stop()
        authority.suspend()
    }
}
