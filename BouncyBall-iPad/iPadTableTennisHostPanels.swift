#if !os(visionOS)
import SwiftUI
import RealityKit

struct iPadTableTennisTopBar: View {
    @Bindable var model: iPadTableTennisHostModel
    @Binding var inputDetailsExpanded: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            iPadHostStatusPanel(model: model)
            Spacer()
            iPadInputPanel(model: model, inputDetailsExpanded: $inputDetailsExpanded)
        }
    }
}

struct iPadTableTennisBottomBar: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        HStack(spacing: 12) {
            if model.isReplayingGame {
                iPadGameReplayTransport(model: model)
            } else if model.inputMode == .debug {
                debugControls
            } else {
                playControls
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var debugControls: some View {
        Group {
            Button(action: model.resetDebugReplay) {
                Label("Reset Replay", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("debugResetReplay")

            Button(action: model.previousDebugScenario) {
                Label("Prev Replay", systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("debugPreviousReplay")

            Button(action: model.toggleDebugReplay) {
                Label(model.debugReplayRunning ? "Pause Replay" : "Run Replay", systemImage: model.debugReplayRunning ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("debugToggleReplay")

            Button(action: model.nextDebugScenario) {
                Label("Next Replay", systemImage: "chevron.right")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("debugNextReplay")
        }
    }

    private var playControls: some View {
        Group {
            Button(action: model.serve) {
                Label("Serve", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)

            Button(action: model.resetBall) {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.bordered)

            Button(action: model.togglePause) {
                Label(model.paused ? "Resume" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.bordered)

            Button {
                model.refreshGameReplayLibrary()
                model.gameReplayLibraryPresented = true
            } label: {
                Label("Game Replays", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("gameReplayLibrary")

            if model.inputMode != .twoPlayer {
                Button(action: model.calibrateActiveInput) {
                    Label("Calibrate", systemImage: "scope")
                }
                .buttonStyle(.bordered)
            }

            if model.inputMode == .phone {
                Button(action: model.startPhoneBrowsing) {
                    Label("Browse", systemImage: "dot.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)

                Button(action: model.disconnectPhone) {
                    Label("Disconnect", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
            }

            if model.inputMode == .manual {
                Button(action: model.manualHit) {
                    Label("Hit", systemImage: "hand.tap.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

struct iPadGameReplayTransport: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        HStack(spacing: 8) {
            button("Close", image: "xmark", action: model.endGameReplay)
            button("Start", image: "backward.end.fill") { model.seekGameReplay(to: 0) }
            button("Previous event", image: "backward.frame.fill", action: model.seekGameReplayToPreviousEvent)
            button(model.gameReplayPlaying ? "Pause" : "Play", image: model.gameReplayPlaying ? "pause.fill" : "play.fill", action: model.toggleGameReplayPlayback)
            button("Next event", image: "forward.frame.fill", action: model.seekGameReplayToNextEvent)
            button("End", image: "forward.end.fill") { model.seekGameReplay(to: model.gameReplayDuration) }

            VStack(spacing: 2) {
                Slider(
                    value: Binding(get: {
                        model.gameReplayPosition
                    }, set: model.seekGameReplay),
                    in: 0...max(model.gameReplayDuration, 0.001),
                    onEditingChanged: { editing in
                        if editing { model.beginGameReplayScrubbing() }
                        else { model.endGameReplayScrubbing() }
                    }
                )
                .frame(minWidth: 220)
                .accessibilityIdentifier("gameReplayTimelineSlider")
                Text("\(Self.time(model.gameReplayPosition)) / \(Self.time(model.gameReplayDuration))")
                    .font(.caption2.monospacedDigit())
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
            .frame(width: 72)
        }
    }

    private func button(_ title: String, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: image) }
            .buttonStyle(.bordered)
            .accessibilityLabel(title)
    }

    private static func time(_ seconds: Double) -> String {
        String(format: "%d:%05.2f", Int(max(seconds, 0)) / 60, max(seconds, 0).truncatingRemainder(dividingBy: 60))
    }
}

struct iPadGameReplayLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        NavigationStack {
            Group {
                if model.gameReplaySummaries.isEmpty {
                    ContentUnavailableView(
                        "No Saved Games",
                        systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                        description: Text("Games are recorded automatically.")
                    )
                } else {
                    List(model.gameReplaySummaries) { summary in
                        Button {
                            model.startGameReplay(id: summary.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                                    .font(.title2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(modeName(summary.mode))
                                        .font(.headline)
                                    Text("\(summary.score)  •  \(summary.outcome)")
                                        .foregroundStyle(.secondary)
                                    Text("\(summary.startedAt.formatted(date: .abbreviated, time: .shortened))  •  \(duration(summary.duration))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Image(systemName: "play.fill")
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("gameReplay.\(summary.id.uuidString)")
                        .swipeActions {
                            Button(role: .destructive) {
                                model.deleteGameReplay(id: summary.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Game Replays")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss.callAsFunction)
                }
            }
        }
        .task { model.refreshGameReplayLibrary() }
    }

    private func modeName(_ rawValue: String) -> String {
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

    private func duration(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}
#endif
