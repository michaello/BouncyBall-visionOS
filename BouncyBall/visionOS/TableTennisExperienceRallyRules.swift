#if os(visionOS)
import Foundation

extension TableTennisExperienceModel {
    func maybeRestartAutoRally(now: TimeInterval) {
        guard !manualPause else { return }

        if paddleMode == .handController && !autoRally {
            guard let autoRestartAt else { return }
            guard now >= autoRestartAt else { return }
            self.autoRestartAt = nil
            resetBall()
            rallyStatus = "Hand ready"
            lastContact = "Hand ready"
            logRally("hand_match_ready score=\(leftScore)-\(rightScore)")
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
        guard receiverReadySide == .right else { return }

        let profile = botProficiency.profile
        guard now - lastAutoHitTime > Double(randomFloat(profile.reactionDelay)) else { return }

        let position = simulation.position
        let velocity = simulation.velocity
        let incomingToBot = velocity.x > 0.12
        let nearBot = position.x > randomFloat(profile.hitDistanceX)
        let playableHeight = position.y > TableTennisMatchSimulation.tableHeight + 0.025 &&
            position.y < TableTennisMatchSimulation.tableHeight + randomFloat(profile.maxPlayableHeight)
        let arriving = velocity.y < randomFloat(0.45...0.82)

        guard incomingToBot && nearBot && playableHeight && arriving else { return }
        applyAutoReturn(from: .right, now: now)
    }

    func updateAutoRally(events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        updateRallyLandings(from: events, now: now)
        guard autoRestartAt == nil else { return }
        let profile = botProficiency.profile
        guard now - lastAutoHitTime > Double(randomFloat(profile.reactionDelay)) else { return }

        let position = simulation.position
        let velocity = simulation.velocity
        let hitter = side(forX: position.x)
        guard receiverReadySide == hitter else { return }
        let incomingToHitter = hitter == .left ? velocity.x < -0.12 : velocity.x > 0.12
        let isNearHitter = abs(position.x) > randomFloat(profile.hitDistanceX)
        let isPlayableHeight = position.y > TableTennisMatchSimulation.tableHeight + 0.025 &&
            position.y < TableTennisMatchSimulation.tableHeight + randomFloat(profile.maxPlayableHeight)
        let isArriving = velocity.y < randomFloat(0.38...0.75)

        guard incomingToHitter && isNearHitter && isPlayableHeight && isArriving else { return }
        applyAutoReturn(from: hitter, now: now)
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
