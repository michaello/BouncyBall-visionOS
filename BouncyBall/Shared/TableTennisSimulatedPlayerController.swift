import Foundation
import simd

// passive contact between the ball and a paddle blade. when the ball reaches the
// blade and the player did not execute a proper shot, the ball must clunk off the
// rubber instead of passing through the paddle
enum TableTennisPaddleBlock {
    struct Result {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var spinScale: Float
    }

    static func blockIfCrossed(
        previousBall: SIMD3<Float>,
        ball: SIMD3<Float>,
        velocity: SIMD3<Float>,
        paddlePosition: SIMD3<Float>,
        bladeHalfHeight: Float,
        bladeHalfWidth: Float,
        ballRadius: Float
    ) -> Result? {
        guard abs(velocity.x) > 0.05 else { return nil }
        let approach: Float = velocity.x > 0 ? 1 : -1
        // plane just past the blade center so a well-timed swing still gets the
        // ball first. crossing it means the swing never happened
        let blockPlane = paddlePosition.x + approach * 0.012
        guard (previousBall.x - blockPlane) * (ball.x - blockPlane) <= 0, previousBall.x != ball.x else { return nil }

        let t = (blockPlane - previousBall.x) / (ball.x - previousBall.x)
        let crossing = previousBall + (ball - previousBall) * t
        let dy = (crossing.y - paddlePosition.y) / (bladeHalfHeight + ballRadius)
        let dz = (crossing.z - paddlePosition.z) / (bladeHalfWidth + ballRadius)
        guard dy * dy + dz * dz <= 1 else { return nil }

        let reboundX = -velocity.x * Float.random(in: 0.28...0.42)
        return Result(
            position: SIMD3<Float>(blockPlane - approach * (ballRadius + 0.01), crossing.y, crossing.z),
            velocity: SIMD3<Float>(reboundX, velocity.y * 0.35 + 0.12, velocity.z * 0.5),
            spinScale: 0.35
        )
    }
}

enum TableTennisSimulatedPlayerSide {
    case left
    case right

    var forwardX: Float {
        self == .left ? 1 : -1
    }

    func isIncoming(velocityX: Float, threshold: Float) -> Bool {
        self == .left ? velocityX < -threshold : velocityX > threshold
    }
}

enum TableTennisSimulatedPlayerPhase {
    case ready
    case tracking
    case backswing
    case swing
    case recover
}

struct TableTennisSimulatedPlayerConfiguration {
    var paddleX: Float
    var neutralY: Float
    var neutralZ: Float
    var minY: Float
    var maxY: Float
    var minZ: Float
    var maxZ: Float
    var paddleCenterYOffset: Float
    var fixedTimeStep: Float
    var maxXSpeed: Float
    var maxYSpeed: Float
    var maxZSpeed: Float
    var readyYJitter: ClosedRange<Float>
    var readyZJitter: ClosedRange<Float>
    // depth movement along x: positive steps back away from the net, negative steps
    // in toward it. zero ranges keep the paddle glued to its plane
    var readyDepthJitter: ClosedRange<Float> = 0...0
    var planDepthJitter: ClosedRange<Float> = 0...0
    var movementSpeedScale: ClosedRange<Float>
    var reactionDelay: ClosedRange<Float>
    var backswingDepth: ClosedRange<Float>
    var backswingDuration: Float
    var swingDuration: Float
    var recoverDuration: Float
    var swingLeadTime: Float
    var swingTriggerDistance: Float
    var strikeProgress: ClosedRange<Float>
    var paddleFaceContactDistance: Float
    var paddleBladeHalfHeight: Float
    var paddleBladeHalfWidth: Float
    var ballRadius: Float = 0.02
    var hitCooldown: TimeInterval
    var incomingVelocityThreshold: Float
    // a ball slower than this will die before it can be returned. the player stands ready instead of chasing it
    var minPlayableSpeed: Float = 0.50
    var maxPlanLeadTime: Float
    var followThroughDistance: Float
    var aimErrorZ: ClosedRange<Float>
    var shotSpeed: ClosedRange<Float>
    var shotLift: ClosedRange<Float>
    var spinXMagnitude: ClosedRange<Float>
    var spinY: ClosedRange<Float>
    var spinZ: ClosedRange<Float>
    var gravity: Float = 9.8

