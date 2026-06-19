#if os(visionOS)
import SwiftUI

struct TableTennisMatchControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            paddleModePicker
            botProficiencyPicker
            primaryButtons
            secondaryButtons
            Toggle(isOn: $model.autoRally) {
                Label("Auto rally", systemImage: "repeat")
            }

            Divider()
            matchStatus
            Text("Last contact: \(model.lastContact)")
                .font(.headline)
            TableTennisPeakList(peakHeights: model.peakHeights)
        }
        .padding(.top, 10)
    }

    private var paddleModePicker: some View {
        Picker("Paddle mode", selection: Binding(get: {
            model.paddleMode
        }, set: { newMode in
            model.setPaddleMode(newMode)
        })) {
            ForEach(TableTennisPaddleMode.allCases) { mode in
                Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    private var botProficiencyPicker: some View {
        Picker("Bot proficiency", selection: $model.botProficiency) {
            ForEach(BotProficiency.allCases) { level in
                Text(level.rawValue).tag(level)
            }
        }
        .pickerStyle(.segmented)
    }

    private var primaryButtons: some View {
        HStack(spacing: 10) {
            Button(action: model.serve) {
                Label("Serve", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button(action: model.scriptedHandHit) {
                Label("Hit", systemImage: "hand.raised.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var secondaryButtons: some View {
        HStack(spacing: 10) {
            Button(action: model.resetBall) {
                Label("Reset", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(action: model.togglePause) {
                Label(model.paused ? "Resume" : "Pause", systemImage: model.paused ? "play" : "pause")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var matchStatus: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                TableTennisMetric("Score", "\(model.leftScore)-\(model.rightScore)")
                TableTennisMetric("Shots", "\(model.rallyShotCount)")
            }
            Text("Rally: \(model.rallyStatus)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}
#endif
