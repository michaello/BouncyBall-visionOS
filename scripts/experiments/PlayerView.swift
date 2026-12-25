import Foundation
import RealityKit

@MainActor
enum PlayerView {
    struct Record: Decodable {
        struct Frame: Decodable {
            let t: Double
            let ball, pivot: SIMD3<Float>
        }
        struct Event: Decodable { let time: Double }
        let grip, label, assist: String
        let frames: [Frame]
        let events: [Event]
    }
    struct Replay: Decodable { let records: [Record] }

    static func run(_ dir: URL, _ capture: Capture, _ ball: Entity, _ paddle: Entity) async throws {
        let data = try Data(contentsOf: dir.appendingPathComponent("metrics.json"))
        let records = try JSONDecoder().decode(Replay.self, from: data).records
        let (_,eye,target,lens) = Materials.shots.first { $0.0 == "player" }!
        capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/lens)
        capture.camera.look(at:target,from:eye,relativeTo:nil)
        var probes = [String:Double]()
        for r in records where r.grip == "bare" && r.label == "forehand" {
            let time = r.events[0].time
            let sample = r.frames.min { abs($0.t-time-0.10)<abs($1.t-time-0.10) }!
            ball.position = sample.ball
            paddle.orientation = simd_quatf(angle:-Float.pi/2, axis:[0,1,0])
            // Bare hand fixture maps the pivot to the blade centre. The
            // authored blade sits 29 mm above its local modelling origin.
            paddle.position = sample.pivot + SIMD3(0,0.091,0)
            probes[r.assist] = sample.t
            for mask in ["full","noBall","noPaddle"] {
                ball.isEnabled = mask != "noBall"
                paddle.isEnabled = mask != "noPaddle"
                _ = try await capture.render()
                _ = try await capture.save(dir.appendingPathComponent(r.assist+"-"+mask+".png"))
            }
        }
        try JSONEncoder().encode(probes).write(to:dir.appendingPathComponent("playerTimes.json"))
    }
}
