import SwiftUI
import RealityKit

struct MultiSimView: View {
    @State private var dropTrigger = UUID()
    
    private let lanes: [SimulationConfig] = [
        .init(name: "Perfect e=1.0",   worldScale: 100,   dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.00, angularDamping: 0.00, restitution: 1.0)),
        .init(name: "High e=0.95",  worldScale: 100,  dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.00, angularDamping: 0.00, restitution: 0.95)),
        .init(name: "Med e=0.85",  worldScale: 100,  dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.00, angularDamping: 0.00, restitution: 0.85)),
        .init(name: "Low damp=0.05", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.05, angularDamping: 0.00, restitution: 0.90)),
        .init(name: "High damp=0.1", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.10, angularDamping: 0.00, restitution: 0.90)),
    ]
    
    var body: some View {
        VStack(spacing: 12) {
            controlBar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(lanes) { lane in
                        SimulationLaneView(config: lane, dropTrigger: $dropTrigger)
                    }
                }
                .padding(.horizontal, 6)
            }
        }
        .padding(10)
        #if os(visionOS)
        .ornament(visibility: .visible, attachmentAnchor: .scene(.trailing), contentAlignment: .top) {
            controlBar.padding(8).glassBackgroundEffect()
        }
        #endif
    }
    
    private var controlBar: some View {
        HStack(spacing: 10) {
            Button("Drop all") { dropTrigger = UUID() }.buttonStyle(.borderedProminent)
            Text("Compare sleeping/bounce across world scales").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

#if os(visionOS)
#Preview(windowStyle: .volumetric) {
    MultiSimView()
}
#else
#Preview {
    MultiSimView()
}
#endif