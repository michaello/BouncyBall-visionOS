#if os(visionOS)
import SwiftUI

struct TableTennisControlsHeader: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                titleBlock
                Spacer()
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
