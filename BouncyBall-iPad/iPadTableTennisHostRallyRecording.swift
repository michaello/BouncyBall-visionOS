#if !os(visionOS)
import Foundation
import BouncyBallCore
import RealityKit
import TableTennisPresentation
import simd

// Records every rally as the sequence of post-hit ball states and replays a stored
// rally by re-seeding the simulation with each state at its recorded time. The
// physics between shots is deterministic, so the replay reproduces the rally.
extension iPadTableTennisHostModel {
    func beginRallyRecording(label: String) {
        guard !isReplayingRally else { return }
        rallyRecordStartedAt = Date().timeIntervalSinceReferenceDate
        rallyRecordStartedDate = Date()
        activeRallyShots = [TableTennisRallyShotRecord(
            time: 0,
            label: label,
            position: simulation.position,
            velocity: simulation.velocity,
            angularVelocity: simulation.angularVelocity
        )]
    }

    func appendRallyShot(label: String) {
        guard !isReplayingRally, !activeRallyShots.isEmpty else { return }
        activeRallyShots.append(TableTennisRallyShotRecord(
            time: Date().timeIntervalSinceReferenceDate - rallyRecordStartedAt,
            label: label,
            position: simulation.position,
            velocity: simulation.velocity,
            angularVelocity: simulation.angularVelocity
        ))
    }

    func finalizeRallyRecord(outcome: String) {
        guard !isReplayingRally else { return }
        defer { activeRallyShots = [] }
        guard activeRallyShots.count >= 2 else { return }
        let record = TableTennisRallyRecord(
            id: UUID(),
            startedAt: rallyRecordStartedDate,
            shots: activeRallyShots,
            outcome: outcome,
            ballRadius: activeBallRadius
        )
        rallyStore.save(record)
        storedRallyCount = rallyStore.recordCount
    }

    func startRallyReplay() {
        if isReplayingRally {
            endRallyReplay(restart: true)
            return
        }
        guard let record = rallyStore.loadLatest(), !record.shots.isEmpty else {
            status = "No stored rally"
            return
        }
        activeRallyShots = []
        isReplayingRally = true
        rallyReplayer = TableTennisRallyReplayer(record: record)
        paused = false
        twoPlayerRallyCount = 0
        status = "Replay"
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "rallyReplayStart",
            note: "\(record.shots.count) shots outcome=\(record.outcome)"
        )
    }

    // steps the shared replayer instead of the live physics and mirrors its ball
    // state into the host simulation so rendering and the HUD stay unchanged
    func stepRallyReplayFrame() {
        guard isReplayingRally, var replayer = rallyReplayer else { return }
        _ = replayer.step(dt: Self.fixedTimeStep)
        rallyReplayer = replayer
        simulation = replayer.controller
        status = "Replay: \(replayer.lastShotLabel)"
        lastContact = replayer.lastShotLabel
        twoPlayerRallyCount = replayer.appliedShotCount
        syncBall()
        if replayer.isFinished {
            endRallyReplay(restart: true)
        }
    }

    func endRallyReplay(restart: Bool) {
        guard isReplayingRally else { return }
        isReplayingRally = false
        rallyReplayer = nil
        status = "Replay done"
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "rallyReplayEnd",
            note: restart ? "restart" : "stopped"
        )
        if restart {
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
        }
    }
}

extension iPadTableTennisHostModel {
    func beginGameReplayRecording() {
        gameReplayRecorder.begin(
            mode: gameplay.selectedMode.rawValue,
            inputSource: inputMode.rawValue,
            opponent: gameplay.selectedMode == .arcadeMatch ? gameplay.selectedAI.rawValue : nil
        )
        gameReplayRecordingElapsed = 0
    }

    func finishCurrentGameReplay(outcome: String) {
        let score = "\(gameplay.snapshot.score)-\(gameplay.snapshot.secondaryScore)"
        guard let replay = gameReplayRecorder.finish(outcome: outcome, score: score) else { return }
        if gameReplayStore.save(replay) {
            refreshGameReplayLibrary()
        }
    }

    func checkpointCurrentGameReplay() {
        guard !isReplayingGame, let replay = gameReplayRecorder.replay else { return }
        _ = gameReplayStore.savePartial(replay)
    }

    func refreshGameReplayLibrary() {
        gameReplaySummaries = gameReplayStore.loadSummaries()
    }

    func deleteGameReplay(id: UUID) {
        if selectedGameReplayID == id, isReplayingGame {
            endGameReplay()
        }
        if gameReplayStore.delete(id: id) {
            refreshGameReplayLibrary()
        }
    }

