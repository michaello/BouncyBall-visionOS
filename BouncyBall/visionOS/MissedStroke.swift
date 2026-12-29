import Foundation
import simd
import BouncyBallCore

/// A half-second court-space recording. No head poses, raw joints, camera
/// images or world transforms. A gap stays a gap when replayed.
struct MissedStroke {
    typealias V = SIMD3<Float>
    typealias Ball = TableTennisPhysicsController
    typealias Values = [String:Double]
    struct Step {
        let end: Double
        let ball: V
        let velocity: V
        let spin: V
        let rolling: Bool
        let samples: [TimedPaddle.Pose]
        let assist: Bool
        let boost: Bool

        var pose: TimedPaddle.Pose? {
            let t = end - 1.0/120
            guard let a = samples.first, a.time <= t,
                  let b = samples.dropFirst().first, b.time >= t else { return nil }
            let f = Float((t-a.time)/(b.time-a.time))
            return .init(time:t,received:b.received,position:a.position+(b.position-a.position)*f,
                         orientation:simd_slerp(a.orientation,b.orientation,f))
        }

        func test(scale: Float, wall: Bool, assist override: Bool? = nil) -> TimedPaddle.Contact? {
            var court = LocalMatch.court
            if wall { court.hasNet = false; court.practiceWallX = 0 }
            var state = Ball(configuration:court,position:ball,velocity:velocity,angularVelocity:spin)
            if rolling { state.supportedSurface = .table }
            return TimedPaddle.replay(samples).contact(ball:state,ending:end,scale:scale,
                assist:override ?? assist,boost:boost)
        }
    }

    let steps: [Step]
    let scale: Float
    let wall: Bool
    let left: Bool

    struct Capture {
        private var recent = [Step]()
        private var closest = Float.infinity
        private var keepThrough = -Double.infinity
        private var attempted = false

        mutating func append(_ ball: Ball, hand: TimedPaddle, ending end: Double, moving: Bool,
                             assist: Bool, boost: Bool) {
            let samples = hand.window(ending:end)
            let step = Step(end:end,ball:ball.position,velocity:ball.velocity,spin:ball.angularVelocity,
                            rolling:ball.supportedSurface == .table,samples:samples,assist:assist,boost:boost)
            if moving && !samples.isEmpty { attempted = true }
            let gap = step.pose.map { distance($0.position,step.ball) } ?? .infinity
            if moving && gap < closest { closest = gap; keepThrough = end + 0.12 }
            // Keep the approach and 120 ms after the closest moving sample.
            // A long roll to the edge must not evict the attempted strike.
            if recent.count == 60 {
                if end > keepThrough && closest.isFinite { return }
                recent.removeFirst()
            }
            recent.append(step)
        }

        mutating func finish(missed: Bool, scale: Float, wall: Bool, left: Bool) -> MissedStroke? {
            defer { self = .init() }
            guard missed, attempted, !recent.isEmpty else { return nil }
            return MissedStroke(steps:recent,scale:scale,wall:wall,left:left)
        }
    }

    // Split a dense bracket across two rows only when necessary. The recorder
    // allows 64 numbers per event and the phone relay retains numeric values.
    func record(_ send: (String,Values,[String:String]) -> Void) {
        guard let first = steps.first else { return }
        let id = (first.end * 1_000_000).rounded()
        let tags = ["mode":wall ? "Wall":"Bot","side":left ? "left":"right"]
        send("miss_clip",["clip":id,"format":1,"origin":first.end,
                          "count":Double(steps.count),"scale":Double(scale)],tags)
        for (i,s) in steps.enumerated() {
            let common: Values = ["clip":id,"i":Double(i)]
            var v = common
            v["t"] = s.end-first.end
            v["n"] = Double(s.samples.count)
            v["edge"] = s.assist ? 1:0
            v["boost"] = s.boost ? 1:0
            v["rolling"] = s.rolling ? 1:0
            for j in 0..<3 {
                v["b\(j)"] = Double(s.ball[j])
                v["v\(j)"] = Double(s.velocity[j])
                v["s\(j)"] = Double(s.spin[j])
            }
            for (k,p) in s.samples.enumerated() {
                if k == 4 { send("miss_step",v,tags); v = common }
                v["t\(k)"] = p.time-first.end
                v["r\(k)"] = p.received-first.end
                for j in 0..<3 { v["p\(k)\(j)"] = Double(p.position[j]) }
                for j in 0..<4 { v["q\(k)\(j)"] = Double(p.orientation.vector[j]) }
            }
            send(s.samples.count > 4 ? "miss_pose":"miss_step",v,tags)
        }
    }

    enum ReadError: Error { case incomplete }
    static func load(header: Values, tags: [String:String], rows: [Values]) throws -> Self {
        guard header["format"] == 1, let count = header["count"].flatMap(Int.init(exactly:)),
              (1...60).contains(count), let scale = header["scale"], (0.39...1.11).contains(scale),
              let clip = header["clip"], let origin = header["origin"], origin.isFinite,
              ["Wall","Bot"].contains(tags["mode"] ?? ""),
              ["left","right"].contains(tags["side"] ?? "") else { throw ReadError.incomplete }
        var fields = Array(repeating:Values(),count:count)
        for row in rows {
            guard row["clip"] == clip, let i = row["i"].flatMap(Int.init(exactly:)),
                  fields.indices.contains(i) else { throw ReadError.incomplete }
            fields[i].merge(row) { old,_ in old }
        }
        var result = [Step]()
        for row in fields {
            func value(_ key:String) throws -> Double {
                guard let n = row[key], n.isFinite, abs(n) < 1e6 else { throw ReadError.incomplete }
                return n
            }
            func vector(_ key:String) throws -> V {
                try V(Float(value(key+"0")),Float(value(key+"1")),Float(value(key+"2")))
            }
            // Restore the original monotonic clock before subtracting a step.
            // Rebasing alone can move an exact boundary by one floating-point unit.
            let t = try origin + value("t")
            guard let n = Int(exactly:try value("n")), (0...7).contains(n), t > (result.last?.end ?? -1)
                else { throw ReadError.incomplete }
            var poses = [TimedPaddle.Pose]()
            for j in 0..<n {
                let q = try SIMD4<Float>(vector("q\(j)"),Float(value("q\(j)3")))
                let time = try origin + value("t\(j)")
                guard (0.99...1.01).contains(length_squared(q)), time > (poses.last?.time ?? -.infinity)
                    else { throw ReadError.incomplete }
                poses.append(try .init(time:time,received:origin+value("r\(j)"),position:vector("p\(j)"),
                                       orientation:simd_quatf(vector:q)))
            }
            result.append(try Step(end:t,ball:vector("b"),velocity:vector("v"),spin:vector("s"),
                               rolling:value("rolling")==1,samples:poses,assist:value("edge")==1,boost:value("boost")==1))
        }
        return .init(steps:result,scale:Float(scale),wall:tags["mode"]=="Wall",left:tags["side"]=="left")
    }
}
