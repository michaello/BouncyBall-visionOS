import Foundation
import simd

// Plans shots by forward-simulating TableTennisPhysicsController outside any renderer.
// A shot is only returned when the simulated flight clears the net and lands at the
// requested spot, so the game loop can apply it knowing the rally stays alive.
struct TableTennisShotPlan {
    var velocity: SIMD3<Float>
    var spin: SIMD3<Float>
    var landing: SIMD3<Float>
    var netClearance: Float
    var flightTime: Float
    var arrivalHeight: Float?
    // where and when the ball crosses the receiver plane, so the receiving side can
    // time its swing to the true bounce-aware arrival instead of guessing
    var arrivalPosition: SIMD3<Float>?
    var arrivalTime: Float?
    var arrivalVelocity: SIMD3<Float>?
    var trajectory: [SIMD3<Float>]
}

enum TableTennisRallyPlanner {
    struct Request {
        var configuration: TableTennisPhysicsController.Configuration
        var start: SIMD3<Float>
        var spin: SIMD3<Float>
        var targetLanding: SIMD3<Float>
        var flightTime: Float
        var minNetClearance: Float = 0.035
        // when set, the simulation continues past the bounce to this x plane and
        // reports the ball height there so callers can check the receiver can reach it
        var arrivalPlaneX: Float?
    }

    private struct FlightResult {
        var landing: SIMD3<Float>?
        var netClearance: Float
        var hitNet: Bool
        var flightTime: Float
        var arrivalHeight: Float?
        var arrivalPosition: SIMD3<Float>?
        var arrivalTime: Float?
        var arrivalVelocity: SIMD3<Float>?
        var trajectory: [SIMD3<Float>]
    }

    static func planShot(_ request: Request) -> TableTennisShotPlan? {
        let flightTime = max(request.flightTime, 0.20)
        let delta = request.targetLanding - request.start
        var velocity = SIMD3<Float>(
            delta.x / flightTime,
            delta.y / flightTime + 0.5 * 9.8 * flightTime,
            delta.z / flightTime
        )

        var bestPlan: TableTennisShotPlan?
        var bestError = Float.greatestFiniteMagnitude

        for _ in 0..<18 {
            let flight = simulateFlight(request: request, velocity: velocity)

            if flight.hitNet || flight.landing == nil {
                velocity.y += 0.55
                continue
            }

            guard let landing = flight.landing else { continue }
            let errorX = request.targetLanding.x - landing.x
            let errorZ = request.targetLanding.z - landing.z
            let clearanceDeficit = max(0, request.minNetClearance - flight.netClearance)
            let error = abs(errorX) + abs(errorZ) + clearanceDeficit * 4

            if clearanceDeficit <= 0, error < bestError {
                bestError = error
                bestPlan = TableTennisShotPlan(
                    velocity: velocity,
                    spin: request.spin,
                    landing: landing,
                    netClearance: flight.netClearance,
                    flightTime: flight.flightTime,
                    arrivalHeight: flight.arrivalHeight,
                    arrivalPosition: flight.arrivalPosition,
                    arrivalTime: flight.arrivalTime,
                    arrivalVelocity: flight.arrivalVelocity,
                    trajectory: flight.trajectory
                )
            }

            if abs(errorX) < 0.03, abs(errorZ) < 0.03, clearanceDeficit <= 0 {
                break
            }

            velocity.x += errorX / flightTime * 0.85
            velocity.z += errorZ / flightTime * 0.85
            if clearanceDeficit > 0 {
                velocity.y += clearanceDeficit * 2.2 + 0.04
            }
        }

        return bestPlan
    }

    // plans a shot across the net toward the receiver, trying several landing depths
    // until one both lands in and reaches the receiver plane at a hittable height.
    // preferredDepth picks which depth is tried first and paceScale stretches or
    // shortens the flight time, so callers can shape drives, loops, drops, and lobs
    // without losing the landing guarantee
    static func planCourtShot(
        configuration: TableTennisPhysicsController.Configuration,
        from start: SIMD3<Float>,
        spin: SIMD3<Float>,
        forwardX: Float,
        targetZ: Float,
        receiverPlaneX: Float,
        arrivalHeightRange: ClosedRange<Float> = 0.20...1.05,
        minNetClearance: Float = 0.035,
        preferredDepth: Float? = nil,
        paceScale: Float = 1.0
    ) -> TableTennisShotPlan? {
        var landingDepths: [Float] = [0.60, 0.46, 0.74, 0.36, 0.86]
        if let preferredDepth {
            landingDepths.sort { abs($0 - preferredDepth) < abs($1 - preferredDepth) }
            landingDepths.insert(min(max(preferredDepth, 0.28), 1.05), at: 0)
        }
        let clampedPace = min(max(paceScale, 0.70), 1.55)
        var fallback: TableTennisShotPlan?
        for depth in landingDepths {
            let target = SIMD3<Float>(forwardX * depth, configuration.radius, targetZ)
            let horizontal = length(SIMD2<Float>(target.x - start.x, target.z - start.z))
            let request = Request(
                configuration: configuration,
                start: start,
                spin: spin,
                targetLanding: target,
                flightTime: (0.30 + horizontal * 0.17) * clampedPace,
                minNetClearance: minNetClearance,
                arrivalPlaneX: receiverPlaneX
            )
            guard let plan = planShot(request) else { continue }
            if let arrival = plan.arrivalHeight, arrivalHeightRange.contains(arrival) {
                return plan
            }
            if fallback == nil {
                fallback = plan
            }
        }
        return fallback
    }

