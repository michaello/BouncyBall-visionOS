import SwiftUI

struct MultiSimRealismControlPanel: View {
    let lanes: [SimulationConfig]
    let dropAll: () -> Void
    let dropLane: (SimulationConfig) -> Void
    let hitLane: (SimulationConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MultiSimRealismControlHeader()

            Button(action: dropAll) {
                Label("Drop all balls", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(lanes) { lane in
                        MultiSimRealismLaneControlRow(
                            lane: lane,
                            drop: { dropLane(lane) },
                            hit: { hitLane(lane) }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .frame(width: 430)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
        #if os(visionOS)
        .glassBackgroundEffect()
        #endif
    }
}

private struct MultiSimRealismControlHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ball Controls")
                .font(.title2.weight(.semibold))
            Text("Drop or hit one ball at a time")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MultiSimRealismLaneControlRow: View {
    let lane: SimulationConfig
    let drop: () -> Void
    let hit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            titleRow
            details
            controls
        }
        .padding(12)
        .background(.thinMaterial, in: .rect(cornerRadius: 12))
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(lane.name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer()
            Text(lane.physicsMode.rawValue)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var details: some View {
        Text("h \(String(format: "%.3f", max(lane.dropHeight - lane.radius, 0)))m  r \(String(format: "%.2f", lane.radius))m\(lane.hasWalls ? "  boxed" : "")")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: drop) {
                Label("Drop", systemImage: "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Button(action: hit) {
                Label("Hit", systemImage: "hand.raised.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }
}
