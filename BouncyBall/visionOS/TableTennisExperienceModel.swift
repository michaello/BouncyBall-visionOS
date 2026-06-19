#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

@MainActor
@Observable
final class TableTennisExperienceModel {
    private static let launchesAutoRally = ProcessInfo.processInfo.environment["BOUNCYBALL_AUTORALLY"] == "1"

    var selectedTab: TableTennisControlTab = .match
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
    var showTrajectory = true
    var handInputSpaceOpen = false
    var handTrackingStatus = "Off"
    var handTrackingSourceLabel = "Off"
    var handPaddleMounted = false
    var simulatedHandInputEnabled = false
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
    var handTraceFileName = ""
    var handTraceSampleCount = 0
    var handTraceEventCount = 0
    var handTraceReplayEnabled = false
    var handTraceReplayStatus = "Not loaded"
    var handTraceReplayFrameCount = 0

    let displayScale: Float = 0.35
    let displayOffset = SIMD3<Float>(0, -0.50, 0)
    let displayRotation = simd_quatf(angle: Float.pi / 2, axis: SIMD3<Float>(0, 1, 0))
    let fixedTimeStep: Float = 1.0 / 120.0
    var simulation = TableTennisMatchSimulation()
    var rootEntity: Entity?
    var ballEntity: ModelEntity?
    var clothBallColliderEntity: Entity?
    var paddleProxyEntity: Entity?
    var leftIdlePaddleEntity: Entity?
    var rightIdlePaddleEntity: Entity?
    var immersiveHandRootEntity: Entity?
    var immersiveHandPaddleEntity: Entity?
    var handDebugJointEntities: [HandSkeleton.JointName: ModelEntity] = [:]
    var immersiveHandDebugJointEntities: [HandSkeleton.JointName: ModelEntity] = [:]
    var trajectoryMarkers: [ModelEntity] = []
    var trajectorySamples: [SIMD3<Float>] = []
    var updateSubscription: Cancellable?
    var trajectoryFrameCounter = 0
    var paddleVisibleTime: Float = 0
    var lastAutoHitTime: TimeInterval = 0
    let rallyLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "AutoRally"
    )
    @ObservationIgnored var handTrackingSession = ARKitSession()
    @ObservationIgnored var handTrackingProvider = HandTrackingProvider()
    @ObservationIgnored var handTrackingTask: Task<Void, Never>?
    @ObservationIgnored var handTrackingSessionEventsTask: Task<Void, Never>?
    @ObservationIgnored var activeMountedHandChirality: HandAnchor.Chirality?
    @ObservationIgnored var activeMountedHandSelectedTime: TimeInterval?
    @ObservationIgnored var mountedHandNeutralPalmPosition: SIMD3<Float>?
    var mountedHandPaddlePosition: SIMD3<Float>?
    var mountedHandPaddleOrientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    var mountedHandPaddleVelocity = SIMD3<Float>.zero
    var mountedHandPaddleAngularSpeed: Float = 0
    var previousMountedHandPaddlePosition: SIMD3<Float>?
    var lastMountedHandPaddlePosition: SIMD3<Float>?
    var lastMountedHandPaddleOrientation: simd_quatf?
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
    var autoRandom = SystemRandomNumberGenerator()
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
    var nextLatencyProbeSequence: UInt64 = 1
    var pendingLatencyProbes: [UInt64: TimeInterval] = [:]
    var lastLatencyProbeTime: TimeInterval = 0
    var lastPhonePoseLogTime: TimeInterval = 0
    @ObservationIgnored let handTraceStore = VisionHandTraceStore()
    @ObservationIgnored var handTraceSequence: UInt64 = 0
    @ObservationIgnored var handTraceWrittenSampleCount = 0
    @ObservationIgnored var handTraceWrittenEventCount = 0
    @ObservationIgnored var lastHandTraceEventTime: TimeInterval = 0
    @ObservationIgnored var handTraceReplayFrames: [VisionHandTraceReplayFrame] = []
    @ObservationIgnored var handTraceReplayStartTime: TimeInterval?
    @ObservationIgnored var handTraceReplayIndex = 0

    init() {
        handTraceFileName = handTraceStore.fileURL.lastPathComponent
        handTraceReplayStatus = "Writing \(handTraceStore.fileURL.lastPathComponent)"
    }

}
#endif
