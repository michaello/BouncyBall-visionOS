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
            if model.inputMode == .debug {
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

            if model.inputMode == .twoPlayer {
                Button(action: model.startRallyReplay) {
                    Label(model.isReplayingRally ? "Replaying" : "Replay", systemImage: "memories")
                }
                .buttonStyle(.bordered)
                .disabled(model.storedRallyCount == 0 && !model.isReplayingRally)
                .accessibilityIdentifier("twoPlayerReplayRally")
            } else {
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
#endif
