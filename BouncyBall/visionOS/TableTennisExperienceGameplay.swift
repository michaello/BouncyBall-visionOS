#if os(visionOS)
import BouncyBallCore
import Foundation
import RealityKit
import TableTennisPresentation
import simd

extension TableTennisExperienceModel {
    func selectGameMode(_ mode: TableTennisGameMode) {
        if gameReplayActive {
            endGameReplay()
        }
        captureGameReplayFrame(force: true)
        finishCurrentGameReplay(outcome: "Abandoned")
        gameplay.selectMode(mode)
        simulation.setPracticeWallEnabled(gameplay.usesPracticeWall)
        updatePresentationTargetSurface()
        gameplayDeadBallReported = false
        nextGameplayFeedAt = nil
        if mode == .arcadeMatch {
            autoRally = false
            setPaddleMode(.handController)
            rallyStatus = "Arcade match"
            serveHumanMatchFeed()
        } else {
            autoRally = false
            setPaddleMode(.handController)
            rallyStatus = mode.displayName
            servePlaygroundFeed()
        }
        beginGameReplayRecording()
        captureGameReplayFrame(force: true)
    }

    func serveHumanMatchFeed() {
        gameplayDeadBallReported = false
        nextGameplayFeedAt = nil
        let position = SIMD3<Float>(
            TableTennisMatchSimulation.tableLength * 0.5 - 0.26,
            TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.25,
            randomFloat(-0.20...0.20)
        )
        let spin = SIMD3<Float>(
            -randomFloat(16...28),
            randomFloat(-8...8),
            randomFloat(-8...8)
        )
        let velocity = playableFeedVelocity(
            from: position,
            spin: spin,
            targetZ: randomFloat(-0.24...0.24)
        )
        lastAutoHitter = .right
        expectedLandingSide = .left
        receiverReadySide = nil
        serveNeedsOwnBounce = false
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = false
        autoRestartAt = nil
        manualPause = false
        rallyStatus = "\(gameplay.selectedAI.rawValue.capitalized) feed"
        recordGameplayFeed(from: .right, velocity: velocity, spin: spin)
        resetSimulation(
            position: position,
            velocity: velocity,
            angularVelocity: spin,
            contactLabel: rallyStatus,
            appliesSpeedScale: false
        )
    }

    func selectAI(_ archetype: AIArchetype) {
        gameplay.selectedAI = archetype
        botProficiency = switch archetype {
        case .coach: .beginner
        case .trickster: .intermediate
        case .rival: .advanced
        }
    }

    func servePlaygroundFeed() {
        gameplayDeadBallReported = false
        nextGameplayFeedAt = nil
        if gameplay.selectedMode == .servePractice {
            servePracticeAttempt()
            return
        }
        let position = SIMD3<Float>(
            TableTennisMatchSimulation.tableLength * 0.5 - 0.24,
            TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.25,
            randomFloat(-0.20...0.20)
        )
        let spin = SIMD3<Float>(
            -randomFloat(14...24),
            randomFloat(-6...6),
            randomFloat(-8...8)
        )
        let velocity = playableFeedVelocity(
            from: position,
            spin: spin,
            targetZ: randomFloat(-0.24...0.24)
        )
        resetSimulation(
            position: position,
            velocity: velocity,
            angularVelocity: spin,
            contactLabel: "Playground feed",
            appliesSpeedScale: false
        )
    }

    func servePracticeAttempt() {
        let target = gameplay.snapshot.activeTargets.first
        let targetX = Float(target?.center.x ?? 1.08)
        let targetZ = Float(target?.center.z ?? 0.38)
        let serve = TableTennisRallyPlanner.legalPracticeServe(targetX: targetX, targetZ: targetZ)
        let position = SIMD3<Float>(
            -1.02,
            TableTennisMatchSimulation.tableHeight + activeBallRadius + 0.32,
            0
        )
        lastAutoHitter = .left
        expectedLandingSide = .left
        receiverReadySide = nil
        serveNeedsOwnBounce = true
        crossedNetSinceHit = false
        clearedNetSinceHit = false
        netTouchedSinceHit = false
        currentHitIsServe = true
        autoRestartAt = nil
        manualPause = false
        rallyStatus = "Serve target"
        recordGameplayServe(side: .left)
        resetSimulation(
            position: position,
            velocity: serve.velocity,
            angularVelocity: serve.spin,
            contactLabel: rallyStatus,
            appliesSpeedScale: false
        )
    }

