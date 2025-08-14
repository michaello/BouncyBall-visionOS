import RealityKit
import SwiftUI
import Combine

@MainActor
class PhysicsManager: ObservableObject {
    let worldScale: Float
    
    @Published var bounceCount: Int = 0
    @Published var ballEntity: Entity?
    @Published var ballStopped: Bool = false
    var physicsRoot: Entity?
    
    private var collisionSubscription: EventSubscription?
    private var updateSubscription: Cancellable?
    private var lastCollisionTime: Date = .distantPast
    private let collisionDebounceThreshold: TimeInterval = 0.1
    private var noMovementTimer: TimeInterval = 0
    private let stopThreshold: TimeInterval = 2.0
    private var lastPeakHeight: Float = 0
    private var currentPhysicsParams: PhysicsParams?
    private var laneName: String = ""
    private var peakHeights: [Float] = []
    private var isMovingUp: Bool = false
    private var currentBounceMaxHeight: Float = 0
    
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
        in content: RealityViewContent,
        at position: SIMD3<Float>,
        radius: Float,
        physicsParams: PhysicsParams,
        laneName: String = ""
    ) {
        removeBall(from: content)
        bounceCount = 0
        ballStopped = false
        noMovementTimer = 0
        lastPeakHeight = position.y
        currentPhysicsParams = physicsParams
        self.laneName = laneName
        peakHeights = [position.y]  // position.y is in meters, not scaled
        isMovingUp = false
        currentBounceMaxHeight = 0  // Reset, will be set after first bounce
        
        // Log the start of the drop
        print("\n[\(laneName)] Starting drop: h=\(String(format: "%.3f", position.y))m | e=\(String(format: "%.2f", physicsParams.restitution)) ld=\(String(format: "%.3f", physicsParams.linearDamping)) scale=\(Int(worldScale))")
        
        guard let physicsRoot = physicsRoot else {
            print("Physics root not initialized")
            return
        }
        
        let ball = createBall(radius: radius, physicsParams: physicsParams)
        ball.position = position * worldScale
        
        ball.setParent(physicsRoot)
        ballEntity = ball
        
        setupCollisionDetection(for: ball, in: content)
        startMotionDetection()
    }
    
    private func createBall(radius: Float, physicsParams: PhysicsParams) -> ModelEntity {
        let scaledRadius = radius * worldScale
        let ballShape = ShapeResource.generateSphere(radius: scaledRadius)
        
        let ball = ModelEntity(
            mesh: MeshResource(shape: ballShape),
            materials: [SimpleMaterial(color: .systemBlue, isMetallic: true)]
        )
        
        ball.components.set(CollisionComponent(shapes: [ballShape], isStatic: false))
        
        var physicsBody = PhysicsBodyComponent(
            massProperties: .init(mass: 0.1),
            material: .generate(
                staticFriction: physicsParams.staticFriction,
                dynamicFriction: physicsParams.dynamicFriction,
                restitution: physicsParams.restitution
            ),
            mode: .dynamic
        )
        
        physicsBody.linearDamping = physicsParams.linearDamping
        physicsBody.angularDamping = physicsParams.angularDamping
        
        ball.components.set(physicsBody)
        
        let physicsMotion = PhysicsMotionComponent(
            linearVelocity: [0, 0, 0],
            angularVelocity: [0, 0, 0]
        )
        
        ball.components.set(physicsMotion)
        
        return ball
    }
    
    private func setupCollisionDetection(for ball: Entity, in content: RealityViewContent) {
        collisionSubscription?.cancel()
        
        collisionSubscription = content.subscribe(
            to: CollisionEvents.Began.self,
            on: ball
        ) { [weak self] event in
            guard let self = self else { return }
            
            let currentTime = Date()
            if currentTime.timeIntervalSince(self.lastCollisionTime) > self.collisionDebounceThreshold {
                self.bounceCount += 1
                self.lastCollisionTime = currentTime
                
                // Log each bounce with previous peak height
                if self.bounceCount > 1 && self.currentBounceMaxHeight > 0 {
                    let heightInMeters = self.currentBounceMaxHeight / self.worldScale
                    self.peakHeights.append(heightInMeters)
                    
                    // Calculate expected height based on restitution
                    let previousHeight = self.peakHeights[self.peakHeights.count - 2]
                    let e = self.currentPhysicsParams?.restitution ?? 1.0
                    let expectedHeight = previousHeight * e * e
                    let ratio = heightInMeters / expectedHeight
                    
                    print("[\(self.laneName)] Bounce #\(self.bounceCount - 1): height = \(String(format: "%.3f", heightInMeters))m (expected \(String(format: "%.3f", expectedHeight))m, ratio \(String(format: "%.2f", ratio))")
                    self.currentBounceMaxHeight = 0
                } else if self.bounceCount == 1 {
                    // First bounce - log initial drop height
                    print("[\(self.laneName)] Bounce #0 (initial drop): height = \(String(format: "%.3f", self.peakHeights.first ?? 0))m")
                }
                
                self.isMovingUp = true  // Will start going up after collision
            }
        }
    }
    
    func hitBall(force: Float) {
        guard let ball = ballEntity,
              var physicsMotion = ball.components[PhysicsMotionComponent.self] else { return }
        
        let scaledForce = force * worldScale
        let randomAngle = Float.random(in: 0...(2 * .pi))
        let forceDirection = SIMD3<Float>(
            cos(randomAngle) * scaledForce,
            scaledForce * 0.5,
            sin(randomAngle) * scaledForce
        )
        
        physicsMotion.linearVelocity += forceDirection / 1000
        
        let spin = SIMD3<Float>(
            Float.random(in: -5...5),
            Float.random(in: -5...5),
            Float.random(in: -5...5)
        )
        physicsMotion.angularVelocity = spin
        
        ball.components.set(physicsMotion)
    }
    
    func moveBall(to position: SIMD3<Float>) {
        guard let ball = ballEntity else { return }
        ball.position = position * worldScale
        
        if var physicsMotion = ball.components[PhysicsMotionComponent.self] {
            physicsMotion.linearVelocity = [0, 0, 0]
            physicsMotion.angularVelocity = [0, 0, 0]
            ball.components.set(physicsMotion)
        }
    }
    
    func removeBall(from content: RealityViewContent) {
        if let ball = ballEntity {
            ball.removeFromParent()
            ballEntity = nil
        }
        collisionSubscription?.cancel()
        updateSubscription?.cancel()
        
        // Clear tracking variables
        peakHeights.removeAll()
        currentBounceMaxHeight = 0
        isMovingUp = false
    }
    
    private func startMotionDetection() {
        updateSubscription?.cancel()
        
        updateSubscription = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self,
                      let ball = self.ballEntity,
                      let motion = ball.components[PhysicsMotionComponent.self],
                      !self.ballStopped else { return }
                
                let velocity = motion.linearVelocity
                let speed = sqrt(velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z)
                let position = ball.position.y
                
                // Check if ball is essentially at rest (very low speed and near ground)
                if speed < 0.05 * self.worldScale && abs(position) < 0.05 * self.worldScale {
                    self.noMovementTimer += 0.1
                    
                    if self.noMovementTimer >= self.stopThreshold {
                        self.ballStopped = true
                        let params = self.currentPhysicsParams
                        
                        // Add final peak if ball was still tracking one
                        if self.currentBounceMaxHeight > 0 {
                            self.peakHeights.append(self.currentBounceMaxHeight / self.worldScale)
                        }
                        
                        // Format peak heights for display (already in meters)
                        let heightsStr = self.peakHeights.map { String(format: "%.2f", $0) }.joined(separator: ", ")
                        
                        print("[\(self.laneName)] STOPPED after \(self.bounceCount) bounces")
                        print("  All peak heights (m): [\(heightsStr)]")
                        print("  Final velocity: \(String(format: "%.3f", speed / self.worldScale))m/s")
                        self.updateSubscription?.cancel()
                    }
                } else {
                    self.noMovementTimer = 0
                    
                    // Track peak height for each bounce
                    if self.isMovingUp && position > self.currentBounceMaxHeight {
                        self.currentBounceMaxHeight = position
                    }
                    
                    // Detect when ball starts falling
                    if velocity.y < -0.1 * self.worldScale && self.isMovingUp {
                        self.isMovingUp = false
                    }
                    
                    // Track overall peak
                    if position > self.lastPeakHeight {
                        self.lastPeakHeight = position
                    }
                }
            }
    }
    
    func setupPhysicsScene(_ content: RealityViewContent, groundRestitution: Float = 0.94) {
        var physicsSimulation = PhysicsSimulationComponent()
        physicsSimulation.gravity = .init(x: 0.0, y: -9.8 * worldScale, z: 0.0)
        
        let physicsRoot = Entity()
        physicsRoot.components.set(physicsSimulation)
        physicsRoot.transform.scale = SIMD3<Float>(repeating: 1.0 / worldScale)
        physicsRoot.name = "Physics Root"
        
        content.add(physicsRoot)
        self.physicsRoot = physicsRoot
        
        let ground = ModelEntity(
            mesh: .generateBox(width: 0.5 * worldScale, height: 0.02 * worldScale, depth: 0.5 * worldScale),
            materials: [SimpleMaterial(color: .gray, isMetallic: false)]
        )
        ground.position = [0, -0.01 * worldScale, 0]
        
        let groundPhysics = PhysicsBodyComponent(
            massProperties: .default,
            material: .generate(staticFriction: 0.0, dynamicFriction: 0.0, restitution: groundRestitution),
            mode: .static
        )
        ground.components.set(groundPhysics)
        ground.generateCollisionShapes(recursive: false)
        
        ground.setParent(physicsRoot)
        
        let light = DirectionalLight()
        light.light.intensity = 5000
        light.orientation = simd_quatf(angle: -.pi / 4, axis: [1, 0, 0])
        content.add(light)
    }
}