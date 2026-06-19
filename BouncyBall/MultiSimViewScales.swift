import SwiftUI
import RealityKit

struct MultiSimViewScales: View {
    @State private var dropTrigger = UUID()
    
    private let lanes: [SimulationConfig] = [
        .init(name: "Scale 1",   worldScale: 1,   dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.001, angularDamping: 0.00, restitution: 0.85)),
        .init(name: "Scale 10",  worldScale: 10,  dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.001, angularDamping: 0.00, restitution: 0.85)),
        .init(name: "Scale 50",  worldScale: 50,  dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.001, angularDamping: 0.00, restitution: 0.85)),
        .init(name: "Scale 100", worldScale: 100, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.001, angularDamping: 0.00, restitution: 0.85)),
        .init(name: "Scale 200", worldScale: 200, dropHeight: 0.5, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.001, angularDamping: 0.00, restitution: 0.85)),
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
            Text("Testing sleep threshold mitigation across scales").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

#if os(visionOS)
#Preview(windowStyle: .volumetric) {
    MultiSimViewScales()
}
#else
#Preview {
    MultiSimViewScales()
}
#endif
