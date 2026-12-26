import Foundation
import Testing
@testable import BouncyBallCore

@Suite("Core types and determinism")
struct CoreTypeTests {
    @Test("All game modes are represented")
    func allModes() {
        #expect(TableTennisGameMode.allCases.count == 7)
        #expect(TableTennisGameMode.arcadeMatch.isPlayground == false)
        #expect(TableTennisGameMode.comboRush.isPlayground)
    }

    @Test("Seeded random streams repeat exactly")
    func seededRandomRepeats() {
        var first = SeededRandomNumberGenerator(seed: 42)
        var second = SeededRandomNumberGenerator(seed: 42)
        let firstValues = (0..<20).map { _ in first.next() }
        let secondValues = (0..<20).map { _ in second.next() }
        #expect(firstValues == secondValues)
        #expect(Set(firstValues).count == firstValues.count)
    }

    @Test("AI profiles create deterministic intents")
    func deterministicAI() {
        for profile in [TableTennisAIProfile.coach, .trickster, .rival] {
            var first = SeededRandomNumberGenerator(seed: 9001)
            var second = SeededRandomNumberGenerator(seed: 9001)
            let firstIntents = (0..<12).map { _ in profile.makeShotIntent(using: &first) }
            let secondIntents = (0..<12).map { _ in profile.makeShotIntent(using: &second) }
            #expect(firstIntents == secondIntents)
            #expect(firstIntents.allSatisfy { profile.reactionDelay.contains($0.reactionDelay) })
            #expect(firstIntents.allSatisfy { profile.paceScale.contains($0.paceScale) })
            #expect(firstIntents.allSatisfy { profile.spinScale.contains($0.spinScale) })
        }
    }

    @Test("Target shapes report normalized distance")
    func targetDistance() {
        let circle = TargetZone(id: "circle", center: CourtPoint(x: 1, z: 0), shape: .circle(radius: 0.2))
        #expect(abs(circle.normalizedDistance(from: CourtPoint(x: 1.1, z: 0)) - 0.5) < 0.000_001)
        #expect(circle.contains(CourtPoint(x: 1.2, z: 0)))

        let rectangle = TargetZone(id: "rect", center: CourtPoint(x: 1, z: 0), shape: .rectangle(halfWidth: 0.2, halfDepth: 0.4))
        #expect(abs(rectangle.normalizedDistance(from: CourtPoint(x: 1.1, z: 0.2)) - 0.5) < 0.000_001)
    }

    @Test("Reducer state round trips through JSON")
    func reducerCodable() throws {
        var reducer = GameplayReducer(mode: .comboRush, seed: 55)
        reducer.reduce(.sessionStarted)
        let encoded = try JSONEncoder().encode(reducer)
        let decoded = try JSONDecoder().decode(GameplayReducer.self, from: encoded)
        #expect(decoded == reducer)
    }
}

@Suite("Arcade match")
struct ArcadeMatchTests {
    @Test("Defaults are first to seven, win by two, best of three")
    func defaults() {
        #expect(MatchConfiguration.arcade == MatchConfiguration(pointsToWin: 7, winBy: 2, bestOfGames: 3, servesPerTurn: 2))
    }

