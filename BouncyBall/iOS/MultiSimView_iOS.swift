#if !os(visionOS)
import SwiftUI
import RealityKit

struct MultiSimView_iOS: View {
    @State private var dropTrigger = UUID()
    @State private var selectedTestType = 0
    
    private let scaleTests: [SimulationConfig] = [
        .init(name: "Scale 5", worldScale: 5, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.9)),
        .init(name: "Scale 10", worldScale: 10, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.9)),
        .init(name: "Scale 100", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.9)),
        .init(name: "Scale 1000", worldScale: 1000, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.9)),
    ]
    
    private let restitutionTests: [SimulationConfig] = [
        .init(name: "e=0.7", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.7)),
        .init(name: "e=0.8", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.8)),
        .init(name: "e=0.9", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.9)),
        .init(name: "e=0.95", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.95)),
    ]
    
    private let dampingTests: [SimulationConfig] = [
        .init(name: "No damping", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "ld=0.01", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.01, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "ld=0.05", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.05, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "ld=0.1", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.1, angularDamping: 0.0, restitution: 0.85)),
    ]
    
    private let frictionTests: [SimulationConfig] = [
        .init(name: "No friction", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "μ=0.1", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.1, dynamicFriction: 0.1, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "μ=0.3", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.3, dynamicFriction: 0.3, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.85)),
        .init(name: "μ=0.5", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.5, dynamicFriction: 0.5, linearDamping: 0.0, angularDamping: 0.0, restitution: 0.85)),
    ]
    
    var currentTests: [SimulationConfig] {
        switch selectedTestType {
        case 0: return scaleTests
        case 1: return restitutionTests
        case 2: return dampingTests
        case 3: return frictionTests
        default: return scaleTests
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Test type selector
            Picker("Test Type", selection: $selectedTestType) {
                Text("Scale").tag(0)
                Text("Restitution").tag(1)
                Text("Damping").tag(2)
                Text("Friction").tag(3)
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding()
            
            // Drop all button
            Button(action: {
                dropTrigger = UUID()
            }) {
                Label("Drop All Balls", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal)
            .padding(.bottom, 8)
            
            // Simulation lanes
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(currentTests) { config in
                        SimulationLaneView(config: config, dropTrigger: $dropTrigger)
                            .frame(height: 300)
                    }
                }
                .padding()
            }
        }
        .onChange(of: selectedTestType) { _, _ in
            // Trigger drop when changing test type
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                dropTrigger = UUID()
            }
        }
    }
}

#Preview {
    MultiSimView_iOS()
}
#endif