    // forward-simulates an already-applied shot (for example a human hand hit,
    // which has no plan object) and reports where and when the ball crosses the
    // receiver plane after its bounce, so the receiving side can be handed the
    // same bounce-aware intercept that planned shots carry
    struct ArrivalEstimate {
        var position: SIMD3<Float>
        var time: Float
        var velocity: SIMD3<Float>
    }

    static func simulateArrival(
        configuration: TableTennisPhysicsController.Configuration,
        start: SIMD3<Float>,
        velocity: SIMD3<Float>,
        spin: SIMD3<Float>,
        receiverPlaneX: Float
    ) -> ArrivalEstimate? {
        let request = Request(
            configuration: configuration,
            start: start,
            spin: spin,
            targetLanding: SIMD3<Float>(receiverPlaneX, configuration.radius, 0),
            flightTime: 0.8,
            arrivalPlaneX: receiverPlaneX
        )
        let flight = simulateFlight(request: request, velocity: velocity)
        guard !flight.hitNet,
              let position = flight.arrivalPosition,
              let time = flight.arrivalTime,
              let arrivalVelocity = flight.arrivalVelocity else { return nil }
        return ArrivalEstimate(position: position, time: time, velocity: arrivalVelocity)
    }

    // answers whether the receiving paddle can actually return an already-applied
    // shot: the ball must clear the net, stay alive to the receiver plane, arrive
    // inside the paddle's reach, and still carry playable speed. this mirrors what
    // the simulated player checks before it swings
    struct ReturnableVerdict {
        var returnable: Bool
        var reason: String
        var arrival: SIMD3<Float>?
        var arrivalSpeedX: Float?
    }

    static func assessReturnable(
        configuration: TableTennisPhysicsController.Configuration,
        start: SIMD3<Float>,
        velocity: SIMD3<Float>,
        spin: SIMD3<Float>,
        receiverPlaneX: Float,
        reachYRange: ClosedRange<Float>,
        maxReachZ: Float,
        minArrivalSpeedX: Float,
        faceContactDistance: Float = 0.13
    ) -> ReturnableVerdict {
        var ball = TableTennisPhysicsController(
            configuration: configuration,
            position: start,
            velocity: velocity,
            angularVelocity: spin
        )
        let dt: Float = 1.0 / 240.0
        let maxSteps = Int(2.6 / dt)
        var sawContactBand = false
        var closest: SIMD3<Float>?
        var closestSpeedX: Float?
        var closestGap = Float.greatestFiniteMagnitude

        for _ in 0..<maxSteps {
            let events = ball.step(dt: dt)
            if events.contacts.contains(where: { $0.kind == .net }) {
                return ReturnableVerdict(returnable: false, reason: "net", arrival: nil, arrivalSpeedX: nil)
            }

            // the paddle can strike anywhere inside its face contact band around the
            // plane, so the shot is returnable if the ball ever passes through the
            // paddle's reach box, not just at the exact plane crossing
            let planeGap = abs(ball.position.x - receiverPlaneX)
            if planeGap <= faceContactDistance {
                sawContactBand = true
                if planeGap < closestGap {
                    closestGap = planeGap
                    closest = ball.position
                    closestSpeedX = abs(ball.velocity.x)
                }
                if reachYRange.contains(ball.position.y),
                   abs(ball.position.z) <= maxReachZ,
                   abs(ball.velocity.x) >= minArrivalSpeedX {
                    return ReturnableVerdict(returnable: true, reason: "ok", arrival: ball.position, arrivalSpeedX: abs(ball.velocity.x))
                }
            } else if sawContactBand {
                break
            }

            if events.didStop {
                break
            }
        }

        guard sawContactBand, let closest, let closestSpeedX else {
            return ReturnableVerdict(returnable: false, reason: "diedBeforePlane", arrival: nil, arrivalSpeedX: nil)
        }
        let reason: String
        if !reachYRange.contains(closest.y) {
            reason = "height"
        } else if abs(closest.z) > maxReachZ {
            reason = "wide"
        } else {
            reason = "slow"
        }
        return ReturnableVerdict(returnable: false, reason: reason, arrival: closest, arrivalSpeedX: closestSpeedX)
    }

