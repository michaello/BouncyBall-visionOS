import Foundation
import simd

// Replays a recorded rally by stepping the shared physics core on simulated time and
// re-seeding the exact recorded ball state at each shot. No wall clock and no
// renderer state is involved, so the same record plays back identically on every
// platform. Hosts read `controller` each frame and map positions into their scene.
struct TableTennisRallyReplayer {
    let record: TableTennisRallyRecord
    private(set) var controller: TableTennisPhysicsController
    private(set) var elapsed: Double = 0
    private(set) var nextShotIndex = 0
    private(set) var lastShotLabel = ""
    private(set) var appliedShotCount = 0

    init(record: TableTennisRallyRecord) {
        self.record = record
        let first = record.shots.first
        controller = TableTennisPhysicsController(
            configuration: record.physicsConfiguration,
            position: first?.position ?? SIMD3<Float>(0, record.ballRadius, 0),
            velocity: first?.velocity ?? .zero,
            angularVelocity: first?.angularVelocity ?? .zero
        )
        lastShotLabel = first?.label ?? ""
    }

    var isFinished: Bool {
        guard nextShotIndex >= record.shots.count else { return false }
        let nearGround = controller.position.y <= record.ballRadius + 0.05
        return controller.isStopped ||
            controller.position.y < -0.25 ||
            abs(controller.position.x) > 2.74 * 0.66 ||
            (nearGround && length(controller.velocity) < 0.18)
    }

    mutating func step(dt: Float) -> TableTennisPhysicsController.StepEvents {
        while nextShotIndex < record.shots.count, elapsed >= record.shots[nextShotIndex].time {
            let shot = record.shots[nextShotIndex]
            controller = TableTennisPhysicsController(
                configuration: record.physicsConfiguration,
                position: shot.position,
                velocity: shot.velocity,
                angularVelocity: shot.angularVelocity
            )
            lastShotLabel = shot.label
            appliedShotCount = nextShotIndex
            nextShotIndex += 1
        }
        elapsed += Double(dt)
        return controller.step(dt: dt)
    }
}

struct TableTennisGameReplayPlayer {
    let replay: TableTennisGameReplay
    private(set) var elapsed: Double = 0
    private(set) var isPlaying = false
    private(set) var playbackRate = 1.0

    init(replay: TableTennisGameReplay, startsPlaying: Bool = false) {
        self.replay = replay
        isPlaying = startsPlaying
    }

    var duration: Double { replay.duration }
    var currentFrame: TableTennisGameReplayFrame? { frame(at: elapsed) }

    mutating func setPlaying(_ playing: Bool) {
        isPlaying = playing && elapsed < duration
    }

    mutating func setPlaybackRate(_ rate: Double) {
        playbackRate = min(max(rate, 0.5), 2.0)
    }

    @discardableResult
    mutating func step(dt: Double) -> TableTennisGameReplayFrame? {
        guard isPlaying else { return currentFrame }
        return seek(to: elapsed + dt * playbackRate)
    }

    @discardableResult
    mutating func seek(to time: Double) -> TableTennisGameReplayFrame? {
        elapsed = min(max(time, 0), duration)
        if elapsed >= duration {
            isPlaying = false
        }
        return currentFrame
    }

    @discardableResult
    mutating func seekToPreviousEvent() -> TableTennisGameReplayFrame? {
        let threshold = elapsed - 0.02
        let target = replay.events.last(where: { $0.time < threshold })?.time ?? 0
        return seek(to: target)
    }

    @discardableResult
    mutating func seekToNextEvent() -> TableTennisGameReplayFrame? {
        let threshold = elapsed + 0.02
        let target = replay.events.first(where: { $0.time > threshold })?.time ?? duration
        return seek(to: target)
    }

    func frame(at time: Double) -> TableTennisGameReplayFrame? {
        let frames = replay.frames
        guard let first = frames.first else { return nil }
        if time <= first.time { return first }
        guard let last = frames.last else { return nil }
        if time >= last.time { return last }

        var lower = 0
        var upper = frames.count - 1
        while lower + 1 < upper {
            let middle = (lower + upper) / 2
            if frames[middle].time <= time {
                lower = middle
            } else {
                upper = middle
            }
        }

        let before = frames[lower]
        let after = frames[upper]
        let span = max(after.time - before.time, 0.000_001)
        let progress = Float(min(max((time - before.time) / span, 0), 1))
        return Self.interpolate(from: before, to: after, progress: progress, time: time)
    }

    private static func interpolate(
        from before: TableTennisGameReplayFrame,
        to after: TableTennisGameReplayFrame,
        progress: Float,
        time: Double
    ) -> TableTennisGameReplayFrame {
        var result = before
        result.time = time
        result.ball = interpolatePose(before.ball, after.ball, progress: progress)
        result.ballVelocity = simd_mix(before.ballVelocity, after.ballVelocity, SIMD3<Float>(repeating: progress))
        result.ballAngularVelocity = simd_mix(before.ballAngularVelocity, after.ballAngularVelocity, SIMD3<Float>(repeating: progress))
        result.leftPaddle = interpolateOptionalPose(before.leftPaddle, after.leftPaddle, progress: progress)
        result.rightPaddle = interpolateOptionalPose(before.rightPaddle, after.rightPaddle, progress: progress)
        result.netImpactFlashRemaining = before.netImpactFlashRemaining + (after.netImpactFlashRemaining - before.netImpactFlashRemaining) * progress
        return result
    }

    private static func interpolateOptionalPose(
        _ before: TableTennisReplayPose?,
        _ after: TableTennisReplayPose?,
        progress: Float
    ) -> TableTennisReplayPose? {
        switch (before, after) {
        case (.some(let lhs), .some(let rhs)):
            return interpolatePose(lhs, rhs, progress: progress)
        case (.some(let pose), .none):
            return pose
        case (.none, .some(let pose)):
            return progress >= 1 ? pose : nil
        case (.none, .none):
            return nil
        }
    }

    private static func interpolatePose(
        _ before: TableTennisReplayPose,
        _ after: TableTennisReplayPose,
        progress: Float
    ) -> TableTennisReplayPose {
        TableTennisReplayPose(
            position: simd_mix(before.position, after.position, SIMD3<Float>(repeating: progress)),
            orientation: simd_slerp(before.quaternion, after.quaternion, progress),
            scale: simd_mix(before.scale, after.scale, SIMD3<Float>(repeating: progress)),
            isVisible: progress < 1 ? before.isVisible : after.isVisible
        )
    }
}
