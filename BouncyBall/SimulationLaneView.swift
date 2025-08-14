import SwiftUI
import RealityKit
import Combine

struct SimulationLaneView: View {
    let config: SimulationConfig
    @Binding var dropTrigger: UUID
    @State private var cancellables = Set<AnyCancellable>()
    
    @State private var appModel: AppModel
    @State private var contentRef: RealityViewContent?
    @State private var finalBounceCount: Int? = nil
    
    init(config: SimulationConfig, dropTrigger: Binding<UUID>) {
        self.config = config
        self._dropTrigger = dropTrigger
        self._appModel = State(initialValue: AppModel(worldScale: config.worldScale))
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            RealityView { content in
                contentRef = content
                // Ground restitution matches ball for consistent testing
                appModel.physicsManager.setupPhysicsScene(content, groundRestitution: config.params.restitution)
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
            
            overlay
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary, lineWidth: 1))
        .padding(6)
    }
    
    private var overlay: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(config.name).font(.headline)
            Text("scale=\(Int(config.worldScale))  h=\(String(format: "%.2f", config.dropHeight))  r=\(String(format: "%.2f", config.radius))")
                .font(.caption).foregroundStyle(.secondary)
            Text("e=\(String(format: "%.2f", config.params.restitution))  μs=\(String(format: "%.2f", config.params.staticFriction))  μd=\(String(format: "%.2f", config.params.dynamicFriction))  ld=\(String(format: "%.2f", config.params.linearDamping))")
                .font(.caption2).foregroundStyle(.secondary)
            if let final = finalBounceCount {
                Text("STOPPED: \(final) bounces")
                    .font(.subheadline)
                    .monospaced()
                    .foregroundColor(.green)
            } else {
                Text("bounces: \(appModel.bounceCount)")
                    .font(.subheadline)
                    .monospaced()
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
        .padding(8)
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
            laneName: config.name
        )
    }
}