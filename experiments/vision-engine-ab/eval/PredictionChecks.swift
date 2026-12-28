import simd

@main
enum PredictionChecks {
    typealias Pose = HandPredictionProbe.Pose

    static func pose(_ x: Float, _ normal: SIMD3<Float> = [1,0,0]) -> Pose {
        .init(blade:[x,0,0],normal:normal)
    }

    static func main() {
        // A 1 m/s stroke measured 20 ms after capture. The next physics
        // tick lies between the second and third incoming measurements.
        var probe = HandPredictionProbe()
        precondition(probe.target(now:1) == nil)
        precondition(probe.observe(time:1,pose:pose(0)) == nil)
        let t = probe.target(now:1.020)!
        precondition(abs(t - (1.020 + 1.0/120)) < 0.000001)
        precondition(probe.record(target:t,prediction:pose(Float(t-1),[-1,0,0])))
        precondition(!probe.record(target:t,prediction:pose(0)))
        precondition(probe.observe(time:1.011,pose:pose(0.011)) == nil)
        precondition(probe.observe(time:1.022,pose:pose(0.022)) == nil)
        let good = probe.observe(time:1.033,pose:pose(0.033,[-1,0,0]))!
        precondition(good.predictedError < 0.000001 && good.predictedAngle < 0.001)
        precondition(abs(Double(good.measuredError)-good.horizon) < 0.000001)
        precondition(probe.target(now:1.054) == nil)
        precondition(probe.target(now:1.093) == nil)

        // Reversals can be worse with prediction. Count both directions of error.
        probe = .init()
        _ = probe.observe(time:2,pose:pose(0))
        precondition(probe.record(target:2.02,prediction:pose(0.02,[0,1,0])))
        let bad = probe.observe(time:2.02,pose:pose(-0.02))!
        precondition(abs(bad.predictedError - 0.04) < 0.00001 && bad.predictedError > bad.measuredError)
        precondition(abs(bad.predictedAngle-90) < 0.01)
        precondition(bad.measuredAngle == 0)
        for (stamp,sample) in [(3.07,pose(0)), (2.99,pose(0)), (3.02,pose(1)),
                               (3.02,pose(.nan)), (3.02,pose(0,.zero))] {
            probe = .init()
            _ = probe.observe(time:3,pose:pose(0))
            precondition(!probe.record(target:3.08,prediction:pose(0)))
            precondition(!probe.record(target:3.02,prediction:pose(0,.zero)))
            precondition(probe.record(target:3.02,prediction:pose(0)))
            precondition(probe.observe(time:stamp,pose:sample) == nil)
            precondition(probe.observe(time:3.03,pose:pose(0)) == nil)
        }
        print("Prediction comparison passed: interpolation, reversal, face sign, invalid input, time gaps and rate limit")
    }
}
