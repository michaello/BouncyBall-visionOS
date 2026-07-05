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
