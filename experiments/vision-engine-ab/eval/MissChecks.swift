import Foundation
import simd
import BouncyBallCore

/// Run "eval/reach --replay [session.jsonl or HeadsetSessions-N.jsonl.gz]"
/// to rescore recorded attempts with the real 120 Hz contact solver.
@main @MainActor
enum MissChecks {
    struct Row: Codable {
        let session: String
        let kind: String
        let values: [String:Double]
        let tags: [String:String]
    }

    static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--replay" {
            let decoder = JSONDecoder()
            var groups = [String:[Row]]()
            while let line = readLine() {
                guard let row = try? decoder.decode(Row.self,from:Data(line.utf8)),
                      row.kind == "miss_clip" || row.kind == "miss_step" || row.kind == "miss_pose",
                      let id = row.values["clip"] else { continue }
                groups["\(row.session)-\(id)",default:[]].append(row)
            }
            var complete = 0
            for key in groups.keys.sorted() {
                guard let group = groups[key], let header = group.first(where:{$0.kind == "miss_clip"}),
                      let clip = try? MissedStroke.load(header:header.values,tags:header.tags,
                        rows:group.filter{$0.kind != "miss_clip"}.map(\.values)) else { continue }
                complete += 1
                let first = clip.steps.firstIndex { $0.test(scale:clip.scale,wall:clip.wall) != nil }
                let gaps = clip.steps.compactMap { step in step.pose.map { distance($0.position,step.ball)*clip.scale } }
                print(key,clip.wall ? "wall":"bot",clip.left ? "left":"right",
                      "steps",clip.steps.count,"missing poses",clip.steps.count-gaps.count,
                      "nearest center mm",gaps.min().map{String(Int($0*1000))} ?? "unknown",
                      "first replay contact",first.map{String($0)} ?? "miss")
            }
            print("Replayed",complete,"complete clips. Incomplete or invalid:",groups.count-complete)
            return
        }
        for wall in [false,true] {
            let q = simd_quatf(from:SIMD3<Float>(0,0,-1),to:[1,0,0])
            var hand = TimedPaddle(), capture = MissedStroke.Capture()
            var ball = TableTennisPhysicsController(configuration:LocalMatch.court,
                position:[-1,0.32,0],velocity:[-1,0,0])
            let scale: Float = 0.65
            // A late swing misses. Five samples within a tick exercise row splitting.
            for k in 0..<120 {
                let t = 10+Double(k)/120
                hand = .init()
                if k % 9 != 0 {
                    for j in -1...4 {
                        let time = t+Double(j)*0.003
                        hand.observe(time:time,position:[-1.036+Float(time-t)*2,0.32,0.21],
                                     orientation:q,scale:scale,received:time+0.024)
                    }
                }
                capture.append(ball,hand:hand,ending:t+1.0/120,moving:k>=51,assist:true,boost:wall)
            }
            let clip = capture.finish(missed:true,scale:scale,wall:wall,left:wall)!
            precondition(clip.steps.count == 60 && clip.steps.contains{$0.samples.isEmpty})
            var rows = [Row]()
            clip.record { kind,values,tags in
                precondition(values.count <= 64)
                rows.append(Row(session:"00000000-0000-0000-0000-000000000001",kind:kind,values:values,tags:tags))
            }
            let data = try JSONEncoder().encode(rows)
            let restored = try JSONDecoder().decode([Row].self,from:data)
            let copy = try MissedStroke.load(header:restored[0].values,tags:restored[0].tags,
                                              rows:restored.dropFirst().reversed().map(\.values))
            precondition(copy.steps.count == 60 && copy.wall == wall)
            for (a,b) in zip(clip.steps,copy.steps) {
                precondition(a.pose?.position == b.pose?.position && a.samples.count == b.samples.count)
                precondition(b.test(scale:scale,wall:wall) == nil)
            }
            let truncated = restored.filter { $0.values["i"] != 5 }
            precondition((try? MissedStroke.load(header:restored[0].values,tags:restored[0].tags,
                                                rows:truncated.dropFirst().map(\.values))) == nil)
            if !wall, let file = CommandLine.arguments.dropFirst().first {
                var lines = Data()
                for row in rows { lines.append(try JSONEncoder().encode(row)); lines.append(10) }
                try lines.write(to:URL(fileURLWithPath:file))
            }
            // Replaying the same motion with a ball in reach must produce contact.
            ball.position.z = 0.21
            capture.append(ball,hand:hand,ending:10+120.0/120,moving:true,assist:true,boost:wall)
            var control = capture
            precondition(capture.finish(missed:false,scale:scale,wall:wall,left:false) == nil)
            let positive = control.finish(missed:true,scale:scale,wall:wall,left:false)!
            precondition(positive.steps[0].test(scale:scale,wall:wall) != nil)
            capture.append(ball,hand:hand,ending:11,moving:false,assist:true,boost:wall)
            precondition(capture.finish(missed:true,scale:scale,wall:wall,left:false) == nil)
        }
        print("Miss replay passed: 2 modes, bounded window, gap, dense anchors, hit control, idle and truncated clip")
    }
}
