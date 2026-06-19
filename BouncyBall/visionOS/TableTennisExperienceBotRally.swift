#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func applyAutoReturn(from hitter: RallySide, now: TimeInterval) {
        let profile = botProficiency.profile
        let shotError = rollBotShotError(profile: profile)
        let position = simulation.position

        if shotError == .miss {
            lastAutoHitTime = now
            rallyStatus = "\(hitter.label) missed"
            showPaddleProxy(direction: SIMD3<Float>(hitter.forwardX, 0.26, randomFloat(-0.22...0.22)))
            logRally("bot_miss side=\(hitter.label) proficiency=\(botProficiency.rawValue) ball=\(position.x),\(position.y),\(position.z)")
            return
        }

        let target = autoReturnTarget(from: hitter, profile: profile, shotError: shotError)
        let styleRoll = randomFloat(0...1)

        let style: String
        let spin: SIMD3<Float>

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

        let returnVelocity = autoReturnVelocity(from: position, to: target, style: style, profile: profile, shotError: shotError)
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
        if paddleMode == .handController && !autoRally && hitter == .right {
            showBotReturnPaddle(from: hitter, direction: returnVelocity)
            applyHit(direction: returnVelocity, speed: speed, spin: spin, contactLabel: rallyStatus, showsPaddleProxy: false)
        } else {
            applyHit(direction: returnVelocity, speed: speed, spin: spin, contactLabel: rallyStatus)
        }
    }

    func showBotReturnPaddle(from hitter: RallySide, direction: SIMD3<Float>) {
        let paddle = hitter == .left ? leftIdlePaddleEntity : rightIdlePaddleEntity
        guard let paddle else { return }
        let normal = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(hitter.forwardX, 0, 0)
        paddle.position = simulation.position - normal * 0.20 + SIMD3<Float>(0, 0.08, 0)
        paddle.look(at: simulation.position, from: paddle.position, relativeTo: rootEntity)
        paddle.isEnabled = true
        if hitter == .right {
            leftIdlePaddleEntity?.isEnabled = false
        } else {
            rightIdlePaddleEntity?.isEnabled = false
        }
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
            TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.ballRadius,
            baseZ + randomFloat((-profile.lateralJitter)...profile.lateralJitter)
        )
    }

    func autoReturnVelocity(from position: SIMD3<Float>, to target: SIMD3<Float>, style: String, profile: BotProficiencyProfile, shotError: BotShotError?) -> SIMD3<Float> {
        let delta = target - position
        let flatDistance = max(length(SIMD2<Float>(delta.x, delta.z)), 0.25)
        let baseHorizontalSpeed: Float = switch style {
        case "drop": randomFloat(3.45...4.25)
        case "loop": randomFloat(3.85...4.85)
        case "serve": randomFloat(3.65...4.45)
        case "net fault": randomFloat(2.45...3.25)
        default: randomFloat(4.20...5.35)
        }
        let horizontalSpeed = baseHorizontalSpeed * randomFloat(profile.speedScale)
        let flightTime = max(0.24, min(flatDistance / horizontalSpeed, 0.52))
        var velocity = ballisticVelocity(from: position, to: target, flightTime: flightTime)

        let netClearance: Float = switch style {
        case "drop": 0.018
        case "loop": 0.055
        case "serve": 0.034
        case "net fault": -0.050
        default: 0.028
        }
        let adjustedNetClearance = shotError == .net ? min(netClearance, -0.050) : netClearance
        let neededCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + TableTennisMatchSimulation.ballRadius + netClearance
        let timeToNet = abs(position.x) / max(abs(velocity.x), 0.001)
        if timeToNet > 0, timeToNet < flightTime {
            let predictedYAtNet = position.y + velocity.y * timeToNet - 0.5 * 9.8 * timeToNet * timeToNet
            if predictedYAtNet < neededCenterY && adjustedNetClearance >= 0 {
                velocity.y = (neededCenterY - position.y + 0.5 * 9.8 * timeToNet * timeToNet) / timeToNet
            }
            if shotError == .net {
                let faultCenterY = TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight + TableTennisMatchSimulation.ballRadius - 0.025
                velocity.y = (faultCenterY - position.y + 0.5 * 9.8 * timeToNet * timeToNet) / timeToNet
            }
        }

        return velocity
    }
}
#endif
