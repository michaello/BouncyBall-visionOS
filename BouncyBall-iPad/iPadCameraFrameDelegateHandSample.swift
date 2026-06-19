#if !os(visionOS)
import Foundation
import Vision
import simd

extension iPadCameraFrameDelegate {
    func makeHandSample(timestamp: TimeInterval) -> iPadCameraHandSample? {
        guard let observation = request.results?.first else { return nil }
        let points = trackedJoints.compactMap { recognizedPoint($0, in: observation, minimumConfidence: 0.08) }
        guard points.count >= 2 else { return nil }
        let debugPoints = trackedJoints.compactMap { joint -> iPadHandDebugPoint? in
            guard let point = recognizedPoint(joint, in: observation, minimumConfidence: 0.04) else { return nil }
            return iPadHandDebugPoint(
                id: Self.jointLabel(joint),
                x: Float(point.location.x),
                y: Float(point.location.y),
                confidence: Float(point.confidence)
            )
        }

        let totalWeight = max(0.001, points.reduce(CGFloat(0)) { $0 + CGFloat($1.confidence) })
        let centerX = Float(points.reduce(CGFloat(0)) { $0 + $1.location.x * CGFloat($1.confidence) } / totalWeight)
        let centerY = Float(points.reduce(CGFloat(0)) { $0 + $1.location.y * CGFloat($1.confidence) } / totalWeight)
        let averageConfidence = points.reduce(Float(0)) { $0 + Float($1.confidence) } / Float(points.count)
        let confidence = min(1, averageConfidence * min(1, Float(points.count) / 5))
        guard confidence >= 0.18 else { return nil }
        let fallbackPoint = points.max { $0.confidence < $1.confidence } ?? points[0]
        let wrist = recognizedPoint(.wrist, in: observation, minimumConfidence: 0.04) ?? fallbackPoint
        let indexKnuckle = recognizedPoint(.indexMCP, in: observation, minimumConfidence: 0.04)
            ?? recognizedPoint(.indexPIP, in: observation, minimumConfidence: 0.04)
            ?? fallbackPoint
        let middleKnuckle = recognizedPoint(.middleMCP, in: observation, minimumConfidence: 0.04)
            ?? recognizedPoint(.middlePIP, in: observation, minimumConfidence: 0.04)
            ?? fallbackPoint
        let dt = max(Float(timestamp - (lastTimestamp ?? timestamp)), 0.001)
        let handTrackingPoint = SIMD2<Float>(Float(wrist.location.x), Float(wrist.location.y))
        let trackingPoint = handTrackingPoint
        let previousPoint = lastPoint ?? trackingPoint
        let velocity = (trackingPoint - previousPoint) / dt
        lastPoint = trackingPoint
        lastTimestamp = timestamp
        sequence += 1

        let measuredDepth = depthMeters(at: trackingPoint)
        let depth = measuredDepth ?? estimatedDepthMeters(from: debugPoints)
        return iPadCameraHandSample(
            sequence: sequence,
            timestamp: Date().timeIntervalSinceReferenceDate,
            centerX: centerX,
            centerY: centerY,
            wristX: trackingPoint.x,
            wristY: trackingPoint.y,
            indexKnuckleX: Float(indexKnuckle.location.x),
            indexKnuckleY: Float(indexKnuckle.location.y),
            middleKnuckleX: Float(middleKnuckle.location.x),
            middleKnuckleY: Float(middleKnuckle.location.y),
            velocityX: velocity.x,
            velocityY: velocity.y,
            confidence: Float(confidence),
            depthMeters: depth,
            depthAvailable: depth != nil,
            source: "Hand",
            debugPoints: debugPoints
        )
    }

    func estimatedDepthMeters(from points: [iPadHandDebugPoint]) -> Float? {
        let confidentPoints = points.filter { $0.confidence >= 0.10 }
        guard confidentPoints.count >= 6 else { return nil }
        let minX = confidentPoints.map(\.x).min() ?? 0
        let maxX = confidentPoints.map(\.x).max() ?? 0
        let minY = confidentPoints.map(\.y).min() ?? 0
        let maxY = confidentPoints.map(\.y).max() ?? 0
        let span = max(maxX - minX, maxY - minY)
        guard span > 0.04 else { return nil }
        return clampFloat(0.18 / span, 0.30, 1.65)
    }
}
#endif
