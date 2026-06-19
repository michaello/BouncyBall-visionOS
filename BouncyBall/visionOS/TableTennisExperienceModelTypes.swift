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

    struct MountedHandPose {
        var position: SIMD3<Float>
        var orientation: simd_quatf
        var palmPosition: SIMD3<Float>
        var debugJoints: [HandSkeleton.JointName: SIMD3<Float>]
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
#endif
