#if !os(visionOS)
import Foundation
import simd

final class iPadTrackingLogStore {
    let fileURL: URL

    private let queue = DispatchQueue(label: "BouncyBall.iPad.TrackingLog")
    private let encoder = JSONEncoder()
    private let appStart = Date().timeIntervalSinceReferenceDate

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = documents.appendingPathComponent("TrackingLogs", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yy-MM-dd-HH-mm-ss"
        fileURL = directory.appendingPathComponent("tracking-\(formatter.string(from: Date())).jsonl")
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        NSLog("[BouncyBallTracking] file=%@", fileURL.path)

        append(iPadTrackingLogRecord(
            kind: "sessionStart",
            wallTime: appStart,
            appTime: 0,
            mode: "startup",
            scenario: nil,
            source: nil,
            segment: nil,
            sequence: nil,
            confidence: nil,
            sampleAgeMilliseconds: nil,
            rawPoint: nil,
            limitedPoint: nil,
            filteredPoint: nil,
            neutralPoint: nil,
            targetPaddle: nil,
            renderedPaddle: nil,
            renderedStep: nil,
            ball: nil,
            velocity: nil,
            yaw: nil,
            pitch: nil,
            alpha: nil,
            jump: nil,
            depthDelta: nil,
            hitState: nil,
            note: fileURL.path
        ))
    }

    func appendCameraFrame(_ frame: iPadCameraDebugFrame, mode: String, sampleTimestamp: TimeInterval, guidedCapture: GuidedCaptureTraceMetadata? = nil) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = iPadTrackingLogRecord(
            kind: "cameraFrame",
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            scenario: frame.scenario,
            source: frame.source,
            segment: frame.segment,
            sequence: frame.sequence,
            confidence: frame.confidence,
            sampleAgeMilliseconds: max(0, now - sampleTimestamp) * 1000,
            rawPoint: iPadTrackingLogVector3(frame.rawPoint),
            limitedPoint: iPadTrackingLogVector3(frame.limitedPoint),
            filteredPoint: iPadTrackingLogVector3(frame.filteredPoint),
            neutralPoint: iPadTrackingLogVector3(frame.neutralPoint),
            targetPaddle: iPadTrackingLogVector3(frame.targetPaddle),
            renderedPaddle: iPadTrackingLogVector3(frame.renderedPaddle),
            renderedStep: frame.renderedStep,
            ball: iPadTrackingLogVector3(frame.ball),
            velocity: iPadTrackingLogVector2(frame.velocity),
            yaw: frame.yaw,
            pitch: frame.pitch,
            alpha: frame.alpha,
            jump: frame.jump,
            depthDelta: frame.depthDelta,
            hitState: frame.hitState,
            note: nil
        )
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }

    func appendHit(
        mode: String,
        result: String,
        sample: iPadCameraHandSample,
        velocity: Float,
        verticalSmash: Float,
        strikeScore: Float,
        distance: Float,
        maxDistance: Float,
        guidedCapture: GuidedCaptureTraceMetadata? = nil
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = iPadTrackingLogRecord(
            kind: "cameraHit",
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            scenario: nil,
            source: sample.source,
            segment: sample.debugSegment,
            sequence: sample.sequence,
            confidence: sample.confidence,
            sampleAgeMilliseconds: max(0, now - sample.timestamp) * 1000,
            rawPoint: nil,
            limitedPoint: nil,
            filteredPoint: nil,
            neutralPoint: nil,
            targetPaddle: nil,
            renderedPaddle: nil,
            renderedStep: nil,
            ball: nil,
            velocity: iPadTrackingLogVector2(SIMD2<Float>(sample.velocityX, sample.velocityY)),
            yaw: nil,
            pitch: nil,
            alpha: nil,
            jump: nil,
            depthDelta: nil,
            hitState: result,
            note: String(format: "speed=%.3f vertical=%.3f score=%.3f distance=%.3f maxDistance=%.3f", velocity, verticalSmash, strikeScore, distance, maxDistance)
        )
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }

    func appendEvent(
        mode: String,
        kind: String,
        note: String,
        ballPosition: SIMD3<Float>? = nil,
        guidedCapture: GuidedCaptureTraceMetadata? = nil
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        var record = iPadTrackingLogRecord(
            kind: kind,
            wallTime: now,
            appTime: now - appStart,
            mode: mode,
            scenario: nil,
            source: nil,
            segment: nil,
            sequence: nil,
            confidence: nil,
            sampleAgeMilliseconds: nil,
            rawPoint: nil,
            limitedPoint: nil,
            filteredPoint: nil,
            neutralPoint: nil,
            targetPaddle: nil,
            renderedPaddle: nil,
            renderedStep: nil,
            ball: ballPosition.map(iPadTrackingLogVector3.init),
            velocity: nil,
            yaw: nil,
            pitch: nil,
            alpha: nil,
            jump: nil,
            depthDelta: nil,
            hitState: nil,
            note: note
        )
        record.applyGuidedCapture(guidedCapture)
        append(record)
    }

    private func append(_ record: iPadTrackingLogRecord) {
        queue.async { [fileURL, encoder] in
            do {
                let data = try encoder.encode(record)
                guard let newline = "\n".data(using: .utf8) else { return }
                let handle = try FileHandle(forWritingTo: fileURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.write(contentsOf: newline)
                try handle.close()
            } catch {
                NSLog("[BouncyBallTracking] write failed %@", error.localizedDescription)
            }
        }
    }
}
#endif
