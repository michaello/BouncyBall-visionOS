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
            if let position = joints[jointName] {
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
        if paddleMode != .phoneController {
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
        mountedHandPaddlePosition = nil
        mountedHandPaddleVelocity = .zero
        mountedHandPaddleAngularSpeed = 0
        previousMountedHandPaddlePosition = nil
        lastMountedHandPaddlePosition = nil
        lastMountedHandPaddleOrientation = nil
        lastMountedHandPaddleTime = nil
        mountedHandHitArmedAt = .infinity
        mountedHandPoseCountSinceNeutral = 0
        mountedHandHitArmedLogged = false
    }
}
#endif
