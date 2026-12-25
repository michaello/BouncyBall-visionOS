import Foundation
import simd

@main
struct Robot {
    typealias V = SIMD3<Double>
    typealias F = SIMD3<Float>
    static let half = V(0.084, 0.0744, 0.01824)
    static let radius = 0.02

    // Independently evaluate rotation about world Y in scalar double precision.
    static func rotate(_ v: V, _ a: Double) -> V {
        V(v.x*cos(a) + v.z*sin(a), v.y, v.z*cos(a) - v.x*sin(a))
    }

    struct Shot {
        let rate: Int
        let phase, yaw, omega, speed: Double
        let offset, incoming, spin: V

        var dt: Double { 1 / Double(rate) }
        var centerVelocity: V { Robot.rotate(V(0, 0, speed), yaw) }
        var velocity: V { Robot.rotate(incoming, yaw) }

        // t = 0 is the translating plane crossing. Only the oracle knows this epoch.
        func relative(_ t: Double) -> V {
            Robot.rotate(offset, yaw) + (velocity - centerVelocity)*t
        }

        func separation(_ t: Double) -> V {
            let local = Robot.rotate(relative(t), -yaw-omega*t)
            return local - simd_clamp(local, -Robot.half, Robot.half)
        }

        func reference() -> Double? {
            // Nonrotating targets are either interior face contacts or clear
            // misses with fixed y outside the full sphere-expanded slab.
            if omega == 0 {
                guard abs(offset.y) <= Robot.half.y + Robot.radius else { return nil }
                let distance = offset.z - Robot.half.z - Robot.radius
                return distance / (speed - incoming.z)
            }
            let begin = -(1 + phase)*dt
            func inside(_ t: Double) -> Bool {
                simd_length_squared(separation(t)) <= Robot.radius*Robot.radius
            }
            precondition(!inside(begin))
            var lo = begin
            for index in 1...1536 {
                var hi = begin + dt*Double(index)/512
                if inside(hi) {
                    for _ in 0..<38 {
                        let t = (lo + hi)*0.5
                        if inside(t) { hi = t } else { lo = t }
                    }
                    return hi
                }
                lo = hi
            }
            return nil
        }

        func entries() -> [Double] {
            var hits = [Double]()
            for frame in -1...1 {
                let a = (Double(frame)-phase)*dt
                let b = a + dt
                func orientation(_ t: Double) -> simd_quatf {
                    simd_quatf(angle: Float(yaw + omega*t), axis: [0,1,0])
                }
                let start = centerVelocity*a
                let end = centerVelocity*b
                if let u = PaddleSweep.contact(ballStart: F(start+relative(a)), ballEnd: F(end+relative(b)),
                    start: F(start), end: F(end), from: orientation(a), to: orientation(b),
                    half: F(Robot.half), radius: Float(Robot.radius)) {
                    precondition((0...1).contains(u))
                    hits.append(a+Double(u)*dt)
                }
            }
            return hits
        }

        func checkRebound(_ t: Double) -> (Bool, Double, Double, Double) {
            let n = Robot.rotate(simd_normalize(separation(t)), yaw+omega*t)
            let contact = relative(t) - n*Robot.radius
            let paddle = centerVelocity + simd_cross(V(0, omega, 0), contact)
            let result = PaddleSweep.rebound(ballVelocity: F(velocity), ballSpin: F(spin),
                paddleVelocity: F(paddle), faceNormal: F(n), radius: Float(Robot.radius))
            let outgoing = V(result.velocity)
            let afterSpin = V(result.angularVelocity)
            // Energy is compared in the instantaneous contact frame. Friction
            // changes orbital and spin angular momentum by opposite amounts.
            let inertiaPerMass = (2.0/3.0)*Robot.radius*Robot.radius
            let before = simd_length_squared(velocity-paddle) + inertiaPerMass*simd_length_squared(spin)
            let after = simd_length_squared(outgoing-paddle) + inertiaPerMass*simd_length_squared(afterSpin)
            let expectedSpinDelta = simd_cross(-Robot.radius*n, outgoing-velocity)/inertiaPerMass
            let spinError = simd_length(afterSpin-spin-expectedSpinDelta)
            let outward = simd_dot(outgoing-paddle,n)
            let slip = velocity-paddle + simd_cross(spin, -Robot.radius*n)
            let tangential = slip-n*simd_dot(slip,n)
            let grip = simd_dot(tangential, outgoing-velocity)
            let valid = outward > 0 && after <= before*1.00001 && spinError < 0.002 &&
                (simd_length(tangential) < 0.001 || grip < 0)
            return (valid, outward, after/before, spinError)
        }
    }

