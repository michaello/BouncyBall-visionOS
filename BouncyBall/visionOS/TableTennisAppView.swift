#if os(visionOS)
import SwiftUI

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
                        Toggle("Mong Kok", isOn: $court.immersive)
                        Button("Play in room · Wall, bot or friend") {
                            Task {
                                if case .opened = await enter(id: "RallyCourt") { failed = false }
                                else { failed = true }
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
            if phase == .active {
                model.startGameplayProofTourIfRequested()
            } else {
                if phase == .background { RallyMonitor.shared.disable() }
                model.checkpointCurrentGameReplay()
                model.suspendGameplayProofTour()
            }
        }
    }
}

#Preview(windowStyle: .volumetric) {
    TableTennisAppView(model: TableTennisExperienceModel(), court: RallyCourt())
}
#endif
