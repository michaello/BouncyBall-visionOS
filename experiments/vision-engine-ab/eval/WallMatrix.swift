import Foundation
import simd

/// The same 525 incoming balls are struck once directly and once with assistance.
/// The real practice session advances from feed to board, miss or the four-second limit.
@main @MainActor
enum WallMatrix {
    typealias V = SIMD3<Float>
    static let ticks = [62, 80, 95, 105, 120]
    static let yaws: [Float] = [-24, -12, -6, 0, 6, 12, 24]
    static let pitches: [Float] = [-12, -6, 0, 6, 12]

    struct Flight: Equatable {
        let launch: LocalMatch.Snapshot
        let end: LocalMatch.Snapshot
        let bounces: Int

        var reachedBoard: Bool { end.events.contains("practiceWall") }
    }

    static func feed(_ tick: Int) -> PracticeSession {
        let session = PracticeSession(mode: .wall)
        for _ in 0..<tick { session.step() }
        precondition(session.snapshot.ready == .left)
        return session
    }

    static func shoot(_ tick: Int, face: V, velocity: V, assisted: Bool) -> Flight {
        let session = feed(tick)
        let before = session.snapshot
        let stroke = WallStroke(orientation: simd_quatf(from: [0, 0, -1], to: face), velocity: velocity)
        precondition(session.strikeWall(lateral: before.position.z, stroke: stroke, speedAssist: assisted))
        let launch = session.snapshot
        // Independent contact oracle. Use the requested face before quaternion conversion.
        // At 0.4 m/s the full boost is 0.8 m/s. The two faster speeds receive none.
        let impulse = velocity + (assisted && velocity.x == 0.4 ? face * 0.8 : .zero)
        let expected = PaddleSweep.rebound(ballVelocity: before.velocity, ballSpin: before.spin,
                                          paddleVelocity: impulse, faceNormal: face, radius: LocalMatch.court.radius)
        precondition(distance(launch.velocity, expected.velocity) < 0.00002, "Face tilt or lift changed")
        precondition(distance(launch.spin, expected.angularVelocity) < 0.0005, "Unexpected spin")
        var bounces = 0
        var frame = launch
        for _ in 0..<480 {
            frame = session.step()
            if frame.events.contains("table") { bounces += 1 }
            if frame.events.contains("practiceWall") || frame.events.contains("settled") { break }
        }
        // step() clears events before snapshot is read, so retain the returned frame.
        return Flight(launch: launch, end: frame, bounces: bounces)
    }

    static func follows(_ z: Float, _ yaw: Float) -> Bool {
        yaw == 0 ? abs(z) < 0.0001 : z * yaw > 0
    }

    static func main() {
        var cases = 0, equal = 0, slowRaw = 0, slowGuided = 0, verticalChanges = 0
        var maxOffAxis: Float = 0
        for tick in ticks {
            for yaw in yaws {
                for pitch in pitches {
                    let face = normalize(V(1, tan(pitch * .pi / 180), tan(yaw * .pi / 180)))
                    for speed: Float in [0.4, 1.4, 2.4] {
                        let raw = shoot(tick, face: face, velocity: [speed, 0, 0], assisted: false)
                        let guided = shoot(tick, face: face, velocity: [speed, 0, 0], assisted: true)
                        cases += 1
                        for shot in [raw, guided] {
                            precondition(follows(shot.launch.velocity.z, yaw), "Yaw reversed on launch")
                            if shot.reachedBoard {
                                precondition(follows(shot.end.position.z, yaw), "Yaw reversed on board")
                                precondition(shot.end.velocity.x < 0 && shot.end.score.leftPoints == 1)
                            }
                        }
                        if speed > 1 {
                            precondition(raw == guided && guided.reachedBoard, "Strong stroke changed")
                            equal += 1
                        } else {
                            slowRaw += raw.reachedBoard ? 1 : 0
                            slowGuided += guided.reachedBoard ? 1 : 0
                            let delta = guided.launch.velocity - raw.launch.velocity
                            precondition(dot(delta, face) > 0)
                            maxOffAxis = max(maxOffAxis, length(cross(delta, face)))
                            if pitch == 0 { precondition(abs(delta.y) < 0.00001, "Level bat acquired lift") }
                            if guided.launch.velocity.y * raw.launch.velocity.y < 0 { verticalChanges += 1 }
                        }
                    }
                }
            }
        }
        print("Wall matrix:", cases, "pairs, ordinary/fast identical:", equal, "/ 350")
        print("Slow board contacts, direct:", slowRaw, "assisted:", slowGuided, "/ 175")
        print("Lateral sign reversals: 0, max off-normal change:", maxOffAxis, "m/s, pitched vertical crossings:", verticalChanges)
        precondition(cases == 525 && equal == 350 && slowGuided == 175 && slowRaw < slowGuided)
        precondition(maxOffAxis < 0.00002)
        controls()
    }

    static func controls() {
        let face = V(1, 0, 0)
        for speed: Float in [1.4, 2.4] {
            for velocity in [V(speed, 0, 0.7), V(speed, 0, -0.7), V(speed, 0.7, 0), V(speed, -0.7, 0)] {
                let direct = shoot(80, face: face, velocity: velocity, assisted: false)
                let assisted = shoot(80, face: face, velocity: velocity, assisted: true)
                precondition(direct == assisted)
                if velocity.z != 0 { precondition(direct.launch.velocity.z * velocity.z > 0) }
            }
        }
        let flat = simd_quatf(from: [0, 0, -1], to: face)
        for v in [V.zero, V(0.09, 0, 0), V(-0.4, 0, 0), V(0, 0.6, 0), V(0.4, 0, 1.5)] {
            precondition(WallStroke(orientation: flat, velocity: v).weakStrokeBoost == 0)
        }
        let stroke = WallStroke(orientation: flat, velocity: [0.4, 0, 0])
        let cold = PracticeSession(mode: .wall)
        precondition(!cold.strikeWall(lateral: 0, stroke: stroke, speedAssist: true))
        let session = feed(80)
        let initial = session.snapshot
        for lateral: Float in [.nan, .infinity, 0.3] {
            precondition(!session.strikeWall(lateral: lateral, stroke: stroke, speedAssist: true))
        }
        for bad in [WallStroke(orientation: simd_quatf(vector: .zero), velocity: stroke.velocity),
                    WallStroke(orientation: flat, velocity: [.nan, 0, 0]),
                    WallStroke(orientation: flat, velocity: [-3, 0, 0])] {
            precondition(!session.strikeWall(lateral: 0, stroke: bad, speedAssist: true))
        }
        precondition(initial == session.snapshot, "Rejected input changed live play")
        print("8 cross-axis pairs, 5 boost exclusions and 7 rejected inputs passed")
    }
}
