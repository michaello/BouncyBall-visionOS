import Foundation

public enum PlaygroundTargets {
    public static let precisionGrid: [TargetZone] = {
        let xs = [0.38, 0.76, 1.14]
        let zs = [-0.50, 0.0, 0.50]
        return xs.enumerated().flatMap { row, x in
            zs.enumerated().map { column, z in
                TargetZone(
                    id: "grid-\(row)-\(column)",
                    center: CourtPoint(x: x, z: z),
                    shape: .rectangle(halfWidth: 0.18, halfDepth: 0.20)
                )
            }
        }
    }()

    public static let serveTargets: [TargetZone] = [
        TargetZone(id: "serve-near-left", center: CourtPoint(x: 0.40, z: -0.38), shape: .rectangle(halfWidth: 0.24, halfDepth: 0.20)),
        TargetZone(id: "serve-near-right", center: CourtPoint(x: 0.40, z: 0.38), shape: .rectangle(halfWidth: 0.24, halfDepth: 0.20)),
        TargetZone(id: "serve-deep-left", center: CourtPoint(x: 1.08, z: -0.38), shape: .rectangle(halfWidth: 0.24, halfDepth: 0.20)),
        TargetZone(id: "serve-deep-right", center: CourtPoint(x: 1.08, z: 0.38), shape: .rectangle(halfWidth: 0.24, halfDepth: 0.20))
    ]

    static func randomTarget(
        prefix: String,
        random: inout SeededRandomNumberGenerator
    ) -> TargetZone {
        let id = "\(prefix)-\(random.next())"
        return TargetZone(
            id: id,
            center: CourtPoint(
                x: random.next(in: 0.35...1.15),
                z: random.next(in: -0.55...0.55)
            ),
            shape: .circle(radius: 0.18)
        )
    }

    static func bandPoints(normalizedDistance: Double) -> Int {
        switch normalizedDistance {
        case ...0.33: 100
        case ...0.66: 70
        case ...1.0: 40
        default: 0
        }
    }
}

