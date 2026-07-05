#if !os(visionOS)
import Foundation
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
#endif
