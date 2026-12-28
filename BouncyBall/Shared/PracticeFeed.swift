import simd

/// A practice feeder commits to one trajectory at launch. No in-flight tracking.
struct PracticeFeed {
    typealias V = SIMD3<Float>
    let target: V

    init(blade: V, scale: Float) {
        guard length_squared(blade).isFinite, scale.isFinite, scale > 0 else {
            target = [-1.20, 0.32, 0]
            return
        }
        // Leave room for an 8 cm drive, measured in physical space.
        target = simd_clamp(blade + [0.08 / scale, 0, 0],
                            [-1.34, 0.18, -0.62], [-0.82, 0.66, 0.62])
    }

    func wall() -> (position: V, velocity: V) {
        let start = V(-0.08, target.y, target.z)
        return (start, drive(from: start))
    }

    func serve() -> (position: V, velocity: V, spin: V) {
        let start = V(1.20, 0.34, target.z)
        // The height multipliers include the measured drag and table losses
        // for two bounces (serve) or one (drive). Leave the intercept on the rise.
        let down = -sqrt(19.6 * (2.36 * target.y + 0.11 - start.y))
        return (start, launch(from: start, vertical: down, bounces: 2), .zero)
    }

    func bot(from start: V) -> (velocity: V, spin: V)? {
        guard (0.80...1.65).contains(start.x), (0.02...1.12).contains(start.y),
              abs(start.z) <= 0.7625 else { return nil }
        return (drive(from: start), .zero)
    }

    private func drive(from start: V) -> V {
        let peak = max(0.40, 1.82 * target.y + 0.10)
        let up = sqrt(max(1.0, 19.6 * (peak - start.y)))
        return launch(from: start, vertical: up, bounces: 1)
    }

    private func launch(from start: V, vertical: Float, bounces: Int) -> V {
        let delta = V(target.x - start.x, 0, target.z - start.z)
        let distance = length(delta)
        let direction = delta / distance
        let dropTime = (vertical + sqrt(vertical * vertical + 19.6 * (start.y - 0.02))) / 9.8
        var speed = distance / (bounces == 1 ? dropTime + 0.065 : 0.40 + 0.35 * target.y)

        // With zero initial spin the whole flight stays in a vertical plane.
        // Measure the rising intercept on an extended table, then correct speed
        // along that plane. Only trial flights can overshoot the actual court.
        var court = LocalMatch.court
        court.hasNet = false
        court.tableHalfLength = 10
        court.tableHalfWidth = 10
        let verticalVelocity = V(0, vertical, 0)
        for _ in 0..<4 {
            let velocity = speed * direction + verticalVelocity
            var ball = TableTennisPhysicsController(configuration: court, position: start, velocity: velocity)
            for _ in 0..<210 {
                let old = ball.position
                _ = ball.step(dt: LocalMatch.dt)
                guard ball.tableBounceCount == bounces else { continue }
                let p = ball.position
                guard p.y >= target.y || ball.velocity.y <= 0 else { continue }
                let fraction = p.y > old.y ? min(1, (target.y - old.y) / (p.y - old.y)) : 1
                let travelled = dot(old + (p - old) * fraction - start, direction)
                if abs(travelled - distance) < 0.0005 { return velocity }
                speed *= distance / travelled
                break
            }
        }
        return speed * direction + verticalVelocity
    }
}
