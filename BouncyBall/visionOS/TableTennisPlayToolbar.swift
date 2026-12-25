#if os(visionOS)
import SwiftUI

struct TableTennisPlayToolbar: View {
    @Bindable var model: TableTennisExperienceModel
    @Binding var inspectorVisible: Bool
    @ScaledMetric private var buttonSize: CGFloat = 52

    var body: some View {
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
            toolbarButton(title: model.rallyReplayActive ? "Replaying" : "Replay rally", systemImage: "memories") {
                model.send(.replayStoredRally)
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
#endif
