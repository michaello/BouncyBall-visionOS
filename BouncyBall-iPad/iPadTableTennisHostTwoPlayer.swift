#if !os(visionOS)
import Foundation
import RealityKit
import simd

extension iPadTableTennisHostModel {
    private var twoPlayerServeX: Float { Self.tableLength * 0.21 }
    private var twoPlayerPaddleX: Float { Self.tableLength * 0.29 }

    func startTwoPlayerRally(servingRight: Bool? = nil) {
        if isReplayingRally {
            endRallyReplay(restart: false)
        }
        if let servingRight {
            twoPlayerServingRight = servingRight
        }
        paused = false
        twoPlayerRallyCount = 0
        bounceCount = 0
        contactCount = 0
        let direction: Float = twoPlayerServingRight ? -1 : 1
        let startX = twoPlayerServingRight ? twoPlayerServeX : -twoPlayerServeX
        let start = SIMD3<Float>(startX, activeBallRadius + 0.30, Float.random(in: -0.16...0.16))
        let spin = SIMD3<Float>(direction * 14, Float.random(in: -4...4), 5)
        // the serve is planned by simulating the real physics so it clears the net,
        // lands in, and arrives at the receiver paddle at a hittable height
        let plan = TableTennisRallyPlanner.planCourtShot(
            configuration: activeTablePhysicsConfiguration,
            from: start,
            spin: spin,
            forwardX: direction,
            targetZ: Float.random(in: -0.18...0.18),
            receiverPlaneX: direction * twoPlayerPaddleX,
            minNetClearance: Float.random(in: 0.025...0.075),
            preferredDepth: Float.random(in: 0.48...0.82),
            paceScale: Float.random(in: 0.92...1.18)
        )
        let velocity = plan?.velocity ?? scaledLaunchVelocity(SIMD3<Float>(direction * 1.30, 1.90, Float.random(in: -0.10...0.10)))
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: start,
            velocity: velocity,
            angularVelocity: spin
        )
        status = twoPlayerServingRight ? "Right serve" : "Left serve"
        lastContact = "Serve"
        opponentPaddleEntity?.isEnabled = true
        assessCurrentShot(forwardX: direction)
        beginRallyRecording(label: "Serve")
        resetTwoPlayerAI(now: Date().timeIntervalSinceReferenceDate)
        if let plan {
            injectTwoPlayerIntercept(for: twoPlayerServingRight ? .left : .right, plan: plan)
        }
        updateTwoPlayerPaddle(.left, with: leftTwoPlayerAIConfiguration)
        updateTwoPlayerPaddle(.right, with: rightTwoPlayerAIConfiguration)
        syncBall()
    }

    func updateTwoPlayerRally(now: TimeInterval) {
        guard inputMode == .twoPlayer else { return }
        let leftShot = updateTwoPlayerSide(.left, now: now)
        let rightShot = updateTwoPlayerSide(.right, now: now)
        guard !paused else { return }
        // during replay the paddles keep tracking the ball but the recorded shots drive it
        guard !isReplayingRally else { return }
        if let leftShot {
            applyTwoPlayerHit(from: .left, shot: leftShot)
        } else if let rightShot {
            applyTwoPlayerHit(from: .right, shot: rightShot)
        }
    }

    func handleTwoPlayerOutIfNeeded() {
        guard inputMode == .twoPlayer, !isReplayingRally else { return }
        let rightOut = simulation.position.x > Self.tableLength * 0.66
        let leftOut = simulation.position.x < -Self.tableLength * 0.66
        let stoppedOnGround = simulation.isStopped && simulation.position.y <= activeBallRadius + 0.02
        let deadGroundBounce = lastContact == TableTennisPhysicsController.SurfaceKind.ground.rawValue &&
            length(simulation.velocity) < 0.18 &&
            simulation.position.y <= activeBallRadius + 0.05
        let dropped = simulation.position.y < -0.25 || stoppedOnGround || deadGroundBounce
        guard rightOut || leftOut || dropped else { return }

        if rightOut || (dropped && simulation.position.x > 0) {
            leftScore += 1
            status = "Left point"
            twoPlayerServingRight = false
        } else {
            rightScore += 1
            status = "Right point"
            twoPlayerServingRight = true
        }
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "twoPlayerPoint",
            note: String(format: "%@ L%d-R%d rallyHits=%d", status, leftScore, rightScore, twoPlayerRallyCount),
            ballPosition: simulation.position
        )
        lastRallyLength = twoPlayerRallyCount
        finalizeRallyRecord(outcome: status)
        startTwoPlayerRally(servingRight: twoPlayerServingRight)
    }

    private var leftTwoPlayerAIConfiguration: TableTennisSimulatedPlayerConfiguration {
        twoPlayerAIConfiguration(for: .left)
    }

    private var rightTwoPlayerAIConfiguration: TableTennisSimulatedPlayerConfiguration {
        twoPlayerAIConfiguration(for: .right)
    }

    private func twoPlayerAIConfiguration(for side: TableTennisSimulatedPlayerSide) -> TableTennisSimulatedPlayerConfiguration {
        TableTennisSimulatedPlayerConfiguration(
            paddleX: side == .left ? -twoPlayerPaddleX : twoPlayerPaddleX,
            neutralY: 0.43,
            neutralZ: 0,
            minY: 0.34,
            maxY: 0.86,
            minZ: -Self.tableWidth * 0.42,
            maxZ: Self.tableWidth * 0.42,
            paddleCenterYOffset: 0.02,
            fixedTimeStep: Self.fixedTimeStep,
            maxXSpeed: 0.86,
            maxYSpeed: 1.45,
            maxZSpeed: 1.42,
            readyYJitter: -0.035...0.045,
            readyZJitter: -0.11...0.11,
            readyDepthJitter: -0.05...0.10,
            planDepthJitter: -0.08...0.14,
            movementSpeedScale: 0.48...1.02,
            reactionDelay: 0.12...0.26,
            backswingDepth: 0.10...0.17,
            backswingDuration: 0.16,
            swingDuration: 0.23,
            recoverDuration: 0.32,
            swingLeadTime: 0.185,
            swingTriggerDistance: 0.26,
            strikeProgress: 0.32...0.95,
            paddleFaceContactDistance: activeBallRadius + 0.085,
            paddleBladeHalfHeight: 0.180,
            paddleBladeHalfWidth: 0.185,
            hitCooldown: 0.42,
            incomingVelocityThreshold: 0.22,
            maxPlanLeadTime: 1.35,
            followThroughDistance: 0.11,
            aimErrorZ: -0.26...0.26,
            shotSpeed: 2.75...3.45,
            shotLift: 0.52...0.66,
            spinXMagnitude: 14...24,
            spinY: -9...9,
            spinZ: -8...8
        )
    }

    private func updateTwoPlayerSide(_ side: TableTennisSimulatedPlayerSide, now: TimeInterval) -> TableTennisSimulatedPlayerShot? {
        let configuration = twoPlayerAIConfiguration(for: side)
        let paddlePosition = twoPlayerPaddleEntity(for: side)?.position ?? configuration.readyPosition
        let update: TableTennisSimulatedPlayerUpdate
        switch side {
        case .left:
            update = leftTwoPlayerAI.update(
                side: side,
                ballPosition: simulation.position,
                ballVelocity: simulation.velocity,
                paddlePosition: paddlePosition,
                now: now,
                configuration: configuration
            )
        case .right:
            update = rightTwoPlayerAI.update(
                side: side,
                ballPosition: simulation.position,
                ballVelocity: simulation.velocity,
                paddlePosition: paddlePosition,
                now: now,
                configuration: configuration
            )
        }
        setTwoPlayerPaddle(side, position: update.position, phase: update.phase, swingProgress: update.swingProgress)
        return update.shot
    }

    private func resetTwoPlayerAI(now: TimeInterval) {
        leftTwoPlayerAI.reset(side: .left, now: now, configuration: leftTwoPlayerAIConfiguration)
        rightTwoPlayerAI.reset(side: .right, now: now, configuration: rightTwoPlayerAIConfiguration)
    }

    private func updateTwoPlayerPaddle(_ side: TableTennisSimulatedPlayerSide, with configuration: TableTennisSimulatedPlayerConfiguration) {
        setTwoPlayerPaddle(side, position: configuration.readyPosition, phase: .ready, swingProgress: 0)
    }

    private func applyTwoPlayerHit(from side: TableTennisSimulatedPlayerSide, shot: TableTennisSimulatedPlayerShot) {
        if side == .left {
            lastLeftSimHitTime = Date().timeIntervalSinceReferenceDate
        } else {
            lastRightSimHitTime = Date().timeIntervalSinceReferenceDate
        }
        twoPlayerRallyCount += 1
        let label = side == .left ? "Left return" : "Right return"
        // roll a shot style so pace, arc, depth, and spin vary between returns
        let styleRoll = Float.random(in: 0...1)
        let preferredDepth: Float
        let paceScale: Float
        var styleSpin = shot.spin
        if styleRoll < 0.34 {
            // flat drive: fast and deep
            preferredDepth = Float.random(in: 0.72...0.92)
            paceScale = Float.random(in: 0.78...0.90)
        } else if styleRoll < 0.62 {
            // topspin loop: arcs higher with heavy forward spin
            preferredDepth = Float.random(in: 0.52...0.72)
            paceScale = Float.random(in: 0.98...1.12)
            styleSpin *= 1.7
        } else if styleRoll < 0.85 {
            // drop shot: slow and short
            preferredDepth = Float.random(in: 0.30...0.44)
            paceScale = Float.random(in: 1.15...1.40)
            styleSpin *= 0.6
        } else {
            // lob: slow and high
            preferredDepth = Float.random(in: 0.60...0.85)
            paceScale = Float.random(in: 1.35...1.55)
            styleSpin *= 0.8
        }
        // every return is planned by simulating the real physics from the contact
        // point, so the shot clears the net and reaches the other paddle
        let plan = TableTennisRallyPlanner.planCourtShot(
            configuration: activeTablePhysicsConfiguration,
            from: simulation.position,
            spin: styleSpin,
            forwardX: side.forwardX,
            targetZ: shot.targetZ,
            receiverPlaneX: side.forwardX * twoPlayerPaddleX,
            minNetClearance: Float.random(in: 0.020...0.085),
            preferredDepth: preferredDepth,
            paceScale: paceScale
        )
        if var velocity = plan?.velocity {
            // a small share of shots are genuine mistakes so rallies end at realistic lengths
            var isMistake = false
            if Float.random(in: 0...1) < 0.16 {
                isMistake = true
                if Bool.random() {
                    velocity.y *= Float.random(in: 0.45...0.65)
                } else {
                    velocity *= Float.random(in: 1.16...1.30)
                }
            }
            simulation.velocity = velocity
            simulation.angularVelocity = styleSpin
            simulation.isStopped = false
            simulation.restFrames = 0
            simulation.isMovingUp = velocity.y > 0
            simulation.currentPeakCenterY = simulation.position.y
            paused = false
            lastContact = label
            status = label
            // give the receiver the planner's simulated arrival so slow lobs and
            // drops are timed correctly. mistake shots left the planned path, so
            // their stale intercept is withheld
            if let plan, !isMistake {
                injectTwoPlayerIntercept(for: side == .left ? .right : .left, plan: plan)
            }
        } else {
            // planner found no landing shot from this contact. fall back to the old heuristic
            let contactLift = shot.lift + max(0, 0.42 - simulation.position.y) * 0.95
            let lateral = (shot.targetZ - simulation.position.z) * 0.55
            simulation.velocity = .zero
            simulation.angularVelocity = .zero
            applyHit(
                direction: SIMD3<Float>(side.forwardX, contactLift, lateral),
                speed: shot.speed,
                spin: shot.spin,
                label: label
            )
        }
        assessCurrentShot(forwardX: side.forwardX)
        appendRallyShot(label: label)
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "twoPlayerReturn",
            note: String(
                format: "%@ hitY=%.3f planned=%@ speed=%.3f willSucceed=%@ verdict=%@ arrival=%.2f,%.2f vx=%.2f",
                side == .left ? "left" : "right",
                simulation.position.y,
                plan == nil ? "no" : "yes",
                length(simulation.velocity),
                projectedShotSucceeds == false ? "no" : "yes",
                lastShotVerdict?.reason ?? "none",
                lastShotVerdict?.arrival?.y ?? -1,
                lastShotVerdict?.arrival?.z ?? -9,
                lastShotVerdict?.arrivalSpeedX ?? -1
            ),
            ballPosition: simulation.position
        )
    }

    // the paddles are physical to the ball: a ball that reaches a blade without a
    // proper swing deflects off the rubber instead of flying through the paddle
    func resolveTwoPlayerPaddleBlocks(previousPosition: SIMD3<Float>) {
        guard inputMode == .twoPlayer, !isReplayingRally else { return }
        for side in [TableTennisSimulatedPlayerSide.left, .right] {
            let paddle = side == .left ? paddleEntity : opponentPaddleEntity
            guard let paddlePosition = paddle?.position else { continue }
            // only a ball flying toward this paddle can be blocked by it
            guard side.isIncoming(velocityX: simulation.velocity.x, threshold: 0.05) else { continue }
            guard let block = TableTennisPaddleBlock.blockIfCrossed(
                previousBall: previousPosition,
                ball: simulation.position,
                velocity: simulation.velocity,
                paddlePosition: paddlePosition,
                bladeHalfHeight: 0.180,
                bladeHalfWidth: 0.185,
                ballRadius: activeBallRadius
            ) else { continue }
            simulation.position = block.position
            simulation.velocity = block.velocity
            simulation.angularVelocity *= block.spinScale
            simulation.isMovingUp = block.velocity.y > 0
            simulation.currentPeakCenterY = simulation.position.y
            let label = side == .left ? "Left block" : "Right block"
            lastContact = label
            status = label
            trackingLog.appendEvent(
                mode: inputMode.rawValue,
                kind: "paddleBlock",
                note: String(format: "%@ y=%.2f z=%.2f", label, simulation.position.y, simulation.position.z),
                ballPosition: simulation.position
            )
            break
        }
    }

    private func injectTwoPlayerIntercept(for receiver: TableTennisSimulatedPlayerSide, plan: TableTennisShotPlan) {
        guard let arrivalPosition = plan.arrivalPosition, let arrivalTime = plan.arrivalTime else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let configuration = twoPlayerAIConfiguration(for: receiver)
        let contactAt = now + TimeInterval(arrivalTime)
        if receiver == .left {
            leftTwoPlayerAI.applyExternalIntercept(side: .left, position: arrivalPosition, contactAt: contactAt, now: now, configuration: configuration)
        } else {
            rightTwoPlayerAI.applyExternalIntercept(side: .right, position: arrivalPosition, contactAt: contactAt, now: now, configuration: configuration)
        }
    }

    // forward-simulates the shot just applied so the projected trajectory can show
    // blue for a shot the receiver will return and red for one that ends the point.
    // the reach values mirror the two-player AI paddle: center travel minY...maxY
    // plus the blade half height, lateral travel plus the blade half width
    private func assessCurrentShot(forwardX: Float) {
        let verdict = TableTennisRallyPlanner.assessReturnable(
            configuration: activeTablePhysicsConfiguration,
            start: simulation.position,
            velocity: simulation.velocity,
            spin: simulation.angularVelocity,
            receiverPlaneX: forwardX * twoPlayerPaddleX,
            reachYRange: 0.17...1.02,
            maxReachZ: 0.80,
            minArrivalSpeedX: 0.45
        )
        projectedShotSucceeds = verdict.returnable
        lastShotVerdict = verdict
    }

    private func setTwoPlayerPaddle(
        _ side: TableTennisSimulatedPlayerSide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) {
        guard let paddle = twoPlayerPaddleEntity(for: side) else { return }
        paddle.position = position
        let faceTarget = twoPlayerPaddleFaceTarget(
            for: side,
            position: position,
            phase: phase,
            swingProgress: swingProgress
        )
        paddle.look(at: faceTarget, from: position, relativeTo: rootEntity)
        paddle.orientation = paddle.orientation * twoPlayerPaddleLocalRotation(
            for: side,
            position: position,
            phase: phase,
            swingProgress: swingProgress
        )
    }

    private func twoPlayerPaddleEntity(for side: TableTennisSimulatedPlayerSide) -> Entity? {
        side == .left ? paddleEntity : opponentPaddleEntity
    }

    private func twoPlayerPaddleFaceTarget(
        for side: TableTennisSimulatedPlayerSide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) -> SIMD3<Float> {
        if phase == .ready || phase == .recover {
            return SIMD3<Float>(
                side == .left ? -Self.tableLength * 0.06 : Self.tableLength * 0.06,
                position.y + 0.03,
                position.z
            )
        }

        let easedProgress = twoPlayerSmoothStep(swingProgress)
        let xOffset: Float
        let yOffset: Float
        switch phase {
        case .backswing:
            xOffset = -side.forwardX * 0.16
            yOffset = 0.08
        case .swing:
            xOffset = side.forwardX * (0.08 + 0.18 * easedProgress)
            yOffset = -0.04 + 0.08 * easedProgress
        default:
            xOffset = side.forwardX * 0.04
            yOffset = 0.02
        }
        return simulation.position + SIMD3<Float>(xOffset, yOffset, 0)
    }

    private func twoPlayerPaddleLocalRotation(
        for side: TableTennisSimulatedPlayerSide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) -> simd_quatf {
        let easedProgress = twoPlayerSmoothStep(swingProgress)
        let sideSign: Float = side == .left ? 1 : -1
        let tracksBall = phase == .tracking || phase == .backswing || phase == .swing
        let aimRoll = tracksBall ? sideSign * max(-0.18, min((simulation.position.z - position.z) * 0.42, 0.18)) : 0
        let aimPitch = tracksBall ? max(-0.16, min((simulation.position.y - position.y) * 0.38, 0.16)) : 0
        let phaseRoll: Float
        let phasePitch: Float
        switch phase {
        case .backswing:
            phaseRoll = -sideSign * 0.34
            phasePitch = 0.16
        case .swing:
            phaseRoll = -sideSign * 0.34 + sideSign * 0.76 * easedProgress
            phasePitch = 0.16 - 0.42 * easedProgress
        case .recover:
            phaseRoll = sideSign * 0.18 * (1 - easedProgress)
            phasePitch = -0.08 * (1 - easedProgress)
        case .tracking:
            phaseRoll = aimRoll
            phasePitch = aimPitch
        case .ready:
            phaseRoll = sideSign * 0.06
            phasePitch = 0.04
        }
        let pitch = simd_quatf(angle: phasePitch + aimPitch, axis: SIMD3<Float>(1, 0, 0))
        let roll = simd_quatf(angle: phaseRoll + aimRoll, axis: SIMD3<Float>(0, 0, 1))
        return pitch * roll
    }

    private func twoPlayerSmoothStep(_ value: Float) -> Float {
        let t = max(0, min(value, 1))
        return t * t * (3 - 2 * t)
    }
}
#endif
