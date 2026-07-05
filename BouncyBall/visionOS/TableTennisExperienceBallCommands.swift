#if os(visionOS)
import Foundation
import SwiftUI
import simd

extension TableTennisExperienceModel {
    func resetBall() {
        autoRestartAt = nil
        manualPause = false
        rallyShotCount = 0
        rallyStatus = "Ready"
        pointAnnouncement = nil
        lastAutoHitter = nil
        expectedLandingSide = nil
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        resetSimulatedGamePlayers()
        resetSimulation(
            position: SIMD3<Float>(-0.9, TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.18, 0),
            velocity: .zero,
            angularVelocity: .zero,
            contactLabel: "Ready",
            startsPaused: true
        )
    }

    func serve() {
        let side: RallySide = autoRally ? nextAutoServer : (simulation.position.x <= 0 ? .left : .right)
        let directionX = side.forwardX
        let serveSpin = SIMD3<Float>(-randomFloat(24...42), randomFloat(-18...18), directionX * randomFloat(8...16)) * randomFloat(botProficiency.profile.spinScale)
        let servePosition: SIMD3<Float>
        let serveVelocity: SIMD3<Float>
        var servePlan: TableTennisShotPlan?
        if autoRally {
            (servePosition, serveVelocity, servePlan) = autoServeState(for: side, spin: serveSpin)
        } else {
            servePosition = SIMD3<Float>(
                side == .left ? -(TableTennisMatchSimulation.tableLength * 0.5 - 0.34) : (TableTennisMatchSimulation.tableLength * 0.5 - 0.34),
                TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.18,
                randomFloat(-0.16...0.16)
            )
            serveVelocity = SIMD3<Float>(directionX * randomFloat(2.25...2.75), randomFloat(0.80...1.05), randomFloat(-0.18...0.18))
        }

        autoRestartAt = nil
        pointAnnouncement = nil
        lastAutoHitter = side
        expectedLandingSide = autoRally ? side.opponent : side
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = autoRally
        manualPause = false
        rallyShotCount = autoRally ? 1 : rallyShotCount
        rallyStatus = autoRally ? "\(side.label) serve" : "Serve"
        resetSimulatedGamePlayers()
        logRally("serve server=\(side.label) expected=\(side.label)")
        if autoRally {
            logRally("serve first bounce side=\(side.label) next=\(side.opponent.label)")
        }
        resetSimulation(
            position: servePosition,
            velocity: serveVelocity,
            angularVelocity: serveSpin,
            contactLabel: "Serve"
        )
        if let servePlan {
            injectReceiverIntercept(for: side.opponent, plan: servePlan, now: Date().timeIntervalSinceReferenceDate)
        }
    }

    func servePhonePracticeBall() {
        let preservesPhoneHeld = paddleMode == .phoneHeldController
        if !preservesPhoneHeld {
            setPaddleMode(.phoneController)
        }
        pointAnnouncement = nil
        autoRestartAt = nil
        lastAutoHitter = .right
        expectedLandingSide = .left
        receiverReadySide = .left
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        manualPause = false
        rallyShotCount = 0
        rallyStatus = preservesPhoneHeld ? "Phone Held feed" : "Phone feed"
        resetSimulation(
            position: SIMD3<Float>(
                TableTennisMatchSimulation.tableLength * 0.5 - 0.34,
                TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.24,
                randomFloat(-0.18...0.18)
            ),
            velocity: SIMD3<Float>(
                -randomFloat(1.65...2.10),
                randomFloat(0.28...0.46),
                randomFloat(-0.12...0.12)
            ),
            angularVelocity: SIMD3<Float>(-randomFloat(14...26), randomFloat(-8...8), -randomFloat(6...12)),
            contactLabel: rallyStatus
        )
        logRally(preservesPhoneHeld ? "phone_held_feed target=Left" : "phone_feed target=Left")
    }

    func drop() {
        pointAnnouncement = nil
        let surfaceY: Float = dropSurface == .table ? TableTennisMatchSimulation.tableHeight : 0
        resetSimulation(
            position: SIMD3<Float>(
                dropSurface == .table ? -0.52 : -1.10,
                surfaceY + activeBallRadius + dropClearance,
                0
            ),
            velocity: .zero,
            angularVelocity: .zero,
            contactLabel: "Drop"
        )
    }

    func scriptedHandHit() {
        if paddleMode == .autoRally {
            setPaddleMode(.manualHit)
        }
        let directionX: Float = simulation.position.x <= 0 ? 1 : -1
        applyHit(
            direction: SIMD3<Float>(directionX, hitLift, -simulation.position.z * 0.45),
            speed: hitSpeed,
            spin: SIMD3<Float>(-topSpin, sideSpin, directionX * 14),
            contactLabel: "Scripted hand"
        )
    }

    func hitFromDrag(_ translation: CGSize) {
        guard paddleMode != .autoRally else { return }
        let directionX: Float = simulation.position.x <= 0 ? 1 : -1
        let lateral = Float(translation.width / 180)
        let lift = max(0.22, min(Float(-translation.height / 140) + hitLift, 0.95))
        let distance = hypot(translation.width, translation.height)
        let speed = max(1.4, min(Float(distance / 50) + 1.2, 5.2))
        applyHit(
            direction: SIMD3<Float>(directionX, lift, lateral),
            speed: speed,
            spin: SIMD3<Float>(Float(translation.height / 6) - topSpin, sideSpin, Float(translation.width / 7)),
            contactLabel: "Gesture hand"
        )
    }

    func togglePause() {
        paused.toggle()
        manualPause = paused
        if paused {
            autoRestartAt = nil
        } else if autoRally && lastAutoHitter == nil {
            autoRestartAt = Date().timeIntervalSinceReferenceDate + 0.18
        }
    }

    private func autoServeState(for side: RallySide, spin: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>, TableTennisShotPlan?) {
        let profile = botProficiency.profile
        let servePosition = SIMD3<Float>(
            side == .left ? -randomFloat(0.34...0.46) : randomFloat(0.34...0.46),
            TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.025,
            randomFloat(-0.16...0.16)
        )
        let targetZ = randomFloat(-0.38...0.38) + randomFloat((-profile.targetJitter * 0.35)...(profile.targetJitter * 0.35))
        if let plan = plannedCourtShot(
            from: servePosition,
            targetZ: targetZ,
            spin: spin,
            forwardX: side.forwardX,
            preferredDepth: randomFloat(0.50...0.85),
            paceScale: randomFloat(0.92...1.15)
        ) {
            return (servePosition, plan.velocity, plan)
        }
        let receiverTarget = SIMD3<Float>(
            side == .left ? randomFloat(0.58...1.08) : -randomFloat(0.58...1.08),
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            targetZ
        )
        let velocity = autoReturnVelocity(from: servePosition, to: receiverTarget, style: "serve", profile: profile, shotError: nil)
        return (servePosition, velocity, nil)
    }
}
#endif