    func captureGameReplayFrame(force: Bool = false) {
        guard !isReplayingGame, gameReplayRecorder.isRecording, ballEntity != nil else { return }
        let previous = gameReplayRecorder.replay?.frames.last
        let frame = makeGameReplayFrame(time: gameReplayRecordingElapsed)
        let scoreChanged = previous.map {
            $0.gameplay.score != frame.gameplay.score || $0.gameplay.secondaryScore != frame.gameplay.secondaryScore
        } ?? false
        let contactChanged = previous.map { $0.contactCount != frame.contactCount || $0.lastContact != frame.lastContact } ?? false
        let statusChanged = previous.map { $0.rallyStatus != frame.rallyStatus } ?? false
        let captured = gameReplayRecorder.append(frame, force: force || scoreChanged || contactChanged || statusChanged)

        if captured, contactChanged {
            let normalized = frame.lastContact.lowercased()
            let kind: TableTennisReplayEventKind = normalized.contains("net")
                ? .netContact
                : (normalized.contains("table") || normalized.contains("bounce") ? .tableBounce : .paddleHit)
            gameReplayRecorder.mark(time: frame.time, kind: kind, label: frame.lastContact)
        }
        if captured, scoreChanged {
            gameReplayRecorder.mark(time: frame.time, kind: .point, label: "Score \(frame.gameplay.score)-\(frame.gameplay.secondaryScore)")
        }
        if captured, statusChanged, frame.rallyStatus.lowercased().contains("serve") {
            gameReplayRecorder.mark(time: frame.time, kind: .serve, label: frame.rallyStatus)
        }
        if gameplay.snapshot.phase == .completed {
            gameReplayRecorder.mark(time: frame.time, kind: .gameCompleted, label: gameplay.lastAnnouncement)
            finishCurrentGameReplay(outcome: gameplay.lastResult?.message ?? gameplay.lastAnnouncement)
        }
    }

    func startGameReplay(id: UUID, startsPlaying: Bool = false) {
        guard let replay = gameReplayStore.load(id: id), !replay.frames.isEmpty else {
            status = "Replay unavailable"
            return
        }
        if isReplayingGame { endGameReplay() }
        gameReplayLiveStatus = status
        gameReplayLiveLastContact = lastContact
        selectedGameReplayID = id
        gameReplayPlayer = TableTennisGameReplayPlayer(replay: replay, startsPlaying: startsPlaying)
        isReplayingGame = true
        gameReplayPlaying = startsPlaying
        gameReplayPosition = 0
        gameReplayDuration = replay.duration
        gameReplayRate = 1
        gameReplayLibraryPresented = false
        status = "Replay: \(replay.summary.outcome)"
        if let frame = gameReplayPlayer?.currentFrame {
            applyGameReplayFrame(frame)
        }
    }

    func startLatestGameReplay() {
        refreshGameReplayLibrary()
        guard let id = gameReplaySummaries.first?.id else {
            status = "No saved games"
            return
        }
        startGameReplay(id: id, startsPlaying: true)
    }

    func toggleGameReplayPlayback() {
        guard var player = gameReplayPlayer else { return }
        if player.elapsed >= player.duration { _ = player.seek(to: 0) }
        player.setPlaying(!player.isPlaying)
        gameReplayPlayer = player
        synchronizeGameReplayControls()
    }

    func setGameReplayRate(_ rate: Double) {
        guard var player = gameReplayPlayer else { return }
        player.setPlaybackRate(rate)
        gameReplayPlayer = player
        synchronizeGameReplayControls()
    }

    func seekGameReplay(to time: Double) {
        guard var player = gameReplayPlayer else { return }
        let frame = player.seek(to: time)
        gameReplayPlayer = player
        synchronizeGameReplayControls()
        if let frame { applyGameReplayFrame(frame) }
    }

    func seekGameReplayToPreviousEvent() {
        guard var player = gameReplayPlayer else { return }
        let frame = player.seekToPreviousEvent()
        gameReplayPlayer = player
        synchronizeGameReplayControls()
        if let frame { applyGameReplayFrame(frame) }
    }

    func seekGameReplayToNextEvent() {
        guard var player = gameReplayPlayer else { return }
        let frame = player.seekToNextEvent()
        gameReplayPlayer = player
        synchronizeGameReplayControls()
        if let frame { applyGameReplayFrame(frame) }
    }

    func beginGameReplayScrubbing() {
        gameReplayWasPlayingBeforeScrub = gameReplayPlaying
        guard var player = gameReplayPlayer else { return }
        player.setPlaying(false)
        gameReplayPlayer = player
        synchronizeGameReplayControls()
    }

    func endGameReplayScrubbing() {
        guard gameReplayWasPlayingBeforeScrub, var player = gameReplayPlayer else { return }
        player.setPlaying(true)
        gameReplayPlayer = player
        gameReplayWasPlayingBeforeScrub = false
        synchronizeGameReplayControls()
    }

    func stepGameReplayFrame() {
        guard isReplayingGame, var player = gameReplayPlayer else { return }
        let frame = player.step(dt: Double(Self.fixedTimeStep))
        gameReplayPlayer = player
        synchronizeGameReplayControls()
        if let frame { applyGameReplayFrame(frame) }
    }

    func endGameReplay() {
        guard isReplayingGame else { return }
        isReplayingGame = false
        gameReplayPlaying = false
        gameReplayPosition = 0
        gameReplayDuration = 0
        selectedGameReplayID = nil
        gameReplayPlayer = nil
        gameReplayFrame = nil
        syncBall()
        paddleEntity?.isEnabled = true
        opponentPaddleEntity?.isEnabled = (inputMode == .twoPlayer || inputMode == .phone) && !gameplay.isPlayground
        updatePresentation(now: Date().timeIntervalSinceReferenceDate)
        status = gameReplayLiveStatus
        lastContact = gameReplayLiveLastContact
    }