    @Test("Legal rally awards the last hitter")
    func legalRallyPoint() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        awardLegalPoint(to: .left, reducer: &reducer)
        let match = matchState(reducer)
        #expect(match.score.leftPoints == 1)
        #expect(match.score.rightPoints == 0)
        #expect(reducer.state.phase == .betweenPoints)
    }

    @Test("A net serve is a let and does not score")
    func letServe() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        reducer.reduce(.serveStarted(server: .left))
        reducer.reduce(.contact(tableContact(.left)))
        reducer.reduce(.contact(netContact()))
        reducer.reduce(.netCrossed(clearance: 0.01))
        let effects = reducer.reduce(.contact(tableContact(.right)))
        let match = matchState(reducer)
        #expect(match.score == MatchScore())
        #expect(effects.contains(.replayServe))
        #expect(effects.contains(.feedback(.letServe)))
    }

    @Test("Wrong-side serve awards the opponent")
    func wrongSideServe() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        reducer.reduce(.serveStarted(server: .left))
        reducer.reduce(.contact(tableContact(.right)))
        #expect(matchState(reducer).score.rightPoints == 1)
    }

    @Test("Game requires a two-point margin")
    func winByTwo() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        for _ in 0..<6 {
            awardLegalPoint(to: .left, reducer: &reducer)
            awardLegalPoint(to: .right, reducer: &reducer)
        }
        awardLegalPoint(to: .left, reducer: &reducer)
        #expect(matchState(reducer).score.leftGames == 0)
        awardLegalPoint(to: .right, reducer: &reducer)
        awardLegalPoint(to: .left, reducer: &reducer)
        awardLegalPoint(to: .left, reducer: &reducer)
        #expect(matchState(reducer).score.leftGames == 1)
        #expect(matchState(reducer).score.leftPoints == 0)
    }

    @Test("Best-of-three completes after two games")
    func matchCompletion() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        for _ in 0..<14 {
            awardLegalPoint(to: .left, reducer: &reducer)
        }
        let match = matchState(reducer)
        #expect(match.score.leftGames == 2)
        #expect(match.winner == .left)
        #expect(reducer.state.phase == .completed)
    }

    @Test("Server changes every two points and every point at deuce")
    func serviceRotation() {
        var reducer = GameplayReducer(mode: .arcadeMatch)
        reducer.reduce(.sessionStarted)
        awardRallyPoint(to: .left, reducer: &reducer)
        #expect(matchState(reducer).server == .left)
        awardRallyPoint(to: .right, reducer: &reducer)
        #expect(matchState(reducer).server == .right)
        for _ in 0..<5 {
            awardRallyPoint(to: .left, reducer: &reducer)
            awardRallyPoint(to: .right, reducer: &reducer)
        }
        let before = matchState(reducer).server
        awardRallyPoint(to: .left, reducer: &reducer)
        #expect(matchState(reducer).server == before.opponent)
    }

    private func matchState(_ reducer: GameplayReducer) -> ArcadeMatchState {
        guard case .arcadeMatch(let match) = reducer.state.modeState else {
            Issue.record("Expected arcade match state")
            return ArcadeMatchState()
        }
        return match
    }

    private func awardLegalPoint(to winner: CourtSide, reducer: inout GameplayReducer) {
        reducer.reduce(.serveStarted(server: winner))
        reducer.reduce(.contact(tableContact(winner)))
        reducer.reduce(.netCrossed(clearance: 0.04))
        reducer.reduce(.contact(tableContact(winner.opponent)))
        reducer.reduce(.ballDead(.floor))
    }

    private func awardRallyPoint(to winner: CourtSide, reducer: inout GameplayReducer) {
        reducer.reduce(.paddleHit(ShotMetrics(hitter: winner, speed: 3, spin: .zero)))
        reducer.reduce(.netCrossed(clearance: 0.04))
        reducer.reduce(.contact(tableContact(winner.opponent)))
        reducer.reduce(.ballDead(.floor))
    }

    private func tableContact(_ side: CourtSide) -> SemanticContact {
        SemanticContact(surface: .table, point: CourtPoint(x: side == .left ? -0.8 : 0.8, z: 0), impactSpeed: 2)
    }

    private func netContact() -> SemanticContact {
        SemanticContact(surface: .net, point: CourtPoint(x: 0, z: 0), impactSpeed: 1)
    }
}

@Suite("Playground reducers")
struct PlaygroundReducerTests {
    @Test("Session setup effects always precede feed effects")
    func sessionFeedOrdering() {
        for mode in TableTennisGameMode.allCases {
            var reducer = GameplayReducer(mode: mode, seed: 31)
            let effects = reducer.reduce(.sessionStarted)
            let feedIndices = effects.indices.filter { index in
                if case .feed = effects[index] { return true }
                return false
            }
            let setupPrecedesFeed = effects.dropLast().contains { effect in
                switch effect {
                case .announce, .configureWall, .activateTargets:
                    true
                default:
                    false
                }
            }

            #expect(feedIndices.count == 1)
            #expect(feedIndices.first == effects.indices.last)
            #expect(setupPrecedesFeed)
        }
    }

