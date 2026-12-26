#if !os(visionOS)
import SwiftUI
import RealityKit
import BouncyBallCore

struct iPadTableTennisHostView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var model = iPadTableTennisHostModel()
    @State private var inputDetailsExpanded = false

    var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                model.setupScene(in: content)
            }
            .ignoresSafeArea()
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        model.handleCameraDrag(translation: value.translation)
                    }
                    .onEnded { _ in
                        model.endCameraDrag()
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        model.handleCameraZoom(magnification: Float(value.magnification))
                    }
                    .onEnded { _ in
                        model.endCameraZoom()
                    }
            )

            VStack {
                if horizontalSizeClass == .compact {
                    iPhoneTableTennisTopBar(model: model)
                } else {
                    iPadTableTennisTopBar(model: model, inputDetailsExpanded: $inputDetailsExpanded)
                }
                Spacer()
                if model.isReplayingGame {
                    iPadGameReplayTransport(model: model)
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else if horizontalSizeClass == .compact {
                    iPhoneTableTennisBottomBar(model: model)
                } else {
                    iPadTableTennisBottomBar(model: model)
                }
            }
            .padding(horizontalSizeClass == .compact ? 10 : 18)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.gameReplayLibraryPresented) {
            iPadGameReplayLibrarySheet(model: model)
        }
        .task {
            model.activateCurrentInputMode()
            if ProcessInfo.processInfo.arguments.contains("--replay-latest") {
                try? await Task.sleep(for: .seconds(2.5))
                model.startLatestGameReplay()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.resumeHost()
            } else {
                model.checkpointCurrentGameReplay()
                model.suspendHost()
            }
        }
        .onDisappear {
            model.checkpointCurrentGameReplay()
            model.suspendHost()
        }
    }
}

private struct iPhoneTableTennisTopBar: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(TableTennisGameMode.allCases) { mode in
                    Button {
                        model.selectGameMode(mode)
                    } label: {
                        Label(mode.displayName, systemImage: mode.systemImage)
                            .accessibilityIdentifier("gameModeOption.\(mode.rawValue)")
                    }
                }
            } label: {
                Label(model.gameplay.selectedMode.displayName, systemImage: model.gameplay.selectedMode.systemImage)
                    .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("gameModePicker")

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                Text(model.displayedScoreLabel)
                    .font(.title2.monospacedDigit().weight(.bold))
                Text(model.gameplay.detailLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct iPhoneTableTennisBottomBar: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(model.watchRelay?.status ?? "Touch paddle ready")
                    .font(.caption)
                    .lineLimit(1)
                Spacer()
                if model.gameplay.selectedMode == .arcadeMatch {
                    Picker("AI", selection: Binding(get: {
                        model.gameplay.selectedAI
                    }, set: { model.gameplay.selectedAI = $0 })) {
                        ForEach(AIArchetype.allCases) { profile in
                            Text(profile.rawValue.capitalized)
                                .tag(profile)
                                .accessibilityIdentifier("aiArchetypeOption.\(profile.rawValue)")
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("aiArchetypePicker")
                }
            }

            HStack(spacing: 8) {
                Button(action: model.serve) {
                    Label("Serve", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)

                Button(action: model.manualHit) {
                    Label("Hit", systemImage: "hand.tap.fill")
                }
                .buttonStyle(.borderedProminent)

                Button(action: model.calibrateActiveInput) {
                    Image(systemName: "scope")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Calibrate paddle")

                Button(action: model.togglePause) {
                    Image(systemName: model.paused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(model.paused ? "Resume" : "Pause")

                Button {
                    model.refreshGameReplayLibrary()
                    model.gameReplayLibraryPresented = true
                } label: {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Game replays")
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#Preview {
    iPadTableTennisHostView()
}
#endif
