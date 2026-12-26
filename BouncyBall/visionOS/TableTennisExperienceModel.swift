#if os(visionOS)
import SwiftUI
import RealityKit
import BouncyBallCore
import TableTennisPresentation
import Combine
import ARKit
import UIKit
import os
import simd

@MainActor
@Observable
final class TableTennisExperienceModel {
    private static let launchesAutoRally = ProcessInfo.processInfo.environment["BOUNCYBALL_AUTORALLY"] == "1"
    static let launchGameMode = ProcessInfo.processInfo.arguments
        .dropFirst()
        .compactMap { argument -> TableTennisGameMode? in
            let prefixes = ["game-mode=", "--game-mode="]
            guard let prefix = prefixes.first(where: argument.hasPrefix) else { return nil }
            let rawValue = String(argument.dropFirst(prefix.count))
            return TableTennisGameMode.allCases.first {
                $0.rawValue.caseInsensitiveCompare(rawValue) == .orderedSame
            }
        }
        .first
    static let launchesGameplayProofTour = ProcessInfo.processInfo.arguments.contains("--gameplay-proof-tour")
    static let gameplayProofTourDwellNanoseconds: UInt64 = 5_000_000_000
    static let launchesVisualProof = ProcessInfo.processInfo.arguments.contains("--visual-proof") ||
        ProcessInfo.processInfo.environment["BOUNCYBALL_VISUAL_PROOF"] == "1"
    static let launchesPhoneHeldProof = ProcessInfo.processInfo.arguments.contains("--phone-held-proof") ||
        ProcessInfo.processInfo.environment["BOUNCYBALL_PHONE_HELD_PROOF"] == "1"
    static let runsValidationSuite = ProcessInfo.processInfo.arguments.contains("--validation-suite") ||
        ProcessInfo.processInfo.environment["BOUNCYBALL_VALIDATION_SUITE"] == "1"
    static let recordsHandTrace = TableTennisExperienceModel.runsValidationSuite ||
        TableTennisExperienceModel.launchesVisualProof ||
        TableTennisExperienceModel.launchesPhoneHeldProof ||
        ProcessInfo.processInfo.environment["BOUNCYBALL_RECORD_HAND_TRACE"] == "1"
    static let autoOpensHandInputSpace = TableTennisExperienceModel.launchesVisualProof ||
        TableTennisExperienceModel.launchesPhoneHeldProof ||
        ProcessInfo.processInfo.environment["BOUNCYBALL_AUTO_OPEN_HAND_INPUT"] == "1"

