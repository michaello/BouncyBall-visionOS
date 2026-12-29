import Foundation
import simd
#if canImport(TableTennisPresentation)
import TableTennisPresentation
#endif

/// Hand observations use the same monotonic clock as the 120 Hz court. Keep
/// five steps of history for the observed 20-32 ms delivery plus one 10 ms sample.
struct TimedPaddle {
    typealias V = SIMD3<Float>
    static let historySteps = 5
    static let delay = Double(historySteps) / 120
    static let edgeAllowance: Float = 0.03
    static let half = PracticeBlade.half

    struct Pose {
        let time: Double
        let received: Double
        let position: V
        let orientation: simd_quatf
    }

    struct Contact {
        let impact: PracticeSession.Impact
        let stroke: WallStroke
        let position: V
        let correction: Float
        let gap: Float
        let angularSpeed: Float
        let sampleSpan: Double
        let incoming: V
    }

    private var samples: [Pose] = []
    private var neutral: (time: Double, position: V)?

    mutating func observe(time: Double, position: V, orientation: simd_quatf, scale: Float, received: Double? = nil) {
        guard time.isFinite, length_squared(position).isFinite,
              (0.9...1.1).contains(length_squared(orientation.vector)),
              scale > 0, scale.isFinite else { self = .init(); return }
        var q = simd_normalize(orientation)
        if let last = samples.last {
            let span = time - last.time
            guard span > 0 else { return }
            let speed = distance(position,last.position) * scale / Float(span)
            // The hand frame can switch which side of the rubber is called front.
            // Preserve the finger axis across that change without spinning the bat.
            if dot(q.act([0,0,1]),last.orientation.act([0,0,1])) < 0 {
                q = q * simd_quatf(angle:.pi,axis:[0,1,0])
            }
            let turn = q * last.orientation.inverse
            let rate = 2 * atan2(length(turn.imag),abs(turn.real)) / Float(span)
            if span < 0.002 || span > 0.035 || speed >= 10 || rate > 45 {
                self = .init()
            } else if speed < 0.55 && rate < 6 {
                // Learn the resting blade, not the end of a drive. Only future
                // launches read this position. It never enters a collision.
                let base = neutral.flatMap { time-$0.time < 0.6 ? $0.position:nil } ?? position
                neutral = (time,base + (position-base) * (1-exp(-Float(span)/0.08)))
            }
        }
        samples.append(.init(time:time,received:received ?? time,position:position,orientation:q))
        if samples.count > 32 { samples.removeFirst() }
    }

    /// Exact inputs consumed by this step, including incomplete brackets.
    /// Never substitute a later observation if the last one arrived late.
    func window(ending end: Double) -> [Pose] {
        guard let last = samples.last, end-last.time < 0.065 else { return [] }
        let first = samples.lastIndex(where:{ $0.time <= end-1.0/120 }) ?? 0
        let stop = samples[first...].firstIndex(where:{ $0.time >= end }) ?? samples.count-1
        return Array(samples[first...stop])
    }

    static func replay(_ window: [Pose]) -> Self {
        var result = Self()
        result.samples = window
        return result
    }

    func restingBlade(now: Double) -> V? {
        guard samples.count >= 5, let neutral, let last = samples.last, (0...0.065).contains(now-last.time),
              (0...0.6).contains(now-neutral.time) else { return nil }
        return neutral.position
    }

    func feed(now: Double, scale: Float) -> PracticeFeed? {
        restingBlade(now:now).map { PracticeFeed(blade:$0,scale:scale) }
    }

    func contact(ball: TableTennisPhysicsController, ending end: Double, scale: Float,
                 assist: Bool, boost: Bool) -> Contact? {
        let start = end - 1.0/120
        guard samples.count > 1, samples[0].time <= start, samples.last!.time >= end,
              scale.isFinite, scale > 0, ball.velocity.x < 0 else { return nil }
        // Split at actual sample boundaries. A reversal inside a physics tick
        // must not become one stationary segment or borrow velocity from the future.
        for i in 1..<samples.count {
            let a = samples[i-1], b = samples[i]
            let lo = max(start,a.time), hi = min(end,b.time)
            guard hi-lo > 1e-9 else { continue }
            let span = b.time-a.time
            let f0 = Float((lo-a.time)/span), f1 = Float((hi-a.time)/span)
            let q0 = simd_slerp(a.orientation,b.orientation,f0)
            let q1 = simd_slerp(a.orientation,b.orientation,f1)
            let p0 = a.position + (b.position-a.position)*f0
            let p1 = a.position + (b.position-a.position)*f1
            let dt0 = Float(lo-start), dt1 = Float(hi-start)
            let acceleration = ball.supportedSurface == nil
                ? ball.acceleration(for:ball.velocity,angularVelocity:ball.angularVelocity) : V.zero
            func point(_ dt: Float) -> V {
                ball.position + ball.velocity * dt + acceleration * (0.5*dt*dt)
            }
            let x0 = point(dt0), x1 = point(dt1)
            let radius = ball.configuration.radius
            let margin = assist ? Self.edgeAllowance / scale : 0
            if distance(x0,p0) > length(Self.half) + radius + margin + distance(x0,x1) + distance(p0,p1) { continue }
            func sweep(_ extensionSize: Float) -> Float? {
                PaddleSweep.contact(ballStart:x0,ballEnd:x1,start:p0,end:p1,from:q0,to:q1,
                    half:Self.half + V(extensionSize,extensionSize,0),radius:radius,oval:true)
            }
            let direct = sweep(0)
            guard let fraction = direct ?? (assist ? sweep(margin) : nil) else { continue }
            let elapsed = min(LocalMatch.dt,dt0 + (dt1-dt0)*fraction)
            var state = ball
            if elapsed > 0 {
                let before = state.step(dt:elapsed)
                // A table, board or net event wins if it occurs first. Never
                // overwrite a bounce or a point with the pre-bounce impulse.
                if !before.contacts.isEmpty || before.didStop { return nil }
            }
            let q = simd_slerp(q0,q1,fraction)
            let center = p0 + (p1-p0)*fraction
            let relative = state.position-center
            let local = q.inverse.act(relative)
            let nearest = PaddleSweep.nearestOnBlade(local,half:Self.half)
            let correction = direct == nil ? length(SIMD2(local.x-nearest.x,local.y-nearest.y))*scale : 0
            guard correction <= Self.edgeAllowance + 1e-6 else { continue }

            // Differentiate physical blade motion only, including the velocity
            // at the actual contact point due to wrist rotation.
            var rotation = simd_normalize(b.orientation * a.orientation.inverse)
            if rotation.real < 0 { rotation = simd_quatf(vector:-rotation.vector) }
            let omega = length_squared(rotation.imag) > 1e-12 ? rotation.axis * (rotation.angle/Float(span)) : V.zero
            let linear = (b.position-a.position)*(scale/Float(span))
            let velocity = linear + cross(omega,q.act(nearest)*scale)
            let stroke = WallStroke(orientation:q,velocity:velocity)
            guard dot(relative,stroke.normal) > 0,
                  direct != nil || length(velocity) > 0.10,
                  let result = stroke.rebound(incoming:state.velocity,spin:state.angularVelocity,
                                              radius:radius,speedAssist:boost) else { continue }
            return Contact(impact:.init(elapsed:elapsed,velocity:result.velocity,spin:result.angularVelocity),
                stroke:stroke,position:state.position,correction:correction,gap:length(relative)*scale,
                angularSpeed:length(omega),
                sampleSpan:span,incoming:state.velocity)
        }
        return nil
    }
}
