#if os(watchOS)
import SwiftUI

@main
struct BouncyBallWatchApp: App {
    @State private var model = WatchControllerModel()

    var body: some Scene {
        WindowGroup {
            WatchControllerView(model: model)
        }
    }
}

private struct WatchControllerView: View {
    @Bindable var model: WatchControllerModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(model.status)
                    .font(.caption)
                    .multilineTextAlignment(.center)

                Button(model.isStreaming ? "Stop" : "Start") {
                    model.isStreaming ? model.stopStreaming() : model.startStreaming()
                }
                .buttonStyle(.borderedProminent)

                Button("Calibrate") { model.send(.calibrate) }
                Button("Serve") { model.send(.serve) }

                HStack {
                    Button { model.send(.pause) } label: {
                        Image(systemName: "pause.fill")
                    }
                    Button { model.send(.reset) } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                }
            }
            .padding(.horizontal, 8)
        }
        .onChange(of: scenePhase) { _, newPhase in
            let lifecyclePhase: BouncyPaddleInputLifecyclePhase = switch newPhase {
            case .active: .active
            case .inactive: .inactive
            case .background: .background
            @unknown default: .inactive
            }
            model.handleLifecycle(lifecyclePhase)
        }
    }
}
#endif
