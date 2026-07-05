#if !os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import os
import simd

extension iPadTableTennisHostModel {
    func startLoop() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(Self.fixedTimeStep), repeats: true) { [weak self] _ in
            self?.stepFrame()
        }
    }

    func stepFrame() {
        let now = Date().timeIntervalSinceReferenceDate
        updatePhoneController(now: now)
        updateCameraController(now: now)
        updateDebugReplay(now: now)
        updateTwoPlayerRally(now: now)
        detectActivePaddleHit(now: now)

        if !paused && isReplayingRally {
            stepRallyReplayFrame()
        } else if !paused {
            let previousPosition = simulation.position
            let previousVelocity = simulation.velocity
            let events = simulation.step(dt: Self.fixedTimeStep)
            if let contact = events.contacts.last {
                lastContact = contact.kind.rawValue
            }
            bounceCount = simulation.groundBounceCount
            contactCount = simulation.contactCount
            resolveTwoPlayerPaddleBlocks(previousPosition: previousPosition)
            syncBall()
            appendSimulationNetContactTrace(beforePosition: previousPosition, beforeVelocity: previousVelocity, events: events)
        }

        if inputMode == .twoPlayer {
            handleTwoPlayerOutIfNeeded()
        } else if simulation.position.x > Self.tableLength * 0.62 || simulation.position.x < -Self.tableLength * 0.72 || simulation.position.y < -0.25 {
            status = "Out"
        }

        updateProjectedTrajectoryMarkers()
    }

    func appendSimulationNetContactTrace(
        beforePosition: SIMD3<Float>,
        beforeVelocity: SIMD3<Float>,
        events: TableTennisPhysicsController.StepEvents
    ) {
        guard let contact = events.contacts.first(where: { $0.kind == .net }) else { return }
        let note = String(
            format: "impact=%.3f normal=(%.1f,%.1f,%.1f) pre=(%.3f,%.3f,%.3f) post=(%.3f,%.3f,%.3f) vpre=(%.3f,%.3f,%.3f) vpost=(%.3f,%.3f,%.3f)",
            contact.impactSpeed,
            contact.normal.x,
            contact.normal.y,
            contact.normal.z,
            beforePosition.x,
            beforePosition.y,
            beforePosition.z,
            simulation.position.x,
            simulation.position.y,
            simulation.position.z,
            beforeVelocity.x,
            beforeVelocity.y,
            beforeVelocity.z,
            simulation.velocity.x,
            simulation.velocity.y,
            simulation.velocity.z
        )
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "simulationNetContact",
            note: note,
            ballPosition: simulation.position
        )
    }

    func handleInputModeChanged() {
        resetCameraTrackingState()
        opponentPaddleEntity?.isEnabled = inputMode == .twoPlayer
        switch inputMode {
        case .twoPlayer:
            cameraInput.stop()
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
            status = "2P rally"
        case .debug:
            cameraInput.stop()
            resetDebugReplay()
            status = "Debug replay"
        case .phone:
            cameraInput.stop()
            if phoneClient == nil {
                startPhoneBrowsing()
            }
            status = "Phone mode"
        case .cameraHand:
            neutralCameraPoint = nil
            cameraInput.start()
            trackingLog.appendEvent(mode: inputMode.rawValue, kind: "cameraModeStart", note: "iPad fallback: 2D hand points, approximate Z/depth and approximate orientation, one-euro fcmin=5 beta=0.5")
            status = "Camera mode"
        case .manual:
            cameraInput.stop()
            status = "Manual mode"
        }
    }
}
#endif
