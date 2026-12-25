import Foundation
import BouncyBallCore
import simd

@main @MainActor
final class Peers {
    let link = MatchTransport()
    let host = CommandLine.arguments[1] == "host"
    let name = CommandLine.arguments[2]
    let folder = URL(fileURLWithPath:CommandLine.arguments[3])
    var authority = MatchAuthority(seed:20261225,limit:101)
    var replica = MatchReplica()
    var last = 0
    var joins = 0
    var frames = [LocalMatch.Snapshot]()
    var accepted = [StrokeInput]()
    var rejected = 0
    var corrections = [Float]()
    var rejoined = false
    var ended = false
    var lastSent: StrokeInput?
    var localHit = -1

    func send(_ packet: MatchPacket) {
        do { link.send(try packet.data) }
        catch { fail("encode: \(error)") }
    }

    func fail(_ reason: String) -> Never {
        print("FAIL",reason,"tick",last)
        exit(1)
    }

    func receiveHost(_ packet: MatchPacket) {
        switch packet {
        case .join(let identity):
            guard let start = authority.join(identity) else { fail("identity") }
            joins += 1
            send(start)
        case .acknowledge(let tick):
            guard tick == last, authority.connected else { fail("acknowledgement") }
            if authority.game.point == 100 {
                ended = true
                send(.finished(frames.last!))
                return
            }
            for _ in 0..<8 {
                let game = authority.game
                if game.match.rally.receiverReadySide == .left, abs(game.ball.position.x)>0.82,
                   game.point % 3 != 0, localHit != game.point {
                    if authority.localStroke(lateral:game.ball.position.z,aim:0.15,pace:1) { localHit = game.point }
                }
                let state = authority.advance()
                guard state.tick>last else { fail("no progress") }
                last = state.tick
                if !state.events.isEmpty || state.tick%8==0 {
                    frames.append(state)
                    send(.state(state))
                    break
                }
            }
        case .stroke(let input):
            let before = authority.game.snapshot
            if authority.receive(input) {
                guard before.velocity != authority.game.ball.velocity && authority.game.ball.velocity.x<0 else { fail("ineffective input") }
                accepted.append(input)
            } else { rejected += 1 }
        case .complete(let count):
            guard ended && count==100 else { fail("unexpected completion") }
            finish()
        default: fail("unexpected client packet")
        }
    }

    func receiveClient(_ packet: MatchPacket) {
        switch packet {
        case .start(let session,let snapshot,let seq):
            if let old = replica.session {
                guard old==session, snapshot.tick==last, snapshot.score==frames.last?.score else { fail("lost match on reconnect") }
            }
            joins += 1
            replica.start(session,snapshot,seq)
            if let stale = lastSent { send(.stroke(stale)) }
            send(.acknowledge(snapshot.tick))
        case .state(let state):
            guard replica.reconcile(state), !replica.reconcile(state) else { fail("duplicate snapshot") }
            corrections.append(replica.correction)
            frames.append(state)
            last = state.tick
            if state.point==50 && !rejoined {
                rejoined = true
                link.stop()
                Task { try? await Task.sleep(for:.milliseconds(350)); link.join(name:name) }
                return
            }
            if state.ready == .right, state.position.x>0.82, lastSent?.point != state.point,
               state.point%4 != 3, let input = replica.stroke(lateral:state.position.z,aim:-0.14,pace:1,
                                                              now:ProcessInfo.processInfo.systemUptime) {
                var obsolete = input
                obsolete.tick -= MatchAuthority.historyTicks+1
                send(.stroke(obsolete))
                send(.stroke(input))
                send(.stroke(input))
                lastSent = input
                accepted.append(input)
            }
            send(.acknowledge(last))
        case .finished(let state):
            guard state == frames.last, state.point==100 else { fail("end mismatch") }
            ended = true
            send(.complete(state.point))
            Task { try? await Task.sleep(for:.milliseconds(350)); finish() }
        default: fail("unexpected host packet")
        }
    }

    struct Evidence: Codable {
        let role: String
        let pid: Int32
        let joins, rejected: Int
        let frames: [LocalMatch.Snapshot]
        let strokes: [StrokeInput]
        let corrections: [Float]
    }

    func finish() -> Never {
        guard joins==2, ended else { fail("missing reconnect or end") }
        let data = Evidence(role:CommandLine.arguments[1],pid:getpid(),joins:joins,rejected:rejected,
                            frames:frames,strokes:accepted,corrections:corrections)
        do { try JSONEncoder().encode(data).write(to:folder.appendingPathComponent(data.role+".json"),options:.atomic) }
        catch { fail(error.localizedDescription) }
        print(data.role,frames.count,"packets",accepted.count,"strokes",rejected,"rejected")
        exit(0)
    }

    func run() async throws {
        link.report = { print($0) }
        link.connected = { if !self.host { self.send(.join(self.replica.player)) } }
        link.disconnected = { if self.host { self.authority.suspend() } }
        link.received = { data in
            do {
                let packet = try MatchPacket.decode(data)
                if self.host { self.receiveHost(packet) } else { self.receiveClient(packet) }
            } catch { self.fail(error.localizedDescription) }
        }
        if host { try link.host(name:name) } else { link.join(name:name) }
        try await Task.sleep(for:.seconds(150))
        fail("timeout")
    }

    static func main() async throws { try await Peers().run() }
}
