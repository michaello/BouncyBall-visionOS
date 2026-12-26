import Foundation

enum ArcadeMatchRules {
    static func reduce(
        _ event: GameplayEvent,
        match: inout ArcadeMatchState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            return [
                .announce("First to \(match.configuration.pointsToWin), win by \(match.configuration.winBy)"),
                .feed(FeedRequest(policy: .afterDeadBall(delay: 0.65)))
            ]

        case .serveStarted(let server):
            phase = .playing
            match.server = server
            match.rally.reset()
            match.rally.lastHitter = server
            match.rally.expectedLandingSide = server
            match.rally.serveNeedsOwnBounce = true
            match.rally.currentHitIsServe = true
            match.rally.shotCount = 1
            return []

        case .paddleHit(let shot):
            phase = .playing
            match.rally.lastHitter = shot.hitter
            match.rally.expectedLandingSide = shot.hitter.opponent
            match.rally.receiverReadySide = nil
            match.rally.serveNeedsOwnBounce = false
            match.rally.crossedNetSinceHit = false
            match.rally.clearedNetSinceHit = false
            match.rally.netTouchedSinceHit = false
            match.rally.currentHitIsServe = false
            match.rally.shotCount += 1
            return []

        case .netCrossed(let clearance):
            match.rally.crossedNetSinceHit = true
            match.rally.clearedNetSinceHit = clearance > 0
            return []

        case .contact(let contact):
            switch contact.surface {
            case .net:
                match.rally.netTouchedSinceHit = true
                return []
            case .table:
                return handleTableContact(contact, match: &match, phase: &phase)
            case .floor:
                return awardDeadBall(reason: .outOfPlay, match: &match, phase: &phase)
            case .endWall, .sideWall:
                return awardDeadBall(reason: .outOfPlay, match: &match, phase: &phase)
            }

        case .ballDead(let reason):
            let pointReason: PointReason = reason == .settled ? .ballSettled : .outOfPlay
            return awardDeadBall(reason: pointReason, match: &match, phase: &phase)

        default:
            return []
        }
    }

    private static func handleTableContact(
        _ contact: SemanticContact,
        match: inout ArcadeMatchState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        let landingSide = contact.point.side
        let rally = match.rally

        if rally.receiverReadySide != nil, let lastHitter = rally.lastHitter {
            return awardPoint(to: lastHitter, reason: .secondBounce, match: &match, phase: &phase)
        }

        guard let expectedSide = rally.expectedLandingSide else {
            return []
        }

        if !rally.serveNeedsOwnBounce && !rally.crossedNetSinceHit {
            let winner = rally.lastHitter?.opponent ?? landingSide.opponent
            return awardPoint(to: winner, reason: .netFault, match: &match, phase: &phase)
        }

        guard landingSide == expectedSide else {
            let winner = rally.lastHitter?.opponent ?? landingSide.opponent
            return awardPoint(to: winner, reason: .wrongSide, match: &match, phase: &phase)
        }

        if rally.currentHitIsServe, rally.netTouchedSinceHit {
            match.rally.reset()
            phase = .betweenPoints
            return [.feedback(.letServe), .announce("Let, replay serve"), .replayServe]
        }

        if rally.serveNeedsOwnBounce {
            match.rally.serveNeedsOwnBounce = false
            match.rally.expectedLandingSide = landingSide.opponent
            match.rally.crossedNetSinceHit = false
            match.rally.clearedNetSinceHit = false
            return []
        }

        match.rally.receiverReadySide = landingSide
        return []
    }

    private static func awardDeadBall(
        reason: PointReason,
        match: inout ArcadeMatchState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        let winner: CourtSide
        if let hitter = match.rally.lastHitter {
            winner = match.rally.receiverReadySide == nil ? hitter.opponent : hitter
        } else {
            winner = match.server.opponent
        }
        return awardPoint(to: winner, reason: reason, match: &match, phase: &phase)
    }

    private static func awardPoint(
        to winner: CourtSide,
        reason: PointReason,
        match: inout ArcadeMatchState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        guard match.winner == nil else { return [] }
        if winner == .left {
            match.score.leftPoints += 1
        } else {
            match.score.rightPoints += 1
        }
        match.rally.reset()

        if gameIsWon(by: winner, match: match) {
            if winner == .left {
                match.score.leftGames += 1
            } else {
                match.score.rightGames += 1
            }

            if match.score.games(for: winner) >= match.configuration.bestOfGames / 2 + 1 {
                match.winner = winner
                phase = .completed
                let result = SessionResult(
                    mode: .arcadeMatch,
                    score: match.score.games(for: winner),
                    winner: winner,
                    message: "\(winner.rawValue.capitalized) wins the match"
                )
                return [
                    .scoreChanged,
                    .feedback(.matchWon),
                    .announce(result.message),
                    .sessionCompleted(result)
                ]
            }

            match.score.leftPoints = 0
            match.score.rightPoints = 0
            match.startingServer = match.startingServer.opponent
            match.server = match.startingServer
            phase = .betweenGames
            return [
                .scoreChanged,
                .feedback(.gameWon),
                .announce("\(winner.rawValue.capitalized) wins the game"),
                .feed(FeedRequest(policy: .afterDeadBall(delay: 1.0)))
            ]
        }

        advanceServer(match: &match)
        phase = .betweenPoints
        return [
            .scoreChanged,
            .announce("\(winner.rawValue.capitalized) point: \(reason.rawValue)"),
            .feed(FeedRequest(policy: .afterDeadBall(delay: 0.65)))
        ]
    }

    private static func gameIsWon(by side: CourtSide, match: ArcadeMatchState) -> Bool {
        let own = match.score.points(for: side)
        let other = match.score.points(for: side.opponent)
        return own >= match.configuration.pointsToWin && own - other >= match.configuration.winBy
    }

    private static func advanceServer(match: inout ArcadeMatchState) {
        let total = match.score.leftPoints + match.score.rightPoints
        let deuceThreshold = match.configuration.pointsToWin - 1
        let atDeuce = match.score.leftPoints >= deuceThreshold && match.score.rightPoints >= deuceThreshold
        let interval = atDeuce ? 1 : match.configuration.servesPerTurn
        if total.isMultiple(of: interval) {
            match.server = match.server.opponent
        }
    }
}