    static func main() throws {
        let seed: UInt64 = 20261225
        var rng = SeededRandomNumberGenerator(seed: seed)
        var csv = "id,hz,phase,yawRad,omegaRadS,speedMps,xM,yM,incomingX,incomingZ,spinX,spinY,spinZ,referenceS,observedS,count,outwardMps,energyRatio,spinErrorRadS\n"
        var counts = ["misses":0, "falseHits":0, "duplicates":0, "timingErrors":0, "invalidRebounds":0]
        var byHz = [String:Int]()
        var expectedHits = 0, stationaryBlocks = 0, rotating = 0
        var maxTimeErrorUs = 0.0
        for i in 0..<12000 {
            let hz = [60,90,120][i%3]
            byHz[String(hz),default:0] += 1
            let omega = i%2 == 0 ? 0 : rng.next(in: -12...12)
            if omega != 0 { rotating += 1 }
            let speed = i%10 == 0 ? 0 : (i%10 == 1 ? 8 : rng.next(in: 0...8))
            let clear = i%5 == 2 || i%5 == 3
            let x = omega != 0 && i%7 == 0 ? rng.next(in: 0.085...0.098) : rng.next(in: -0.065...0.065)
            let y = clear ? rng.next(in: 0.0946...0.135) : rng.next(in: -0.066...0.066)
            let shot = Shot(rate: hz, phase: rng.next(in: 0.002...0.998), yaw: rng.next(in: -1.15...1.15),
                omega: omega, speed: speed, offset: V(x, y, half.z+radius),
                incoming: V(rng.next(in: -1.5...1.5),0,-rng.next(in: 4...24)),
                spin: V(rng.next(in: -100...100), rng.next(in: -100...100), rng.next(in: -100...100)))
            let expected = shot.reference()
            let hits = shot.entries()
            counts["duplicates",default:0] += max(0, hits.count-1)
            var rebound = ["","",""]
            if let expected {
                expectedHits += 1
                if let hit = hits.first {
                    if speed == 0 && omega == 0 { stationaryBlocks += 1 }
                    let error = abs(hit-expected)*1e6
                    maxTimeErrorUs = max(maxTimeErrorUs,error)
                    if error > 10 { counts["timingErrors",default:0] += 1 }
                    let (valid, outward, ratio, spinError) = shot.checkRebound(hit)
                    if !valid { counts["invalidRebounds",default:0] += 1 }
                    rebound = [String(outward),String(ratio),String(spinError)]
                } else {
                    counts["misses",default:0] += 1
                }
            } else if !hits.isEmpty {
                counts["falseHits",default:0] += 1
            }
            let inputs = [shot.phase, shot.yaw, omega, speed, x, y, shot.incoming.x,
                          shot.incoming.z, shot.spin.x, shot.spin.y, shot.spin.z]
            var fields = [String(i), String(hz)] + inputs.map { String($0) }
            fields.append(expected.map { String($0) } ?? "")
            fields.append(hits.first.map { String($0) } ?? "")
            fields.append(String(hits.count))
            csv += (fields+rebound).joined(separator:",") + "\n"
        }
        try csv.write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
        var report: [String:Any] = counts
        report["seed"] = seed
        report["swings"] = 12000
        report["rotating"] = rotating
        report["analytic"] = 12000-rotating
        report["expectedHits"] = expectedHits
        report["clearMisses"] = 12000-expectedHits
        report["stationaryBlocks"] = stationaryBlocks
        report["byHz"] = byHz
        report["maxTimeErrorUs"] = maxTimeErrorUs
        let data = try JSONSerialization.data(withJSONObject: report, options: .sortedKeys)
        print(String(decoding: data, as: UTF8.self))
        if counts.values.contains(where: { $0 != 0 }) || stationaryBlocks == 0 { exit(1) }
    }
}
