#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func updateHandDebugVisuals(_ joints: [HandSkeleton.JointName: SIMD3<Float>]) {
        for (jointName, marker) in handDebugJointEntities {
            if visualQuality == .diagnostic, let position = joints[jointName] {
                marker.position = position
                marker.isEnabled = true
            } else {
                marker.isEnabled = false
            }
        }
    }

    func clearMountedHandPaddle(resetSelectedHand: Bool = false) {
        handPaddleMounted = false
        resetMountedHandTrackingState(resetSelectedHand: resetSelectedHand)
        if paddleMode == .phoneHeldController {
            phoneHeldReady = false
            phoneHeldStatus = "Missing hand"
            controllerWarning = "Hand tracking unavailable"
        }
        if paddleMode.usesMountedHandInput {
            paddleVisibleTime = 0.45
        } else if paddleMode != .phoneController {
            paddleProxyEntity?.isEnabled = false
            leftIdlePaddleEntity?.isEnabled = true
            rightIdlePaddleEntity?.isEnabled = true
        }
    }

    func resetMountedHandTrackingState(resetSelectedHand: Bool) {
        if resetSelectedHand {
            activeMountedHandChirality = nil
            activeMountedHandSelectedTime = nil
        }
        mountedHandNeutralPalmPosition = nil
        tableTransformCalibration.neutralPalmTablePosition = nil
        mountedHandRenderPositionFilter.reset()
        mountedHandRenderOrientationFilter.reset()
        mountedHandPaddlePosition = nil
        mountedHandPaddleFaceNormal = SIMD3<Float>(0, 0, -1)
        mountedHandPaddleVelocity = .zero
        mountedHandPaddleAngularSpeed = 0
        mountedHandHitObbHalfExtents = .zero
        previousMountedHandPaddlePosition = nil
        previousMountedHandPaddleOrientation = nil
        lastMountedHandHitTestBallPosition = nil
        lastMountedHandPaddlePosition = nil
        lastMountedHandPaddleOrientation = nil
        lastMountedHandWorldFaceNormal = nil
        lastMountedHandTableFaceNormal = nil
        lastMountedHandNormalContinuityDot = nil
        lastMountedHandPaddleTime = nil
        mountedHandHitArmedAt = .infinity
        mountedHandPoseCountSinceNeutral = 0
        mountedHandHitArmedLogged = false
    }
}
#endif
