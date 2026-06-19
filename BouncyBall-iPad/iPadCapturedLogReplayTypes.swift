#if !os(visionOS)
import Foundation
import simd

struct iPadCapturedLogVector2: Decodable {
    var x: Float
    var y: Float
}

struct iPadCapturedLogVector3: Decodable {
    var x: Float
    var y: Float
    var z: Float
}

struct iPadCapturedLogRecord: Decodable {
    var kind: String
    var wallTime: TimeInterval?
    var scenario: String?
    var source: String?
    var sequence: UInt64?
    var confidence: Float?
    var rawPoint: iPadCapturedLogVector3?
    var velocity: iPadCapturedLogVector2?
}

struct iPadCapturedReplayFrame {
    var rawPoint: SIMD3<Float>
    var velocity: SIMD2<Float>
    var confidence: Float
    var source: String
    var segment: String
}
#endif
