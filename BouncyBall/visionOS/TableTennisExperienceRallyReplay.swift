#if os(visionOS)
import BouncyBallCore
import Foundation
import RealityKit
import TableTennisPresentation
import simd

extension TableTennisExperienceModel {
    var gameReplaySceneOffset: SIMD3<Float> {
        SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
    }

    func beginGameReplayRecording() {
        gameReplayRecorder.begin(
            mode: gameplay.selectedMode.rawValue,
            inputSource: paddleMode.rawValue,
            opponent: gameplay.selectedMode == .arcadeMatch ? gameplay.selectedAI.rawValue : nil
        )
        gameReplayRecordingElapsed = 0
        gameReplayLastSavedAt = 0
        gameReplayStatus = "Recording current game"
    }

    func finishCurrentGameReplay(outcome: String) {
        let score = "\(gameplay.snapshot.score)-\(gameplay.snapshot.secondaryScore)"
        guard let replay = gameReplayRecorder.finish(outcome: outcome, score: score) else { return }
        if gameReplayStore.save(replay) {
            refreshGameReplayLibrary()
            gameReplayStatus = "Saved \(replay.summary.mode)"
        } else {
            gameReplayStatus = "Could not save replay"
        }
    }

    func checkpointCurrentGameReplay() {
        guard !gameReplayActive, let replay = gameReplayRecorder.replay else { return }
        _ = gameReplayStore.savePartial(replay)
    }

    func refreshGameReplayLibrary() {
        gameReplaySummaries = gameReplayStore.loadSummaries()
    }

    func deleteGameReplay(id: UUID) {
        if selectedGameReplayID == id, gameReplayActive {
            endGameReplay()
        }
        if gameReplayStore.delete(id: id) {
            refreshGameReplayLibrary()
        }
    }

    func captureGameReplayFrame(force: Bool = false) {
        guard !gameReplayActive, gameReplayRecorder.isRecording, ballEntity != nil else { return }
        let previous = gameReplayRecorder.replay?.frames.last
        let frame = makeGameReplayFrame(time: gameReplayRecordingElapsed)
        let scoreChanged = previous.map {
            $0.gameplay.score != frame.gameplay.score ||
                $0.gameplay.secondaryScore != frame.gameplay.secondaryScore ||
                $0.leftScore != frame.leftScore ||
                $0.rightScore != frame.rightScore
        } ?? false
        let contactChanged = previous.map { $0.contactCount != frame.contactCount || $0.lastContact != frame.lastContact } ?? false
        let statusChanged = previous.map { $0.rallyStatus != frame.rallyStatus } ?? false
        let didCapture = gameReplayRecorder.append(frame, force: force || scoreChanged || contactChanged || statusChanged)

        if didCapture, contactChanged {
            let normalized = frame.lastContact.lowercased()
            let kind: TableTennisReplayEventKind
            if normalized.contains("net") {
                kind = .netContact
            } else if normalized.contains("table") || normalized.contains("bounce") {
                kind = .tableBounce
            } else {
                kind = .paddleHit
            }
            gameReplayRecorder.mark(time: frame.time, kind: kind, label: frame.lastContact)
        }
        if didCapture, scoreChanged {
            gameReplayRecorder.mark(
                time: frame.time,
                kind: .point,
                label: "Score \(frame.gameplay.score)-\(frame.gameplay.secondaryScore)"
            )
        }
        if didCapture, statusChanged, frame.rallyStatus.lowercased().contains("serve") {
            gameReplayRecorder.mark(time: frame.time, kind: .serve, label: frame.rallyStatus)
        }
        if gameplay.snapshot.phase == .completed {
            gameReplayRecorder.mark(time: frame.time, kind: .gameCompleted, label: gameplay.lastAnnouncement)
            finishCurrentGameReplay(outcome: gameplay.lastResult?.message ?? gameplay.lastAnnouncement)
        }
    }

    func startGameReplay(id: UUID, startsPlaying: Bool = false) {
        guard let replay = gameReplayStore.load(id: id), !replay.frames.isEmpty else {
            gameReplayStatus = "Replay unavailable"
            return
        }
        if gameReplayActive {
            endGameReplay()
        }
        gameReplayLivePointAnnouncement = pointAnnouncement
        gameReplayLiveNetImpactFlashRemaining = netImpactFlashRemaining
        selectedGameReplayID = id
        gameReplayPlayer = TableTennisGameReplayPlayer(replay: replay, startsPlaying: startsPlaying)
        gameReplayActive = true
        gameReplayPlaying = startsPlaying
        gameReplayPosition = 0
        gameReplayDuration = replay.duration
        gameReplayRate = 1
        gameReplayStatus = replay.summary.outcome
        if let frame = gameReplayPlayer?.currentFrame {
            applyGameReplayFrame(frame)
        }
        logRally("game_replay_start id=\(id.uuidString) frames=\(replay.frames.count)")
    }

