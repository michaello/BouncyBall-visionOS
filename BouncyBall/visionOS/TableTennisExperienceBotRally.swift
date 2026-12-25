#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func applyAutoReturn(from hitter: RallySide, now: TimeInterval, plannedShot: TableTennisSimulatedPlayerShot? = nil) {
        let profile = botProficiency.profile
        let shotError = takePendingBotShotError(for: hitter)
        let position = simulation.position

        if shotError == .miss {
            lastAutoHitTime = now
            rallyStatus = "\(hitter.label) missed"
            logRally("bot_miss side=\(hitter.label) proficiency=\(botProficiency.rawValue) ball=\(position.x),\(position.y),\(position.z)")
            return
        }

        var target = autoReturnTarget(from: hitter, profile: profile, shotError: shotError)
        if let plannedShot {
            target.z = max(-0.58, min(plannedShot.targetZ, 0.58))
        }
        let forward = hitter.forwardX
        let styleRoll = randomFloat(0...1)

        let style: String
        var spin: SIMD3<Float>

        if shotError == .net {
            style = "net fault"
            spin = SIMD3<Float>(randomFloat(6...18), randomFloat(-6...6), hitter.forwardX * randomFloat(2...8)) * randomFloat(profile.spinScale)
        } else if styleRoll < 0.18 {
            style = "drop"
            spin = SIMD3<Float>(randomFloat(12...26), randomFloat(-12...12), hitter.forwardX * randomFloat(4...10)) * randomFloat(profile.spinScale)
        } else if styleRoll < 0.42 {
            style = "loop"
            spin = SIMD3<Float>(-randomFloat(38...62), randomFloat(-20...20), hitter.forwardX * randomFloat(8...20)) * randomFloat(profile.spinScale)
        } else {
            style = shotError == nil ? "drive" : "drive fault"
            spin = SIMD3<Float>(-randomFloat(20...42), randomFloat(-22...22), hitter.forwardX * randomFloat(6...18)) * randomFloat(profile.spinScale)
        }
        if let plannedShot {
            spin = plannedShot.spin * randomFloat(profile.spinScale)
        }

        // clean shots come from the planner: they clear the net, land in, and reach
        // the opponent paddle at a hittable height. deliberate faults keep the plain
        // arc since they are meant to fail
        var courtPlan: TableTennisShotPlan?
        if shotError == nil {
            let preferredDepth: Float
            let paceScale: Float
            switch style {
            case "drop":
                preferredDepth = randomFloat(0.32...0.46)
                paceScale = randomFloat(1.15...1.38)
            case "loop":
                preferredDepth = randomFloat(0.55...0.75)
                paceScale = randomFloat(0.98...1.12)
            default:
                preferredDepth = randomFloat(0.72...0.95)
                paceScale = randomFloat(0.80...0.92)
            }
            courtPlan = plannedCourtShot(
                from: position,
                targetZ: target.z,
                spin: spin,
                forwardX: forward,
                preferredDepth: preferredDepth,
                paceScale: paceScale
            )
        }
        let returnVelocity = courtPlan?.velocity
            ?? autoReturnVelocity(from: position, to: target, style: style, profile: profile, shotError: shotError)
        let speed = length(returnVelocity)
        lastAutoHitter = hitter
        expectedLandingSide = hitter.opponent
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        rallyShotCount += 1
        lastAutoHitTime = now
        rallyStatus = "\(hitter.label) \(style)"
        logRally("hit side=\(hitter.label) style=\(style) proficiency=\(botProficiency.rawValue) target=\(target.x),\(target.z) speed=\(speed) velocity=\(returnVelocity.x),\(returnVelocity.y),\(returnVelocity.z)")
        if paddleMode.usesHandMatchFlow && !autoRally && hitter == .right {
            showBotReturnPaddle(from: hitter, direction: returnVelocity)
            applyHit(
                direction: returnVelocity,
                speed: speed,
                spin: spin,
                contactLabel: rallyStatus,
                showsPaddleProxy: false,
                appliesSpeedScale: false
            )
        } else {
            applyHit(
                direction: returnVelocity,
                speed: speed,
                spin: spin,
                contactLabel: rallyStatus,
                showsPaddleProxy: false,
                appliesSpeedScale: false
            )
        }
        if let courtPlan {
            injectReceiverIntercept(for: hitter.opponent, plan: courtPlan, now: now)
        }
        assessProjectedShot(receiver: hitter.opponent)
    }

    // the receiver's deliberate error is rolled the moment the shot is applied,
    // so the trajectory verdict can honestly include "the bot will whiff this one"
    func takePendingBotShotError(for side: RallySide) -> BotShotError? {
        if pendingBotShotErrorSide == side {
            let error = pendingBotShotError
            pendingBotShotError = nil
            pendingBotShotErrorSide = nil
            return error
        }
        return rollBotShotError(profile: botProficiency.profile)
    }

    // verdict for the shot now in flight: replay the actual receiving AI (a value
    // copy, injection already applied) against the forward-simulated ball and see
    // whether its swing really connects, then fold in the receiver's pre-rolled
    // miss. blue means the ball is coming back, red means this shot ends the point
    func assessProjectedShot(receiver: RallySide, now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        let receiverIsBot = autoRally || receiver == .right
        if receiverIsBot {
            pendingBotShotError = rollBotShotError(profile: botProficiency.profile)
            pendingBotShotErrorSide = receiver
        } else {
            pendingBotShotError = nil
            pendingBotShotErrorSide = nil
        }
        let willWhiff = receiverIsBot && pendingBotShotError == .miss
        let returns = simulateReceiverOutcome(receiver: receiver, now: now)
        projectedShotReceiver = receiver
        projectedShotSucceeds = returns && !willWhiff
        logRally("shot_verdict receiver=\(receiver.label) verdict=\(projectedShotSucceeds == true ? "blue" : "red") returnable=\(returns) reason=replay whiff=\(willWhiff)")
    }

    private func simulateReceiverOutcome(receiver: RallySide, now: TimeInterval) -> Bool {
        let offset = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        let configuration = simulatedGamePlayerConfiguration(for: receiver)
        let sharedSide = simulatedPlayerSide(for: receiver)
        var ball = TableTennisPhysicsController(
            configuration: plannerPhysicsConfiguration,
            position: simulation.position - offset,
            velocity: simulation.velocity,
            angularVelocity: simulation.angularVelocity
        )
        var ai = receiver == .left ? leftSimulatedPlayerAI : rightSimulatedPlayerAI
        var paddle = (receiver == .left ? leftIdlePaddleEntity : rightIdlePaddleEntity)?.position ?? configuration.readyPosition
        let receiverSign: Float = receiver == .left ? -1 : 1
        var bounces = 0
        var simTime = now
        let dt = fixedTimeStep
        for _ in 0..<Int(3.0 / dt) {
            simTime += TimeInterval(dt)
            let update = ai.update(
                side: sharedSide,
                ballPosition: ball.position + offset,
                ballVelocity: ball.velocity,
                paddlePosition: paddle,
                now: simTime,
                configuration: configuration
            )
            paddle = clampedPaddlePositionAboveTable(update.position)
            // like the live loop, a swing only counts once the ball has legally
            // bounced on the receiver side. an early swing still spends the AI's
            // cooldown, exactly as it would live
            if update.shot != nil, bounces >= 1 {
                return true
            }
            let events = ball.step(dt: dt)
            if events.contacts.contains(where: { $0.kind == .ground || $0.kind == .table || $0.kind == .edge }) {
                if ball.position.x * receiverSign > 0 {
                    bounces += 1
                    if bounces >= 2 { return false }
                } else {
                    return false
                }
            }
            if events.didStop { return false }
        }
        return false
    }

    // the bot paddles are physical to the ball: a ball that reaches a blade without
    // a proper swing deflects off the rubber instead of flying through the paddle
    func resolveAutoRallyPaddleBlocks(previousPosition: SIMD3<Float>) {
        guard autoRally else { return }
        let paddles: [(Entity?, Bool)] = [(leftIdlePaddleEntity, true), (rightIdlePaddleEntity, false)]
        for (paddle, isLeft) in paddles {
            guard let paddle, paddle.isEnabled else { continue }
            let incoming = isLeft ? simulation.velocity.x < -0.05 : simulation.velocity.x > 0.05
            guard incoming else { continue }
            guard let block = TableTennisPaddleBlock.blockIfCrossed(
                previousBall: previousPosition,
                ball: simulation.position,
                velocity: simulation.velocity,
                paddlePosition: paddle.position,
                bladeHalfHeight: 0.079,
                bladeHalfWidth: 0.075,
                ballRadius: activeBallRadius
            ) else { continue }
            simulation.position = block.position
            simulation.velocity = block.velocity
            simulation.angularVelocity *= block.spinScale
            simulation.isMovingUp = block.velocity.y > 0
            simulation.currentPeakCenterY = simulation.position.y
            lastContact = "Block"
            rallyStatus = isLeft ? "Left block" : "Right block"
            logRally("paddle_block side=\(isLeft ? "Left" : "Right")")
            break
        }
    }

    // hands the receiving side the planner's simulated arrival point and time so its
    // swing lines up with the true bounce-aware flight
    func injectReceiverIntercept(for receiver: RallySide, plan: TableTennisShotPlan, now: TimeInterval) {
        guard let arrivalPosition = plan.arrivalPosition, let arrivalTime = plan.arrivalTime else { return }
        let scenePosition = arrivalPosition + SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        let configuration = simulatedGamePlayerConfiguration(for: receiver)
        let contactAt = now + TimeInterval(arrivalTime)
        switch receiver {
        case .left:
            leftSimulatedPlayerAI.applyExternalIntercept(side: .left, position: scenePosition, velocity: plan.arrivalVelocity, contactAt: contactAt, now: now, configuration: configuration)
        case .right:
            rightSimulatedPlayerAI.applyExternalIntercept(side: .right, position: scenePosition, velocity: plan.arrivalVelocity, contactAt: contactAt, now: now, configuration: configuration)
        }
    }

    var plannerPhysicsConfiguration: TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: activeBallRadius,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: TableTennisMatchSimulation.netHeight,
            netHalfWidth: TableTennisMatchSimulation.tableWidth * 0.5 + 0.04,
            netHalfThickness: 0.009,
            tableHalfLength: TableTennisMatchSimulation.tableLength * 0.5,
            tableHalfWidth: TableTennisMatchSimulation.tableWidth * 0.5,
            floorY: -TableTennisMatchSimulation.tableHeight
        )
    }

    // a human hit carries no shot plan, so forward-simulate the actual post-hit
    // ball state and hand the bot the same bounce-aware intercept planned shots get
    func injectBotInterceptAfterHumanHit(now: TimeInterval) {
        guard paddleMode.usesHandMatchFlow, !autoRally else { return }
        let offset = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        guard let arrival = TableTennisRallyPlanner.simulateArrival(
            configuration: plannerPhysicsConfiguration,
            start: simulation.position - offset,
            velocity: simulation.velocity,
            spin: simulation.angularVelocity,
            receiverPlaneX: 1.45
        ) else { return }
        rightSimulatedPlayerAI.applyExternalIntercept(
            side: .right,
            position: arrival.position + offset,
            velocity: arrival.velocity,
            contactAt: now + TimeInterval(arrival.time),
            now: now,
            configuration: simulatedGamePlayerConfiguration(for: .right)
        )
        logRally("hand_hit_intercept arrival=\(String(format: "%.2f", arrival.position.x)),\(String(format: "%.2f", arrival.position.y + TableTennisMatchSimulation.tableHeight)),\(String(format: "%.2f", arrival.position.z)) inSeconds=\(String(format: "%.2f", arrival.time))")
    }

    // planner shot from the current contact toward the opponent, in table space
    func plannedCourtShot(
        from position: SIMD3<Float>,
        targetZ: Float,
        spin: SIMD3<Float>,
        forwardX: Float,
        preferredDepth: Float? = nil,
        paceScale: Float = 1.0
    ) -> TableTennisShotPlan? {
        let offset = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        return TableTennisRallyPlanner.planCourtShot(
            configuration: plannerPhysicsConfiguration,
            from: position - offset,
            spin: spin,
            forwardX: forwardX,
            targetZ: max(-0.58, min(targetZ, 0.58)),
            receiverPlaneX: forwardX * 1.45,
            minNetClearance: randomFloat(0.020...0.080),
            preferredDepth: preferredDepth,
            paceScale: paceScale
        )
    }

    func showBotReturnPaddle(from hitter: RallySide, direction: SIMD3<Float>) {
        let paddle = hitter == .left ? leftIdlePaddleEntity : rightIdlePaddleEntity
        guard let paddle else { return }
        let normal = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(hitter.forwardX, 0, 0)
        paddle.position = clampedPaddlePositionAboveTable(
            simulation.position - normal * 0.12 + SIMD3<Float>(0, 0.04, 0)
        )
        paddle.look(at: simulation.position, from: paddle.position, relativeTo: rootEntity)
        paddle.isEnabled = true
        if hitter == .right {
            leftIdlePaddleEntity?.isEnabled = false
        } else {
            rightIdlePaddleEntity?.isEnabled = false
        }
    }

    func resetSimulatedGamePlayers(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        leftSimulatedPlayerAI.reset(side: .left, now: now, configuration: simulatedGamePlayerConfiguration(for: .left))
        rightSimulatedPlayerAI.reset(side: .right, now: now, configuration: simulatedGamePlayerConfiguration(for: .right))
        // paddles keep their current spots and glide back to ready through the
        // regular update path. snapping them to the ready position reads as a
        // teleport after every point
        let leftPosition = leftIdlePaddleEntity?.position ?? simulatedGamePlayerConfiguration(for: .left).readyPosition
        let rightPosition = rightIdlePaddleEntity?.position ?? simulatedGamePlayerConfiguration(for: .right).readyPosition
        setSimulatedGamePlayerPaddle(.left, position: leftPosition, phase: .ready, swingProgress: 0)
        setSimulatedGamePlayerPaddle(.right, position: rightPosition, phase: .ready, swingProgress: 0)
    }

    func updateSimulatedGamePlayer(_ side: RallySide, now: TimeInterval) -> TableTennisSimulatedPlayerShot? {
        guard paddleVisibleTime <= 0 || paddleMode.usesHandMatchFlow else { return nil }

        let sharedSide = simulatedPlayerSide(for: side)
        let configuration = simulatedGamePlayerConfiguration(for: side)
        let paddle = side == .left ? leftIdlePaddleEntity : rightIdlePaddleEntity
        let paddlePosition = paddle?.position ?? configuration.readyPosition
        let update: TableTennisSimulatedPlayerUpdate
        switch side {
        case .left:
            update = leftSimulatedPlayerAI.update(
                side: sharedSide,
                ballPosition: simulation.position,
                ballVelocity: simulation.velocity,
                paddlePosition: paddlePosition,
                now: now,
                configuration: configuration
            )
        case .right:
            update = rightSimulatedPlayerAI.update(
                side: sharedSide,
                ballPosition: simulation.position,
                ballVelocity: simulation.velocity,
                paddlePosition: paddlePosition,
                now: now,
                configuration: configuration
            )
        }
        setSimulatedGamePlayerPaddle(side, position: update.position, phase: update.phase, swingProgress: update.swingProgress)
        return update.shot
    }

    private func simulatedGamePlayerConfiguration(for side: RallySide) -> TableTennisSimulatedPlayerConfiguration {
        let sharedSide = simulatedPlayerSide(for: side)
        return TableTennisSimulatedPlayerConfiguration(
            paddleX: sharedSide == .left ? -1.45 : 1.45,
            neutralY: TableTennisMatchSimulation.tableHeight + 0.46,
            neutralZ: -0.26,
            minY: minimumGameplayPaddleCenterY,
            maxY: TableTennisMatchSimulation.tableHeight + 0.90,
            minZ: -TableTennisMatchSimulation.tableWidth * 0.42,
            maxZ: TableTennisMatchSimulation.tableWidth * 0.42,
            paddleCenterYOffset: 0.03,
            fixedTimeStep: fixedTimeStep,
            maxXSpeed: 1.08,
            maxYSpeed: 1.70,
            maxZSpeed: 2.40,
            readyYJitter: -0.040...0.050,
            readyZJitter: -0.13...0.13,
            readyDepthJitter: -0.04...0.10,
            planDepthJitter: -0.07...0.12,
            movementSpeedScale: 0.62...1.06,
            reactionDelay: 0.12...0.28,
            backswingDepth: 0.12...0.20,
            backswingDuration: 0.16,
            swingDuration: 0.23,
            recoverDuration: 0.32,
            swingLeadTime: 0.185,
            swingTriggerDistance: 0.26,
            strikeProgress: 0.32...0.95,
            paddleFaceContactDistance: activeBallRadius + 0.085,
            paddleBladeHalfHeight: 0.079,
            paddleBladeHalfWidth: 0.075,
            hitCooldown: 0.42,
            incomingVelocityThreshold: 0.16,
            maxPlanLeadTime: 1.35,
            followThroughDistance: 0.13,
            aimErrorZ: -0.035...0.035,
            shotSpeed: 2.65...3.45,
            shotLift: 0.38...0.58,
            spinXMagnitude: 16...34,
            spinY: -14...14,
            spinZ: -12...12
        )
    }

    private func setSimulatedGamePlayerPaddle(
        _ side: RallySide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) {
        let paddle = side == .left ? leftIdlePaddleEntity : rightIdlePaddleEntity
        guard let paddle else { return }
        let safePosition = clampedPaddlePositionAboveTable(position)
        paddle.position = safePosition
        let faceTarget = simulatedGamePlayerPaddleFaceTarget(side, position: safePosition, phase: phase, swingProgress: swingProgress)
        paddle.look(at: faceTarget, from: safePosition, relativeTo: rootEntity)
        paddle.orientation = paddle.orientation * simulatedGamePlayerPaddleLocalRotation(
            side,
            position: safePosition,
            phase: phase,
            swingProgress: swingProgress
        )
        constrainPaddleAboveTable(paddle)
        if autoRally || side == .right {
            paddle.isEnabled = true
        }
        if phase == .swing {
            TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
        }
    }

    private func simulatedPlayerSide(for side: RallySide) -> TableTennisSimulatedPlayerSide {
        side == .left ? .left : .right
    }

    private func simulatedGamePlayerPaddleFaceTarget(
        _ side: RallySide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) -> SIMD3<Float> {
        if phase == .ready || phase == .recover {
            return SIMD3<Float>(
                side == .left ? -0.16 : 0.16,
                position.y + 0.04,
                position.z
            )
        }

        let easedProgress = simulatedGamePlayerSmoothStep(swingProgress)
        let xOffset: Float
        let yOffset: Float
        switch phase {
        case .backswing:
            xOffset = -side.forwardX * 0.18
            yOffset = 0.09
        case .swing:
            xOffset = side.forwardX * (0.08 + 0.20 * easedProgress)
            yOffset = -0.04 + 0.09 * easedProgress
        default:
            xOffset = side.forwardX * 0.05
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

    private func simulatedGamePlayerPaddleLocalRotation(
        _ side: RallySide,
        position: SIMD3<Float>,
        phase: TableTennisSimulatedPlayerPhase,
        swingProgress: Float
    ) -> simd_quatf {
        let easedProgress = simulatedGamePlayerSmoothStep(swingProgress)
        let sideSign: Float = side == .left ? 1 : -1
        let tracksBall = phase == .tracking || phase == .backswing || phase == .swing
        let aimRoll = tracksBall ? sideSign * max(-0.20, min((simulation.position.z - position.z) * 0.36, 0.20)) : 0
        let aimPitch = tracksBall ? max(-0.18, min((simulation.position.y - position.y) * 0.30, 0.18)) : 0
        let phaseRoll: Float
        let phasePitch: Float
        switch phase {
        case .backswing:
            phaseRoll = -sideSign * 0.36
            phasePitch = 0.18
        case .swing:
            phaseRoll = -sideSign * 0.36 + sideSign * 0.82 * easedProgress
            phasePitch = 0.18 - 0.44 * easedProgress
        case .recover:
            phaseRoll = sideSign * 0.20 * (1 - easedProgress)
            phasePitch = -0.09 * (1 - easedProgress)
        case .tracking:
            phaseRoll = aimRoll
            phasePitch = aimPitch
        case .ready:
            phaseRoll = sideSign * 0.07
            phasePitch = 0.04
        }
        let pitch = simd_quatf(angle: phasePitch + aimPitch, axis: SIMD3<Float>(1, 0, 0))
        let roll = simd_quatf(angle: phaseRoll + aimRoll, axis: SIMD3<Float>(0, 0, 1))
        return pitch * roll
    }

    private func simulatedGamePlayerSmoothStep(_ value: Float) -> Float {
        let t = max(0, min(value, 1))
        return t * t * (3 - 2 * t)
    }

    func rollBotShotError(profile: BotProficiencyProfile) -> BotShotError? {
        let roll = randomFloat(0...1)
        if roll < profile.missChance {
            return .miss
        }
        if roll < profile.missChance + profile.netFaultChance {
            return .net
        }
        if roll < profile.missChance + profile.netFaultChance + profile.outFaultChance {
            return randomFloat(0...1) < 0.55 ? .outLong : .outWide
        }
        return nil
    }

    func autoReturnTarget(from hitter: RallySide, profile: BotProficiencyProfile, shotError: BotShotError?) -> SIMD3<Float> {
        let deepChance = randomFloat(0...1)
        let targetX: Float
        switch shotError {
        case .outLong:
            targetX = hitter == .left ? randomFloat(1.46...1.82) : randomFloat(-1.82...(-1.46))
        case .net:
            targetX = hitter == .left ? randomFloat(0.16...0.30) : randomFloat(-0.30...(-0.16))
        default:
            if hitter == .left {
                targetX = deepChance < 0.72 ? randomFloat(0.58...1.18) : randomFloat(0.28...0.58)
            } else {
                targetX = deepChance < 0.72 ? randomFloat(-1.18...(-0.58)) : randomFloat(-0.58...(-0.28))
            }
        }

        let baseZ: Float
        if shotError == .outWide {
            baseZ = randomFloat(0...1) < 0.5 ? randomFloat(0.86...1.12) : randomFloat(-1.12...(-0.86))
        } else {
            baseZ = randomFloat(-0.58...0.58)
        }

        return SIMD3<Float>(
            targetX + randomFloat((-profile.targetJitter)...profile.targetJitter),
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            baseZ + randomFloat((-profile.lateralJitter)...profile.lateralJitter)
        )
    }

    func autoReturnVelocity(from position: SIMD3<Float>, to target: SIMD3<Float>, style: String, profile: BotProficiencyProfile, shotError: BotShotError?) -> SIMD3<Float> {
        let delta = target - position
        let flatDistance = max(length(SIMD2<Float>(delta.x, delta.z)), 0.25)
        let baseHorizontalSpeed: Float = switch style {
        case "drop": randomFloat(2.35...3.00)
        case "loop": randomFloat(2.75...3.55)
        case "serve": randomFloat(2.55...3.20)
        case "net fault": randomFloat(1.90...2.45)
        default: randomFloat(2.95...3.85)
        }
        let horizontalSpeed = baseHorizontalSpeed * randomFloat(profile.speedScale)
        let flightTime = max(0.34, min(flatDistance / horizontalSpeed, 0.72))
        var velocity = ballisticVelocity(from: position, to: target, flightTime: flightTime)

        let netClearance: Float = switch style {
        case "drop": 0.018
        case "loop": 0.055
        case "serve": 0.034
        case "net fault": -0.050
        default: 0.028
        }
        let adjustedNetClearance = shotError == .net ? min(netClearance, -0.050) : netClearance
        let neededCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + activeBallRadius + netClearance
        let timeToNet = abs(position.x) / max(abs(velocity.x), 0.001)
        if timeToNet > 0, timeToNet < flightTime {
            let predictedYAtNet = position.y + velocity.y * timeToNet - 0.5 * 9.8 * timeToNet * timeToNet
            if predictedYAtNet < neededCenterY && adjustedNetClearance >= 0 {
                velocity.y = (neededCenterY - position.y + 0.5 * 9.8 * timeToNet * timeToNet) / timeToNet
            }
            if shotError == .net {
                let faultCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + activeBallRadius - 0.025
                velocity.y = (faultCenterY - position.y + 0.5 * 9.8 * timeToNet * timeToNet) / timeToNet
            }
        }

        return velocity
    }
}
#endif
