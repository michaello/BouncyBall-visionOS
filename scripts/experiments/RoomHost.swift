import Foundation
import BouncyBallCore

@main @MainActor
struct RoomHost {
    static func main() async throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let room = MatchRoom(seed:20261225,limit:101)
        let events = dir.appendingPathComponent("host.jsonl")
        guard FileManager.default.createFile(atPath:events.path,contents:nil) else { exit(1) }
        let log = try FileHandle(forWritingTo:events)
        func record(_ values: [String:Any]) {
            do { try log.write(contentsOf:JSONSerialization.data(withJSONObject:values)+Data([10])) }
            catch { exit(1) }
        }
        room.onStatus = { status in record(["status":status]) }
        room.onStroke = { input,accepted in
            record(["sequence":input.sequence,"tick":input.tick,"point":input.point,"accepted":accepted])
        }
        room.onState = { frame in
            // Independent practice opponent. Feed back only serves coming
            // from the right. A successful remote return can win a point.
            if frame.ready == .left && frame.position.x < -0.79 && frame.server == .right {
                _ = room.strike(lateral:frame.position.z,aim:0.10,pace:1.1)
            }
            if !frame.events.isEmpty {
                record(["events":frame.events,"tick":frame.tick,"point":frame.point,
                        "left":frame.score.leftPoints,"right":frame.score.rightPoints,"serve":frame.server.rawValue])
            }
        }
        try room.start(name:CommandLine.arguments[2])
        for _ in 0..<300 {
            if let port = room.port, port > 0 {
                try String(port).write(to:dir.appendingPathComponent("port"),atomically:true,encoding:.utf8)
                break
            }
            try await Task.sleep(for:.milliseconds(50))
        }
        try await Task.sleep(for:.seconds(300))
        room.stop()
    }
}
