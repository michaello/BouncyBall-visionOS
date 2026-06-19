#if !os(visionOS)
import Foundation
import simd

struct iPadTrackingLogVector2: Encodable {
    var x: Float
    var y: Float

    init(_ value: SIMD2<Float>) {
        x = value.x
        y = value.y
    }
}

struct iPadTrackingLogVector3: Encodable {
    var x: Float
    var y: Float
    var z: Float

    init(_ value: SIMD3<Float>) {
        x = value.x
        y = value.y
        z = value.z
    }
}

struct iPadTrackingLogRecord: Encodable {
    var kind: String
    var wallTime: TimeInterval
    var appTime: TimeInterval
    var mode: String
    var scenario: String?
    var source: String?
    var segment: String?
    var sequence: UInt64?
    var confidence: Float?
    var sampleAgeMilliseconds: Double?
    var rawPoint: iPadTrackingLogVector3?
    var limitedPoint: iPadTrackingLogVector3?
    var filteredPoint: iPadTrackingLogVector3?
    var neutralPoint: iPadTrackingLogVector3?
    var targetPaddle: iPadTrackingLogVector3?
    var renderedPaddle: iPadTrackingLogVector3?
    var renderedStep: Float?
    var ball: iPadTrackingLogVector3?
    var velocity: iPadTrackingLogVector2?
    var yaw: Float?
    var pitch: Float?
    var alpha: Float?
    var jump: Float?
    var depthDelta: Float?
    var hitState: String?
    var note: String?
}
#endif
