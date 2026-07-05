#if os(visionOS)
import Foundation

extension TableTennisExperienceModel {
    func handleTableLanding(now: TimeInterval) {
        let landingSide = side(forX: simulation.position.x)

        if let receiverReadySide, let lastAutoHitter {
            awardPoint(to: lastAutoHitter, reason: "second bounce on \(receiverReadySide.label)", now: now)
            return
        }

        guard let expectedLandingSide else {
            logRally("table bounce ignored side=\(landingSide.label)")
            return
        }

        if !serveNeedsOwnBounce && !crossedNetSinceHit {
            let winner = lastAutoHitter?.opponent ?? landingSide.opponent
            let reason = landingSide == lastAutoHitter ? "own side \(landingSide.label)" : "no net crossing before \(landingSide.label) bounce"
            awardPoint(to: winner, reason: reason, now: now)
            return
        }

        guard landingSide == expectedLandingSide else {
            let winner = lastAutoHitter?.opponent ?? landingSide.opponent
            awardPoint(to: winner, reason: "wrong side \(landingSide.label), expected \(expectedLandingSide.label)", now: now)
            return
        }

        if currentHitIsServe && netTouchedSinceHit {
            replayServe(reason: "serve let net", now: now)
            return
        }

        if serveNeedsOwnBounce {
            serveNeedsOwnBounce = false
            self.expectedLandingSide = landingSide.opponent
            crossedNetSinceHit = false
            clearedNetSinceHit = false
            netTouchedSinceHit = false
            rallyStatus = "Serve to \(landingSide.opponent.label)"
            logRally("serve first bounce side=\(landingSide.label) next=\(landingSide.opponent.label)")
            return
        }

        receiverReadySide = landingSide
        rallyStatus = "\(landingSide.label) return"
        logRally("legal table bounce side=\(landingSide.label) hitter=\(lastAutoHitter?.label ?? "none") crossed=\(crossedNetSinceHit) clear=\(clearedNetSinceHit) net=\(netTouchedSinceHit ? "clip" : "clean")")
    }

    func handleDeadBall(reason: String, now: TimeInterval) {
        let winner: RallySide
        if let lastAutoHitter {
            winner = receiverReadySide == nil ? lastAutoHitter.opponent : lastAutoHitter
        } else {
            winner = side(forX: simulation.position.x).opponent
        }

        awardPoint(to: winner, reason: reason, now: now)
    }

    func awardPoint(to winner: RallySide, reason: String, now: TimeInterval) {
        guard autoRestartAt == nil else { return }

        if winner == .left {
            leftScore += 1
        } else {
            rightScore += 1
        }

        advanceAutoServer()
        let displayedReason = pointAnnouncementReason(for: reason)
        rallyStatus = "\(winner.label) point, \(displayedReason)"
        pointAnnouncement = PointAnnouncement(
            winnerLabel: winner.label,
            winnerIsLeft: winner == .left,
            reason: displayedReason,
            score: "\(leftScore)-\(rightScore)"
        )
        lastAutoHitter = nil
        expectedLandingSide = nil
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        rallyShotCount = 0
        resetSimulatedGamePlayers(now: now)
        paused = false
        manualPause = false
        let resetDelay = randomFloat(1.05...1.35)
        autoRestartAt = now + Double(resetDelay)
        logRally("point winner=\(winner.label) reason=\(reason) display=\(displayedReason) resetDelay=\(resetDelay) score=\(leftScore)-\(rightScore)")
    }

    func pointAnnouncementReason(for reason: String) -> String {
        if reason.contains("second bounce") {
            return "Second bounce on table"
        }
        if reason.contains("own side") || reason.contains("no net crossing") {
            return "Net fault"
        }
        if reason.contains("wrong side") {
            return "Wrong side"
        }
        if reason == "floor" {
            return "Out of play"
        }
        if reason == "settled" {
            return "Ball settled"
        }
        return reason
    }

    func replayServe(reason: String, now: TimeInterval) {
        guard autoRestartAt == nil else { return }

        rallyStatus = "Let, replay serve"
        lastAutoHitter = nil
        expectedLandingSide = nil
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        rallyShotCount = 0
        paused = true
        manualPause = false
        autoRestartAt = now + Double(randomFloat(0.30...0.50))
        logRally("let reason=\(reason) server=\(nextAutoServer.label) score=\(leftScore)-\(rightScore)")
    }

    func advanceAutoServer() {
        let totalPoints = leftScore + rightScore
        let deuce = leftScore >= 10 && rightScore >= 10
        let interval = deuce ? 1 : 2
        if totalPoints % interval == 0 {
            nextAutoServer = nextAutoServer.opponent
        }
    }
}
#endif