    func playableFeedVelocity(
        from position: SIMD3<Float>,
        spin: SIMD3<Float>,
        targetZ: Float
    ) -> SIMD3<Float> {
        let tableOffset = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        if let plan = TableTennisRallyPlanner.planPlayableFeed(
            configuration: plannerPhysicsConfiguration,
            from: position - tableOffset,
            spin: spin,
            forwardX: -1,
            targetZ: targetZ,
            receiverPlaneX: -1.10
        ) {
            return plan.velocity
        }
        let target = SIMD3<Float>(
            -0.82,
            TableTennisMatchSimulation.tableHeight + activeBallRadius,
            targetZ
        )
        return tableClearingVelocity(from: position, to: target, flightTime: 1.02, netClearance: 0.07)
    }

    func processGameplay(_ events: TableTennisMatchSimulation.StepEvents, now: TimeInterval) {
        for contact in events.contacts {
            let point = CourtPoint(x: Double(simulation.position.x), z: Double(simulation.position.z))
            let surface: SemanticSurface
            switch contact.kind {
            case .table:
                surface = .table
                presentationRenderer?.handle(.tableBounce(position: presentationPosition, intensity: min(max(contact.impactSpeed / 4, 0.2), 1), time: now))
                resolveGameplayTarget(at: point, now: now)
            case .side:
                surface = .sideWall
            case .floor:
                surface = .floor
            case .net:
                surface = .net
                presentationRenderer?.handle(.netContact(position: presentationPosition, intensity: min(max(contact.impactSpeed / 3, 0.2), 1), time: now))
            case .wall:
                surface = .endWall
                _ = gameplay.send(.wallReturned)
                resolveGameplayWallTarget(now: now)
            }
            let effects = gameplay.send(.contact(.init(surface: surface, point: point, impactSpeed: Double(contact.impactSpeed))))
            scheduleGameplayEffects(effects, now: now)
        }

        if events.didStop, !gameplayDeadBallReported {
            gameplayDeadBallReported = true
            let effects = gameplay.send(.ballDead(.settled))
            scheduleGameplayEffects(effects, now: now)
        }
    }

    func recordGameplayHit(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>, now: TimeInterval) {
        gameplayDeadBallReported = false
        _ = gameplay.send(.paddleHit(.init(
            hitter: direction.x >= 0 ? .left : .right,
            speed: Double(speed),
            spin: .init(x: Double(spin.x), y: Double(spin.y), z: Double(spin.z)),
            paddleVelocity: .init(x: Double(direction.x * speed), y: Double(direction.y * speed), z: Double(direction.z * speed))
        )))
        presentationRenderer?.handle(.paddleHit(position: presentationPosition, intensity: min(max(speed / 5.5, 0.25), 1), time: now))
    }

    func recordGameplayServe(side: RallySide) {
        gameplayDeadBallReported = false
        _ = gameplay.send(.serveStarted(server: side == .left ? .left : .right))
        presentationRenderer?.handle(.serve(position: presentationPosition, time: Date().timeIntervalSinceReferenceDate))
    }

    func recordGameplayFeed(from side: RallySide, velocity: SIMD3<Float>, spin: SIMD3<Float>) {
        gameplayDeadBallReported = false
        let speed = length(velocity)
        _ = gameplay.send(.paddleHit(.init(
            hitter: side == .left ? .left : .right,
            speed: Double(speed),
            spin: .init(x: Double(spin.x), y: Double(spin.y), z: Double(spin.z)),
            paddleVelocity: .init(x: Double(velocity.x), y: Double(velocity.y), z: Double(velocity.z))
        )))
        presentationRenderer?.handle(.serve(position: presentationPosition, time: Date().timeIntervalSinceReferenceDate))
    }

    func updateGameplayPresentation(now: TimeInterval) {
        let mood: TableTennisRobotMood = gameplay.lastFeedback == .gameWon || gameplay.lastFeedback == .matchWon || gameplay.lastFeedback == .perfect
            ? .celebrating
            : (paused ? .cheerful : .focused)
        presentationRenderer?.apply(.init(
            time: now,
            ballVisible: false,
            leftPaddleVisible: false,
            rightPaddleVisible: false,
            activeTargetIndices: activePresentationTargetIndices,
            availableTargetIndices: availablePresentationTargetIndices,
            leftScore: gameplay.snapshot.score,
            rightScore: gameplay.snapshot.secondaryScore,
            robotMood: mood
        ))
    }

