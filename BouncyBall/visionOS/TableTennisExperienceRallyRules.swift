#if os(visionOS)
import Foundation
import simd

extension TableTennisExperienceModel {
    func maybeRestartAutoRally(now: TimeInterval) {
        guard !manualPause else { return }

        if paddleMode.usesHandMatchFlow && !autoRally {
            guard let autoRestartAt else { return }
            guard now >= autoRestartAt else { return }
            self.autoRestartAt = nil
            resetBall()
            rallyStatus = paddleMode == .phoneHeldController ? "Phone Held ready" : "Hand ready"
            lastContact = rallyStatus
            logRally("hand_match_ready mode=\(paddleMode.rawValue) score=\(leftScore)-\(rightScore)")
            return
        }

        if let autoRestartAt {
            guard now >= autoRestartAt else { return }
            self.autoRestartAt = nil
            serve()
            return
        }

        if paused && lastAutoHitter == nil {
            autoRestartAt = now + 0.18
            if rallyStatus == "Ready" {
                rallyStatus = "Auto rally queued"
            }
        }
    }

    func updateHandMatchRally(events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        updateRallyLandings(from: events, now: now)
        // the bot paddle tracks and swings every frame, including the pause
        // between points so it glides back to ready instead of teleporting. a
        // swing only becomes a hit once the ball has legally bounced on its side
        let rightShot = updateSimulatedGamePlayer(.right, now: now)
        guard autoRestartAt == nil else { return }
        guard receiverReadySide == .right else { return }

        guard let plannedShot = rightShot else { return }
        applyAutoReturn(from: .right, now: now, plannedShot: plannedShot)
    }

    func resolvePendingServeStrike(now: TimeInterval) {
        guard let pending = pendingServeStrike, now >= pending.strikeAt else { return }
        pendingServeStrike = nil
        let side = pending.side
        lastAutoHitter = side
        expectedLandingSide = side.opponent
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = true
        rallyShotCount = 1
        lastAutoHitTime = now
        rallyStatus = "\(side.label) serve"
        logRally("serve server=\(side.label) expected=\(side.label)")
        logRally("serve first bounce side=\(side.label) next=\(side.opponent.label)")
        applyHit(
            direction: pending.velocity,
            speed: length(pending.velocity),
            spin: pending.spin,
            contactLabel: "Serve",
            showsPaddleProxy: false,
            appliesSpeedScale: false
        )
        if let plan = pending.plan {
            injectReceiverIntercept(for: side.opponent, plan: plan, now: now)
        }
        assessProjectedShot(receiver: side.opponent)
    }

    func updateAutoRally(events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        resolvePendingServeStrike(now: now)
        updateRallyLandings(from: events, now: now)
        // both paddles track and swing every frame, including the pause between
        // points so they glide back to ready instead of teleporting. a swing only
        // becomes a hit once the ball has legally bounced on that side
        let leftShot = updateSimulatedGamePlayer(.left, now: now)
        let rightShot = updateSimulatedGamePlayer(.right, now: now)
        guard autoRestartAt == nil else { return }
        guard let hitter = receiverReadySide else { return }
        guard let plannedShot = hitter == .left ? leftShot : rightShot else { return }
        applyAutoReturn(from: hitter, now: now, plannedShot: plannedShot)
    }

    func updateRallyLandings(from events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        for contact in events.contacts {
            guard autoRestartAt == nil else { break }

            switch contact.kind {
            case .table:
                handleTableLanding(now: now)
            case .side:
                handleDeadBall(reason: "table side", now: now)
            case .floor:
                handleDeadBall(reason: "floor", now: now)
            case .net:
                netTouchedSinceHit = true
                logRally("net contact hitter=\(lastAutoHitter?.label ?? "none") expected=\(expectedLandingSide?.label ?? "none") serve=\(currentHitIsServe)")
            case .wall:
                logRally("practice wall contact")
            }
        }

        if events.didStop && autoRestartAt == nil {
            handleDeadBall(reason: "settled", now: now)
        }
    }
}
#endif
