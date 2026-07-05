#if os(visionOS)
import SwiftUI
import simd

struct TableTennisControlsHeader: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                titleBlock
                Spacer()
                Button(action: model.startGuidedTroubleshooting) {
                    Label("Troubleshoot", systemImage: "figure.wave")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("Start guided capture")
                Button(action: toggleDiagnostics) {
                    Image(systemName: model.showDiagnostics ? "tablecells" : "chart.xyaxis.line")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help(model.showDiagnostics ? "Show table" : "Show diagnostics")
            }

            HStack(spacing: 14) {
                TableTennisMetric("Bounces", "\(model.bounceCount)")
                TableTennisMetric("Contacts", "\(model.contactCount)")
                TableTennisMetric("Apex", "\(String(format: "%.3f", model.lastApex))m")
            }

            if model.showBallDebugHUD {
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ], alignment: .leading, spacing: 8) {
                    TableTennisCompactMetric("Ball pos", vector(model.ballDebugPosition))
                    TableTennisCompactMetric("Ball vel", vector(model.ballDebugVelocity))
                    TableTennisCompactMetric("Speed", String(format: "%.2fm/s", model.ballDebugSpeed))
                    TableTennisCompactMetric("Size", String(format: "%.2fcm", model.activeBallRadius * 100))
                }
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Table Tennis")
                .font(.title.weight(.semibold))
            Text(model.showDiagnostics ? "Diagnostics bench" : "Volumetric simulation")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func toggleDiagnostics() {
        model.showDiagnostics.toggle()
    }

    private func vector(_ value: SIMD3<Float>) -> String {
        String(format: "%.2f %.2f %.2f", value.x, value.y, value.z)
    }
}

struct TableTennisMetric: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(minWidth: 96, maxWidth: .infinity, alignment: .leading)
    }
}

struct TableTennisCompactMetric: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct TableTennisPeakList: View {
    let peakHeights: [Float]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Peak clearances")
                .font(.headline)
            Text(peakHeights.suffix(8).map { String(format: "%.3f", $0) }.joined(separator: "  "))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct TableTennisSliderRow: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Text("\(String(format: "%.2f", value))\(unit)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}
#endif