    func startLatestGameReplay() {
        refreshGameReplayLibrary()
        guard let id = gameReplaySummaries.first?.id else {
            rallyStatus = "No saved games"
            gameReplayStatus = "No saved games"
            return
        }
        startGameReplay(id: id, startsPlaying: true)
    }

    func toggleGameReplayPlayback() {
        guard var player = gameReplayPlayer else { return }
        if player.elapsed >= player.duration {
            _ = player.seek(to: 0)
        }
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
        if let frame {
            applyGameReplayFrame(frame)
        }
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
        guard gameReplayActive, var player = gameReplayPlayer else { return }
        let frame = player.step(dt: Double(fixedTimeStep))
        gameReplayPlayer = player
        synchronizeGameReplayControls()
        if let frame { applyGameReplayFrame(frame) }
    }

    func endGameReplay() {
        guard gameReplayActive else { return }
        gameReplayActive = false
        gameReplayPlaying = false
        gameReplayPosition = 0
        gameReplayDuration = 0
        selectedGameReplayID = nil
        gameReplayPlayer = nil
        gameReplayFrame = nil
        pointAnnouncement = gameReplayLivePointAnnouncement
        netImpactFlashRemaining = gameReplayLiveNetImpactFlashRemaining
        syncScene(events: .init())
        updatePaddleVisibility()
        updateGameplayPresentation(now: Date().timeIntervalSinceReferenceDate)
        gameReplayStatus = "Recording current game"
        logRally("game_replay_end")
    }

    // Compatibility entry point used by the existing toolbar and automation.
    func startRallyReplay() {
        if gameReplayActive {
            endGameReplay()
        } else {
            startLatestGameReplay()
        }
    }

    func checkAutoReplayTrigger(now: TimeInterval) {
        if !autoReplayChecked {
            autoReplayChecked = true
            if ProcessInfo.processInfo.environment["BOUNCY_REPLAY_RALLY"] == "1"
                || ProcessInfo.processInfo.arguments.contains("--replay-latest") {
                autoReplayAt = now + 2.5
            }
        }
        if let triggerAt = autoReplayAt, now >= triggerAt {
            autoReplayAt = nil
            startLatestGameReplay()
        }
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
            ball: replayPose(for: ballEntity, subtracting: gameReplaySceneOffset) ?? TableTennisReplayPose(
                position: simulation.position - gameReplaySceneOffset,
                orientation: simulation.orientation,
                scale: SIMD3<Float>(repeating: activeBallScale)
            ),
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            leftPaddle: replayPose(for: activeLeftReplayPaddle, subtracting: gameReplaySceneOffset),
            rightPaddle: replayPose(for: rightIdlePaddleEntity, subtracting: gameReplaySceneOffset),
            gameplay: replayGameState(from: snapshot),
            leftScore: leftScore,
            rightScore: rightScore,
            rallyShotCount: rallyShotCount,
            rallyStatus: rallyStatus,
            lastContact: lastContact,
            contactCount: contactCount,
            projectedReceiver: projectedShotReceiver?.label,
            projectedShotSucceeds: projectedShotSucceeds,
            pointAnnouncement: pointAnnouncement.map {
                TableTennisReplayAnnouncement(
                    winnerLabel: $0.winnerLabel,
                    winnerIsLeft: $0.winnerIsLeft,
                    reason: $0.reason,
                    score: $0.score
                )
            },
            netImpactFlashRemaining: netImpactFlashRemaining
        )
    }

    private var activeLeftReplayPaddle: Entity? {
        if let immersiveHandPaddleEntity, immersiveHandPaddleEntity.isEnabled {
            return immersiveHandPaddleEntity
        }
        if let paddleProxyEntity, paddleProxyEntity.isEnabled {
            return paddleProxyEntity
        }
        return leftIdlePaddleEntity
    }

    private func replayPose(for entity: Entity?, subtracting offset: SIMD3<Float>) -> TableTennisReplayPose? {
        guard let entity else { return nil }
        return TableTennisReplayPose(
            position: entity.position(relativeTo: rootEntity) - offset,
            orientation: entity.orientation(relativeTo: rootEntity),
            scale: entity.scale(relativeTo: rootEntity),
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
        apply(frame.ball, to: clothBallColliderEntity)
        apply(frame.leftPaddle, to: leftIdlePaddleEntity)
        apply(frame.rightPaddle, to: rightIdlePaddleEntity)
        paddleProxyEntity?.isEnabled = false
        immersiveHandPaddleEntity?.isEnabled = false
        pointAnnouncement = frame.pointAnnouncement.map {
            PointAnnouncement(
                winnerLabel: $0.winnerLabel,
                winnerIsLeft: $0.winnerIsLeft,
                reason: $0.reason,
                score: $0.score
            )
        }
        netImpactFlashRemaining = frame.netImpactFlashRemaining
        applyReplayPresentation(frame)
        updateVisualEffects()
    }

    private func apply(_ pose: TableTennisReplayPose?, to entity: Entity?) {
        guard let entity else { return }
        guard let pose else {
            entity.isEnabled = false
            return
        }
        entity.position = pose.position + gameReplaySceneOffset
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
