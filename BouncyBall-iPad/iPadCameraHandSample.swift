#if !os(visionOS)
import Foundation

struct iPadHandDebugPoint: Equatable, Identifiable, Sendable {
    var id: String
    var x: Float
    var y: Float
    var confidence: Float
}

struct iPadCameraHandSample: Equatable, Sendable {
    var sequence: UInt64
    var timestamp: TimeInterval
    var centerX: Float
    var centerY: Float
    var wristX: Float
    var wristY: Float
    var indexKnuckleX: Float
    var indexKnuckleY: Float
    var middleKnuckleX: Float
    var middleKnuckleY: Float
    var velocityX: Float
    var velocityY: Float
    var confidence: Float
    var depthMeters: Float?
    var depthAvailable: Bool
    var source: String
    var debugPoints: [iPadHandDebugPoint] = []
    var debugSegment: String? = nil
}
#endif
