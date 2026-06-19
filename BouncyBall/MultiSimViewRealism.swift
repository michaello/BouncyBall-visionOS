import SwiftUI

struct MultiSimViewRealism: View {
    @State private var dropTrigger = UUID()
    @State private var laneDropTriggers: [UUID: UUID] = [:]
    @State private var laneHitTriggers: [UUID: UUID] = [:]
    
    private static let idleTrigger = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    
    private let lanes = MultiSimRealismLanes.defaultConfigs()
    
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            MultiSimRealismControlPanel(
                lanes: lanes,
                dropAll: dropAll,
                dropLane: dropLane,
                hitLane: hitLane
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(lanes) { lane in
                        SimulationLaneView(
                            config: lane,
                            dropTrigger: $dropTrigger,
                            laneDropTrigger: laneDropBinding(for: lane),
                            hitTrigger: laneHitBinding(for: lane)
                        )
                    }
                }
                .padding(.horizontal, 6)
            }
        }
        .padding(16)
    }
    
    private func dropAll() {
        dropTrigger = UUID()
    }

    private func dropLane(_ lane: SimulationConfig) {
        laneDropTriggers[lane.id] = UUID()
    }

    private func hitLane(_ lane: SimulationConfig) {
        laneHitTriggers[lane.id] = UUID()
    }
    
    private func laneDropBinding(for lane: SimulationConfig) -> Binding<UUID> {
        Binding(
            get: { laneDropTriggers[lane.id] ?? Self.idleTrigger },
            set: { laneDropTriggers[lane.id] = $0 }
        )
    }
    
    private func laneHitBinding(for lane: SimulationConfig) -> Binding<UUID> {
        Binding(
            get: { laneHitTriggers[lane.id] ?? Self.idleTrigger },
            set: { laneHitTriggers[lane.id] = $0 }
        )
    }
}

#if os(visionOS)
#Preview(windowStyle: .volumetric) {
    MultiSimViewRealism()
}
#else
#Preview {
    MultiSimViewRealism()
}
#endif
