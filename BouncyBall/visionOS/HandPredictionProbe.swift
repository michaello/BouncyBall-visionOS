import Foundation
import simd

/// Shadow measurement only. Never publishes a pose to rendering or physics.
/// Coordinates are physical metres in one reference frame, before reach assist.
struct HandPredictionProbe {
    struct Pose {
        var blade: SIMD3<Float>
        var normal: SIMD3<Float>
        var valid: Bool {
            length_squared(blade).isFinite && (0.99...1.01).contains(length_squared(normal))
        }
    }

    struct Comparison {
        let measuredError: Float
        let predictedError: Float
        let measuredAngle: Float
        let predictedAngle: Float
        let horizon: Double
    }

    private var previous: (time: Double, pose: Pose)?
    private var pending: (time: Double, target: Double, held: Pose, predicted: Pose)?
    private var nextQuery = -Double.infinity

    /// Match the query to the two subsequent observations bracketing its target.
    /// Never interpolate over tracking loss or a discontinuous timestamp.
    mutating func observe(time: Double, pose: Pose) -> Comparison? {
        guard time.isFinite, pose.valid else { self = .init(); return nil }
        defer { previous = (time,pose) }
        guard let last = previous else { return nil }
        let step = time - last.time
        guard step > 0, step <= 0.035, distance(last.pose.blade,pose.blade) <= Float(step) * 10 else {
            pending = nil
            return nil
        }
        guard let sample = pending, sample.target <= time else { return nil }
        pending = nil
        guard sample.target >= last.time else { return nil }
        let t = Float((sample.target - last.time) / step)
        let blade = last.pose.blade + (pose.blade-last.pose.blade) * t
        // Either rubber face may be in use. Compare planes modulo a sign flip.
        let n = dot(last.pose.normal,pose.normal) < 0 ? -pose.normal : pose.normal
        let normal = normalize(last.pose.normal + (n-last.pose.normal)*t)
        func degrees(_ face: SIMD3<Float>) -> Float {
            acos(min(1,abs(dot(face,normal)))) * 180 / .pi
        }
        return Comparison(measuredError:distance(sample.held.blade,blade),
                          predictedError:distance(sample.predicted.blade,blade),
                          measuredAngle:degrees(sample.held.normal),
                          predictedAngle:degrees(sample.predicted.normal),
                          horizon:sample.target-sample.time)
    }

    /// Ask at most 15 times per second for one physics step past query time.
    mutating func target(now: Double) -> Double? {
        guard pending == nil, let last = previous, now.isFinite,
              now >= nextQuery, (0...0.040).contains(now-last.time) else { return nil }
        nextQuery = now + 1.0/15
        return now + 1.0/120
    }

    @discardableResult
    mutating func record(target: Double, prediction: Pose) -> Bool {
        guard pending == nil, let last = previous, prediction.valid,
              target > last.time, target-last.time <= 0.05 else { return false }
        pending = (last.time,target,last.pose,prediction)
        return true
    }
}