    // checks whether an already-chosen shot will work: clears the net, first bounce
    // lands on the receiver half of the table, and the ball reaches the receiver
    // plane at a hittable height
    static func assessCourtShot(
        configuration: TableTennisPhysicsController.Configuration,
        start: SIMD3<Float>,
        velocity: SIMD3<Float>,
        spin: SIMD3<Float>,
        forwardX: Float,
        receiverPlaneX: Float,
        arrivalHeightRange: ClosedRange<Float> = 0.20...1.05,
        tableHalfLength: Float = 1.37,
        tableHalfWidth: Float = 0.7625
    ) -> Bool {
        let request = Request(
            configuration: configuration,
            start: start,
            spin: spin,
            targetLanding: SIMD3<Float>(receiverPlaneX, configuration.radius, 0),
            flightTime: 0.8,
            arrivalPlaneX: receiverPlaneX
        )
        let flight = simulateFlight(request: request, velocity: velocity)
        guard !flight.hitNet, let landing = flight.landing else { return false }
        guard landing.x * forwardX > 0.02,
              abs(landing.x) <= tableHalfLength,
              abs(landing.z) <= tableHalfWidth else { return false }
        guard let arrival = flight.arrivalHeight, arrivalHeightRange.contains(arrival) else { return false }
        return true
    }

    private static func simulateFlight(request: Request, velocity: SIMD3<Float>) -> FlightResult {
        var ball = TableTennisPhysicsController(
            configuration: request.configuration,
            position: request.start,
            velocity: velocity,
            angularVelocity: request.spin
        )

        let dt: Float = 1.0 / 240.0
        let maxSteps = Int((request.flightTime * 3.0 + 0.8) / dt)
        var netClearance = Float.greatestFiniteMagnitude
        var hitNet = false
        var landing: SIMD3<Float>?
        var landingTime: Float = 0
        var landingVelocity = SIMD3<Float>.zero
        var arrivalHeight: Float?
        var arrivalPosition: SIMD3<Float>?
        var arrivalTime: Float?
        var arrivalVelocity: SIMD3<Float>?
        var trajectory: [SIMD3<Float>] = [ball.position]
        var previousX = ball.position.x

        for step in 0..<maxSteps {
            let events = ball.step(dt: dt)
            let time = Float(step + 1) * dt
            if step % 6 == 0 {
                trajectory.append(ball.position)
            }

            if events.contacts.contains(where: { $0.kind == .net }) {
                hitNet = true
                break
            }

            let netX = request.configuration.netCenterX
            if (previousX - netX) * (ball.position.x - netX) <= 0, previousX != ball.position.x {
                let netTop = request.configuration.netBaseY + request.configuration.netHeight + request.configuration.radius
                netClearance = min(netClearance, ball.position.y - netTop)
            }
            previousX = ball.position.x

            if landing == nil, events.contacts.contains(where: { $0.kind == .ground }) {
                landing = ball.position
                landingTime = time
                landingVelocity = ball.velocity
                if request.arrivalPlaneX == nil {
                    break
                }
            }

            if landing != nil, let planeX = request.arrivalPlaneX {
                let towardPlane = (planeX - ball.position.x) * landingVelocity.x
                if towardPlane <= 0 || abs(ball.position.x - planeX) < 0.02 {
                    arrivalHeight = ball.position.y
                    arrivalPosition = ball.position
                    arrivalTime = time
                    arrivalVelocity = ball.velocity
                    break
                }
                if events.didStop || time > request.flightTime * 3.0 {
                    arrivalHeight = ball.position.y
                    arrivalPosition = ball.position
                    arrivalTime = time
                    arrivalVelocity = ball.velocity
                    break
                }
            }

            if events.didStop {
                break
            }
        }

        trajectory.append(ball.position)
        return FlightResult(
            landing: landing,
            netClearance: netClearance == .greatestFiniteMagnitude ? -1 : netClearance,
            hitNet: hitNet,
            flightTime: landingTime,
            arrivalHeight: arrivalHeight,
            arrivalPosition: arrivalPosition,
            arrivalTime: arrivalTime,
            arrivalVelocity: arrivalVelocity,
            trajectory: trajectory
        )
    }
}
