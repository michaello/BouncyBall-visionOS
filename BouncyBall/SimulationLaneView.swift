import SwiftUI
import RealityKit
import Combine
#if !os(visionOS)
import ARKit
#endif

struct SimulationLaneView: View {
    let config: SimulationConfig
    @Binding var dropTrigger: UUID
    @Binding var laneDropTrigger: UUID
    @Binding var hitTrigger: UUID
    @State private var cancellables = Set<AnyCancellable>()
    
    @State private var appModel: AppModel
    #if os(visionOS)
    @State private var contentRef: RealityViewContent?
    #else
    @State private var contentRef: RealityViewCameraContent?
    #endif
    @State private var finalBounceCount: Int? = nil
    private static let idleTrigger = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    
    init(config: SimulationConfig, dropTrigger: Binding<UUID>) {
        self.config = config
        self._dropTrigger = dropTrigger
        self._laneDropTrigger = .constant(Self.idleTrigger)
        self._hitTrigger = .constant(Self.idleTrigger)
        self._appModel = State(initialValue: AppModel(worldScale: config.worldScale))
    }

    init(config: SimulationConfig, dropTrigger: Binding<UUID>, laneDropTrigger: Binding<UUID>, hitTrigger: Binding<UUID>) {
        self.config = config
        self._dropTrigger = dropTrigger
        self._laneDropTrigger = laneDropTrigger
        self._hitTrigger = hitTrigger
        self._appModel = State(initialValue: AppModel(worldScale: config.worldScale))
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            #if os(visionOS)
            RealityView { content in
                contentRef = content
                // Ground restitution matches ball for consistent testing
                appModel.physicsManager.setupPhysicsScene(
                    content,
                    groundRestitution: config.params.restitution,
                    hasWalls: config.hasWalls,
                    wallHalfExtent: config.wallHalfExtent,
                    wallHeight: config.wallHeight
                )
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    drop()
                }
                
                // Monitor when ball stops
                appModel.physicsManager.$ballStopped
                    .sink { stopped in
                        if stopped {
                            finalBounceCount = appModel.physicsManager.bounceCount
                        }
                    }
                    .store(in: &cancellables)
            }
            .onChange(of: dropTrigger) { _, _ in drop() }
            .onChange(of: laneDropTrigger) { _, _ in drop() }
            .onChange(of: hitTrigger) { _, _ in hit() }
            #else
            RealityView { content in
                contentRef = content
                content.camera = .virtual
                
                // Set up camera for iOS
                let cameraEntity = PerspectiveCamera()
                cameraEntity.position = SIMD3<Float>(0, 1, 3)
                cameraEntity.look(at: SIMD3<Float>(0, 0.3, 0), from: cameraEntity.position, relativeTo: nil)
                content.add(cameraEntity)
                
                // Ground restitution matches ball for consistent testing
                appModel.physicsManager.setupPhysicsScene(
                    content,
                    groundRestitution: config.params.restitution,
                    hasWalls: config.hasWalls,
                    wallHalfExtent: config.wallHalfExtent,
                    wallHeight: config.wallHeight
                )
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    drop()
                }
                
                // Monitor when ball stops
                appModel.physicsManager.$ballStopped
                    .sink { stopped in
                        if stopped {
                            finalBounceCount = appModel.physicsManager.bounceCount
                        }
                    }
                    .store(in: &cancellables)
            }
            .onChange(of: dropTrigger) { _, _ in drop() }
            .onChange(of: laneDropTrigger) { _, _ in drop() }
            .onChange(of: hitTrigger) { _, _ in hit() }
            #endif
            
            SimulationLaneOverlay(
                config: config,
                finalBounceCount: finalBounceCount,
                bounceCount: appModel.bounceCount,
                drop: { drop() },
                hit: { hit() }
            )
        }
        #if os(visionOS)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary, lineWidth: 1))
        #else
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(0.3), lineWidth: 1))
        #endif
        .padding(6)
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onEnded { value in
                    gestureHit(translation: value.translation)
                }
        )
    }
    
    @MainActor
    private func drop() {
        guard let content = contentRef else { return }
        appModel.physicsManager.removeBall(from: content)
        appModel.bounceCount = 0
        finalBounceCount = nil
        
        let pos = SIMD3<Float>(0, config.dropHeight, 0)
        appModel.physicsManager.dropBall(
            in: content,
            at: pos,
            radius: config.radius,
            physicsParams: config.params,
            physicsMode: config.physicsMode,
            hasWalls: config.hasWalls,
            wallHalfExtent: config.wallHalfExtent,
            wallHeight: config.wallHeight,
            laneName: config.name
        )

        if config.autoHitAfterDrop {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                hit()
            }
        }
    }

    @MainActor
    private func hit() {
        finalBounceCount = nil
        appModel.physicsManager.hitBall(force: config.hitSpeed * 18)
    }

    @MainActor
    private func gestureHit(translation: CGSize) {
        finalBounceCount = nil
        let direction = SIMD3<Float>(
            Float(translation.width / 120),
            0.65,
            Float(-translation.height / 180)
        )
        let planarDistance = hypot(translation.width, translation.height)
        let speed = max(1.2, min(Float(planarDistance / 45), 4.5))
        let spin = SIMD3<Float>(
            Float(-translation.height / 12),
            28,
            Float(translation.width / 10)
        )
        appModel.physicsManager.hitBall(direction: direction, speed: speed, spin: spin)
    }
}