    @Test("Target activation precedes the replacement feed")
    func targetReplacementFeedOrdering() {
        var reducer = GameplayReducer(mode: .targetPractice, seed: 41)
        reducer.reduce(.sessionStarted)
        guard let target = reducer.state.snapshot.activeTargets.first else {
            Issue.record("Expected active target")
            return
        }

        let effects = reducer.reduce(.targetHit(TargetHit(
            targetID: target.id,
            point: target.center,
            normalizedDistance: 0
        )))

        #expect(effects.count == 4)
        #expect({
            if case .activateTargets = effects[2] { return true }
            return false
        }())
        #expect({
            if case .feed = effects[3] { return true }
            return false
        }())
    }

    @Test("Free Wall counts completed wall returns and resets on dead ball")
    func freeWall() {
        var reducer = GameplayReducer(mode: .freeWall)
        let startEffects = reducer.reduce(.sessionStarted)
        #expect(startEffects.contains(.configureWall(.arcade)))
        reducer.reduce(.wallReturned)
        reducer.reduce(.paddleHit(shot()))
        reducer.reduce(.wallReturned)
        reducer.reduce(.paddleHit(shot()))
        #expect(reducer.state.snapshot.score == 2)
        #expect(reducer.state.snapshot.bestStreak == 2)
        reducer.reduce(.ballDead(.floor))
        #expect(reducer.state.snapshot.score == 0)
        #expect(reducer.state.snapshot.bestStreak == 2)
    }

    @Test("Target Practice applies 100, 70, and 40 point bands")
    func targetPracticeBands() {
        var reducer = GameplayReducer(mode: .targetPractice, seed: 1)
        reducer.reduce(.sessionStarted)
        hitActiveTarget(distance: 0.2, reducer: &reducer)
        hitActiveTarget(distance: 0.5, reducer: &reducer)
        hitActiveTarget(distance: 0.9, reducer: &reducer)
        #expect(reducer.state.snapshot.score == 210)
        reducer.reduce(.tick(delta: 60))
        #expect(reducer.state.phase == .completed)
    }

    @Test("Precision Grid clears nine unique cells")
    func precisionGridCompletion() {
        var reducer = GameplayReducer(mode: .precisionGrid)
        reducer.reduce(.sessionStarted)
        for target in PlaygroundTargets.precisionGrid {
            reducer.reduce(.targetHit(TargetHit(targetID: target.id, point: target.center, normalizedDistance: 0)))
        }
        #expect(reducer.state.snapshot.score == 900)
        #expect(reducer.state.snapshot.attemptsRemaining == 9)
        #expect(reducer.state.phase == .completed)
    }

    @Test("Precision Grid gives a small repeat bonus")
    func precisionGridRepeat() {
        var reducer = GameplayReducer(mode: .precisionGrid)
        reducer.reduce(.sessionStarted)
        let target = PlaygroundTargets.precisionGrid[0]
        let hit = TargetHit(targetID: target.id, point: target.center, normalizedDistance: 0)
        reducer.reduce(.targetHit(hit))
        reducer.reduce(.targetHit(hit))
        #expect(reducer.state.snapshot.score == 125)
        #expect(reducer.state.snapshot.attemptsRemaining == 16)
    }

    @Test("Combo Rush raises multiplier every third hit and resets on miss")
    func comboRush() {
        var reducer = GameplayReducer(mode: .comboRush, seed: 7)
        reducer.reduce(.sessionStarted)
        for _ in 0..<3 {
            hitActiveTarget(distance: 0, reducer: &reducer)
        }
        #expect(reducer.state.snapshot.streak == 3)
        #expect(reducer.state.snapshot.multiplier == 2)
        #expect(reducer.state.snapshot.score == 400)
        reducer.reduce(.targetMiss)
        #expect(reducer.state.snapshot.streak == 0)
        #expect(reducer.state.snapshot.multiplier == 1)
        reducer.reduce(.tick(delta: 45))
        #expect(reducer.state.phase == .completed)
    }

    @Test("Spin Lab grades signed spin axes and rotates prompts")
    func spinLab() {
        var reducer = GameplayReducer(mode: .spinLab)
        reducer.reduce(.sessionStarted)
        let spins = [
            Vector3(x: -40, y: 0, z: 0),
            Vector3(x: 40, y: 0, z: 0),
            Vector3(x: 0, y: -40, z: 0),
            Vector3(x: 0, y: 40, z: 0)
        ]
        for spin in spins {
            reducer.reduce(.paddleHit(shot(spin: spin)))
        }
        #expect(reducer.state.snapshot.score == 400)
        #expect(reducer.state.snapshot.secondaryScore == 4)
        #expect(reducer.state.snapshot.prompt == .topspin)
    }

    @Test("Serve Practice scores a legal accurate serve")
    func legalServe() {
        var reducer = GameplayReducer(mode: .servePractice)
        reducer.reduce(.sessionStarted)
        let target = PlaygroundTargets.serveTargets[0]
        reducer.reduce(.serveStarted(server: .left))
        reducer.reduce(.contact(tableContact(.left)))
        reducer.reduce(.netCrossed(clearance: 0.03))
        reducer.reduce(.contact(SemanticContact(surface: .table, point: target.center, impactSpeed: 2)))
        #expect(reducer.state.snapshot.score == 100)
        #expect(reducer.state.snapshot.secondaryScore == 1)
        #expect(reducer.state.snapshot.attemptsRemaining == 19)
    }

    @Test("Serve Practice lets do not consume attempts")
    func serveLet() {
        var reducer = GameplayReducer(mode: .servePractice)
        reducer.reduce(.sessionStarted)
        reducer.reduce(.serveStarted(server: .left))
        reducer.reduce(.contact(tableContact(.left)))
        reducer.reduce(.contact(SemanticContact(surface: .net, point: CourtPoint(x: 0, z: 0), impactSpeed: 1)))
        reducer.reduce(.netCrossed(clearance: 0.01))
        let effects = reducer.reduce(.contact(tableContact(.right)))
        #expect(reducer.state.snapshot.attemptsRemaining == 20)
        #expect(effects.contains(.replayServe))
    }

    @Test("Serve Practice rejects a wrong-side first bounce")
    func illegalServe() {
        var reducer = GameplayReducer(mode: .servePractice)
        reducer.reduce(.sessionStarted)
        reducer.reduce(.serveStarted(server: .left))
        reducer.reduce(.contact(tableContact(.right)))
        #expect(reducer.state.snapshot.score == 0)
        #expect(reducer.state.snapshot.attemptsRemaining == 19)
    }

    @Test("Same seed yields the same target sequence")
    func deterministicTargets() {
        var first = GameplayReducer(mode: .targetPractice, seed: 123)
        var second = GameplayReducer(mode: .targetPractice, seed: 123)
        var firstTargets: [TargetZone] = []
        var secondTargets: [TargetZone] = []
        first.reduce(.sessionStarted)
        second.reduce(.sessionStarted)
        for _ in 0..<8 {
            firstTargets.append(first.state.snapshot.activeTargets[0])
            secondTargets.append(second.state.snapshot.activeTargets[0])
            first.reduce(.targetMiss)
            second.reduce(.targetMiss)
        }
        #expect(firstTargets == secondTargets)
    }

    private func hitActiveTarget(distance: Double, reducer: inout GameplayReducer) {
        guard let target = reducer.state.snapshot.activeTargets.first else {
            Issue.record("Expected active target")
            return
        }
        let point: CourtPoint
        switch target.shape {
        case .circle(let radius):
            point = CourtPoint(x: target.center.x + radius * distance, z: target.center.z)
        case .rectangle(let halfWidth, _):
            point = CourtPoint(x: target.center.x + halfWidth * distance, z: target.center.z)
        }
        reducer.reduce(.targetHit(TargetHit(targetID: target.id, point: point, normalizedDistance: distance)))
    }

    private func shot(spin: Vector3 = .zero) -> ShotMetrics {
        ShotMetrics(hitter: .left, speed: 3, spin: spin)
    }

    private func tableContact(_ side: CourtSide) -> SemanticContact {
        SemanticContact(surface: .table, point: CourtPoint(x: side == .left ? -0.7 : 0.7, z: 0), impactSpeed: 2)
    }
}

