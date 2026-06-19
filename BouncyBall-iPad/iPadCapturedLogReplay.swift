#if !os(visionOS)
import Foundation
import SwiftUI
import simd

final class iPadCapturedLogReplay {
    static let shared = iPadCapturedLogReplay()

    let duration: TimeInterval

    private let frames: [iPadCapturedReplayFrame]

    private init() {
        frames = Self.loadFrames()
        duration = max(1.0, TimeInterval(frames.count) / 30.0)
    }

    func sample(at elapsed: TimeInterval, sequence: UInt64) -> iPadCameraHandSample? {
        guard !frames.isEmpty else { return nil }
        let replayTime = elapsed.truncatingRemainder(dividingBy: duration)
        let rawIndex = Int((replayTime / duration) * TimeInterval(frames.count))
        let frame = frames[max(0, min(rawIndex, frames.count - 1))]
        let wrist = SIMD2<Float>(
            clampFloat(frame.rawPoint.x, 0.04, 0.96),
            clampFloat(frame.rawPoint.y, 0.04, 0.96)
        )
        let confidence = max(0.18, min(frame.confidence, 1.0))
        let points = iPadCameraDebugScenario.handPoints(wrist: wrist, twist: 0, confidence: confidence)
        let pointMap = Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0) })
        let index = pointMap["indexMCP"] ?? iPadHandDebugPoint(id: "indexMCP", x: wrist.x + 0.03, y: wrist.y + 0.17, confidence: confidence)
        let middle = pointMap["middleMCP"] ?? iPadHandDebugPoint(id: "middleMCP", x: wrist.x, y: wrist.y + 0.18, confidence: confidence)
        let center = points.reduce(SIMD2<Float>(0, 0)) { partial, point in
            partial + SIMD2<Float>(point.x, point.y)
        } / max(Float(points.count), 1)

        return iPadCameraHandSample(
            sequence: sequence,
            timestamp: Date().timeIntervalSinceReferenceDate,
            centerX: center.x,
            centerY: center.y,
            wristX: wrist.x,
            wristY: wrist.y,
            indexKnuckleX: index.x,
            indexKnuckleY: index.y,
            middleKnuckleX: middle.x,
            middleKnuckleY: middle.y,
            velocityX: frame.velocity.x,
            velocityY: frame.velocity.y,
            confidence: confidence,
            depthMeters: frame.rawPoint.z,
            depthAvailable: true,
            source: frame.source,
            debugPoints: points,
            debugSegment: frame.segment
        )
    }

}
#endif
