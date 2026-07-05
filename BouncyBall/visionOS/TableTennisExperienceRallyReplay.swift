#if os(visionOS)
import Foundation
import simd

// Replays a stored rally through the shared TableTennisRallyReplayer. The record is
// in table space (origin at the table surface, net at x = 0) and carries its own
// physics configuration, so a rally recorded on the iPad plays back identically
// here. Only the render mapping is platform specific: the visionOS scene keeps the
// table surface at tableHeight, so positions get a fixed y offset.
extension TableTennisExperienceModel {
    var rallyReplaySceneOffset: SIMD3<Float> {
        SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
    }

    // launching with BOUNCY_REPLAY_RALLY=1 starts replaying the latest stored rally
    // shortly after the scene is up. used by automation so no spatial tap is needed
    func checkAutoReplayTrigger(now: TimeInterval) {
        if !autoReplayChecked {
            autoReplayChecked = true
            if ProcessInfo.processInfo.environment["BOUNCY_REPLAY_RALLY"] == "1" {
                autoReplayAt = now + 2.5
            }
        }
        if let triggerAt = autoReplayAt, now >= triggerAt {
            autoReplayAt = nil
            startRallyReplay()
        }
    }

    func startRallyReplay() {
        if rallyReplayActive {
            endRallyReplay()
            return
        }
        guard let record = rallyStore.loadLatest(), !record.shots.isEmpty else {
            rallyStatus = "No stored rally"
            return
        }
        rallyReplayActive = true
        rallyReplayer = TableTennisRallyReplayer(record: record)
        paused = false
        manualPause = false
        autoRestartAt = nil
        rallyStatus = "Replay"
        logRally("rally_replay_start shots=\(record.shots.count) outcome=\(record.outcome)")
    }

    func stepRallyReplayFrame(now: TimeInterval) {
        guard rallyReplayActive, var replayer = rallyReplayer else { return }
        _ = replayer.step(dt: fixedTimeStep)
        rallyReplayer = replayer
        simulation.position = replayer.controller.position + rallyReplaySceneOffset
        simulation.velocity = replayer.controller.velocity
        simulation.angularVelocity = replayer.controller.angularVelocity
        simulation.orientation = replayer.controller.orientation
        syncScene(events: TableTennisMatchSimulation.StepEvents(), now: now)
        rallyStatus = "Replay: \(replayer.lastShotLabel)"
        if replayer.isFinished {
            endRallyReplay()
        }
    }

    func endRallyReplay() {
        guard rallyReplayActive else { return }
        rallyReplayActive = false
        rallyReplayer = nil
        rallyStatus = "Replay done"
        logRally("rally_replay_end")
    }
}
#endif
