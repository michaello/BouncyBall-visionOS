#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func startTimer() {
        updateSubscription?.cancel()
        updateSubscription = nil
    }

    func stepFrame(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        checkAutoReplayTrigger(now: now)
        if gameReplayActive {
            stepGameReplayFrame()
            return
        }
        _ = gameplay.tick(delta: Double(fixedTimeStep))
        if let feedAt = nextGameplayFeedAt, now >= feedAt {
            nextGameplayFeedAt = nil
            if gameplay.isPlayground {
                servePlaygroundFeed()
            } else if paddleMode.usesHandMatchFlow && !autoRally {
                serveHumanMatchFeed()
            } else {
                serve()
            }
        }
        updatePhoneController(now: now)
        updateHandTraceReplay(now: now)
        if !handTraceReplayEnabled {
            updateSimulatedHandPaddle(now: now)
        }
        if paddleMode == .phoneHeldController {
            updatePhoneHeldReadiness(now: now)
        }
        if autoRally || paddleMode.usesHandMatchFlow {
            maybeRestartAutoRally(now: now)
        }

        if paddleMode == .phoneController {
            detectPhonePaddleHit(now: now)
        }
        if paddleMode == .phoneHeldController {
            detectPhoneHeldPaddleHit(now: now)
        }
        if handPaddleMounted && paddleMode == .handController {
            detectMountedHandPaddleHit(now: now)
        }
        updateHandPracticeBallRecovery(now: now)

        guard !paused else {
            updateVisualEffects()
            updateGameplayPresentation(now: now)
            return
        }
        let previousPosition = simulation.position
        let previousVelocity = simulation.velocity
        let events = simulation.step(dt: fixedTimeStep)
        if autoRally {
            resolveAutoRallyPaddleBlocks(previousPosition: previousPosition)
        }
        syncScene(events: events, now: now)
        processGameplay(events, now: now)
        updateGameplayPresentation(now: now)
        appendSimulationNetContactTrace(beforePosition: previousPosition, beforeVelocity: previousVelocity, events: events)
        updatePaddleVisibility()
        if paddleMode == .phoneController {
            detectPhonePaddleHit(now: now)
        }
        if paddleMode == .phoneHeldController {
            detectPhoneHeldPaddleHit(now: now)
        }
        if handPaddleMounted && paddleMode == .handController {
            detectMountedHandPaddleHit(now: now)
        }
        if autoRally || paddleMode.usesHandMatchFlow {
            logNetCrossing(from: previousPosition, to: simulation.position)
        }
        if autoRally {
            updateAutoRally(events: events, now: now)
        } else if paddleMode.usesHandMatchFlow {
            updateHandMatchRally(events: events, now: now)
        }
        updateHandPracticeBallRecovery(now: now)
        gameReplayRecordingElapsed += Double(fixedTimeStep)
        captureGameReplayFrame()
    }

    func appendSimulationNetContactTrace(
        beforePosition: SIMD3<Float>,
        beforeVelocity: SIMD3<Float>,
        events: TableTennisMatchSimulation.StepEvents
    ) {
        guard let contact = events.contacts.first(where: { $0.kind == .net }) else { return }
        let note = String(
            format: "impact=%.3f pre=(%.3f,%.3f,%.3f) post=(%.3f,%.3f,%.3f) vpre=(%.3f,%.3f,%.3f) vpost=(%.3f,%.3f,%.3f)",
            contact.impactSpeed,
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
        appendHandTraceEvent(
            kind: "simulationNetContact",
            status: lastContact,
            note: note,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity
        )
    }

    func syncScene(events: TableTennisMatchSimulation.StepEvents, now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        ballEntity?.position = simulation.position
        ballEntity?.transform.rotation = simulation.orientation
        clothBallColliderEntity?.position = simulation.position
        applyBallDebugVisuals()
        publishBallDebugTelemetry()
        updateProjectedTrajectoryMarkers()
        publishSimulationUiState(now: now, force: !events.contacts.isEmpty)

        if let contact = events.contacts.last {
            lastContact = contact.kind.label
        }
        for contact in events.contacts where contact.kind == .net {
            triggerNetImpactFlash(at: simulation.position, impactSpeed: contact.impactSpeed)
        }
        for impact in events.contacts {
            RallyMonitor.shared.contact(impact.kind.label, speed: impact.impactSpeed)
        }
        playContactAudio(events.contacts, now: now)
        updateVisualEffects()

        if showTrajectory {
            trajectoryFrameCounter += 1
            if trajectoryFrameCounter % 4 == 0 {
                trajectorySamples.append(simulation.position)
                let activeMarkers = activeTrajectoryMarkerCount()
                if trajectorySamples.count > activeMarkers {
                    trajectorySamples.removeFirst()
                }
                for index in trajectoryMarkers.indices {
                    let sampleIndex = trajectorySamples.count - activeMarkers + index
                    if index < activeMarkers && sampleIndex >= 0 && sampleIndex < trajectorySamples.count {
                        trajectoryMarkers[index].position = trajectorySamples[sampleIndex]
                        trajectoryMarkers[index].isEnabled = true
                    } else {
                        trajectoryMarkers[index].isEnabled = false
                    }
                }
            }
        }
    }

    func publishSimulationUiState(now: TimeInterval, force: Bool = false) {
        let bounceChanged = simulation.tableBounceCount != lastPublishedBounceCount
        let contactChanged = simulation.contactCount != lastPublishedContactCount
        guard force || bounceChanged || contactChanged || now - lastSimulationUiPublishTime >= 1.0 / 12.0 else {
            return
        }
        lastSimulationUiPublishTime = now
        lastPublishedBounceCount = simulation.tableBounceCount
        lastPublishedContactCount = simulation.contactCount
        bounceCount = simulation.tableBounceCount
        contactCount = simulation.contactCount
        peakHeights = simulation.peakHeights
        lastApex = simulation.peakHeights.last ?? 0
    }

    func updatePaddleVisibility() {
        guard paddleMode != .phoneController else { return }
        guard !(handPaddleMounted && paddleMode.usesMountedHandInput) else { return }

        guard paddleVisibleTime > 0 else {
            paddleProxyEntity?.isEnabled = false
            leftIdlePaddleEntity?.isEnabled = true
            rightIdlePaddleEntity?.isEnabled = true
            return
        }

        paddleVisibleTime -= fixedTimeStep
        if paddleVisibleTime <= 0 {
            paddleProxyEntity?.isEnabled = false
            leftIdlePaddleEntity?.isEnabled = true
            rightIdlePaddleEntity?.isEnabled = true
        }
    }
}
#endif
