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
        updateSubscription = Timer.publish(every: TimeInterval(fixedTimeStep), on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.stepFrame()
            }
    }

    func stepFrame() {
        let now = Date().timeIntervalSinceReferenceDate
        updatePhoneController(now: now)
        updateHandTraceReplay(now: now)
        if !handTraceReplayEnabled {
            updateSimulatedHandPaddle(now: now)
        }
        if autoRally || paddleMode == .handController {
            maybeRestartAutoRally(now: now)
        }

        if paddleMode == .phoneController {
            detectPhonePaddleHit(now: now)
        }
        if handPaddleMounted && paddleMode == .handController {
            detectMountedHandPaddleHit(now: now)
        }
        updateHandPracticeBallRecovery(now: now)

        guard !paused else { return }
        let previousPosition = simulation.position
        let events = simulation.step(dt: fixedTimeStep)
        syncScene(events: events)
        updatePaddleVisibility()
        if paddleMode == .phoneController {
            detectPhonePaddleHit(now: now)
        }
        if handPaddleMounted && paddleMode == .handController {
            detectMountedHandPaddleHit(now: now)
        }
        if autoRally || paddleMode == .handController {
            logNetCrossing(from: previousPosition, to: simulation.position)
        }
        if autoRally {
            updateAutoRally(events: events, now: now)
        } else if paddleMode == .handController {
            updateHandMatchRally(events: events, now: now)
        }
        updateHandPracticeBallRecovery(now: now)
    }

    func syncScene(events: TableTennisMatchSimulation.StepEvents) {
        ballEntity?.position = simulation.position
        ballEntity?.transform.rotation = simulation.orientation
        clothBallColliderEntity?.position = simulation.position
        bounceCount = simulation.tableBounceCount
        contactCount = simulation.contactCount
        peakHeights = simulation.peakHeights
        lastApex = simulation.peakHeights.last ?? 0

        if let contact = events.contacts.last {
            lastContact = contact.kind.label
        }

        if showTrajectory {
            trajectoryFrameCounter += 1
            if trajectoryFrameCounter % 4 == 0 {
                trajectorySamples.append(simulation.position)
                if trajectorySamples.count > trajectoryMarkers.count {
                    trajectorySamples.removeFirst()
                }
                for index in trajectoryMarkers.indices {
                    let sampleIndex = trajectorySamples.count - trajectoryMarkers.count + index
                    if sampleIndex >= 0 && sampleIndex < trajectorySamples.count {
                        trajectoryMarkers[index].position = trajectorySamples[sampleIndex]
                        trajectoryMarkers[index].isEnabled = true
                    } else {
                        trajectoryMarkers[index].isEnabled = false
                    }
                }
            }
        }
    }

    func updatePaddleVisibility() {
        guard paddleMode != .phoneController else { return }
        guard !(handPaddleMounted && paddleMode == .handController) else { return }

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