@Suite("Local profile")
struct LocalProfileTests {
    @Test("Profile records personal bests without reducing them")
    func recordsBests() {
        let date = Date(timeIntervalSince1970: 100)
        var profile = LocalPlayerProfile(playerID: "test", updatedAt: date)
        profile.record(SessionResult(mode: .comboRush, score: 600, bestStreak: 8, message: "one"), at: date)
        profile.record(SessionResult(mode: .comboRush, score: 400, bestStreak: 5, message: "two"), at: date)
        #expect(profile.modeProgress[.comboRush] == ModeProgress(sessionsPlayed: 2, bestScore: 600, bestStreak: 8))
    }

    @Test("Atomic JSON store saves and loads a profile")
    func atomicStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BouncyBallCoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalProfileStore(directory: directory)
        let profile = LocalPlayerProfile(
            playerID: "player-1",
            displayName: "Test Player",
            preferredAI: .trickster,
            updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        try await store.save(profile)
        let loaded = try await store.load()
        #expect(loaded == profile)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("BouncyBallProfile.json").path))
    }

    @Test("Store rejects future profile versions")
    func rejectsFutureVersion() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BouncyBallCoreFuture-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("BouncyBallProfile.json")
        let profile = LocalPlayerProfile(version: 999, playerID: "future")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(profile).write(to: url, options: .atomic)
        let store = LocalProfileStore(directory: directory)
        await #expect(throws: LocalProfileStoreError.unsupportedVersion(999)) {
            try await store.load()
        }
    }
}