    var selectedTab: TableTennisControlTab = (TableTennisExperienceModel.launchesVisualProof || TableTennisExperienceModel.runsValidationSuite) ? .diagnostics : .match
    var paddleMode: TableTennisPaddleMode = TableTennisExperienceModel.launchesAutoRally ? .autoRally : .handController
    var botProficiency: BotProficiency = .intermediate
    var showDiagnostics = false
    var dropClearance: Float = 0.305
    var dropSurface: TableTennisDropSurface = .table
    var hitSpeed: Float = 3.2
    var hitLift: Float = 0.48
    var sideSpin: Float = 8
    var topSpin: Float = 34
    var autoRally = TableTennisExperienceModel.launchesAutoRally {
        didSet {
            handleAutoRallyToggle()
        }
    }
    var paused = false
    var gameReplayActive = false
    var gameReplayPlaying = false
    var gameReplayPosition: Double = 0
    var gameReplayDuration: Double = 0
    var gameReplayRate: Double = 1
    var gameReplayFrame: TableTennisGameReplayFrame?
    var gameReplaySummaries: [TableTennisGameReplaySummary] = []
    var selectedGameReplayID: UUID?
    var gameReplayStatus = "Recording current game"
    var showTrajectory = false
    var showProjectedTrajectory = false
    var showBallDebugHUD = false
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
    var ballDebugPosition = SIMD3<Float>.zero
    var ballDebugVelocity = SIMD3<Float>.zero
    var ballDebugAngularVelocity = SIMD3<Float>.zero
    var ballDebugSpeed: Float = 0
    var visualQuality: TableTennisVisualQuality = (TableTennisExperienceModel.launchesVisualProof || TableTennisExperienceModel.runsValidationSuite) ? .diagnostic : .balanced {
        didSet {
            guard visualQuality != oldValue else { return }
            rebuildVisualOnlyEntities()
        }
    }
    var visualFeatureStatus = "Visual features initializing"
    var visualShadowStatus = "Fallback shadows pending"
    var visualNativeShadowStatus = "Native soft shadows unavailable"
    var visualAssetStatus = "Procedural table fallback"
    var visualLightmapStatus = "Lightmaps unavailable"
    var visualProjectionStatus = "Training projections disabled"
    var visualPhysicalLightingStatus = "Physical space lighting unavailable"
    var visualLodStatus = "Full procedural detail"
    var visualThermalStatus = "Thermal state unknown"
    var showProceduralTableVisual = false {
        didSet {
            applyTableVisualSelection()
        }
    }
    var handInputSpaceOpen = false
    var handTrackingStatus = "Off"
    var handTrackingSourceLabel = "Off"
    var handPaddleMounted = false
    var simulatedHandInputEnabled = false
    // test seam: the simulated hand swings at every incoming ball so a full
    // hand-match rally can run unattended in the simulator
    var simulatedHandAutoRally = false
    var bounceCount = 0
    var contactCount = 0
    var lastContact = "None"
    var lastApex: Float = 0
    var peakHeights: [Float] = []
    var leftScore = 0
    var rightScore = 0
    var rallyShotCount = 0
    var rallyStatus = "Ready"
    var pointAnnouncement: PointAnnouncement?
    var controllerStatus: BouncyPaddleConnectionStatus = .idle
    var controllerDeviceName = "No iPhone"
    var controllerSampleRate: Double = 0
    var controllerBatteryState: String?
    var controllerCalibrated = false
    var controllerEnabled = false
    var controllerWarning: String?
    var lastControllerSampleAgeMilliseconds: Double?
    var controllerLatencyMilliseconds: Double?
    var lastControllerSequence: UInt64 = 0
    var phoneHeldStatus = "Missing phone"
    var phoneHeldReady = false
    var phoneHeldSampleAgeMilliseconds: Double?
    var phoneHeldSwingScore: Float = 0
    var phoneHeldLastHitDistance: Float?
    var handTraceFileName = ""
    var handTraceSampleCount = 0
    var handTraceEventCount = 0
    var handTraceRecordingEnabled = TableTennisExperienceModel.recordsHandTrace {
        didSet {
            handTraceReplayStatus = handTraceRecordingEnabled
                ? "Writing \(handTraceStore.fileURL.lastPathComponent)"
                : "Recording off"
        }
    }
    var handTraceReplayEnabled = false
    var handTraceReplayStatus = "Not loaded"
    var handTraceReplayFrameCount = 0
    var guidedCaptureSessionId: String?
    var guidedCapturePhase: GuidedCapturePhase = .idle
    var guidedCaptureStepIndex = 0
    var guidedCaptureStepStartedAt: TimeInterval?
    var guidedCaptureLastResult = "Not analyzed"
    var guidedCaptureRecordedStepCount = 0
    var latestSnapshot: TableTennisSnapshot?
    let gameplay = TableTennisGameplayCoordinator(
        mode: TableTennisExperienceModel.launchGameMode ?? .arcadeMatch
    )

