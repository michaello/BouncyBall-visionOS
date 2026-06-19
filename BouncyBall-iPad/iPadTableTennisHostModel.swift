#if !os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import os
import simd

@Observable
final class iPadTableTennisHostModel {
    static let tableLength: Float = 2.74
    static let tableWidth: Float = 1.525
    static let tableThickness: Float = 0.045
    static let netHeight: Float = 0.1525
    static let ballRadius: Float = 0.04
    static let fixedTimeStep: Float = 1.0 / 120.0

    var inputMode: iPadPaddleInputMode = .cameraHand {
        didSet {
            handleInputModeChanged()
        }
    }
    var status = "Ready"
    var lastContact = "None"
    var bounceCount = 0
    var contactCount = 0
    var paused = false
    var controllerStatus: BouncyPaddleConnectionStatus = .idle
    var controllerDeviceName = "No iPhone"
    var controllerSampleRate: Double = 0
    var controllerLatencyMilliseconds: Double?
    var controllerSampleAgeMilliseconds: Double?
    var controllerCalibrated = false
    var controllerWarning: String?
    var handConfidence: Float = 0
    var handDepthAvailable = false
    var handSampleAgeMilliseconds: Double?
    var debugScenario: iPadCameraDebugScenario = .vertical {
        didSet {
            resetDebugReplay()
        }
    }
    var debugReplayRunning = true
    var debugFrame: iPadCameraDebugFrame?
    var lastCameraHitResult = "none"

    let cameraInput = iPadCameraHandInputModel()

    init() {
        let environmentScenario = ProcessInfo.processInfo.environment["BOUNCY_DEBUG_SCENARIO"]
        let argumentScenario = ProcessInfo.processInfo.arguments
            .dropFirst()
            .compactMap { argument -> String? in
                guard argument.hasPrefix("debug-scenario=") else { return nil }
                return String(argument.dropFirst("debug-scenario=".count))
            }
            .first
        let environmentInputMode = ProcessInfo.processInfo.environment["BOUNCY_INPUT_MODE"]
        let argumentInputMode = ProcessInfo.processInfo.arguments
            .dropFirst()
            .compactMap { argument -> String? in
                guard argument.hasPrefix("input-mode=") else { return nil }
                return String(argument.dropFirst("input-mode=".count))
            }
            .first
        if let requested = environmentInputMode ?? argumentInputMode,
           let mode = iPadPaddleInputMode.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(requested) == .orderedSame }) {
            inputMode = mode
        } else if environmentScenario != nil || argumentScenario != nil {
            inputMode = .debug
        }

        if let requested = environmentScenario ?? argumentScenario,
           let scenario = iPadCameraDebugScenario.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(requested) == .orderedSame }) {
            debugScenario = scenario
        }

        cameraInput.onDiagnostics = { [weak self] note in
            guard let self else { return }
            self.trackingLog.appendEvent(mode: self.inputMode.rawValue, kind: "cameraDiagnostics", note: note)
        }
    }

    @ObservationIgnored let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "iPadHost"
    )
    @ObservationIgnored var rootEntity: Entity?
    @ObservationIgnored var ballEntity: ModelEntity?
    @ObservationIgnored var paddleEntity: Entity?
    @ObservationIgnored var phoneClient: BouncyPaddleClient?
    @ObservationIgnored var latestPhoneSample: BouncyPaddleMotionSample?
    @ObservationIgnored var neutralPhoneAttitude: simd_quatf?
    @ObservationIgnored var neutralCameraPoint: SIMD3<Float>?
    @ObservationIgnored var simulation = TableTennisPhysicsController(
        configuration: .tableTennis(radius: iPadTableTennisHostModel.ballRadius, hasWalls: false, wallHalfExtent: 1.6),
        position: SIMD3<Float>(0.92, iPadTableTennisHostModel.ballRadius + 0.22, 0),
        velocity: SIMD3<Float>(-1.7, 0.22, 0.05),
        angularVelocity: SIMD3<Float>(-12, 0, 3)
    )
    @ObservationIgnored var timer: Timer?
    @ObservationIgnored var lastPhoneHitTime: TimeInterval = 0
    @ObservationIgnored var lastCameraHitTime: TimeInterval = 0
    @ObservationIgnored var lastManualHitTime: TimeInterval = 0
    @ObservationIgnored var latestCameraControlSample: iPadCameraHandSample?
    @ObservationIgnored var lastProcessedCameraSequence: UInt64?
    @ObservationIgnored var cameraPaddleTargetPosition: SIMD3<Float>?
    @ObservationIgnored var cameraPaddleTargetOrientation: simd_quatf?
    @ObservationIgnored var cameraFilter = iPadCameraPaddleFilter()
    @ObservationIgnored var cameraDepthControlDelta: Float = 0
    @ObservationIgnored var debugReplayElapsed: TimeInterval = 0
    @ObservationIgnored var debugReplaySequence: UInt64 = 1
    @ObservationIgnored var lastDebugReplayLogTime: TimeInterval = 0
    @ObservationIgnored var nextLatencyProbeSequence: UInt64 = 1
    @ObservationIgnored var pendingLatencyProbes: [UInt64: TimeInterval] = [:]
    @ObservationIgnored var lastLatencyProbeTime: TimeInterval = 0
    @ObservationIgnored var lastCameraControllerLogTime: TimeInterval = 0
    @ObservationIgnored var lastCameraHitDecisionLogTime: TimeInterval = 0
    @ObservationIgnored var lastCameraUIStateUpdateTime: TimeInterval = 0
    @ObservationIgnored let trackingLog = iPadTrackingLogStore()
}
#endif
