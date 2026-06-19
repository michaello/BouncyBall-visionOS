import RealityKit
import SwiftUI
import Combine
import OSLog
#if canImport(UIKit)
import UIKit
#endif

@MainActor
class PhysicsManager: ObservableObject {
    let worldScale: Float
    let simulationSpeed: Float = 1.0  // Can be adjusted like Apple's pendulum (0.5 = slower, more realistic)
    
    @Published var bounceCount: Int = 0
    @Published var ballEntity: Entity?
    @Published var ballStopped: Bool = false
    var physicsRoot: Entity?
    var ballVisualEntity: Entity?
    var ballLabelEntity: Entity?
    
    var collisionSubscription: EventSubscription?
    var updateSubscription: Cancellable?
    var lastCollisionTime: Date = .distantPast
    let collisionDebounceThreshold: TimeInterval = 0.1
    var noMovementTimer: TimeInterval = 0
    let stopThreshold: TimeInterval = 5.0  // Give even more time for small bounces to settle naturally
    var lastPeakHeight: Float = 0
    var currentPhysicsParams: PhysicsParams?
    var laneName: String = ""
    @Published var peakHeights: [Float] = []
    var isMovingUp: Bool = false
    var currentBounceMaxHeight: Float = 0
    
    // Height trend tracking for subtle impulse system
    var recentHeightTrend: [Float] = []  // Last 5 bounce heights for trend analysis
    var lastImpulseTime: TimeInterval = 0
    var consecutiveDecayBounces: Int = 0
    let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
        category: "Physics"
    )
    var motionElapsedTime: TimeInterval = 0
    var nextMotionLogTime: TimeInterval = 1
    var currentBallRadius: Float = 0.05
    var currentPhysicsMode: PhysicsMode = .nativeRealityKit
    var customPosition: SIMD3<Float> = .zero
    var customVelocity: SIMD3<Float> = .zero
    var customPeakHeight: Float = 0
    var customIsMovingUp: Bool = false
    var customRestFrames: Int = 0
    var customHasWalls: Bool = false
    var tableTennisController: TableTennisPhysicsController?
    let customTimeStep: Float = 1.0 / 120.0
    let customTangentialRetention: Float = 0.985
    let customGroundFriction: Float = 0.96
    let customStopImpactSpeed: Float = 0.50
    var currentWallHalfExtent: Float = 0.45
    var currentWallHeight: Float = 0.04
    let tableTennisDragFactor: Float = 0.134
    let tableTennisLowImpactSpeed: Float = 1.2
    let tableTennisLowImpactRetention: Float = 0.86
    
    struct PhysicsParams: Hashable, Equatable {
        var staticFriction: Float = 0.5
        var dynamicFriction: Float = 0.5
        var linearDamping: Float = 0.0
        var angularDamping: Float = 0.0
        var restitution: Float = 1.0
    }
    
    init(worldScale: Float = 100.0) {
        self.worldScale = worldScale
    }
    
    func dropBall(
        in content: any RealityContentProtocol,
        at position: SIMD3<Float>,
        radius: Float,
        physicsParams: PhysicsParams,
        physicsMode: PhysicsMode = .nativeRealityKit,
        hasWalls: Bool = false,
        wallHalfExtent: Float = 0.45,
        wallHeight: Float = 0.04,
        laneName: String = ""
    ) {
        removeBall(from: content)
        bounceCount = 0
        ballStopped = false
        noMovementTimer = 0
        lastPeakHeight = clearanceHeight(centerY: position.y)
        currentPhysicsParams = physicsParams
        self.laneName = laneName
        currentBallRadius = radius
        currentPhysicsMode = physicsMode
        customHasWalls = hasWalls
        currentWallHalfExtent = wallHalfExtent
        currentWallHeight = wallHeight
        let dropClearance = clearanceHeight(centerY: position.y)
        peakHeights = [dropClearance]
        isMovingUp = false
        currentBounceMaxHeight = 0  // Reset, will be set after first bounce
        motionElapsedTime = 0
        nextMotionLogTime = 1
        customPosition = position
        customVelocity = .zero
        customPeakHeight = position.y
        customIsMovingUp = false
        customRestFrames = 0
        
        // Log the start of the drop
        physicsLog("[\(laneName)] Starting drop: mode=\(physicsMode.rawValue) centerY=\(String(format: "%.3f", position.y))m clearance=\(String(format: "%.3f", dropClearance))m | e=\(String(format: "%.2f", physicsParams.restitution)) ld=\(String(format: "%.3f", physicsParams.linearDamping)) scale=\(Int(worldScale)) walls=\(hasWalls)")
        physicsLog("[\(laneName)] Constant-e/no-drag reference: \(expectedVisibleBounceCount(dropClearance: dropClearance, restitution: physicsParams.restitution)) bounces before impact clearance < \(String(format: "%.3f", customStopClearance()))m")
        
        guard let physicsRoot = physicsRoot else {
            physicsLog("Physics root not initialized")
            return
        }

        if physicsMode == .hybridRealityKitTableTennis {
            let visualBall = createBallVisual(radius: radius)
            visualBall.position = position
            content.add(visualBall)
            addFloatingLabel(laneName, to: content, at: position)
            ballEntity = visualBall
            ballVisualEntity = nil
            startHybridTableTennisMotion()
            return
        }

        if physicsMode == .customKinematic {
            let visualBall = createBallVisual(radius: radius)
            visualBall.position = position
            content.add(visualBall)
            addFloatingLabel(laneName, to: content, at: position)
            ballEntity = visualBall
            ballVisualEntity = nil
            startCustomMotion()
            return
        }
        
        let ball = createBall(radius: radius, physicsParams: physicsParams, addPhysicsDelayed: true)
        ball.position = position * worldScale
        let visualBall = createBallVisual(radius: radius)
        visualBall.position = position
        
        // Debug: Log actual values being used
        physicsLog("[\(laneName)] Ball created with:")
        physicsLog("  - WorldScale: \(worldScale)")
        physicsLog("  - Scaled radius: \(radius * worldScale)m") 
        physicsLog("  - Scaled position: \(position * worldScale)")
        physicsLog("  - Gravity: \(-9.8 * worldScale)m/s²")
        physicsLog("  - Scale factor: 1/\(worldScale) = \(1.0/worldScale)")
        
        ball.setParent(physicsRoot)
        content.add(visualBall)
        addFloatingLabel(laneName, to: content, at: position)
        ballEntity = ball
        ballVisualEntity = visualBall
        
        // Add physics body after a frame to work around RealityKit bug
        // where first few frames are dropped for scaled scenes
        Task { @MainActor in
            // No delay needed, just being in a Task fixes the issue
            self.addPhysicsBodyToBall(ball, physicsParams: physicsParams)
        }
        
        setupCollisionDetection(for: ball, in: content)
        startMotionDetection()
    }
}