    var handAssist = PaddleAssist.standard
    let displayScale: Float = 0.42
    let displayOffset = SIMD3<Float>(0, -0.50, 0)
    let displayRotation = simd_quatf(angle: Float.pi / 2 + 0.32, axis: SIMD3<Float>(0, 1, 0))
    let fixedTimeStep: Float = 1.0 / 120.0
    var simulation = TableTennisMatchSimulation()
    @ObservationIgnored var presentationRenderer: TableTennisSceneRenderer?
    @ObservationIgnored var gameplayDeadBallReported = false
    @ObservationIgnored var nextGameplayFeedAt: TimeInterval?
    var rootEntity: Entity?
    var ballEntity: ModelEntity?
    var clothBallColliderEntity: Entity?
    var paddleProxyEntity: Entity?
    var leftIdlePaddleEntity: Entity?
    var rightIdlePaddleEntity: Entity?
    var scoreboardAttachmentAnchorEntity: Entity?
    var pointAnnouncementAttachmentAnchorEntity: Entity?
    var trainingCueAttachmentAnchorEntity: Entity?
    var immersiveHandRootEntity: Entity?
    var immersiveHandPaddleEntity: Entity?
    var handDebugJointEntities: [HandSkeleton.JointName: ModelEntity] = [:]
    var immersiveHandDebugJointEntities: [HandSkeleton.JointName: ModelEntity] = [:]
    var trajectoryMarkers: [ModelEntity] = []
    var trajectorySamples: [SIMD3<Float>] = []
    var projectedTrajectoryMarkers: [ModelEntity] = []
    var updateSubscription: Cancellable?
    var trajectoryFrameCounter = 0
    @ObservationIgnored var visualRootEntity: Entity?
    @ObservationIgnored var visualLightingRootEntity: Entity?
    @ObservationIgnored var courtShadows: CourtShadows?
    @ObservationIgnored var visualTrainingProjectionRootEntity: Entity?
    @ObservationIgnored var visualAmbientLightEntity: Entity?
    @ObservationIgnored var authoredTableVisualRootEntity: Entity?
    @ObservationIgnored var proceduralTableVisualRootEntity: Entity?
    var authoredTableVisualLoaded = false
    @ObservationIgnored var authoredTableLoadError: String?
    var realityKit27VisualAPIsAvailable = false
    @ObservationIgnored var nativeSoftShadowsActive = false
    @ObservationIgnored var nativeProjectiveTrainingLightActive = false
    @ObservationIgnored var nativePhysicalLightingActive = false
    @ObservationIgnored var generatedAmbientLightActive = false
    @ObservationIgnored var nativeLightmapAPIsAvailable = false
    @ObservationIgnored var visualKeyLightEntity: Entity?
    @ObservationIgnored var visualProjectorEntity: Entity?
    @ObservationIgnored var netImpactFlashEntity: ModelEntity?
    @ObservationIgnored var visualThermalObserver: NSObjectProtocol?
    @ObservationIgnored var visualThermalQualityLimited = false
    var spatialAudioStatus = "Audio initializing"
    @ObservationIgnored var paddleHitAudioResource: AudioBufferResource?
    @ObservationIgnored var tableBounceAudioResource: AudioBufferResource?
    @ObservationIgnored var netHitAudioResource: AudioBufferResource?
    @ObservationIgnored var lastContactAudioTimes: [String: TimeInterval] = [:]
    var objectTrackingStatus = "Object tracking not started"
    @ObservationIgnored var objectTrackingTask: Task<Void, Never>?
    @ObservationIgnored var objectTrackingSession = ARKitSession()
    @ObservationIgnored var trackedPaddleMetricTransform: simd_float4x4?
    @ObservationIgnored var trackedPaddleRenderedTransform: simd_float4x4?
    @ObservationIgnored var decorativeDetailEntities: [Entity] = []
    @ObservationIgnored var lastAppliedVisualQuality: TableTennisVisualQuality?
    @ObservationIgnored var lastAppliedThermalQualityLimited: Bool?
    @ObservationIgnored var lastAppliedShowTrajectory: Bool?
    @ObservationIgnored var lastAppliedTrajectoryMarkerCount = -1
    @ObservationIgnored var lastAppliedShowProjectedTrajectory: Bool?
    @ObservationIgnored var lastAppliedProjectedTrajectoryMarkerCount = -1
    @ObservationIgnored var lastSimulationUiPublishTime: TimeInterval = 0
    @ObservationIgnored var lastPublishedBounceCount = -1
    @ObservationIgnored var lastPublishedContactCount = -1
    @ObservationIgnored var netFlashAlphaBucket = -1
    var netImpactFlashRemaining: Float = 0
    var paddleVisibleTime: Float = 0
    var lastAutoHitTime: TimeInterval = 0
    let rallyLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "AutoRally"
    )
    let phoneLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "PhonePaddle"
    )
    @ObservationIgnored var handTrackingSession = ARKitSession()
    @ObservationIgnored var handTrackingProvider = HandTrackingProvider()
    @ObservationIgnored var handTrackingTask: Task<Void, Never>?
    @ObservationIgnored var handTrackingSessionEventsTask: Task<Void, Never>?
    @ObservationIgnored var activeMountedHandChirality: HandAnchor.Chirality?
    @ObservationIgnored var activeMountedHandSelectedTime: TimeInterval?
    @ObservationIgnored var tableTransformCalibration = TableTransformCalibration()
    @ObservationIgnored var mountedHandNeutralPalmPosition: SIMD3<Float>?
    @ObservationIgnored var mountedHandRenderPositionFilter = OneEuroFilter3D(minimumCutoff: 2.4, beta: 0.32)
    @ObservationIgnored var mountedHandRenderOrientationFilter = OneEuroQuaternionFilter(minimumCutoff: 2.0, beta: 0.18)
    var mountedHandPaddlePosition: SIMD3<Float>?
    var mountedHandPaddleOrientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    // Table-space striking normal. Raw world-space continuity uses lastMountedHandWorldFaceNormal.
    var mountedHandPaddleFaceNormal = SIMD3<Float>(0, 0, -1)
    var mountedHandPaddleVelocity = SIMD3<Float>.zero
    var mountedHandPaddleAngularSpeed: Float = 0
    var mountedHandHitObbHalfExtents = SIMD3<Float>.zero
    var previousMountedHandPaddlePosition: SIMD3<Float>?
    var previousMountedHandPaddleOrientation: simd_quatf?
    var lastMountedHandHitTestBallPosition: SIMD3<Float>?
    var lastMountedHandPaddlePosition: SIMD3<Float>?
    var lastMountedHandPaddleOrientation: simd_quatf?
    var lastMountedHandWorldFaceNormal: SIMD3<Float>?
    var lastMountedHandTableFaceNormal: SIMD3<Float>?
    var lastMountedHandNormalContinuityDot: Float?
    var lastMountedHandPaddleTime: TimeInterval?
    var lastMountedHandHitTime: TimeInterval = 0
    var lastHandPracticeRefillTime: TimeInterval = 0
    var lastMountedHandPoseLogTime: TimeInterval = 0
    var mountedHandHitArmedAt: TimeInterval = .infinity
    var mountedHandPoseCountSinceNeutral = 0
    var mountedHandHitArmedLogged = false
    var lastHandHitRejectLogTime: TimeInterval = 0
    var simulatedHandPhaseStart: TimeInterval?
    var simulatedHandSwingStart: TimeInterval?
    @ObservationIgnored var simulatedStrokePlan: SimulatedStrokePlan?
    struct PendingServeStrike {
        var side: RallySide
        var velocity: SIMD3<Float>
        var spin: SIMD3<Float>
        var plan: TableTennisShotPlan?
        var strikeAt: TimeInterval
    }
    var pendingServeStrike: PendingServeStrike?
    var projectedShotReceiver: RallySide?
    var projectedShotSucceeds: Bool?
    var appliedProjectedTintSucceeds: Bool?
    var pendingBotShotError: BotShotError?
    var pendingBotShotErrorSide: RallySide?
    var autoRandom = SystemRandomNumberGenerator()
    @ObservationIgnored var leftSimulatedPlayerAI = TableTennisSimulatedPlayerAIState()
    @ObservationIgnored var rightSimulatedPlayerAI = TableTennisSimulatedPlayerAIState()
    var lastAutoHitter: RallySide?
    var expectedLandingSide: RallySide?
    var receiverReadySide: RallySide?
    var serveNeedsOwnBounce = false
    var nextAutoServer: RallySide = .left
    var autoRestartAt: TimeInterval?
    var manualPause = false
    var crossedNetSinceHit = false
    var clearedNetSinceHit = false
    var netTouchedSinceHit = false
    var currentHitIsServe = false
    @ObservationIgnored var phoneClient: BouncyPaddleClient?
    var latestPhoneSample: BouncyPaddleMotionSample?
    var neutralPhoneAttitude: simd_quatf?
    var neutralPhoneGravity: SIMD3<Float>?
    var phoneMotionRunning = false
    var lastPhoneHitTime: TimeInterval = 0
    var lastPhoneHeldHitTime: TimeInterval = 0
    var nextLatencyProbeSequence: UInt64 = 1
    var pendingLatencyProbes: [UInt64: TimeInterval] = [:]
    var lastLatencyProbeTime: TimeInterval = 0
    var lastPhonePoseLogTime: TimeInterval = 0
    var lastPhoneHeldPoseLogTime: TimeInterval = 0
    @ObservationIgnored let handTraceStore = VisionHandTraceStore()
    @ObservationIgnored let rallyStore = TableTennisRallyRecordStore()
    @ObservationIgnored var rallyReplayer: TableTennisRallyReplayer?
    @ObservationIgnored let gameReplayStore = TableTennisGameReplayStore()
    @ObservationIgnored var gameReplayRecorder = TableTennisGameReplayRecorder()
    @ObservationIgnored var gameReplayPlayer: TableTennisGameReplayPlayer?
    @ObservationIgnored var gameReplayRecordingElapsed: Double = 0
    @ObservationIgnored var gameReplayLastSavedAt: Double = 0
    @ObservationIgnored var gameReplayWasPlayingBeforeScrub = false
    @ObservationIgnored var gameReplayLivePointAnnouncement: PointAnnouncement?
    @ObservationIgnored var gameReplayLiveNetImpactFlashRemaining: Float = 0
    @ObservationIgnored var autoReplayChecked = false
    @ObservationIgnored var autoReplayAt: TimeInterval?
    @ObservationIgnored var handTraceSequence: UInt64 = 0
    @ObservationIgnored var handTraceWrittenSampleCount = 0
    @ObservationIgnored var handTraceWrittenEventCount = 0
    @ObservationIgnored var lastHandTraceEventTime: TimeInterval = 0
    @ObservationIgnored var handTraceReplayFrames: [VisionHandTraceReplayFrame] = []
    @ObservationIgnored var handTraceReplayStartTime: TimeInterval?
    @ObservationIgnored var handTraceReplayIndex = 0
    @ObservationIgnored var validationTask: Task<Void, Never>?
    @ObservationIgnored var validationNaturalContactPending = false
    @ObservationIgnored var validationNaturalContactObserved = false
    @ObservationIgnored var gameplayProofTourTask: Task<Void, Never>?
    @ObservationIgnored var gameplayProofTourNextIndex = 0
    @ObservationIgnored var gameplayProofTourGeneration: UInt64 = 0
    @ObservationIgnored var didApplyLaunchGameMode = false

    var activeBallRadius: Float {
        TableTennisMatchSimulation.ballRadius * ballRadiusScale
    }

    var activeBallScale: Float {
        activeBallRadius / TableTennisMatchSimulation.ballRadius
    }

    init() {
        handTraceFileName = handTraceStore.fileURL.lastPathComponent
        handTraceReplayStatus = handTraceRecordingEnabled
            ? "Writing \(handTraceStore.fileURL.lastPathComponent)"
            : "Recording off"
        gameReplayStore.recoverInterrupted()
        gameReplaySummaries = gameReplayStore.loadSummaries()
        beginGameReplayRecording()
        applySimulatorLaunchOverrides()
    }

    var displayedLeftScore: Int {
        gameReplayFrame?.leftScore ?? leftScore
    }

    var displayedRightScore: Int {
        gameReplayFrame?.rightScore ?? rightScore
    }

    var displayedRallyStatus: String {
        gameReplayFrame?.rallyStatus ?? rallyStatus
    }

    var displayedLastContact: String {
        gameReplayFrame?.lastContact ?? lastContact
    }

    var displayedContactCount: Int {
        gameReplayFrame?.contactCount ?? contactCount
    }

    var displayedGameScoreLabel: String {
        guard let frame = gameReplayFrame else { return gameplay.scoreLabel }
        if frame.gameplay.mode == TableTennisGameMode.arcadeMatch.rawValue {
            return "\(frame.gameplay.score) : \(frame.gameplay.secondaryScore)"
        }
        return "\(frame.gameplay.score)"
    }

    var displayedRallyShotCount: Int {
        gameReplayFrame?.rallyShotCount ?? rallyShotCount
    }

    var displayedAnnouncement: String {
        gameReplayFrame?.pointAnnouncement?.reason ?? gameplay.lastAnnouncement
    }

    func applySimulatorLaunchOverrides() {
        #if targetEnvironment(simulator)
        if Self.launchesVisualProof || Self.runsValidationSuite {
            visualQuality = .diagnostic
            selectedTab = .diagnostics
            showTrajectory = true
        }
        if Self.launchesPhoneHeldProof {
            paddleMode = .phoneHeldController
            selectedTab = .controller
            phoneHeldReady = false
            phoneHeldStatus = "Missing phone"
            controllerWarning = "Phone disconnected"
        }
        #endif
    }

}
#endif
