import SwiftUI

struct MultiSimViewRestitution: View {
    @State private var dropTrigger = UUID()
    
    private let lanes: [SimulationConfig] = [
        .init(name: "Baseline e=1.0", worldScale: 100, dropHeight: 0.8, radius: 0.05,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.00, angularDamping: 0.00, restitution: 1.0)),
        .init(name: "TableTennis e=0.93", worldScale: 100, dropHeight: 0.8, radius: 0.04,
              params: .init(staticFriction: 0.0, dynamicFriction: 0.0, linearDamping: 0.00, angularDamping: 0.00, restitution: 0.93)),
        .init(name: "Tennis e=0.86", worldScale: 100, dropHeight: 0.8, radius: 0.033,
              params: .init(staticFriction: 0.05, dynamicFriction: 0.05, linearDamping: 0.02, angularDamping: 0.00, restitution: 0.86)),
        .init(name: "Basketball e=0.80", worldScale: 100, dropHeight: 0.8, radius: 0.06,
              params: .init(staticFriction: 0.08, dynamicFriction: 0.08, linearDamping: 0.03, angularDamping: 0.00, restitution: 0.80)),
        .init(name: "Friction Study", worldScale: 100, dropHeight: 0.8, radius: 0.05,
              params: .init(staticFriction: 0.20, dynamicFriction: 0.15, linearDamping: 0.00, angularDamping: 0.00, restitution: 0.90))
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
            Text("Compare different ball materials").font(.footnote).foregroundStyle(.secondary)
        }
    }
}