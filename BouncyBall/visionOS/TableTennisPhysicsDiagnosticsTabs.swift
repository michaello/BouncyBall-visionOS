#if os(visionOS)
import SwiftUI

struct TableTennisPhysicsControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TableTennisSliderRow(title: "Hit speed", value: $model.hitSpeed, range: 1.0...5.2, step: 0.1, unit: "m/s")
            TableTennisSliderRow(title: "Lift", value: $model.hitLift, range: 0.15...0.95, step: 0.01, unit: "")
            TableTennisSliderRow(title: "Topspin", value: $model.topSpin, range: -60...60, step: 1, unit: "rad/s")
            TableTennisSliderRow(title: "Sidespin", value: $model.sideSpin, range: -40...40, step: 1, unit: "rad/s")

            Toggle(isOn: $model.showTrajectory) {
                Label("Trajectory dots", systemImage: "point.3.connected.trianglepath.dotted")
            }

            Divider()
            TableTennisPeakList(peakHeights: model.peakHeights)
        }
        .padding(.top, 10)
    }
}

struct TableTennisDiagnosticsControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            diagnosticsButtons
            Divider()
            scoreSummary
            Divider()
            handTraceControls
        }
        .padding(.top, 10)
    }

    private var diagnosticsButtons: some View {
        VStack(spacing: 10) {
            Button(action: showTableSimulation) {
                Label("Show table simulation", systemImage: "tablecells")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button(action: showBounceDiagnostics) {
                Label("Show bounce diagnostics", systemImage: "chart.xyaxis.line")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var scoreSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            TableTennisMetric("Score", "\(model.leftScore)-\(model.rightScore)")
            TableTennisMetric("Shots", "\(model.rallyShotCount)")
            Text(model.rallyStatus)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
    }

    private var handTraceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hand trace")
                .font(.headline)
            HStack(spacing: 12) {
                TableTennisMetric("Samples", "\(model.handTraceSampleCount)")
                TableTennisMetric("Events", "\(model.handTraceEventCount)")
                TableTennisMetric("Replay", "\(model.handTraceReplayFrameCount)")
            }
            Text(model.handTraceFileName)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Button(action: model.loadLatestHandTraceReplay) {
                Label("Load latest trace", systemImage: "doc.text.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Toggle(isOn: Binding(get: {
                model.handTraceReplayEnabled
            }, set: { enabled in
                model.setHandTraceReplayEnabled(enabled)
            })) {
                Label("Replay loaded trace", systemImage: "play.rectangle.on.rectangle")
            }

            Text(model.handTraceReplayStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func showTableSimulation() {
        model.showDiagnostics = false
    }

    private func showBounceDiagnostics() {
        model.showDiagnostics = true
    }
}
#endif
