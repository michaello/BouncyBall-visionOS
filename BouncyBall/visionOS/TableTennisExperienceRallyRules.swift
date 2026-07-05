#if os(visionOS)
import Foundation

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
        guard autoRestartAt == nil else { return }
        // the bot paddle tracks and swings every frame so its timing lines up with
        // the injected arrival. a swing only becomes a hit once the ball has
        // legally bounced on the bot side
        let rightShot = updateSimulatedGamePlayer(.right, now: now)
        guard receiverReadySide == .right else { return }

        guard let plannedShot = rightShot else { return }
        applyAutoReturn(from: .right, now: now, plannedShot: plannedShot)
    }

    func updateAutoRally(events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        updateRallyLandings(from: events, now: now)
        guard autoRestartAt == nil else { return }
        // both paddles track and swing every frame so their timing lines up with the
        // planned arrival. a swing only becomes a hit once the ball has legally
        // bounced on that side
        let leftShot = updateSimulatedGamePlayer(.left, now: now)
        let rightShot = updateSimulatedGamePlayer(.right, now: now)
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
            case .floor:
                handleDeadBall(reason: "floor", now: now)
            case .net:
                netTouchedSinceHit = true
                logRally("net contact hitter=\(lastAutoHitter?.label ?? "none") expected=\(expectedLandingSide?.label ?? "none") serve=\(currentHitIsServe)")
            }
        }

        if events.didStop && autoRestartAt == nil {
            handleDeadBall(reason: "settled", now: now)
        }
    }
}
#endif
