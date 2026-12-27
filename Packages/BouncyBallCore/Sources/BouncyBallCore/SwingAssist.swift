import simd

/// The input is measured in physical metres, in court axes (+X towards the net).
/// Only a recent stroke can extend reach. The game still owns bounce and scoring.
public struct SwingAssist: Sendable {
    private var history: [(time: Double, position: SIMD3<Float>)] = []
    private var lastStroke = -Double.infinity
    private var guidedPosition: SIMD3<Float>?
    public init() {}

    public mutating func consume() {
        guidedPosition = nil
        history.removeAll(keepingCapacity: true)
        lastStroke = -.infinity
    }

    public func armed(at time: Double) -> Bool {
        time >= lastStroke && time - lastStroke <= 0.42
    }

    public mutating func observe(time: Double, position: SIMD3<Float>) {
        guard time.isFinite, position.x.isFinite, position.y.isFinite, position.z.isFinite else {
            consume()
            return
        }
        if let last = history.last {
            let elapsed = time - last.time
            if elapsed <= 0 || elapsed > 0.15 || length(position - last.position) > max(0.055, Float(elapsed) * 9) {
                consume()
            }
        }
        history.removeAll { time - $0.time > 0.135 }
        defer { history.append((time, position)) }
        guard let last = history.last,
              length(position - last.position) > 0.0005 else { return }
        for sample in history {
            let dt = Float(time - sample.time)
            let delta = position - sample.position
            // Accept forehand and backhand drives, ignore lifting or pulling back.
            let travel = length(SIMD2(delta.x, delta.z))
            if dt >= 0.025 && travel >= 0.035 && travel >= 0.32 * dt &&
                (delta.x >= 0.018 || (abs(delta.z) >= 0.035 && delta.x >= -0.012)) {
                lastStroke = time
                break
            }
        }
    }

    /// Move the blade at a bounded speed from the grip toward the impact point.
    /// One call per 120 Hz step. A stale pose or an out-of-court hand cannot hit.
    public mutating func guide(time: Double, incoming: Bool, ball: SIMD3<Float>, velocityX: Float,
                               blade: SIMD3<Float>, scale: Float) -> (position: SIMD3<Float>, hit: Bool) {
        guard scale > 0, scale.isFinite, incoming, velocityX < 0, armed(at: time),
              ball.x >= -1.65, length(ball - blade) * scale <= 0.90 else {
            guidedPosition = nil
            return (blade, false)
        }
        let target = ball - SIMD3<Float>(0.024,0,0)
        let start = guidedPosition ?? blade
        let displacement = target - start
        let maxStep: Float = 7.5 / 120 / scale
        let next = start + displacement * min(1, maxStep / max(0.00001, length(displacement)))
        guidedPosition = next
        let touching = length(target - next) <= 0.02
        return (next, touching && shouldReturn(time: time, incoming: incoming, x: ball.x, velocityX: velocityX))
    }

    public func shouldReturn(time: Double, incoming: Bool, x: Float, velocityX: Float) -> Bool {
        incoming && velocityX < 0 && x < -0.74 && x >= -1.65 && armed(at: time)
    }
}