    var readyPosition: SIMD3<Float> {
        SIMD3<Float>(paddleX, neutralY, neutralZ)
    }

    // unit direction that moves the paddle back, away from the net at x = 0
    var backAwayFromNetSign: Float {
        paddleX < 0 ? -1 : 1
    }
}

struct TableTennisSimulatedPlayerShot {
    var targetZ: Float
    var speed: Float
    var lift: Float
    var spin: SIMD3<Float>
}

struct TableTennisSimulatedPlayerUpdate {
    var position: SIMD3<Float>
    var phase: TableTennisSimulatedPlayerPhase
    var swingProgress: Float
    var shot: TableTennisSimulatedPlayerShot?
}

struct TableTennisSimulatedPlayerAIState {
    // randomness lives inside the state so a value copy replays the exact same
    // future rolls. the projected-shot verdict replays a copy of this struct and
    // must see the same decisions the live player will make
    private struct SeededRandomGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
    private var rng = SeededRandomGenerator(state: UInt64.random(in: .min ... .max))

    private struct InterceptPlan {
        var position: SIMD3<Float>
        var time: Float
        // ball velocity at the intercept point, used to correct the contact for
        // the paddle's depth offset off its base plane
        var velocity: SIMD3<Float>? = nil
    }

    // the paddle rarely stands exactly on its base plane: depth jitter and step-in
    // shift it along x. the ball's height and arrival time at the shifted depth
    // differ from the plane values, so extrapolate the flight to the actual depth
    private static func depthCorrected(
        intercept: InterceptPlan,
        toX paddleX: Float,
        gravity: Float
    ) -> (position: SIMD3<Float>, timeDelta: Float) {
        guard let velocity = intercept.velocity, abs(velocity.x) > 0.25 else {
            return (SIMD3<Float>(paddleX, intercept.position.y, intercept.position.z), 0)
        }
        let dt = min(max((paddleX - intercept.position.x) / velocity.x, -0.30), 0.30)
        let y = intercept.position.y + velocity.y * dt - 0.5 * gravity * dt * dt
        let z = intercept.position.z + velocity.z * dt
        return (SIMD3<Float>(paddleX, y, z), dt)
    }

    var phase: TableTennisSimulatedPlayerPhase = .ready
    var targetPosition = SIMD3<Float>.zero
    var renderVelocity = SIMD3<Float>.zero
    var reactionReadyAt: TimeInterval = 0
    var phaseStartedAt: TimeInterval = 0
    var plannedContactAt: TimeInterval = 0
    var aimErrorZ: Float = 0
    var backswingDepth: Float = 0.07
    var swingArcHeight: Float = 0.03
    var swingArcZ: Float = 0
    var readyOffset = SIMD3<Float>.zero
    var movementSpeedScale: Float = 1
    var shotSpeed: Float = 2.25
    var shotLift: Float = 0.38
    var shotSpin = SIMD3<Float>.zero
    var lastHitTime: TimeInterval = -.infinity
    var hasActivePlan = false
    var currentPlanDepthOffset: Float = 0
    // while now is before this, the plan came from the shot planner's forward
    // simulation and the internal straight-line prediction must not overwrite it
    var externalPlanUntil: TimeInterval = -.infinity