enum PlaygroundRules {
    static func reduceFreeWall(
        _ event: GameplayEvent,
        wall: inout FreeWallState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            return [
                .configureWall(wall.wallProfile),
                .feed(FeedRequest(policy: wall.wallProfile.feedPolicy))
            ]
        case .wallReturned:
            wall.wallReturns += 1
            wall.awaitingPlayerReturn = true
            return []
        case .paddleHit:
            guard wall.awaitingPlayerReturn else { return [] }
            wall.awaitingPlayerReturn = false
            wall.currentStreak += 1
            wall.bestStreak = max(wall.bestStreak, wall.currentStreak)
            return [.scoreChanged, .feedback(wall.currentStreak.isMultiple(of: 5) ? .comboUp : .positive)]
        case .ballDead:
            wall.currentStreak = 0
            wall.awaitingPlayerReturn = false
            return [.scoreChanged, .feedback(.miss), .feed(FeedRequest(policy: wall.wallProfile.feedPolicy))]
        default:
            return []
        }
    }

    static func reduceTargetPractice(
        _ event: GameplayEvent,
        target: inout TargetPracticeState,
        phase: inout SessionPhase,
        random: inout SeededRandomNumberGenerator
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            target.activeTarget = PlaygroundTargets.randomTarget(prefix: "target", random: &random)
            return activateAndFeed(target.activeTarget, policy: .continuous(delay: 0.55))
        case .tick(let delta):
            guard phase == .playing else { return [] }
            target.remainingTime = max(0, target.remainingTime - max(delta, 0))
            guard target.remainingTime == 0 else { return [] }
            phase = .completed
            let result = SessionResult(mode: .targetPractice, score: target.score, message: "Target Practice complete")
            return [.sessionCompleted(result)]
        case .targetHit(let hit):
            guard let active = target.activeTarget, hit.targetID == active.id else { return [] }
            let points = PlaygroundTargets.bandPoints(normalizedDistance: hit.normalizedDistance)
            guard points > 0 else {
                return resolveTargetMiss(target: &target, random: &random)
            }
            target.score += points
            target.hits += 1
            target.attempts += 1
            target.activeTarget = PlaygroundTargets.randomTarget(prefix: "target", random: &random)
            return [.scoreChanged, .feedback(points == 100 ? .perfect : .positive)] + activateAndFeed(target.activeTarget, policy: .continuous(delay: 0.55))
        case .targetMiss, .ballDead:
            return resolveTargetMiss(target: &target, random: &random)
        default:
            return []
        }
    }

    static func reducePrecisionGrid(
        _ event: GameplayEvent,
        grid: inout PrecisionGridState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            grid.targets = PlaygroundTargets.precisionGrid
            return [
                .activateTargets(grid.targets),
                .feed(FeedRequest(policy: .limitedBalls(grid.ballsRemaining)))
            ]
        case .targetHit(let hit):
            guard phase == .playing, grid.ballsRemaining > 0,
                  grid.targets.contains(where: { $0.id == hit.targetID && $0.contains(hit.point) }) else { return [] }
            grid.ballsRemaining -= 1
            let isNew = grid.clearedTargetIDs.insert(hit.targetID).inserted
            grid.score += isNew ? 100 : 25
            return finishGridIfNeeded(grid: &grid, phase: &phase, feedback: isNew ? .perfect : .positive)
        case .targetMiss, .ballDead:
            guard phase == .playing, grid.ballsRemaining > 0 else { return [] }
            grid.ballsRemaining -= 1
            return finishGridIfNeeded(grid: &grid, phase: &phase, feedback: .miss)
        default:
            return []
        }
    }

    static func reduceComboRush(
        _ event: GameplayEvent,
        combo: inout ComboRushState,
        phase: inout SessionPhase,
        random: inout SeededRandomNumberGenerator
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            combo.activeTarget = PlaygroundTargets.randomTarget(prefix: "combo", random: &random)
            return activateAndFeed(combo.activeTarget, policy: .continuous(delay: 0.35))
        case .tick(let delta):
            guard phase == .playing else { return [] }
            combo.remainingTime = max(0, combo.remainingTime - max(delta, 0))
            guard combo.remainingTime == 0 else { return [] }
            phase = .completed
            let result = SessionResult(mode: .comboRush, score: combo.score, bestStreak: combo.bestStreak, message: "Combo Rush complete")
            return [.sessionCompleted(result)]
        case .targetHit(let hit):
            guard let active = combo.activeTarget,
                  hit.targetID == active.id,
                  hit.normalizedDistance <= 1 else { return [] }
            combo.streak += 1
            combo.bestStreak = max(combo.bestStreak, combo.streak)
            combo.multiplier = min(1 + combo.streak / 3, 5)
            combo.score += 100 * combo.multiplier
            combo.activeTarget = PlaygroundTargets.randomTarget(prefix: "combo", random: &random)
            return [.scoreChanged, .feedback(combo.multiplier > 1 ? .comboUp : .positive)] + activateAndFeed(combo.activeTarget, policy: .continuous(delay: 0.35))
        case .targetMiss, .ballDead:
            combo.streak = 0
            combo.multiplier = 1
            combo.activeTarget = PlaygroundTargets.randomTarget(prefix: "combo", random: &random)
            return [.scoreChanged, .feedback(.miss)] + activateAndFeed(combo.activeTarget, policy: .continuous(delay: 0.35))
        default:
            return []
        }
    }

    static func reduceSpinLab(
        _ event: GameplayEvent,
        spin: inout SpinLabState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            return [.announce("Create \(spin.prompt.rawValue)"), .feed(FeedRequest(policy: .afterDeadBall(delay: 0.6)))]
        case .paddleHit(let metrics):
            let component = promptedSpinComponent(metrics.spin, prompt: spin.prompt)
            let points = Int((min(max(component, 0), 40) / 40 * 100).rounded())
            let succeeded = component >= 20
            spin.attempts += 1
            spin.score += points
            if succeeded { spin.successes += 1 }
            spin.promptIndex = (spin.promptIndex + 1) % SpinPrompt.allCases.count
            return [
                .scoreChanged,
                .feedback(succeeded ? .positive : .miss),
                .announce("Next: \(spin.prompt.rawValue)"),
                .feed(FeedRequest(policy: .afterDeadBall(delay: 0.6)))
            ]
        default:
            return []
        }
    }

    static func reduceServePractice(
        _ event: GameplayEvent,
        serve: inout ServePracticeState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        switch event {
        case .sessionStarted:
            phase = .playing
            return activateServeTarget(serve)
        case .serveStarted(let server):
            guard serve.attemptsRemaining > 0 else { return [] }
            serve.server = server
            resetServeAttempt(&serve)
            serve.serveInProgress = true
            return []
        case .netCrossed:
            guard serve.serveInProgress else { return [] }
            serve.crossedNet = true
            return []
        case .contact(let contact):
            guard serve.serveInProgress else { return [] }
            switch contact.surface {
            case .net:
                serve.netTouched = true
                return []
            case .table:
                if !serve.ownBounceSeen {
                    guard contact.point.side == serve.server else {
                        return resolveServe(legal: false, point: contact.point, serve: &serve, phase: &phase)
                    }
                    serve.ownBounceSeen = true
                    return []
                }

                guard contact.point.side == serve.server.opponent, serve.crossedNet else {
                    return resolveServe(legal: false, point: contact.point, serve: &serve, phase: &phase)
                }
                if serve.netTouched {
                    serve.lets += 1
                    resetServeAttempt(&serve)
                    return [.feedback(.letServe), .replayServe]
                }
                return resolveServe(legal: true, point: contact.point, serve: &serve, phase: &phase)
            case .floor, .endWall, .sideWall:
                return resolveServe(legal: false, point: contact.point, serve: &serve, phase: &phase)
            }
        case .ballDead:
            guard serve.serveInProgress else { return [] }
            return resolveServe(legal: false, point: nil, serve: &serve, phase: &phase)
        default:
            return []
        }
    }

    private static func resolveTargetMiss(
        target: inout TargetPracticeState,
        random: inout SeededRandomNumberGenerator
    ) -> [GameplayEffect] {
        target.attempts += 1
        target.activeTarget = PlaygroundTargets.randomTarget(prefix: "target", random: &random)
        return [.feedback(.miss)] + activateAndFeed(target.activeTarget, policy: .continuous(delay: 0.55))
    }

    private static func finishGridIfNeeded(
        grid: inout PrecisionGridState,
        phase: inout SessionPhase,
        feedback: FeedbackCue
    ) -> [GameplayEffect] {
        var effects: [GameplayEffect] = [.scoreChanged, .feedback(feedback)]
        if grid.clearedTargetIDs.count == grid.targets.count || grid.ballsRemaining == 0 {
            phase = .completed
            let result = SessionResult(mode: .precisionGrid, score: grid.score, message: "Precision Grid complete")
            effects.append(.sessionCompleted(result))
        } else {
            effects.append(.feed(FeedRequest(policy: .limitedBalls(grid.ballsRemaining))))
        }
        return effects
    }

    private static func promptedSpinComponent(_ value: Vector3, prompt: SpinPrompt) -> Double {
        switch prompt {
        case .topspin: -value.x
        case .backspin: value.x
        case .leftSidespin: -value.y
        case .rightSidespin: value.y
        }
    }

    private static func activateAndFeed(_ target: TargetZone?, policy: FeedPolicy) -> [GameplayEffect] {
        guard let target else { return [] }
        return [
            .activateTargets([target]),
            .feed(FeedRequest(policy: policy, destination: target.center))
        ]
    }

    private static func activateServeTarget(_ serve: ServePracticeState) -> [GameplayEffect] {
        let target = PlaygroundTargets.serveTargets[serve.activeTargetIndex % PlaygroundTargets.serveTargets.count]
        return [
            .activateTargets([target]),
            .feed(FeedRequest(policy: .manual, destination: target.center))
        ]
    }

    private static func resetServeAttempt(_ serve: inout ServePracticeState) {
        serve.ownBounceSeen = false
        serve.crossedNet = false
        serve.netTouched = false
        serve.serveInProgress = false
    }

    private static func resolveServe(
        legal: Bool,
        point: CourtPoint?,
        serve: inout ServePracticeState,
        phase: inout SessionPhase
    ) -> [GameplayEffect] {
        let target = PlaygroundTargets.serveTargets[serve.activeTargetIndex % PlaygroundTargets.serveTargets.count]
        serve.attemptsRemaining -= 1
        if legal {
            serve.legalServes += 1
            serve.score += point.map(target.contains) == true ? 100 : 25
        }
        serve.activeTargetIndex = (serve.activeTargetIndex + 1) % PlaygroundTargets.serveTargets.count
        resetServeAttempt(&serve)

        var effects: [GameplayEffect] = [
            .scoreChanged,
            .feedback(legal ? .positive : .miss),
            .announce(legal ? "Legal serve" : "Illegal serve")
        ]
        if serve.attemptsRemaining == 0 {
            phase = .completed
            effects.append(.sessionCompleted(SessionResult(
                mode: .servePractice,
                score: serve.score,
                message: "Serve Practice complete: \(serve.legalServes)/20 legal"
            )))
        } else {
            effects.append(contentsOf: activateServeTarget(serve))
        }
        return effects
    }
}
