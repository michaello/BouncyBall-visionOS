#if !os(visionOS)
import Foundation
import simd

enum GuidedCapturePhase: String, Codable, Equatable {
    case idle
    case ready
    case recording
    case complete
}

struct GuidedCaptureStep: Identifiable, Equatable {
    var id: String
    var name: String
    var instruction: String
    var expectedPrimaryAxis: String
    var expectedDirection: Int
    var expectedBehavior: String
}

struct GuidedCaptureTraceMetadata: Equatable {
    var sessionId: String
    var stepId: String
    var stepName: String
    var phase: String
    var stepIndex: Int
    var stepCount: Int
    var expectedPrimaryAxis: String
    var expectedDirection: Int
    var expectedBehavior: String
    var instructionElapsed: TimeInterval
}

let guidedCaptureSteps: [GuidedCaptureStep] = [
    .init(id: "neutral_hold", name: "Neutral hold", instruction: "Hold your playing hand where the paddle should rest.", expectedPrimaryAxis: "none", expectedDirection: 0, expectedBehavior: "neutral"),
    .init(id: "move_left", name: "Move left", instruction: "Move your hand left, then return to center.", expectedPrimaryAxis: "tableZ", expectedDirection: -1, expectedBehavior: "move"),
    .init(id: "move_right", name: "Move right", instruction: "Move your hand right, then return to center.", expectedPrimaryAxis: "tableZ", expectedDirection: 1, expectedBehavior: "move"),
    .init(id: "move_up", name: "Move up", instruction: "Move your hand upward, then return to center.", expectedPrimaryAxis: "tableY", expectedDirection: 1, expectedBehavior: "move"),
    .init(id: "move_down", name: "Move down", instruction: "Move your hand downward, then return to center.", expectedPrimaryAxis: "tableY", expectedDirection: -1, expectedBehavior: "move"),
    .init(id: "move_forward", name: "Move forward", instruction: "Move your hand toward the table, then return.", expectedPrimaryAxis: "tableX", expectedDirection: 1, expectedBehavior: "move"),
    .init(id: "move_backward", name: "Move backward", instruction: "Move your hand away from the table, then return.", expectedPrimaryAxis: "tableX", expectedDirection: -1, expectedBehavior: "move"),
    .init(id: "pitch_forward", name: "Pitch forward", instruction: "Tilt the paddle face forward.", expectedPrimaryAxis: "pitch", expectedDirection: 1, expectedBehavior: "rotate"),
    .init(id: "pitch_backward", name: "Pitch backward", instruction: "Tilt the paddle face backward.", expectedPrimaryAxis: "pitch", expectedDirection: -1, expectedBehavior: "rotate"),
    .init(id: "roll_clockwise", name: "Roll clockwise", instruction: "Roll your wrist clockwise.", expectedPrimaryAxis: "roll", expectedDirection: 1, expectedBehavior: "rotate"),
    .init(id: "roll_counterclockwise", name: "Roll counter", instruction: "Roll your wrist counterclockwise.", expectedPrimaryAxis: "roll", expectedDirection: -1, expectedBehavior: "rotate"),
    .init(id: "yaw_left", name: "Yaw left", instruction: "Rotate the paddle face left.", expectedPrimaryAxis: "yaw", expectedDirection: -1, expectedBehavior: "rotate"),
    .init(id: "yaw_right", name: "Yaw right", instruction: "Rotate the paddle face right.", expectedPrimaryAxis: "yaw", expectedDirection: 1, expectedBehavior: "rotate"),
    .init(id: "corner_near_left", name: "Near-left corner", instruction: "Move the paddle to the near-left table zone.", expectedPrimaryAxis: "tableCorner", expectedDirection: 0, expectedBehavior: "move"),
    .init(id: "corner_near_right", name: "Near-right corner", instruction: "Move the paddle to the near-right table zone.", expectedPrimaryAxis: "tableCorner", expectedDirection: 0, expectedBehavior: "move"),
    .init(id: "corner_far_left", name: "Far-left corner", instruction: "Move the paddle to the far-left table zone.", expectedPrimaryAxis: "tableCorner", expectedDirection: 0, expectedBehavior: "move"),
    .init(id: "corner_far_right", name: "Far-right corner", instruction: "Move the paddle to the far-right table zone.", expectedPrimaryAxis: "tableCorner", expectedDirection: 0, expectedBehavior: "move"),
    .init(id: "smooth_lateral_sweep", name: "Smooth sweep", instruction: "Sweep smoothly left and right.", expectedPrimaryAxis: "tableZ", expectedDirection: 0, expectedBehavior: "sweep"),
    .init(id: "vertical_smash", name: "Vertical smash", instruction: "Raise your hand and swing down and forward.", expectedPrimaryAxis: "tableY", expectedDirection: -1, expectedBehavior: "smash"),
    .init(id: "slow_ball_cross", name: "Slow ball cross", instruction: "Pass the paddle slowly through the fixed ball.", expectedPrimaryAxis: "none", expectedDirection: 0, expectedBehavior: "crossBall"),
    .init(id: "fast_ball_cross", name: "Fast ball cross", instruction: "Pass the paddle quickly through the fixed ball.", expectedPrimaryAxis: "none", expectedDirection: 0, expectedBehavior: "crossBall"),
    .init(id: "tracking_loss", name: "Tracking loss", instruction: "Briefly hide or rotate your hand edge-on.", expectedPrimaryAxis: "none", expectedDirection: 0, expectedBehavior: "trackingLoss")
]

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
    var guidedSessionId: String? = nil
    var guidedStepId: String? = nil
    var guidedStepName: String? = nil
    var guidedPhase: String? = nil
    var guidedStepIndex: Int? = nil
    var guidedStepCount: Int? = nil
    var guidedExpectedPrimaryAxis: String? = nil
    var guidedExpectedDirection: Int? = nil
    var guidedExpectedBehavior: String? = nil
    var guidedInstructionElapsed: TimeInterval? = nil
}

extension iPadTrackingLogRecord {
    mutating func applyGuidedCapture(_ metadata: GuidedCaptureTraceMetadata?) {
        guard let metadata else { return }
        guidedSessionId = metadata.sessionId
        guidedStepId = metadata.stepId
        guidedStepName = metadata.stepName
        guidedPhase = metadata.phase
        guidedStepIndex = metadata.stepIndex
        guidedStepCount = metadata.stepCount
        guidedExpectedPrimaryAxis = metadata.expectedPrimaryAxis
        guidedExpectedDirection = metadata.expectedDirection
        guidedExpectedBehavior = metadata.expectedBehavior
        guidedInstructionElapsed = metadata.instructionElapsed
    }
}
#endif
