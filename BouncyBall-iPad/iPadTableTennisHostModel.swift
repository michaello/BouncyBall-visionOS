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

    static var tablePhysicsConfiguration: TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: ballRadius,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: netHeight,
            netHalfWidth: tableWidth * 0.5 + 0.04,
            netHalfThickness: 0.009
        )
    }

    var inputMode: iPadPaddleInputMode = .twoPlayer {
        didSet {
            handleInputModeChanged()
        }
    }
    var status = "Ready"
    var lastContact = "None"
    var bounceCount = 0
    var contactCount = 0
    var leftScore = 0
    var rightScore = 0
    var twoPlayerRallyCount = 0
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
    var guidedCaptureSessionId: String?
    var guidedCapturePhase: GuidedCapturePhase = .idle
    var guidedCaptureStepIndex = 0
    var guidedCaptureStepStartedAt: TimeInterval?
    var guidedCaptureLastResult = "Not analyzed"
    var guidedCaptureRecordedStepCount = 0
    var showBallDebugHUD = true
    var showProjectedTrajectory = true
    var ballDebugPosition = SIMD3<Float>.zero
    var ballDebugVelocity = SIMD3<Float>.zero
    var ballDebugAngularVelocity = SIMD3<Float>.zero
    var ballDebugSpeed: Float = 0
    var ballRadiusScale: Float = 1.0 {
        didSet {
            let clamped = min(max(ballRadiusScale, 0.55), 1.85)
            if clamped != ballRadiusScale {
                ballRadiusScale = clamped
                return
            }
            applyBallDebugConfiguration()
        }
    }
    var hitSpeedScale: Float = 1.0 {
        didSet {
            hitSpeedScale = min(max(hitSpeedScale, 0.55), 1.55)
        }
    }
    var isReplayingRally = false
    var lastRallyLength = 0
    var storedRallyCount = 0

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

        storedRallyCount = rallyStore.recordCount
        cameraInput.onDiagnostics = { [weak self] note in
            guard let self else { return }
            self.trackingLog.appendEvent(mode: self.inputMode.rawValue, kind: "cameraDiagnostics", note: note, guidedCapture: self.guidedCaptureMetadata())
        }
    }

    @ObservationIgnored let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "iPadHost"
    )
    @ObservationIgnored var rootEntity: Entity?
    @ObservationIgnored var cameraEntity: PerspectiveCamera?
    @ObservationIgnored var cameraAzimuth: Float = 0
    @ObservationIgnored var cameraElevation: Float = 0.32
    @ObservationIgnored var cameraOrbitDistance: Float = 3.42
    @ObservationIgnored var lastCameraDragTranslation: CGSize?
    @ObservationIgnored var cameraZoomBaseDistance: Float?
    @ObservationIgnored var ballEntity: ModelEntity?
    @ObservationIgnored var clothBallColliderEntity: Entity?
    @ObservationIgnored var projectedTrajectoryMarkers: [ModelEntity] = []
    @ObservationIgnored var paddleEntity: Entity?
    @ObservationIgnored var opponentPaddleEntity: Entity?
    @ObservationIgnored var phoneClient: BouncyPaddleClient?
    @ObservationIgnored var latestPhoneSample: BouncyPaddleMotionSample?
    @ObservationIgnored var neutralPhoneAttitude: simd_quatf?
    @ObservationIgnored var neutralCameraPoint: SIMD3<Float>?
    @ObservationIgnored var simulation = TableTennisPhysicsController(
        configuration: iPadTableTennisHostModel.tablePhysicsConfiguration,
        position: SIMD3<Float>(0.92, iPadTableTennisHostModel.ballRadius + 0.22, 0),
        velocity: SIMD3<Float>(-1.7, 0.22, 0.05),
        angularVelocity: SIMD3<Float>(-12, 0, 3)
    )
    @ObservationIgnored var timer: Timer?
    @ObservationIgnored var lastPhoneHitTime: TimeInterval = 0
    @ObservationIgnored var lastCameraHitTime: TimeInterval = 0
    @ObservationIgnored var lastManualHitTime: TimeInterval = 0
    @ObservationIgnored var lastLeftSimHitTime: TimeInterval = 0
    @ObservationIgnored var lastRightSimHitTime: TimeInterval = 0
    @ObservationIgnored var twoPlayerServingRight = true
    @ObservationIgnored var leftTwoPlayerAI = TableTennisSimulatedPlayerAIState()
    @ObservationIgnored var rightTwoPlayerAI = TableTennisSimulatedPlayerAIState()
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
    @ObservationIgnored let rallyStore = TableTennisRallyRecordStore()
    @ObservationIgnored var activeRallyShots: [TableTennisRallyShotRecord] = []
    @ObservationIgnored var rallyRecordStartedAt: TimeInterval = 0
    @ObservationIgnored var rallyRecordStartedDate = Date()
    @ObservationIgnored var rallyReplayer: TableTennisRallyReplayer?
    // nil means no verdict (default blue). false paints the projected trajectory red
    @ObservationIgnored var projectedShotSucceeds: Bool?
    @ObservationIgnored var appliedTrajectoryTintSucceeds: Bool?
    @ObservationIgnored var lastShotVerdict: TableTennisRallyPlanner.ReturnableVerdict?

    var activeBallRadius: Float {
        Self.ballRadius * ballRadiusScale
    }

    var activeBallScale: Float {
        activeBallRadius / Self.ballRadius
    }

    var activeTablePhysicsConfiguration: TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: activeBallRadius,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: Self.netHeight,
            netHalfWidth: Self.tableWidth * 0.5 + 0.04,
            netHalfThickness: 0.009
        )
    }
}
#endif