    private func synchronizeGameReplayControls() {
        guard let player = gameReplayPlayer else { return }
        gameReplayPlaying = player.isPlaying
        gameReplayPosition = player.elapsed
        gameReplayDuration = player.duration
        gameReplayRate = player.playbackRate
    }

    private func makeGameReplayFrame(time: Double) -> TableTennisGameReplayFrame {
        let snapshot = gameplay.snapshot
        return TableTennisGameReplayFrame(
            time: time,
            ball: replayPose(for: ballEntity) ?? TableTennisReplayPose(
                position: simulation.position,
                orientation: simulation.orientation,
                scale: SIMD3<Float>(repeating: activeBallScale)
            ),
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            leftPaddle: replayPose(for: paddleEntity),
            rightPaddle: replayPose(for: opponentPaddleEntity),
            gameplay: replayGameState(from: snapshot),
            leftScore: leftScore,
            rightScore: rightScore,
            rallyShotCount: twoPlayerRallyCount,
            rallyStatus: status,
            lastContact: lastContact,
            contactCount: contactCount,
            projectedReceiver: nil,
            projectedShotSucceeds: projectedShotSucceeds,
            pointAnnouncement: nil,
            netImpactFlashRemaining: 0
        )
    }

    private func replayPose(for entity: Entity?) -> TableTennisReplayPose? {
        guard let entity else { return nil }
        return TableTennisReplayPose(
            position: entity.position,
            orientation: entity.orientation,
            scale: entity.scale,
            isVisible: entity.isEnabled
        )
    }

    private func replayGameState(from snapshot: GameplaySnapshot) -> TableTennisReplayGameState {
        TableTennisReplayGameState(
            mode: snapshot.mode.rawValue,
            phase: snapshot.phase.rawValue,
            score: snapshot.score,
            secondaryScore: snapshot.secondaryScore,
            streak: snapshot.streak,
            bestStreak: snapshot.bestStreak,
            multiplier: snapshot.multiplier,
            remainingTime: snapshot.remainingTime,
            attemptsRemaining: snapshot.attemptsRemaining,
            activeTargets: snapshot.activeTargets.map { target in
                let shape: (String, Double, Double) = switch target.shape {
                case .circle(let radius): ("circle", radius, radius)
                case .rectangle(let halfWidth, let halfDepth): ("rectangle", halfWidth, halfDepth)
                }
                return TableTennisReplayTarget(
                    id: target.id,
                    x: target.center.x,
                    z: target.center.z,
                    shape: shape.0,
                    primarySize: shape.1,
                    secondarySize: shape.2
                )
            },
            prompt: snapshot.prompt?.rawValue
        )
    }

    private func applyGameReplayFrame(_ frame: TableTennisGameReplayFrame) {
        gameReplayFrame = frame
        apply(frame.ball, to: ballEntity)
        apply(frame.leftPaddle, to: paddleEntity)
        apply(frame.rightPaddle, to: opponentPaddleEntity)
        status = "Replay: \(frame.rallyStatus)"
        lastContact = frame.lastContact
        applyReplayPresentation(frame)
    }

    private func apply(_ pose: TableTennisReplayPose?, to entity: Entity?) {
        guard let entity else { return }
        guard let pose else {
            entity.isEnabled = false
            return
        }
        entity.position = pose.position
        entity.orientation = pose.quaternion
        entity.scale = pose.scale
        entity.isEnabled = pose.isVisible
    }

    private func applyReplayPresentation(_ frame: TableTennisGameReplayFrame) {
        guard let presentationRenderer else { return }
        let activeIndices = frame.gameplay.activeTargets.map(replayTargetIndex)
        let availableIndices: [Int]
        switch TableTennisGameMode(rawValue: frame.gameplay.mode) {
        case .freeWall, .targetPractice, .comboRush:
            availableIndices = Array(0..<TableTennisPresentationConfiguration.targetSlotCount)
        case .precisionGrid, .servePractice:
            availableIndices = activeIndices
        default:
            availableIndices = []
        }
        presentationRenderer.apply(.init(
            time: frame.time,
            ballVisible: false,
            leftPaddleVisible: false,
            rightPaddleVisible: false,
            activeTargetIndices: activeIndices,
            availableTargetIndices: availableIndices,
            leftScore: frame.gameplay.score,
            rightScore: frame.gameplay.secondaryScore,
            robotMood: frame.gameplay.phase == SessionPhase.completed.rawValue ? .celebrating : .focused
        ))
    }

    private func replayTargetIndex(_ target: TableTennisReplayTarget) -> Int {
        let row = min(max(Int(((target.x - 0.35) / 0.80 * 2).rounded()), 0), 2)
        let column = min(max(Int(((target.z + 0.55) / 1.10 * 2).rounded()), 0), 2)
        return row * 3 + column
    }
}
#endif
