#if os(visionOS)
import SwiftUI
import BouncyBallCore

struct TableTennisMatchControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            gameModePicker
            paddleModePicker
            if model.gameplay.selectedMode == .arcadeMatch {
                aiArchetypePicker
            }
            primaryButtons
            secondaryButtons
            Toggle(isOn: $model.autoRally) {
                Label("Auto rally", systemImage: "repeat")
            }
            if model.autoRally {
                autoRallyPrediction
            }

            Divider()
            matchStatus
            Text("Last contact: \(model.displayedLastContact)")
                .font(.headline)
            TableTennisPeakList(peakHeights: model.peakHeights)
        }
        .padding(.top, 10)
    }

    private var autoRallyPrediction: some View {
        let receiver = model.gameReplayFrame?.projectedReceiver?.uppercased()
            ?? model.projectedShotReceiver?.label.uppercased()
            ?? "NEXT CPU"
        let outcome = model.gameReplayFrame?.projectedShotSucceeds ?? model.projectedShotSucceeds
        let predictionText = outcome.map { "\(receiver) \($0 ? "WILL HIT" : "WILL MISS")" }
            ?? "CALCULATING NEXT HIT"
        let tint: Color = outcome.map { $0 ? .green : .red } ?? .orange
        let icon = outcome.map { $0 ? "checkmark.circle.fill" : "xmark.circle.fill" }
            ?? "scope"

        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 2) {
                Text("AUTO RALLY PREDICTION")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(predictionText)
                    .font(.headline.weight(.bold))
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.16))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(tint.opacity(0.48), lineWidth: 1)
                }
        }
        .animation(.snappy(duration: 0.22), value: predictionText)
        .accessibilityIdentifier("autoRallyPrediction")
        .accessibilityLabel(predictionText)
    }

    private var gameModePicker: some View {
        Picker("Game mode", selection: Binding(get: {
            model.gameplay.selectedMode
        }, set: model.selectGameMode)) {
            ForEach(TableTennisGameMode.allCases) { mode in
                Label(mode.displayName, systemImage: mode.systemImage)
                    .tag(mode)
                    .accessibilityIdentifier("gameModeOption.\(mode.rawValue)")
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("gameModePicker")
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

    private var aiArchetypePicker: some View {
        Picker("Opponent", selection: Binding(get: {
            model.gameplay.selectedAI
        }, set: model.selectAI)) {
            ForEach(AIArchetype.allCases) { profile in
                Text(profile.rawValue.capitalized)
                    .tag(profile)
                    .accessibilityIdentifier("aiArchetypeOption.\(profile.rawValue)")
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("aiArchetypePicker")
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
                TableTennisMetric("Score", model.displayedGameScoreLabel)
                TableTennisMetric("Mode", model.gameplay.detailLabel)
                TableTennisMetric("Shots", "\(model.displayedRallyShotCount)")
            }
            Text(model.displayedAnnouncement)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}
#endif
