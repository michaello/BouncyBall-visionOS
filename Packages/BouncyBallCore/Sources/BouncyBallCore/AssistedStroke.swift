import simd

/// Presentation only. The match and tracked-hand contact tests own the actual hits.
/// Positions use table-local metres and times use the match's 120 Hz clock.
public struct AssistedStroke {
    public static let ready = SIMD3<Float>(-1.22,0.265,0.49)
    public static let duration = 54
    public private(set) var position = ready
    private var contact: (tick: Int, point: SIMD3<Float>)?
    private var previous: Int?

    public init() {}

    public static func path(through contact: SIMD3<Float>, offset t: Float) -> SIMD3<Float> {
        guard abs(t) < Float(duration) else { return ready }
        var point = contact
        // The grip extends 191 mm below the pivot.
        point.y = max(0.205,point.y)
        let reach = SIMD3<Float>(0.14,min(0.11,point.y-0.205),point.z > 0 ? -0.235 : 0.235)
        func ease(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
            a + (b-a) * (t*t*(3-2*t))
        }
        let recovery = Float(duration)-10
        if t < -10 { return ease(ready,point-reach,(t+Float(duration))/recovery) }
        if t <= 10 { return ease(point-reach,point+reach,(t+10)/20) }
        return ease(point+reach,ready,(t-10)/recovery)
    }

    public mutating func update(tick: Int, ball: SIMD3<Float>, velocity: SIMD3<Float>,
                                didReturn: Bool) -> SIMD3<Float> {
        if let previous, tick < previous { self = .init() }
        let elapsed = min(6, max(0, tick - (previous ?? tick-1)))
        previous = tick
        if didReturn { contact = (tick,ball-[0.024,0,0]) }
        var goal = Self.ready
        if let contact, tick-contact.tick < Self.duration {
            goal = Self.path(through: contact.point, offset: Float(tick-contact.tick))
        } else if velocity.x < -0.1 && ball.x > -0.8 {
            // Approach the predicted intercept, then take the real impact point
            // when the assisted strike succeeds. A bounce can change this estimate.
            let seconds = max(0,(ball.x+0.79) / -velocity.x)
            var target = ball + velocity*seconds
            target.x = -0.814
            target.y = min(0.8,max(0.24,target.y-4.905*seconds*seconds))
            goal = Self.path(through: target, offset: -120*seconds)
        }
        let delta = goal-position
        let limit = Float(elapsed)*7.5/120
        position += delta * min(1,limit/max(0.00001,length(delta)))
        return position
    }
}