    private var presentationPosition: SIMD3<Float> {
        simulation.position - SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
    }

    private func resolveGameplayTarget(at point: CourtPoint, now: TimeInterval) {
        guard gameplay.selectedMode == .servePractice,
              let target = nearestGameplayTarget(to: point) else { return }
        let distance = target.normalizedDistance(from: point)
        let effects = gameplay.send(.targetHit(.init(targetID: target.id, point: point, normalizedDistance: distance)))
        scheduleGameplayEffects(effects, now: now)
        presentationRenderer?.handle(.targetHit(index: presentationTargetIndex(for: target), position: presentationPosition, intensity: 1, time: now))
    }

    private func resolveGameplayWallTarget(now: TimeInterval) {
        guard gameplay.usesPracticeWall else { return }
        let tableY = simulation.position.y - TableTennisMatchSimulation.tableHeight
        let mappedX = min(max(0.35 + Double(tableY / 0.76) * 0.80, 0.35), 1.15)
        let point = CourtPoint(x: mappedX, z: Double(simulation.position.z))
        guard let target = nearestGameplayTarget(to: point) else {
            scheduleGameplayEffects(gameplay.send(.targetMiss), now: now)
            return
        }
        let distance = target.normalizedDistance(from: point)
        let effects = gameplay.send(.targetHit(.init(targetID: target.id, point: point, normalizedDistance: distance)))
        presentationRenderer?.handle(.targetHit(index: presentationTargetIndex(for: target), position: presentationPosition, intensity: 1, time: now))
        scheduleGameplayEffects(effects, now: now)
    }

    private func scheduleGameplayEffects(_ effects: [GameplayEffect], now: TimeInterval) {
        for effect in effects {
            guard case .feed(let request) = effect else { continue }
            let delay: TimeInterval
            switch request.policy {
            case .manual:
                continue
            case .afterDeadBall(let value), .continuous(let value):
                delay = value
            case .timed(let interval):
                delay = interval
            case .limitedBalls:
                delay = 0.55
            }
            nextGameplayFeedAt = now + delay
        }
    }

    private func presentationTargetIndex(for target: TargetZone) -> Int {
        let row = min(max(Int(((target.center.x - 0.35) / 0.80 * 2).rounded()), 0), 2)
        let column = min(max(Int(((target.center.z + 0.55) / 1.10 * 2).rounded()), 0), 2)
        return row * 3 + column
    }

    private func nearestGameplayTarget(to point: CourtPoint) -> TargetZone? {
        gameplay.snapshot.activeTargets
            .map { ($0, $0.normalizedDistance(from: point)) }
            .filter { $0.1 <= 1 }
            .min { $0.1 < $1.1 }?.0
    }

    private var activePresentationTargetIndices: [Int] {
        gameplay.snapshot.activeTargets.map(presentationTargetIndex(for:))
    }

    private var availablePresentationTargetIndices: [Int] {
        switch gameplay.selectedMode {
        case .arcadeMatch, .spinLab:
            []
        case .freeWall, .targetPractice, .comboRush:
            Array(0..<TableTennisPresentationConfiguration.targetSlotCount)
        case .precisionGrid, .servePractice:
            activePresentationTargetIndices
        }
    }

    private var presentationTargetSurface: TableTennisTargetSurface {
        if gameplay.selectedMode == .servePractice { return .table }
        if gameplay.usesPracticeWall { return .wall }
        return .hidden
    }

    private func updatePresentationTargetSurface() {
        guard let presentationRenderer,
              presentationRenderer.configuration.targetSurface != presentationTargetSurface else { return }
        presentationRenderer.setTargetSurface(presentationTargetSurface)
        for hiddenName in ["Procedural Table", "Authored Table", "Static Net", "Ball", "Left Paddle", "Right Paddle", "Ball Contact Shadow", "Paddle Contact Shadow"] {
            presentationRenderer.rootEntity.findEntity(named: hiddenName)?.isEnabled = false
        }
    }
}
#endif
