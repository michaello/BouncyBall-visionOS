#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func startHandTracking() {
        handTrackingTask?.cancel()
        handTrackingSessionEventsTask?.cancel()
        resetMountedHandTrackingState(resetSelectedHand: true)
        handTrackingStatus = "Starting"
        handTrackingSourceLabel = "Real hand"
        appendHandTraceEvent(kind: "handTrackingStart", status: handTrackingStatus, note: nil)
        if paddleMode != .phoneHeldController {
            setPaddleMode(.handController)
        }

        guard HandTrackingProvider.isSupported else {
            handTrackingStatus = "Hand tracking unsupported"
            handTrackingSourceLabel = "Unavailable"
            appendHandTraceEvent(kind: "handTrackingUnsupported", status: handTrackingStatus, note: nil)
            return
        }

        let session = handTrackingSession
        let provider = handTrackingProvider
        handTrackingSessionEventsTask = Task { @MainActor [weak self, session] in
            for await event in session.events {
                guard !Task.isCancelled else { break }
                self?.appendHandTraceEvent(
                    kind: "handTrackingSessionEvent",
                    status: self?.handTrackingStatus,
                    note: String(describing: event),
                    throttle: 0.25
                )
            }
        }

        handTrackingTask = Task { @MainActor [weak self, session, provider] in
            let authorizationResults = await session.requestAuthorization(for: [.handTracking])
            if let status = authorizationResults[.handTracking] {
                let statusText = "Authorization \(String(describing: status))"
                self?.handTrackingStatus = statusText
                self?.appendHandTraceEvent(kind: "handTrackingAuthorization", status: statusText, note: nil)
            }

            do {
                try await session.run([provider])
                self?.handTrackingStatus = "Waiting for hand"
                self?.appendHandTraceEvent(kind: "handTrackingReady", status: "Waiting for hand", note: nil)
            } catch {
                self?.handTrackingStatus = "Unavailable"
                self?.handTrackingSourceLabel = "Unavailable"
                self?.appendHandTraceEvent(kind: "handTrackingUnavailable", status: "Unavailable", note: error.localizedDescription)
                return
            }

            for await update in provider.anchorUpdates {
                guard !Task.isCancelled else { break }
                self?.processHandAnchor(update.anchor)
            }
        }
    }

    func stopHandTracking() {
        handTrackingTask?.cancel()
        handTrackingTask = nil
        handTrackingSessionEventsTask?.cancel()
        handTrackingSessionEventsTask = nil
        handTrackingSession.stop()
        handTrackingStatus = "Off"
        appendHandTraceEvent(kind: "handTrackingStop", status: handTrackingStatus, note: nil)
        if !simulatedHandInputEnabled {
            clearMountedHandPaddle(resetSelectedHand: true)
            hideHandDebugVisuals()
            handTrackingSourceLabel = "Off"
        }
    }

    func markHandInputSpaceOpened() {
        handInputSpaceOpen = true
        appendHandTraceEvent(kind: "handInputSpaceOpened", status: handTrackingStatus, note: nil)
    }

    func markHandInputSpaceUnavailable(_ status: String) {
        handInputSpaceOpen = false
        handTrackingStatus = status
        handTrackingSourceLabel = "Unavailable"
        appendHandTraceEvent(kind: "handInputSpaceUnavailable", status: status, note: nil)
    }

    func loadLatestHandTraceReplay() {
        let result = VisionHandTraceStore.latestReplay(excluding: handTraceStore.fileURL)
        handTraceReplayFrames = result.frames
        handTraceReplayFrameCount = result.frames.count
        handTraceReplayIndex = 0
        handTraceReplayStartTime = nil

        guard let fileURL = result.fileURL, !result.frames.isEmpty else {
            handTraceReplayEnabled = false
            handTraceReplayStatus = "No captured trace with handPose frames"
            appendHandTraceEvent(kind: "traceReplayMissing", status: handTraceReplayStatus, note: nil)
            return
        }

        handTraceReplayEnabled = true
        handTraceReplayStatus = "Loaded \(fileURL.lastPathComponent)"
        appendHandTraceEvent(kind: "traceReplayLoaded", status: handTraceReplayStatus, note: "\(result.frames.count) frames")
        if paddleMode == .phoneHeldController || ProcessInfo.processInfo.arguments.contains("--phone-held-proof") {
            setPaddleMode(.phoneHeldController)
        } else {
            setPaddleMode(.handController)
        }
        handTrackingSourceLabel = "Trace replay"
        handTrackingStatus = "\(result.frames.count) replay frames"
    }

    func setHandTraceReplayEnabled(_ enabled: Bool) {
        if enabled {
            if handTraceReplayFrames.isEmpty {
                loadLatestHandTraceReplay()
            } else {
                handTraceReplayEnabled = true
                handTraceReplayStartTime = nil
                handTraceReplayIndex = 0
                appendHandTraceEvent(kind: "traceReplayEnabled", status: handTraceReplayStatus, note: "\(handTraceReplayFrames.count) frames")
                if paddleMode == .phoneHeldController || ProcessInfo.processInfo.arguments.contains("--phone-held-proof") {
                    setPaddleMode(.phoneHeldController)
                } else {
                    setPaddleMode(.handController)
                }
                handTrackingSourceLabel = "Trace replay"
                handTrackingStatus = "\(handTraceReplayFrames.count) replay frames"
            }
        } else {
            handTraceReplayEnabled = false
            handTraceReplayStartTime = nil
            handTraceReplayIndex = 0
            appendHandTraceEvent(kind: "traceReplayDisabled", status: handTraceReplayStatus, note: nil)
            if !handInputSpaceOpen && !simulatedHandInputEnabled {
                handTrackingSourceLabel = "Off"
                handTrackingStatus = "Off"
                clearMountedHandPaddle()
                hideHandDebugVisuals()
            }
        }
    }
}
#endif
