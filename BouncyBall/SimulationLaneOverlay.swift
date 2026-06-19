import SwiftUI

struct SimulationLaneOverlay: View {
    let config: SimulationConfig
    let finalBounceCount: Int?
    let bounceCount: Int
    let drop: () -> Void
    let hit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(config.name).font(.headline)
            Text("scale=\(Int(config.worldScale))  h=\(String(format: "%.2f", config.dropHeight))  r=\(String(format: "%.2f", config.radius))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(config.physicsMode.rawValue)  e=\(String(format: "%.2f", config.params.restitution))  ld=\(String(format: "%.2f", config.params.linearDamping))")
                .font(.caption2)
                .foregroundStyle(.secondary)
            bounceStatus
            controls
        }
        .padding(8)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
        .padding(8)
    }

    private var bounceStatus: some View {
        Group {
            if let finalBounceCount {
                Text("STOPPED: \(finalBounceCount) bounces")
                    .foregroundColor(.green)
            } else {
                Text("bounces: \(bounceCount)")
            }
        }
        .font(.subheadline)
        .monospaced()
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Button("Drop", action: drop)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            Button("Hit", action: hit)
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
        }
    }
}
