#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func setupScene(in content: RealityViewContent) {
        rootEntity?.removeFromParent()
        handDebugJointEntities.removeAll()
        let root = Entity()
        root.name = "Table Tennis Scene Root"
        root.scale = SIMD3<Float>(repeating: displayScale)
        root.position = displayOffset
        root.orientation = displayRotation

        buildTable(into: root)
        buildBall(into: root)
        buildPaddleProxy(into: root)
        buildHandDebugVisuals(into: root)
        buildTrajectoryMarkers(into: root)

        rootEntity = root
        content.add(root)
        resetBall()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--sim-hand") {
            setSimulatedHandInputEnabled(true)
        }
        if ProcessInfo.processInfo.arguments.contains("--sim-hand-swing") {
            triggerSimulatedHandSwing()
        }
        #endif
        if ProcessInfo.processInfo.arguments.contains("--replay-hand-trace") ||
            ProcessInfo.processInfo.environment["BOUNCYBALL_REPLAY_HAND_TRACE"] == "1" {
            loadLatestHandTraceReplay()
        }
        logRally("scene_setup auto=\(autoRally) proficiency=\(botProficiency.rawValue) mode=\(paddleMode.rawValue)")
        startTimer()
    }

    func setupHandInputScene(in content: RealityViewContent) {
        immersiveHandRootEntity?.removeFromParent()
        immersiveHandDebugJointEntities.removeAll()

        let root = Entity()
        root.name = "Hand Mounted Paddle Root"

        let paddle = TableTennisPaddleFactory.makePaddle(
            name: "Immersive Hand Paddle",
            frontColor: UIColor(red: 1.0, green: 0.20, blue: 0.04, alpha: 1),
            backColor: UIColor(red: 0.08, green: 0.025, blue: 0.018, alpha: 1),
            accentColor: UIColor(red: 1.0, green: 0.48, blue: 0.10, alpha: 1),
            enablesManipulation: false
        )
        paddle.scale = SIMD3<Float>(repeating: 0.46)
        paddle.isEnabled = false
        immersiveHandPaddleEntity = paddle
        root.addChild(paddle)

        immersiveHandRootEntity = root
        content.add(root)
        appendHandTraceEvent(kind: "handInputVisualsReady", status: "Immersive paddle ready", note: nil)
    }

    func applySceneSettings() {
        for marker in trajectoryMarkers {
            marker.isEnabled = showTrajectory
        }
    }

    func setPaddleMode(_ mode: TableTennisPaddleMode) {
        paddleMode = mode
        switch mode {
        case .autoRally:
            autoRally = true
            controllerEnabled = false
            clearMountedHandPaddle(resetSelectedHand: true)
        case .handController, .manualHit, .manipulate:
            autoRally = false
            controllerEnabled = false
            autoRestartAt = nil
            if paused && !manualPause {
                paused = false
            }
        case .phoneController:
            autoRally = false
            controllerEnabled = true
            autoRestartAt = nil
            clearMountedHandPaddle(resetSelectedHand: true)
            if paused && !manualPause {
                paused = false
            }
        }
        applySceneSettings()
    }
}
#endif
