#if !os(visionOS)
import Foundation
import RealityKit
import simd

extension iPadTableTennisHostModel {
    func updateCameraController(now: TimeInterval) {
        guard inputMode == .cameraHand else { return }
        refreshCameraUIState(now: now)

        guard let sample = cameraInput.latestSample, sample.confidence > 0.10 else {
            moveCameraPaddleTowardTarget(positionBlend: 0.045, orientationBlend: 0.08)
            logCameraController(now: now, sample: cameraInput.latestSample, position: nil)
            return
        }
        let sampleAge = now - sample.timestamp
        guard sampleAge <= 1.20 else {
            latestCameraControlSample = nil
            cameraPaddleTargetPosition = nil
            cameraPaddleTargetOrientation = nil
            trackingLog.appendEvent(
                mode: inputMode.rawValue,
                kind: "cameraStaleSample",
                note: String(format: "seq=%llu ageMs=%.1f", sample.sequence, max(0, now - sample.timestamp) * 1000)
            )
            logCameraController(now: now, sample: sample, position: nil)
            return
        }
        guard sampleAge <= 0.35 else {
            moveCameraPaddleTowardTarget(positionBlend: 0.045, orientationBlend: 0.08)
            return
        }
        guard lastProcessedCameraSequence != sample.sequence else {
            moveCameraPaddleTowardTarget(positionBlend: 0.28, orientationBlend: 0.18, verticalBlend: 0.32)
            return
        }
        lastProcessedCameraSequence = sample.sequence
        applyCameraSample(sample, now: now, scenario: "Live camera")
    }

    func refreshCameraUIState(now: TimeInterval, force: Bool = false) {
        guard force || now - lastCameraUIStateUpdateTime >= 1.0 / 12.0 else { return }
        lastCameraUIStateUpdateTime = now
        cameraInput.updateSampleAge(now: now)
        handConfidence = cameraInput.confidence
        handDepthAvailable = cameraInput.depthAvailable
        handSampleAgeMilliseconds = cameraInput.sampleAgeMilliseconds
    }

    func updateDebugReplay(now: TimeInterval) {
        guard inputMode == .debug else { return }
        if debugReplayRunning {
            debugReplayElapsed += TimeInterval(Self.fixedTimeStep)
        }
        let sample = debugScenario.sample(at: debugReplayElapsed, sequence: debugReplaySequence)
        debugReplaySequence += 1
        handConfidence = sample.confidence
        handDepthAvailable = sample.depthAvailable
        handSampleAgeMilliseconds = 0
        applyCameraSample(sample, now: now, scenario: debugScenario.rawValue)
    }

    func applyCameraSample(_ sample: iPadCameraHandSample, now: TimeInterval, scenario: String) {
        let rawPoint = cameraPoint(from: sample)
        let neutral = cameraNeutralPoint(for: rawPoint, sample: sample)
        let filterResult = cameraFilter.update(rawPoint: rawPoint, confidence: sample.confidence, now: now)
        var controlSample = sample
        controlSample.wristX = filterResult.filteredPoint.x
        controlSample.wristY = filterResult.filteredPoint.y
        controlSample.centerX = filterResult.filteredPoint.x
        controlSample.centerY = filterResult.filteredPoint.y
        controlSample.velocityX = filterResult.velocity.x
        controlSample.velocityY = filterResult.velocity.y
        latestCameraControlSample = controlSample

        let point = filterResult.filteredPoint
        let lateralAxis = shapedAxis((point.x - neutral.x) * 4.5)
        let normalizedWristY = max(0, min(point.y, 1))
        let paddleY = 0.06 + normalizedWristY * 0.86
        let depthDelta = cameraDepthDelta(from: point, neutral: neutral, confidence: sample.confidence, depthAvailable: sample.depthAvailable)
        let rawPosition = SIMD3<Float>(
            -Self.tableLength * 0.5 + 0.24 + depthDelta,
            max(0.05, min(0.92, paddleY)),
            max(-Self.tableWidth * 0.68, min(lateralAxis * Self.tableWidth * 0.70, Self.tableWidth * 0.68))
        )
        let rotation = cameraPaddleRotation(sample: sample, filteredVelocity: filterResult.velocity)
        let position = limitedCameraTargetPosition(rawPosition, confidence: sample.confidence)
        cameraPaddleTargetPosition = position
        cameraPaddleTargetOrientation = rotation.orientation
        let previousRenderedPaddle = paddleEntity?.position
        moveCameraPaddleTowardTarget(positionBlend: 0.42, orientationBlend: 0.34, verticalBlend: 0.55)
        if let paddle = paddleEntity {
            let renderedStep = previousRenderedPaddle.map { length(paddle.position - $0) } ?? 0
            debugFrame = iPadCameraDebugFrame(
                scenario: scenario,
                source: sample.source,
                segment: sample.debugSegment,
                sequence: sample.sequence,
                rawPoint: filterResult.rawPoint,
                limitedPoint: filterResult.limitedPoint,
                filteredPoint: filterResult.filteredPoint,
                neutralPoint: neutral,
                velocity: filterResult.velocity,
                targetPaddle: position,
                renderedPaddle: paddle.position,
                renderedStep: renderedStep,
                ball: simulation.position,
                yaw: rotation.yaw,
                pitch: rotation.pitch,
                depthDelta: depthDelta,
                hitState: lastCameraHitResult,
                confidence: sample.confidence,
                alpha: filterResult.alpha,
                jump: filterResult.jump,
                points: sample.debugPoints
            )
            logDebugReplay(now: now, frame: debugFrame)
            if let debugFrame {
                trackingLog.appendCameraFrame(debugFrame, mode: inputMode.rawValue, sampleTimestamp: sample.timestamp, guidedCapture: guidedCaptureMetadata())
            }
        }
        logCameraController(now: now, sample: sample, position: position)
    }

}
#endif
