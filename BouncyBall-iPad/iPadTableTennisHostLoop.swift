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
        detectActivePaddleHit(now: now)

        if !paused {
            let events = simulation.step(dt: Self.fixedTimeStep)
            if let contact = events.contacts.last {
                lastContact = contact.kind.rawValue
            }
            bounceCount = simulation.groundBounceCount
            contactCount = simulation.contactCount
            syncBall()
        }

        if simulation.position.x > Self.tableLength * 0.62 || simulation.position.x < -Self.tableLength * 0.72 || simulation.position.y < -0.25 {
            status = "Out"
        }
    }

    func handleInputModeChanged() {
        resetCameraTrackingState()
        switch inputMode {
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
            trackingLog.appendEvent(mode: inputMode.rawValue, kind: "cameraModeStart", note: "hand-pose-only full-frame ROI holdMs=1200")
            status = "Camera mode"
        case .manual:
            cameraInput.stop()
            status = "Manual mode"
        }
    }
}
#endif
