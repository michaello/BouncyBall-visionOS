#if os(visionOS)
import SwiftUI
import BouncyBallCore

#if HK_MARKET && !targetEnvironment(simulator)
struct MarketEntry: View {
    @Bindable var court: RallyCourt
    @Environment(\.openImmersiveSpace) private var enter
    @Environment(\.scenePhase) private var phase
    @State private var opening = false
    @State private var countdown = false
    @State private var message = "Swing either hand to start."

    var body: some View {
        VStack(spacing:14) {
            Text("Temple Street").font(.title)
            Text(message).font(.body).multilineTextAlignment(.center)
            HStack {
                Button("Play in room") { Task { await play(false) } }
                Button("Enter Temple Street") { Task { await play(true) } }.buttonStyle(.borderedProminent)
            }.disabled(opening)
            if countdown {
                Button("Stay in window") {
                    countdown = false
                    message = "Ready when you are."
                }
            }
        }
        .padding(24).frame(width:460)
        .task {
            SessionRecorder.shared.event("window_ready")
            guard !court.startedEntry, !court.active else { return }
            court.startedEntry = true
            countdown = true
            let wall = ProcessInfo.processInfo.arguments.contains("-wall-drill")
            message = wall ? "Starting wall practice in 4 seconds. Turn the paddle to aim." :
                "Entering the immersive court in 4 seconds. Swing either hand to start."
            do { try await Task.sleep(for:.seconds(4)) } catch { return }
            guard countdown, !opening, !court.active else { return }
            countdown = false
            if phase == .active { await play(!wall) }
            else { message = "Ready when you are." }
        }
    }

    @MainActor private func play(_ street: Bool) async {
        guard !opening, !court.active else { return }
        countdown=false
        opening=true
        defer { opening=false }
        court.immersive=street
        message="Setting up the court…"
        SessionRecorder.shared.event("court_requested",tags:["style":street ? "full":"mixed"])
        switch await enter(id:"RallyCourt") {
        case .opened: message="Court open"
        case .userCancelled:
            SessionRecorder.shared.event("court_cancelled")
            message="Ready when you are."
        default:
            SessionRecorder.shared.event("court_open_failed")
            message="Close any other immersive space and try again."
        }
    }
}
#endif

struct TableTennisAppView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: TableTennisExperienceModel
    @Bindable var court: RallyCourt
    @State private var inspectorVisible = TableTennisExperienceModel.launchesVisualProof
    @Environment(\.openImmersiveSpace) private var enter
    @State private var failed = false

    var body: some View {
        Group {
            if court.active {
                Color.clear
            } else if model.showDiagnostics {
                MultiSimViewRealism()
            } else {
                TableTennisSceneView(model: model)
            }
        }
        // Put the street controls beside the table so the entire net stays visible.
        .ornament(visibility: .visible, attachmentAnchor: .scene(court.active && court.immersive ? .bottomLeading : .bottomFront),
                  contentAlignment: court.active && court.immersive ? .topTrailing : .top) {
            if court.active {
                VStack {
                    RallyControls(court: court)
                    MonitorButton(model:model,court:court)
                }
                .rotation3DEffect(.degrees(court.immersive ? 20 : 0), axis: (0,1,0))
                .padding(.trailing, court.immersive ? 95 : 0)
            } else {
                VStack {
                    if failed { Text("Close other immersive spaces and retry. Volume play is available.") }
                    HStack {
                        MonitorButton(model:model,court:court)
                        #if HK_MARKET && !targetEnvironment(simulator)
                        Toggle("Temple Street", isOn: $court.immersive)
                        #else
                        Toggle("Mong Kok", isOn: $court.immersive)
                        #endif
                        Button(court.immersive ? "Enter court" : "Play in room · Wall, bot or friend") {
                            Task {
                                SessionRecorder.shared.event("court_requested", tags:["style":court.immersive ? "full":"mixed"])
                                switch await enter(id: "RallyCourt") {
                                case .opened: failed=false
                                case .userCancelled:
                                    SessionRecorder.shared.event("court_cancelled")
                                default:
                                    failed=true
                                    SessionRecorder.shared.event("court_open_failed")
                                }
                            }
                        }
                    }
                    TableTennisPlayToolbar(model: model, inspectorVisible: $inspectorVisible)
                }
            }
        }
        .ornament(visibility: inspectorVisible && !court.active ? .visible : .hidden, attachmentAnchor: .scene(.leading), contentAlignment: .center) {
            TableTennisControlsOrnament(model: model)
                .frame(width: 560, height: 720)
                .glassBackgroundEffect()
                .rotation3DEffect(.degrees(8), axis: .y)
        }
        .task {
            SessionRecorder.shared.event("window_ready")
            model.applySimulatorLaunchOverrides()
            #if targetEnvironment(simulator)
            if court.trial {
                try? await Task.sleep(for: .seconds(1))
                print("AB enter", await enter(id: "RallyCourt"))
            }
            #endif
            model.startPhoneControllerBrowsing()
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["RALLY_PROBE"] == "1" {
                RallyMonitor.shared.enable(model,court)
            }
            #endif
            if ProcessInfo.processInfo.arguments.contains("--replay-latest") {
                try? await Task.sleep(for: .seconds(2.5))
                model.startLatestGameReplay()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            SessionRecorder.shared.event("window_phase", tags:["phase": String(describing:phase)])
            if phase == .active {
                if case .failed = model.controllerStatus, model.phoneClient != nil {
                    SessionRecorder.shared.event("phone_discovery_retry")
                    model.startPhoneControllerBrowsing()
                }
                model.startGameplayProofTourIfRequested()
            } else {
                if phase == .background { RallyMonitor.shared.disable() }
                model.checkpointCurrentGameReplay()
                model.suspendGameplayProofTour()
                SessionRecorder.shared.flush()
            }
        }
    }
}

#Preview(windowStyle: .volumetric) {
    TableTennisAppView(model: TableTennisExperienceModel(), court: RallyCourt())
}
#endif
