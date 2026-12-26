#if os(visionOS)
import SwiftUI

struct TableTennisPlayToolbar: View {
    @Bindable var model: TableTennisExperienceModel
    @Binding var inspectorVisible: Bool
    @ScaledMetric private var buttonSize: CGFloat = 52

    var body: some View {
        Group {
            if model.gameReplayActive {
                TableTennisReplayTransport(model: model)
            } else {
                playControls
            }
        }
    }

    private var playControls: some View {
        HStack(spacing: 12) {
            toolbarButton(title: "Serve", systemImage: "play.fill", prominent: true) {
                model.send(.serve)
            }
            toolbarButton(title: "Hit", systemImage: "hand.tap.fill") {
                model.send(.scriptedHandHit)
            }
            toolbarButton(title: model.paused ? "Resume" : "Pause", systemImage: model.paused ? "play" : "pause") {
                model.send(.togglePause)
            }
            toolbarButton(title: "Reset", systemImage: "arrow.counterclockwise") {
                model.send(.resetBall)
            }
            toolbarButton(title: model.autoRally ? "Auto rally on" : "Auto rally off", systemImage: model.autoRally ? "repeat.circle.fill" : "repeat", action: toggleAutoRally)
            toolbarButton(title: "Replay latest game", systemImage: "memories") {
                model.startLatestGameReplay()
            }

            Divider()
                .frame(height: buttonSize * 0.64)

            Menu {
                Picker("Return assistance", selection: $model.handAssist) {
                    ForEach(PaddleAssist.allCases, id: \.self) { level in
                        Text(level.rawValue.capitalized).tag(level)
                    }
                }
            } label: {
                Image(systemName: "scope")
            }
            .accessibilityLabel("Return assistance")

            Text(model.botProficiency.shortLabel)
                .font(.headline.monospacedDigit())
                .frame(minWidth: 42)
                .accessibilityLabel("Bot proficiency \(model.botProficiency.rawValue)")

            toolbarButton(title: inspectorVisible ? "Hide inspector" : "Show inspector", systemImage: inspectorVisible ? "sidebar.right" : "sidebar.right.fill", action: toggleInspector)
        }
        .padding(12)
        .glassBackgroundEffect(in: .capsule)
    }

    @ViewBuilder
    private func toolbarButton(title: String, systemImage: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        if prominent {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .frame(width: buttonSize, height: buttonSize)
            }
            .buttonStyle(.borderedProminent)
            .help(title)
            .accessibilityLabel(title)
        } else {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .frame(width: buttonSize, height: buttonSize)
            }
            .buttonStyle(.bordered)
            .help(title)
            .accessibilityLabel(title)
        }
    }

    private func toggleAutoRally() {
        model.autoRally.toggle()
    }

    private func toggleInspector() {
        inspectorVisible.toggle()
    }
}

struct TableTennisReplayTransport: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        HStack(spacing: 10) {
            transportButton("Close replay", image: "xmark", action: model.endGameReplay)
            transportButton("Start", image: "backward.end.fill") {
                model.seekGameReplay(to: 0)
            }
            transportButton("Previous event", image: "backward.frame.fill", action: model.seekGameReplayToPreviousEvent)
            transportButton(model.gameReplayPlaying ? "Pause" : "Play", image: model.gameReplayPlaying ? "pause.fill" : "play.fill", action: model.toggleGameReplayPlayback)
            transportButton("Next event", image: "forward.frame.fill", action: model.seekGameReplayToNextEvent)
            transportButton("End", image: "forward.end.fill") {
                model.seekGameReplay(to: model.gameReplayDuration)
            }

            VStack(spacing: 3) {
                Slider(
                    value: Binding(
                        get: { model.gameReplayPosition },
                        set: model.seekGameReplay
                    ),
                    in: 0...max(model.gameReplayDuration, 0.001),
                    onEditingChanged: { editing in
                        if editing {
                            model.beginGameReplayScrubbing()
                        } else {
                            model.endGameReplayScrubbing()
                        }
                    }
                )
                .frame(width: 310)
                .accessibilityIdentifier("gameReplayTimelineSlider")
                .accessibilityLabel("Game replay timeline")

                Text("\(Self.time(model.gameReplayPosition)) / \(Self.time(model.gameReplayDuration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Picker("Speed", selection: Binding(get: {
                model.gameReplayRate
            }, set: model.setGameReplayRate)) {
                Text("0.5x").tag(0.5)
                Text("1x").tag(1.0)
                Text("2x").tag(2.0)
            }
            .pickerStyle(.menu)
            .frame(width: 80)
            .accessibilityIdentifier("gameReplaySpeedPicker")
        }
        .padding(12)
        .glassBackgroundEffect(in: .capsule)
    }

    private func transportButton(_ title: String, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.headline)
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.bordered)
        .help(title)
        .accessibilityLabel(title)
    }

    private static func time(_ seconds: Double) -> String {
        let clamped = max(seconds, 0)
        return String(format: "%d:%05.2f", Int(clamped) / 60, clamped.truncatingRemainder(dividingBy: 60))
    }
}

struct TableTennisReplayLibraryTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Game Replays")
                        .font(.title2.weight(.semibold))
                    Text("Scrub any saved game from start to finish")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: model.refreshGameReplayLibrary) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Refresh replays")
            }

            if model.gameReplaySummaries.isEmpty {
                ContentUnavailableView(
                    "No Saved Games",
                    systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                    description: Text("The current game is being recorded automatically.")
                )
                .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                ForEach(model.gameReplaySummaries) { summary in
                    replayRow(summary)
                }
            }
        }
        .padding(.top, 10)
        .task { model.refreshGameReplayLibrary() }
    }

    private func replayRow(_ summary: TableTennisGameReplaySummary) -> some View {
        HStack(spacing: 12) {
            Button {
                model.startGameReplay(id: summary.id)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: summary.isLegacy ? "film" : "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .font(.title2)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(replayModeName(summary.mode))
                            .font(.headline)
                        Text("\(summary.score)  •  \(summary.outcome)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text("\(summary.startedAt.formatted(date: .abbreviated, time: .shortened))  •  \(Self.duration(summary.duration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Image(systemName: "play.fill")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("gameReplay.\(summary.id.uuidString)")

            Button(role: .destructive) {
                model.deleteGameReplay(id: summary.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Delete replay")
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func replayModeName(_ rawValue: String) -> String {
        switch rawValue {
        case "arcadeMatch": "Arcade Match"
        case "freeWall": "Free Wall"
        case "targetPractice": "Target Practice"
        case "precisionGrid": "Precision Grid"
        case "comboRush": "Combo Rush"
        case "spinLab": "Spin Lab"
        case "servePractice": "Serve Practice"
        default: rawValue
        }
    }

    private static func duration(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}
#endif