    mutating func reset(
        side: TableTennisSimulatedPlayerSide,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        phase = .ready
        refreshReadiness(configuration: configuration)
        targetPosition = readyPosition(configuration: configuration)
        renderVelocity = .zero
        reactionReadyAt = now
        phaseStartedAt = now
        plannedContactAt = now
        aimErrorZ = 0
        backswingDepth = (configuration.backswingDepth.lowerBound + configuration.backswingDepth.upperBound) * 0.5
        swingArcHeight = 0.03
        swingArcZ = 0
        movementSpeedScale = (configuration.movementSpeedScale.lowerBound + configuration.movementSpeedScale.upperBound) * 0.5
        shotSpeed = (configuration.shotSpeed.lowerBound + configuration.shotSpeed.upperBound) * 0.5
        shotLift = (configuration.shotLift.lowerBound + configuration.shotLift.upperBound) * 0.5
        shotSpin = SIMD3<Float>(-side.forwardX * 22, 0, 0)
        lastHitTime = -.infinity
        hasActivePlan = false
        currentPlanDepthOffset = 0
        externalPlanUntil = -.infinity
    }

    mutating func update(
        side: TableTennisSimulatedPlayerSide,
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        paddlePosition: SIMD3<Float>,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> TableTennisSimulatedPlayerUpdate {
        if side.isIncoming(velocityX: ballVelocity.x, threshold: configuration.incomingVelocityThreshold),
           abs(ballVelocity.x) >= configuration.minPlayableSpeed {
            updateIncomingPlan(side: side, ballPosition: ballPosition, ballVelocity: ballVelocity, now: now, configuration: configuration)
        } else {
            updateRecovery(now: now, configuration: configuration)
        }

        let progress = swingProgress(now: now, configuration: configuration)
        let renderTarget = renderTarget(side: side, progress: progress, now: now, configuration: configuration)
        let nextPosition = easedMove(from: paddlePosition, to: renderTarget, progress: progress, now: now, configuration: configuration)
        let shot = shotIfNeeded(
            side: side,
            ballPosition: ballPosition,
            ballVelocity: ballVelocity,
            paddlePosition: nextPosition,
            swingProgress: progress,
            now: now,
            configuration: configuration
        )

        return TableTennisSimulatedPlayerUpdate(
            position: nextPosition,
            phase: phase,
            swingProgress: progress,
            shot: shot
        )
    }

    // seeds a plan from the shot planner's simulated flight: the exact spot and time
    // the ball will cross this paddle's plane, bounces included
    mutating func applyExternalIntercept(
        side: TableTennisSimulatedPlayerSide,
        position: SIMD3<Float>,
        velocity: SIMD3<Float>? = nil,
        contactAt: TimeInterval,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        // a ball dying short of the paddle plane pulls the paddle in toward the
        // net (up to 0.30), like a player stepping in for a drop shot
        let backSign = configuration.backAwayFromNetSign
        let stepInX = configuration.paddleX - backSign * 0.30
        let stepBackX = configuration.paddleX + backSign * 0.12
        let intercept = InterceptPlan(
            position: SIMD3<Float>(
                clampFloatShared(position.x, min(stepInX, stepBackX), max(stepInX, stepBackX)),
                clampFloatShared(position.y + configuration.paddleCenterYOffset, configuration.minY, configuration.maxY),
                clampFloatShared(position.z, configuration.minZ, configuration.maxZ)
            ),
            time: Float(max(contactAt - now, 0.01)),
            velocity: velocity
        )
        beginPlan(side: side, intercept: intercept, now: now, configuration: configuration)
        externalPlanUntil = contactAt + 0.30
    }

    private mutating func updateIncomingPlan(
        side: TableTennisSimulatedPlayerSide,
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        if phase == .recover {
            updateRecovery(now: now, configuration: configuration)
            guard phase != .recover else { return }
        }

        if now < externalPlanUntil {
            advancePlannedSwingPhases(ballPosition: ballPosition, now: now, configuration: configuration)
            return
        }

        guard let intercept = predictedInterceptPlan(ballPosition: ballPosition, ballVelocity: ballVelocity, configuration: configuration) else {
            recoverFromMissedBallIfNeeded(ballPosition: ballPosition, ballVelocity: ballVelocity, now: now, configuration: configuration)
            return
        }

        if shouldStartPlan(intercept: intercept.position) {
            beginPlan(side: side, intercept: intercept, now: now, configuration: configuration)
        } else {
            retargetPlan(intercept: intercept, now: now, configuration: configuration)
        }

        advancePlannedSwingPhases(ballPosition: ballPosition, now: now, configuration: configuration)
    }

    private mutating func advancePlannedSwingPhases(
        ballPosition: SIMD3<Float>,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        let leadTime = max(0, Float(plannedContactAt - now))
        let backswingLead = configuration.swingLeadTime + configuration.backswingDuration * 0.65
        if phase == .tracking && now >= reactionReadyAt && (leadTime <= backswingLead || abs(ballPosition.x - configuration.paddleX) <= configuration.swingTriggerDistance) {
            phase = .backswing
            phaseStartedAt = now
        }
        if phase == .backswing && (now - phaseStartedAt >= TimeInterval(configuration.backswingDuration) || leadTime <= configuration.swingDuration * 0.56) {
            phase = .swing
            phaseStartedAt = now
        }
    }

    private mutating func updateRecovery(now: TimeInterval, configuration: TableTennisSimulatedPlayerConfiguration) {
        if phase == .tracking || phase == .backswing {
            phase = .recover
            phaseStartedAt = now
        }
        if phase == .swing && now - phaseStartedAt >= TimeInterval(configuration.swingDuration) {
            phase = .recover
            phaseStartedAt = now
        }
        if phase == .recover && now - phaseStartedAt >= TimeInterval(configuration.recoverDuration) {
            phase = .ready
            refreshReadiness(configuration: configuration)
            hasActivePlan = false
        }
        if phase == .ready {
            targetPosition = readyPosition(configuration: configuration)
        }
    }

    private mutating func recoverFromMissedBallIfNeeded(
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        guard phase == .tracking || phase == .backswing || phase == .swing else { return }
        guard abs(ballVelocity.x) > 0.001 else { return }
        let time = (configuration.paddleX - ballPosition.x) / ballVelocity.x
        guard time <= 0 else { return }
        phase = .recover
        phaseStartedAt = now
        hasActivePlan = false
    }

    private func shouldStartPlan(intercept: SIMD3<Float>) -> Bool {
        if !hasActivePlan || phase == .ready {
            return true
        }
        return phase == .tracking && length(intercept - targetPosition) > 0.24
    }

    private mutating func beginPlan(
        side: TableTennisSimulatedPlayerSide,
        intercept: InterceptPlan,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        phase = .tracking
        currentPlanDepthOffset = Float.random(in: configuration.planDepthJitter, using: &rng) * configuration.backAwayFromNetSign
        let corrected = Self.depthCorrected(
            intercept: intercept,
            toX: intercept.position.x + currentPlanDepthOffset,
            gravity: configuration.gravity
        )
        targetPosition = corrected.position
        targetPosition.y = clampFloatShared(targetPosition.y, configuration.minY, configuration.maxY)
        targetPosition.z = clampFloatShared(targetPosition.z, configuration.minZ, configuration.maxZ)
        plannedContactAt = now + TimeInterval(intercept.time + corrected.timeDelta)
        reactionReadyAt = now + TimeInterval(Float.random(in: configuration.reactionDelay, using: &rng))
        phaseStartedAt = now
        aimErrorZ = Float.random(in: configuration.aimErrorZ, using: &rng)
        backswingDepth = Float.random(in: configuration.backswingDepth, using: &rng)
        swingArcHeight = Float.random(in: 0.008...0.024, using: &rng)
        swingArcZ = Float.random(in: -0.016...0.016, using: &rng)
        movementSpeedScale = Float.random(in: configuration.movementSpeedScale, using: &rng)
        shotSpeed = Float.random(in: configuration.shotSpeed, using: &rng)
        shotLift = Float.random(in: configuration.shotLift, using: &rng)
        shotSpin = SIMD3<Float>(
            -side.forwardX * Float.random(in: configuration.spinXMagnitude, using: &rng),
            Float.random(in: configuration.spinY, using: &rng),
            side.forwardX * Float.random(in: configuration.spinZ, using: &rng)
        )
        hasActivePlan = true
    }

    private mutating func retargetPlan(
        intercept: InterceptPlan,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) {
        guard phase == .tracking || phase == .backswing else { return }
        let blend: Float = phase == .tracking ? 0.16 : 0.045
        let corrected = Self.depthCorrected(
            intercept: intercept,
            toX: intercept.position.x + currentPlanDepthOffset,
            gravity: configuration.gravity
        )
        targetPosition += (corrected.position - targetPosition) * blend
        let contactBlend: Double = phase == .tracking ? 0.16 : 0.05
        plannedContactAt += (now + TimeInterval(intercept.time + corrected.timeDelta) - plannedContactAt) * contactBlend
        targetPosition.y = clampFloatShared(targetPosition.y, configuration.minY, configuration.maxY)
        targetPosition.z = clampFloatShared(targetPosition.z, configuration.minZ, configuration.maxZ)
    }

    private func renderTarget(
        side: TableTennisSimulatedPlayerSide,
        progress: Float,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> SIMD3<Float> {
        switch phase {
        case .ready:
            return readyPosition(configuration: configuration)
        case .tracking:
            guard now >= reactionReadyAt else { return readyPosition(configuration: configuration) }
            let leadTime = max(0, Float(plannedContactAt - now))
            let settle = 1 - smoothStep(leadTime / max(configuration.maxPlanLeadTime, 0.001))
            // feet move early, the arm lifts late: hold the paddle near ready
            // height until the ball is about half a second away, then raise or
            // drop it to the contact height. hovering at a high intercept for
            // seconds reads as robotic
            let heightApproach = 1 - smoothStep(min(leadTime / 0.85, 1))
            let readyY = readyPosition(configuration: configuration).y
            var held = targetPosition
            held.y = readyY + (targetPosition.y - readyY) * (0.30 + 0.70 * heightApproach)
            let loadOffset = SIMD3<Float>(
                -side.forwardX * (0.018 + 0.035 * settle),
                -0.018 * settle,
                swingArcZ * 0.35
            )
            return held + loadOffset
        case .backswing:
            return targetPosition - SIMD3<Float>(side.forwardX * backswingDepth, -swingArcHeight * 0.45, -swingArcZ * 0.5)
        case .swing:
            let backswing = targetPosition - SIMD3<Float>(side.forwardX * backswingDepth, 0, 0)
            let followThrough = targetPosition + SIMD3<Float>(side.forwardX * configuration.followThroughDistance, 0.018, swingArcZ)
            let eased = smoothStep(progress)
            let arc = SIMD3<Float>(0, sin(progress * Float.pi) * swingArcHeight, sin(progress * Float.pi) * swingArcZ)
            return backswing + (followThrough - backswing) * eased + arc
        case .recover:
            let ready = readyPosition(configuration: configuration)
            return targetPosition + (ready - targetPosition) * smoothStep(progress)
        }
    }

    private mutating func shotIfNeeded(
        side: TableTennisSimulatedPlayerSide,
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        paddlePosition: SIMD3<Float>,
        swingProgress: Float,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> TableTennisSimulatedPlayerShot? {
        guard phase == .swing else { return nil }
        guard side.isIncoming(velocityX: ballVelocity.x, threshold: configuration.incomingVelocityThreshold) else { return nil }
        guard now - lastHitTime >= configuration.hitCooldown else { return nil }
        guard configuration.strikeProgress.contains(swingProgress) else { return nil }
        guard isInsidePlannedContactWindow(now: now, swingProgress: swingProgress) else { return nil }
        guard isBallInsidePaddleFace(ballPosition: ballPosition, paddlePosition: paddlePosition, configuration: configuration) else { return nil }

        lastHitTime = now
        phase = .recover
        phaseStartedAt = now
        hasActivePlan = false
        let targetZ = clampFloatShared(-ballPosition.z * 0.55 + aimErrorZ, configuration.minZ, configuration.maxZ)
        return TableTennisSimulatedPlayerShot(targetZ: targetZ, speed: shotSpeed, lift: shotLift, spin: shotSpin)
    }

    private func isBallInsidePaddleFace(
        ballPosition: SIMD3<Float>,
        paddlePosition: SIMD3<Float>,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> Bool {
        let faceDistance = abs(ballPosition.x - paddlePosition.x)
        guard faceDistance <= configuration.paddleFaceContactDistance else { return false }

        // contact happens when the ball surface reaches the blade, so the reach
        // ellipse is the blade plus the ball radius
        let vertical = abs(ballPosition.y - paddlePosition.y)
        let lateral = abs(ballPosition.z - paddlePosition.z)
        let normalizedY = vertical / max(configuration.paddleBladeHalfHeight + configuration.ballRadius, 0.001)
        let normalizedZ = lateral / max(configuration.paddleBladeHalfWidth + configuration.ballRadius, 0.001)
        return normalizedY * normalizedY + normalizedZ * normalizedZ <= 1
    }

    private func predictedInterceptPlan(
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> InterceptPlan? {
        guard let time = timeToPaddle(ballPosition: ballPosition, ballVelocity: ballVelocity, configuration: configuration) else { return nil }
        let predictedY = ballPosition.y + ballVelocity.y * time - 0.5 * configuration.gravity * time * time
        let predictedZ = ballPosition.z + ballVelocity.z * time
        let position = SIMD3<Float>(
            configuration.paddleX,
            clampFloatShared(predictedY + configuration.paddleCenterYOffset, configuration.minY, configuration.maxY),
            clampFloatShared(predictedZ, configuration.minZ, configuration.maxZ)
        )
        let arrivalVelocity = SIMD3<Float>(
            ballVelocity.x,
            ballVelocity.y - configuration.gravity * time,
            ballVelocity.z
        )
        return InterceptPlan(position: position, time: time, velocity: arrivalVelocity)
    }

    private func timeToPaddle(
        ballPosition: SIMD3<Float>,
        ballVelocity: SIMD3<Float>,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> Float? {
        guard abs(ballVelocity.x) > 0.001 else { return nil }
        let time = (configuration.paddleX - ballPosition.x) / ballVelocity.x
        guard time > 0, time <= configuration.maxPlanLeadTime else { return nil }
        return time
    }

    private func swingProgress(now: TimeInterval, configuration: TableTennisSimulatedPlayerConfiguration) -> Float {
        switch phase {
        case .swing:
            return clampFloatShared(Float(now - phaseStartedAt) / configuration.swingDuration, 0, 1)
        case .recover:
            return clampFloatShared(Float(now - phaseStartedAt) / configuration.recoverDuration, 0, 1)
        default:
            return 0
        }
    }

    private mutating func refreshReadiness(configuration: TableTennisSimulatedPlayerConfiguration) {
        readyOffset = SIMD3<Float>(
            Float.random(in: configuration.readyDepthJitter, using: &rng) * configuration.backAwayFromNetSign,
            Float.random(in: configuration.readyYJitter, using: &rng),
            Float.random(in: configuration.readyZJitter, using: &rng)
        )
    }

    private func readyPosition(configuration: TableTennisSimulatedPlayerConfiguration) -> SIMD3<Float> {
        SIMD3<Float>(
            configuration.paddleX + readyOffset.x,
            clampFloatShared(configuration.neutralY + readyOffset.y, configuration.minY, configuration.maxY),
            clampFloatShared(configuration.neutralZ + readyOffset.z, configuration.minZ, configuration.maxZ)
        )
    }

    private mutating func easedMove(
        from current: SIMD3<Float>,
        to target: SIMD3<Float>,
        progress: Float,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> SIMD3<Float> {
        let delta = target - current
        let scale = movementScale(delta: delta, progress: progress, now: now, configuration: configuration)
        let dt = max(configuration.fixedTimeStep, 0.001)
        let stiffness = movementStiffness(progress: progress)
        let damping = movementDamping(progress: progress)
        renderVelocity += delta * stiffness * dt
        renderVelocity *= exp(-damping * dt)
        renderVelocity.x = clampFloatShared(renderVelocity.x, -configuration.maxXSpeed * scale, configuration.maxXSpeed * scale)
        renderVelocity.y = clampFloatShared(renderVelocity.y, -configuration.maxYSpeed * scale, configuration.maxYSpeed * scale)
        renderVelocity.z = clampFloatShared(renderVelocity.z, -configuration.maxZSpeed * scale, configuration.maxZSpeed * scale)

        var next = SIMD3<Float>(
            movedAxis(current.x, target.x, renderVelocity.x * dt),
            movedAxis(current.y, target.y, renderVelocity.y * dt),
            movedAxis(current.z, target.z, renderVelocity.z * dt)
        )
        next.y = clampFloatShared(next.y, configuration.minY, configuration.maxY)
        next.z = clampFloatShared(next.z, configuration.minZ, configuration.maxZ)
        return next
    }

    private func movementScale(
        delta: SIMD3<Float>,
        progress: Float,
        now: TimeInterval,
        configuration: TableTennisSimulatedPlayerConfiguration
    ) -> Float {
        let distanceScale = 0.30 + 0.70 * smoothStep(length(delta) / 0.42)
        let elapsed = max(Float(now - phaseStartedAt), 0)
        let phaseScale: Float
        switch phase {
        case .ready:
            phaseScale = 0.42
        case .tracking:
            guard now >= reactionReadyAt else { return 0 }
            phaseScale = 0.35 + 0.85 * smoothStep(Float(now - reactionReadyAt) / 0.18)
        case .backswing:
            phaseScale = 0.48 + 0.52 * smoothStep(elapsed / max(configuration.backswingDuration, 0.001))
        case .swing:
            let strikePulse = Float(sin(Double(Float.pi * progress)))
            phaseScale = 0.78 + 0.78 * strikePulse
        case .recover:
            phaseScale = 0.30 + 0.70 * (1 - smoothStep(progress))
        }
        return clampFloatShared(movementSpeedScale * distanceScale * phaseScale, 0.05, 1.65)
    }

    private func isInsidePlannedContactWindow(now: TimeInterval, swingProgress: Float) -> Bool {
        let contactDelta = Float(now - plannedContactAt)
        let timingOK = contactDelta >= -0.075 && contactDelta <= 0.105
        let progressOK = abs(swingProgress - 0.56) <= 0.30
        return timingOK || progressOK
    }

    private func movementStiffness(progress: Float) -> Float {
        switch phase {
        case .ready:
            return 15
        case .tracking:
            return 28
        case .backswing:
            return 38
        case .swing:
            return 54 + 26 * sin(progress * Float.pi)
        case .recover:
            return 20
        }
    }

    private func movementDamping(progress: Float) -> Float {
        switch phase {
        case .ready:
            return 11
        case .tracking:
            return 10
        case .backswing:
            return 8
        case .swing:
            return 7 + 3 * progress
        case .recover:
            return 12
        }
    }

    private func movedAxis(_ current: Float, _ target: Float, _ step: Float) -> Float {
        guard abs(step) < abs(target - current) else { return target }
        return current + step
    }

    private func smoothStep(_ value: Float) -> Float {
        let t = clampFloatShared(value, 0, 1)
        return t * t * (3 - 2 * t)
    }

    private func clampFloatShared(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        max(lower, min(value, upper))
    }
}
