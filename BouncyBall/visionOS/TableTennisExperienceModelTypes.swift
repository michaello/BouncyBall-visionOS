#if os(visionOS)
import ARKit
import Foundation
import simd

extension TableTennisExperienceModel {
    struct PointAnnouncement: Identifiable, Equatable {
        let id = UUID()
        var winnerLabel: String
        var winnerIsLeft: Bool
        var reason: String
        var score: String
    }

    enum BotShotError: String {
        case miss
        case net
        case outLong
        case outWide
    }

    enum RallySide {
        case left
        case right

        var opponent: RallySide {
            self == .left ? .right : .left
        }

        var forwardX: Float {
            self == .left ? 1 : -1
        }

        var label: String {
            self == .left ? "Left" : "Right"
        }
    }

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

    var guidedCaptureSteps: [GuidedCaptureStep] {
        [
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
    }

    struct MountedHandPose {
        var position: SIMD3<Float>
        var orientation: simd_quatf
        var palmPosition: SIMD3<Float>
        var debugJoints: [HandSkeleton.JointName: SIMD3<Float>]
        // faceAxis is the paddle local +Z back axis. faceNormal is local -Z, the striking face used for hits.
        var sideAxis: SIMD3<Float> = SIMD3<Float>(1, 0, 0)
        var fingerAxis: SIMD3<Float> = SIMD3<Float>(0, 1, 0)
        var faceAxis: SIMD3<Float> = SIMD3<Float>(0, 0, 1)
        var faceNormal: SIMD3<Float> = SIMD3<Float>(0, 0, -1)
        var normalContinuityDot: Float? = nil
        var handTracked: Bool? = nil
        var handSampleTime: TimeInterval? = nil
    }

    struct HandPoseStreams {
        var raw: MountedHandPose
        var hit: MountedHandPose
        var render: MountedHandPose
        var rawWorld: MountedHandPose
        var hitPoseIsPredicted: Bool
        var sampleInterval: TimeInterval
        var rawToHitDistance: Float
        var rawToRenderDistance: Float
        var filterAlphaPosition: Float
        var filterAlphaRotation: Float
    }

    struct TableTransformCalibration {
        var worldFromTable = matrix_identity_float4x4
        var tableFromWorld = matrix_identity_float4x4
        var neutralPalmTablePosition: SIMD3<Float>? = nil
        var depthGain: Float = 3.1
        var lateralGain: Float = 2.0
        var upwardGain: Float = 1.35
        var downwardGain: Float = 1.70
        var basePaddlePosition = SIMD3<Float>(-1.18, TableTennisMatchSimulation.tableHeight + 0.36, 0)
        var xClamp = SIMD2<Float>(-1.72, 0.14)
        var yClamp = SIMD2<Float>(TableTennisMatchSimulation.tableHeight + 0.01, TableTennisMatchSimulation.tableHeight + 1.08)
        var zClamp = SIMD2<Float>(
            -TableTennisMatchSimulation.tableWidth * 0.5 - 0.42,
            TableTennisMatchSimulation.tableWidth * 0.5 + 0.42
        )

        mutating func update(worldFromTable transform: simd_float4x4) {
            worldFromTable = transform
            tableFromWorld = simd_inverse(transform)
        }
    }

    struct OneEuroFilter3D {
        var minimumCutoff: Float
        var beta: Float
        var derivativeCutoff: Float = 1.0
        private var previousValue: SIMD3<Float>?
        private var previousDerivative = SIMD3<Float>.zero
        private var lastTime: TimeInterval?
        private(set) var lastAlpha: Float = 1

        init(minimumCutoff: Float, beta: Float, derivativeCutoff: Float = 1.0) {
            self.minimumCutoff = minimumCutoff
            self.beta = beta
            self.derivativeCutoff = derivativeCutoff
        }

        mutating func reset() {
            previousValue = nil
            previousDerivative = .zero
            lastTime = nil
            lastAlpha = 1
        }

        mutating func update(_ value: SIMD3<Float>, timestamp: TimeInterval) -> SIMD3<Float> {
            let dt = max(Float(timestamp - (lastTime ?? timestamp)), 1.0 / 120.0)
            guard let previousValue else {
                self.previousValue = value
                lastTime = timestamp
                lastAlpha = 1
                return value
            }

            let derivative = (value - previousValue) / dt
            let derivativeAlpha = Self.alpha(cutoff: derivativeCutoff, dt: dt)
            let derivativeHat = previousDerivative + (derivative - previousDerivative) * derivativeAlpha
            let cutoff = minimumCutoff + beta * length(derivativeHat)
            let alpha = Self.alpha(cutoff: cutoff, dt: dt)
            let filtered = previousValue + (value - previousValue) * alpha
            self.previousValue = filtered
            previousDerivative = derivativeHat
            lastTime = timestamp
            lastAlpha = alpha
            return filtered
        }

        private static func alpha(cutoff: Float, dt: Float) -> Float {
            let tau = 1.0 / (2.0 * Float.pi * max(cutoff, 0.0001))
            return 1.0 / (1.0 + tau / max(dt, 0.0001))
        }
    }

    struct OneEuroQuaternionFilter {
        var minimumCutoff: Float
        var beta: Float
        private var previousValue: simd_quatf?
        private var lastTime: TimeInterval?
        private(set) var lastAlpha: Float = 1

        init(minimumCutoff: Float, beta: Float) {
            self.minimumCutoff = minimumCutoff
            self.beta = beta
        }

        mutating func reset() {
            previousValue = nil
            lastTime = nil
            lastAlpha = 1
        }

        mutating func update(_ value: simd_quatf, timestamp: TimeInterval) -> simd_quatf {
            let normalizedValue = simd_normalize(value)
            let dt = max(Float(timestamp - (lastTime ?? timestamp)), 1.0 / 120.0)
            guard let previousValue else {
                self.previousValue = normalizedValue
                lastTime = timestamp
                lastAlpha = 1
                return normalizedValue
            }

            let delta = simd_normalize(normalizedValue * previousValue.inverse)
            let rawAngle = 2 * acos(clampFloatStatic(delta.real, -1, 1))
            let shortestAngle = rawAngle > Float.pi ? (Float.pi * 2) - rawAngle : rawAngle
            let angularSpeed = shortestAngle / dt
            let cutoff = minimumCutoff + beta * angularSpeed
            let alpha = Self.alpha(cutoff: cutoff, dt: dt)
            let filtered = simd_normalize(simd_slerp(previousValue, normalizedValue, alpha))
            self.previousValue = filtered
            lastTime = timestamp
            lastAlpha = alpha
            return filtered
        }

        private static func alpha(cutoff: Float, dt: Float) -> Float {
            let tau = 1.0 / (2.0 * Float.pi * max(cutoff, 0.0001))
            return 1.0 / (1.0 + tau / max(dt, 0.0001))
        }
    }

    var tableStrikePaddleScale: Float { 0.48 }
    var immersiveHandPaddleScale: Float { 0.46 }
    var paddleGripCenterLocalY: Float { -0.25 }
    var paddleFaceMountOffset: Float { 0.012 }

    func mountedPaddleCenterFromGrip(
        gripPosition: SIMD3<Float>,
        fingerAxis: SIMD3<Float>,
        faceAxis: SIMD3<Float>,
        scale: Float
    ) -> SIMD3<Float> {
        let bladeOffset = abs(paddleGripCenterLocalY) * scale
        return gripPosition + fingerAxis * bladeOffset + faceAxis * (paddleFaceMountOffset * scale)
    }

    var mountedHandJointNames: [HandSkeleton.JointName] {
        [
            .forearmWrist,
            .thumbKnuckle,
            .thumbIntermediateBase,
            .thumbIntermediateTip,
            .thumbTip,
            .indexFingerMetacarpal,
            .indexFingerKnuckle,
            .indexFingerIntermediateBase,
            .indexFingerIntermediateTip,
            .indexFingerTip,
            .middleFingerMetacarpal,
            .middleFingerKnuckle,
            .middleFingerIntermediateBase,
            .middleFingerIntermediateTip,
            .middleFingerTip,
            .ringFingerMetacarpal,
            .ringFingerKnuckle,
            .ringFingerIntermediateBase,
            .ringFingerIntermediateTip,
            .ringFingerTip,
            .littleFingerMetacarpal,
            .littleFingerKnuckle,
            .littleFingerIntermediateBase,
            .littleFingerIntermediateTip,
            .littleFingerTip
        ]
    }
}

private func clampFloatStatic(_ value: Float, _ lowerBound: Float, _ upperBound: Float) -> Float {
    max(lowerBound, min(value, upperBound))
}
#endif
