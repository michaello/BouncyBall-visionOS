#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func startValidationScenarioIfNeeded() {
        guard TableTennisExperienceModel.runsValidationSuite, validationTask == nil else { return }
        handTraceRecordingEnabled = true
        selectedTab = .diagnostics
        showDiagnostics = false
        visualQuality = .diagnostic
        appendValidationCheckpoint("suiteStart")
        validationTask = Task { @MainActor in
            await runValidationScenario()
        }
    }

    func runValidationScenario() async {
        appendValidationCheckpoint("sceneVisible")
        await validationSleep(0.45)

        selectedTab = .diagnostics
        appendValidationCheckpoint("controlsDiagnostics")
        await validationSleep(0.25)

        for mode in [TableTennisPaddleMode.autoRally, .handController, .phoneHeldController, .phoneController, .handController] {
            setPaddleMode(mode)
            appendValidationCheckpoint("modeSwitch", note: "selected=\(validationValue(mode.rawValue))")
            await validationSleep(0.35)
        }

        setSimulatedHandInputEnabled(true)
        triggerSimulatedHandSwing()
        appendValidationCheckpoint("simulatedHandSwing")
        await validationSleep(0.85)

        await runValidationNaturalHandContact()
        await validationSleep(0.20)

        runValidationForcedHandContact()
        await validationSleep(0.45)

        runValidationForcedHandReject()
        await validationSleep(0.45)

        appendValidationCheckpoint("visualDiagnostics")
        appendValidationCheckpoint("physicsBounds")
        appendValidationCheckpoint("suiteComplete")
        appendValidationTraceFlushMarker()
    }

    func validationSleep(_ seconds: Double) async {
        let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    func appendValidationCheckpoint(_ status: String, note: String? = nil) {
        let ballSpeed = length(simulation.velocity)
        let spin = length(simulation.angularVelocity)
        let payload = [
            "checkpoint=\(validationValue(status))",
            "mode=\(validationValue(paddleMode.rawValue))",
            "tab=\(validationValue(selectedTab.rawValue))",
            "visualQuality=\(validationValue(visualQuality.rawValue))",
            "shadow=\(validationValue(visualShadowStatus))",
            "nativeShadow=\(validationValue(visualNativeShadowStatus))",
            "asset=\(validationValue(visualAssetStatus))",
            "projection=\(validationValue(visualProjectionStatus))",
            "thermal=\(validationValue(visualThermalStatus))",
            "ballSpeed=\(String(format: "%.3f", ballSpeed))",
            "spin=\(String(format: "%.3f", spin))",
            "lastApex=\(String(format: "%.3f", lastApex))",
            "bounces=\(simulation.tableBounceCount)",
            "contacts=\(simulation.contactCount)",
            "handMounted=\(handPaddleMounted)",
            "traceSamples=\(handTraceWrittenSampleCount)",
            "traceEvents=\(handTraceWrittenEventCount)",
            note
        ].compactMap { $0 }.joined(separator: " ")
        appendHandTraceEvent(kind: "validationCheckpoint", status: status, note: payload)
        NSLog("[BouncyBallValidation] %@", payload)
    }

    func appendValidationTraceFlushMarker() {
        appendValidationCheckpoint("traceFlush", note: "marker=validationTraceFlush")
        handTraceStore.flush()
    }

    func validationValue(_ value: String) -> String {
        value
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "\n", with: "_")
            .replacingOccurrences(of: "\t", with: "_")
    }

    func runValidationNaturalHandContact() async {
        guard let paddlePosition = mountedHandPaddlePosition else {
            appendValidationCheckpoint("naturalContactSkipped", note: "reason=noMountedHandPaddle")
            return
        }

        let now = Date().timeIntervalSinceReferenceDate
        setPaddleMode(.handController)
        handTrackingSourceLabel = "Simulated hand"
        handPaddleMounted = true
        validationNaturalContactPending = true
        validationNaturalContactObserved = false
        mountedHandPoseCountSinceNeutral = max(mountedHandPoseCountSinceNeutral, 12)
        mountedHandHitArmedAt = min(mountedHandHitArmedAt, now - 0.05)
        lastMountedHandHitTime = now - 1
        mountedHandPaddleVelocity = SIMD3<Float>(1.20, 0.08, 0.05)
        mountedHandPaddleAngularSpeed = max(mountedHandPaddleAngularSpeed, 1.8)
        mountedHandPaddleFaceNormal = SIMD3<Float>(1, 0, 0)
        previousMountedHandPaddlePosition = paddlePosition - SIMD3<Float>(0.040, 0, 0)
        previousMountedHandPaddleOrientation = mountedHandPaddleOrientation
        lastMountedHandHitTestBallPosition = paddlePosition - SIMD3<Float>(0.012, 0, 0)
        resetSimulation(
            position: paddlePosition + SIMD3<Float>(0.004, 0, 0),
            velocity: SIMD3<Float>(-0.20, 0.02, 0),
            angularVelocity: SIMD3<Float>(0, 6, 0),
            contactLabel: "Validation natural contact"
        )
        appendValidationCheckpoint("naturalContactCandidate")
        await validationSleep(0.28)
        let result = validationNaturalContactObserved ? "observed=true" : "observed=false"
        appendValidationCheckpoint("naturalContactComplete", note: result)
        validationNaturalContactPending = false
    }

    func runValidationForcedHandContact() {
        guard let paddlePosition = mountedHandPaddlePosition else {
            appendValidationCheckpoint("forcedContactSkipped", note: "reason=noMountedHandPaddle")
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        setPaddleMode(.handController)
        handTrackingSourceLabel = "Simulated hand"
        handPaddleMounted = true
        mountedHandPoseCountSinceNeutral = max(mountedHandPoseCountSinceNeutral, 12)
        mountedHandHitArmedAt = min(mountedHandHitArmedAt, now - 0.05)
        lastMountedHandHitTime = now - 1
        mountedHandPaddleVelocity = SIMD3<Float>(1.35, 0.10, 0.08)
        mountedHandPaddleAngularSpeed = max(mountedHandPaddleAngularSpeed, 2.2)
        mountedHandPaddleFaceNormal = SIMD3<Float>(1, 0, 0)
        previousMountedHandPaddlePosition = paddlePosition - SIMD3<Float>(0.045, 0, 0)
        previousMountedHandPaddleOrientation = mountedHandPaddleOrientation
        lastMountedHandHitTestBallPosition = paddlePosition - SIMD3<Float>(0.010, 0, 0)
        resetSimulation(
            position: paddlePosition + SIMD3<Float>(0.006, 0, 0),
            velocity: SIMD3<Float>(-0.22, 0.02, 0),
            angularVelocity: SIMD3<Float>(0, 7, 0),
            contactLabel: "Validation contact"
        )
        appendValidationCheckpoint("forcedContactCandidate")
        detectMountedHandPaddleHit(now: now)
        appendValidationCheckpoint("forcedContactComplete")
    }

    func runValidationForcedHandReject() {
        guard let paddlePosition = mountedHandPaddlePosition else {
            appendValidationCheckpoint("forcedRejectSkipped", note: "reason=noMountedHandPaddle")
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        setPaddleMode(.handController)
        mountedHandPoseCountSinceNeutral = max(mountedHandPoseCountSinceNeutral, 12)
        mountedHandHitArmedAt = min(mountedHandHitArmedAt, now - 0.05)
        lastMountedHandHitTime = now - 1
        lastHandHitRejectLogTime = now - 1
        mountedHandPaddleVelocity = SIMD3<Float>(0.85, 0, 0)
        mountedHandPaddleAngularSpeed = max(mountedHandPaddleAngularSpeed, 1.4)
        mountedHandPaddleFaceNormal = SIMD3<Float>(1, 0, 0)
        previousMountedHandPaddlePosition = paddlePosition - SIMD3<Float>(0.020, 0, 0)
        previousMountedHandPaddleOrientation = mountedHandPaddleOrientation
        lastMountedHandHitTestBallPosition = paddlePosition + SIMD3<Float>(0.46, 0, 0)
        resetSimulation(
            position: paddlePosition + SIMD3<Float>(0.46, 0, 0),
            velocity: SIMD3<Float>(-0.12, 0, 0),
            angularVelocity: .zero,
            contactLabel: "Validation reject"
        )
        appendValidationCheckpoint("forcedRejectCandidate")
        detectMountedHandPaddleHit(now: now)
        appendValidationCheckpoint("forcedRejectComplete")
    }
}
#endif
