import Foundation
import BouncyBallCore
import simd

@main
struct NetworkTrials {
    enum Strategy: String, CaseIterable, Codable {
        case replication, trajectory, rollback, validation, reconciliation
    }
    struct Link {
        var random: SeededRandomNumberGenerator
        let rtt: Int
        let impaired: Bool
        var drops = 0
        mutating func delay() -> Int {
            let lost = impaired && random.nextUnitDouble()<0.02
            if lost { drops += 1 }
            let jitter = impaired ? random.next(in:-10...10) : 0
            let ms = Double(rtt)/2 + jitter + (lost ? Double(rtt) : 0)
            return max(1,Int((ms*0.12).rounded()))
        }
    }
    struct Trial: Codable {
        let mode: Strategy
        let point, rtt, lost, delay, heldTicks: Int
        let impaired, rejected, disagreement, peerMismatch: Bool
        let corrections: [Float]
        let settled, offline: LocalMatch.Snapshot
    }

    static func compare(_ source: MatchAuthority, fixture: StrokeInput, offline: LocalMatch.Snapshot,
                        link: Link, mode: Strategy) -> Trial {
        var network = link
        var host = source
        var replica = MatchReplica()
        replica.start(host.session,host.game.snapshot,host.lastSequence)
        let delay = network.delay()+network.delay()
        var accepted = false
        var incoming = [(Int,LocalMatch.Snapshot)]()
        var corrections = [Float]()
        var finish: LocalMatch.Snapshot?
        var elapsed = 0
        var lastDelivery = 0
        var held = 0
        var displayed = host.game.ball.position
        while elapsed<600 {
            if elapsed == delay && finish == nil {
                accepted = host.receive(fixture,rewind:mode == .rollback || mode == .reconciliation)
            }
            if finish == nil {
                let frame = mode == .reconciliation ? host.advanceForNetwork() : host.advance()
                if frame == nil { held += 1 }
                if let s = frame {
                if s.point>source.game.point { finish = s }
                if elapsed%4==0 || !s.events.isEmpty {
                    lastDelivery = max(lastDelivery,elapsed+network.delay())
                    incoming.append((lastDelivery,s))
                }
                }
            }
            while let (due,frame) = incoming.first, due<=elapsed {
                incoming.removeFirst()
                let prior = displayed
                precondition(replica.reconcile(frame))
                if mode == .replication || mode == .rollback {
                    displayed = frame.position
                } else {
                    replica.predict(through:source.game.tick+elapsed+1)
                    displayed = replica.predicted!.position
                    if mode == .reconciliation && frame.point==source.game.point {
                        displayed = prior+(displayed-prior)*0.45
                    }
                }
                corrections.append(distance(prior,displayed))
            }
            if mode == .trajectory || mode == .reconciliation {
                replica.predict(through:source.game.tick+elapsed+2)
                let target = replica.predicted!.position
                displayed = mode == .trajectory ? target : displayed+(target-displayed)*0.45
            }
            if let finish, replica.authoritative?.tick==finish.tick { break }
            elapsed += 1
        }
        guard let finish else { fatalError("point did not settle") }
        return Trial(mode:mode,point:finish.point,rtt:link.rtt,lost:network.drops,delay:delay,heldTicks:held,impaired:link.impaired,
                     rejected:!accepted,disagreement:finish.score != offline.score || finish.server != offline.server,
                     peerMismatch:replica.authoritative != finish,corrections:corrections,settled:finish,offline:offline)
    }

    static func main() throws {
        var base = MatchAuthority(seed:20261225,limit:101)
        _ = base.join(UUID())
        var results = [Trial]()
        for point in 0..<100 {
            // Reach a legal receiver window via the same serve and left-side
            // stroke used for every treatment. Fork before the timed input.
            for _ in 0..<500 {
                let game = base.game
                if game.match.rally.receiverReadySide == .right && game.ball.position.x>0.79 { break }
                if game.match.rally.receiverReadySide == .left && game.ball.position.x < -0.79 {
                    _ = base.localStroke(lateral:game.ball.position.z,aim:0.12,pace:1)
                }
                _ = base.advance()
                precondition(base.game.point == point,"no right-side opportunity")
            }
            let source = base
            let stroke = StrokeInput(sequence:point+1,tick:base.game.tick,point:point,timestamp:Double(base.game.tick)/120,
                lateral:base.game.ball.position.z,aim:Float(point%7-3)*0.1,pace:0.92+Float(point%5)*0.05)
            precondition(base.receive(stroke))
            var offline = base.advance()
            while offline.point==point { offline = base.advance() }
            for rtt in [20,50,100,150] {
                for impaired in [false,true] {
                    let link = Link(random:.init(seed:20261225+UInt64(point*1000+rtt)),rtt:rtt,impaired:impaired)
                    for mode in Strategy.allCases {
                        results.append(compare(source,fixture:stroke,offline:offline,link:link,mode:mode))
                    }
                }
            }
        }
        try JSONEncoder().encode(results).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        print(results.count,"trials",results.filter(\.peerMismatch).count,"settled peer mismatches")
    }
}
