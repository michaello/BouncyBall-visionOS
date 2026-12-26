#if !os(visionOS)
import Foundation
import BouncyBallCore
import RealityKit
import simd

extension iPadTableTennisHostModel {
    private var twoPlayerServeX: Float { Self.tableLength * 0.5 + 0.13 }
    private var twoPlayerPaddleX: Float { Self.tableLength * 0.5 + 0.08 }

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
        let start = SIMD3<Float>(startX, 0.34, Float.random(in: -0.30...(-0.06)))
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
        if gameplay.selectedMode == .arcadeMatch {
            recordGameplayFeed(
                from: twoPlayerServingRight ? .right : .left,
                velocity: velocity,
                spin: spin
            )
        }
        // a real serve is a toss and a strike at the server's paddle, not a ball
        // materializing mid-flight. the ball goes up now, the planned velocity is
        // applied at the strike time
        simulation = TableTennisPhysicsController(
            configuration: activeTablePhysicsConfiguration,
            position: start,
            velocity: SIMD3<Float>(0, 1.9, 0),
            angularVelocity: .zero
        )
        status = twoPlayerServingRight ? "Right toss" : "Left toss"
        lastContact = "Toss"
        opponentPaddleEntity?.isEnabled = true
        resetTwoPlayerAI(now: Date().timeIntervalSinceReferenceDate)
        pendingTwoPlayerServeStrike = PendingTwoPlayerServeStrike(
            servingRight: twoPlayerServingRight,
            velocity: velocity,
            spin: spin,
            plan: plan,
            strikeAt: Date().timeIntervalSinceReferenceDate + 0.36
        )
        if inputMode != .phone {
            updateTwoPlayerPaddle(.left, with: leftTwoPlayerAIConfiguration)
        }
        updateTwoPlayerPaddle(.right, with: rightTwoPlayerAIConfiguration)
        syncBall()
    }

    private func resolveTwoPlayerServeStrike(now: TimeInterval) {
        guard let pending = pendingTwoPlayerServeStrike, now >= pending.strikeAt else { return }
        pendingTwoPlayerServeStrike = nil
        let direction: Float = pending.servingRight ? -1 : 1
        simulation.velocity = pending.velocity
        simulation.angularVelocity = pending.spin
        simulation.isStopped = false
        simulation.restFrames = 0
        simulation.isMovingUp = pending.velocity.y > 0
        simulation.currentPeakCenterY = simulation.position.y
        status = pending.servingRight ? "Right serve" : "Left serve"
        lastContact = "Serve"
        assessCurrentShot(forwardX: direction)
        beginRallyRecording(label: "Serve")
        if let plan = pending.plan {
            injectTwoPlayerIntercept(for: pending.servingRight ? .left : .right, plan: plan)
        }
    }

    func updateTwoPlayerRally(now: TimeInterval) {
        guard inputMode == .twoPlayer || inputMode == .phone else { return }
        guard !gameplay.isPlayground else { return }
        resolveTwoPlayerServeStrike(now: now)
        if inputMode == .phone {
            let rightShot = updateTwoPlayerSide(.right, now: now)
            guard !paused, !isReplayingRally, let rightShot else { return }
            applyTwoPlayerHit(from: .right, shot: rightShot, now: now)
            return
        }
        let leftShot = updateTwoPlayerSide(.left, now: now)
        let rightShot = updateTwoPlayerSide(.right, now: now)
        guard !paused else { return }
        // during replay the paddles keep tracking the ball but the recorded shots drive it
        guard !isReplayingRally else { return }
        if let leftShot {
            applyTwoPlayerHit(from: .left, shot: leftShot, now: now)
        } else if let rightShot {
            applyTwoPlayerHit(from: .right, shot: rightShot, now: now)
        }
    }

    func handleTwoPlayerOutIfNeeded() {
        guard inputMode == .twoPlayer || inputMode == .phone, !isReplayingRally else { return }
        guard !gameplay.isPlayground else { return }
        let rightOut = simulation.position.x > Self.tableLength * 0.66
        let leftOut = simulation.position.x < -Self.tableLength * 0.66
        let stoppedOnFloor = simulation.isStopped && simulation.floorBounceCount > 0
        let deadFloorBounce = lastContact == TableTennisPhysicsController.SurfaceKind.floor.rawValue &&
            length(simulation.velocity) < 0.18 &&
            simulation.position.y <= -0.76 + activeBallRadius + 0.05
        let dropped = simulation.position.y < -0.25 || stoppedOnFloor || deadFloorBounce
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
        let opponentUsesPersonality = side == .right && inputMode == .phone
        let movementScale: Float
        let reactionDelay: ClosedRange<Float>
        let aimError: ClosedRange<Float>
        let shotSpeed: ClosedRange<Float>
        if opponentUsesPersonality {
            switch gameplay.selectedAI {
            case .coach:
                movementScale = 0.82
                reactionDelay = 0.34...0.56
                aimError = -0.12...0.12
                shotSpeed = 2.45...3.05
            case .trickster:
                movementScale = 0.94
                reactionDelay = 0.25...0.46
                aimError = -0.18...0.18
                shotSpeed = 2.30...3.55
            case .rival:
                movementScale = 1.12
                reactionDelay = 0.16...0.31
                aimError = -0.045...0.045
                shotSpeed = 3.05...3.75
            }
        } else {
            movementScale = 1
            reactionDelay = 0.12...0.26
            aimError = -0.06...0.06
            shotSpeed = 2.75...3.45
        }
        return TableTennisSimulatedPlayerConfiguration(
            paddleX: side == .left ? -twoPlayerPaddleX : twoPlayerPaddleX,
            neutralY: 0.43,
            neutralZ: 0,
            minY: 0.02,
            maxY: 0.86,
            minZ: -Self.tableWidth * 0.42,
            maxZ: Self.tableWidth * 0.42,
            paddleCenterYOffset: 0.02,
            fixedTimeStep: Self.fixedTimeStep,
            maxXSpeed: 1.05 * movementScale,
            maxYSpeed: 1.45 * movementScale,
            maxZSpeed: 2.00 * movementScale,
            readyYJitter: -0.035...0.045,
            readyZJitter: -0.11...0.11,
            readyDepthJitter: -0.05...0.10,
            planDepthJitter: -0.08...0.14,
            movementSpeedScale: 0.60...1.05,
            reactionDelay: reactionDelay,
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
            ballRadius: activeBallRadius,
            hitCooldown: 0.42,
            incomingVelocityThreshold: 0.22,
            maxPlanLeadTime: 1.35,
            followThroughDistance: 0.11,
            aimErrorZ: aimError,
            shotSpeed: shotSpeed,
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

    private func applyTwoPlayerHit(from side: TableTennisSimulatedPlayerSide, shot: TableTennisSimulatedPlayerShot, now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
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
            // a fresh arrival is simulated from the actual altered velocity - the
            // receiver stays bounce-aware and the trajectory verdict stays exact
            let receiver: TableTennisSimulatedPlayerSide = side == .left ? .right : .left
            if let plan, !isMistake {
                injectTwoPlayerIntercept(for: receiver, plan: plan, now: now)
            } else if let arrival = TableTennisRallyPlanner.simulateArrival(
                configuration: activeTablePhysicsConfiguration,
                start: simulation.position,
                velocity: simulation.velocity,
                spin: simulation.angularVelocity,
                receiverPlaneX: receiver == .left ? -twoPlayerPaddleX : twoPlayerPaddleX
            ) {
                let configuration = twoPlayerAIConfiguration(for: receiver)
                if receiver == .left {
                    leftTwoPlayerAI.applyExternalIntercept(side: .left, position: arrival.position, velocity: arrival.velocity, contactAt: now + TimeInterval(arrival.time), now: now, configuration: configuration)
                } else {
                    rightTwoPlayerAI.applyExternalIntercept(side: .right, position: arrival.position, velocity: arrival.velocity, contactAt: now + TimeInterval(arrival.time), now: now, configuration: configuration)
                }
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
        assessCurrentShot(forwardX: side.forwardX, now: now)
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
        guard inputMode == .twoPlayer || inputMode == .phone, !isReplayingRally else { return }
        guard !gameplay.isPlayground else { return }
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

    private func injectTwoPlayerIntercept(for receiver: TableTennisSimulatedPlayerSide, plan: TableTennisShotPlan, now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        guard let arrivalPosition = plan.arrivalPosition, let arrivalTime = plan.arrivalTime else { return }
        let configuration = twoPlayerAIConfiguration(for: receiver)
        let contactAt = now + TimeInterval(arrivalTime)
        if receiver == .left {
            leftTwoPlayerAI.applyExternalIntercept(side: .left, position: arrivalPosition, velocity: plan.arrivalVelocity, contactAt: contactAt, now: now, configuration: configuration)
        } else {
            rightTwoPlayerAI.applyExternalIntercept(side: .right, position: arrivalPosition, velocity: plan.arrivalVelocity, contactAt: contactAt, now: now, configuration: configuration)
        }
    }

    // verdict for the shot now in flight: replay the actual receiving AI (a value
    // copy, injection already applied) against the simulated flight and see
    // whether its swing really connects. blue means the ball comes back, red
    // means this shot ends the point
    private func assessCurrentShot(forwardX: Float, now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        let receiver: TableTennisSimulatedPlayerSide = forwardX > 0 ? .right : .left
        let configuration = twoPlayerAIConfiguration(for: receiver)
        var ball = simulation
        var ai = receiver == .left ? leftTwoPlayerAI : rightTwoPlayerAI
        var paddle = twoPlayerPaddleEntity(for: receiver)?.position ?? configuration.readyPosition
        let receiverSign: Float = receiver == .left ? -1 : 1
        var bounces = 0
        var contact: SIMD3<Float>?
        var contactSpeedX: Float = 0
        var simTime = now
        let dt = Self.fixedTimeStep
        for _ in 0..<Int(3.0 / dt) {
            simTime += TimeInterval(dt)
            let update = ai.update(
                side: receiver,
                ballPosition: ball.position,
                ballVelocity: ball.velocity,
                paddlePosition: paddle,
                now: simTime,
                configuration: configuration
            )
            paddle = update.position
            // like the live loop, a swing only counts once the ball has bounced on
            // the receiver side. an early swing still spends the AI's cooldown
            if update.shot != nil, bounces >= 1 {
                contact = ball.position
                contactSpeedX = abs(ball.velocity.x)
                break
            }
            let events = ball.step(dt: dt)
            if events.contacts.contains(where: { $0.kind == .ground || $0.kind == .table || $0.kind == .edge }) {
                if ball.position.x * receiverSign > 0 {
                    bounces += 1
                    if bounces >= 2 { break }
                } else {
                    break
                }
            }
            if events.didStop { break }
        }
        projectedShotSucceeds = contact != nil
        lastShotVerdict = TableTennisRallyPlanner.ReturnableVerdict(
            returnable: contact != nil,
            reason: contact != nil ? "replay" : "noContact",
            arrival: contact,
            arrivalSpeedX: contact != nil ? contactSpeedX : nil
        )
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
        // keep the look direction mostly level and always across the table.
        // aiming straight at a ball right under the blade flips the face sideways
        var toBall = simulation.position + SIMD3<Float>(xOffset, yOffset, 0) - position
        toBall.y = max(-0.30, min(toBall.y, 0.30))
        if side == .left {
            toBall.x = max(toBall.x, 0.30)
        } else {
            toBall.x = min(toBall.x, -0.30)
        }
        return position + toBall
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
