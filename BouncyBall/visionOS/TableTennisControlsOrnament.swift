#if os(visionOS)
import SwiftUI

struct TableTennisControlsOrnament: View {
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    @Bindable var model: TableTennisExperienceModel
    @State private var attemptedAutomaticHandInputOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TableTennisControlsHeader(model: model)
            TabView(selection: $model.selectedTab) {
                TableTennisMatchControlsTab(model: model)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.match.rawValue, systemImage: TableTennisControlTab.match.systemImage) }
                    .tag(TableTennisControlTab.match)

                TableTennisControllerControlsTab(model: model)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.controller.rawValue, systemImage: TableTennisControlTab.controller.systemImage) }
                    .tag(TableTennisControlTab.controller)

                TableTennisTrainingControlsTab(model: model, onToggleHandInputSpace: toggleHandInputSpace)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.training.rawValue, systemImage: TableTennisControlTab.training.systemImage) }
                    .tag(TableTennisControlTab.training)

                TableTennisReplayLibraryTab(model: model)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.replays.rawValue, systemImage: TableTennisControlTab.replays.systemImage) }
                    .tag(TableTennisControlTab.replays)

                TableTennisPhysicsControlsTab(model: model)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.physics.rawValue, systemImage: TableTennisControlTab.physics.systemImage) }
                    .tag(TableTennisControlTab.physics)

                TableTennisDiagnosticsControlsTab(model: model)
                    .inspectorTabBody()
                    .tabItem { Label(TableTennisControlTab.diagnostics.rawValue, systemImage: TableTennisControlTab.diagnostics.systemImage) }
                    .tag(TableTennisControlTab.diagnostics)
            }
        }
        .padding(20)
        .task {
            guard TableTennisExperienceModel.autoOpensHandInputSpace else { return }
            await openHandInputSpaceIfNeeded()
        }
    }

    private func toggleHandInputSpace() {
        Task {
            if model.handInputSpaceOpen {
                await dismissImmersiveSpace()
                model.handInputSpaceOpen = false
                model.stopHandTracking()
            } else {
                await openHandInputSpace()
            }
        }
    }

    private func openHandInputSpaceIfNeeded() async {
        guard !attemptedAutomaticHandInputOpen, !model.handInputSpaceOpen else { return }
        attemptedAutomaticHandInputOpen = true
        await openHandInputSpace()
    }

    private func openHandInputSpace() async {
        switch await openImmersiveSpace(id: "HandInputSpace") {
        case .opened:
            model.markHandInputSpaceOpened()
        case .error:
            model.markHandInputSpaceUnavailable("Immersive error")
        case .userCancelled:
            model.markHandInputSpaceUnavailable("Immersive cancelled")
        @unknown default:
            model.markHandInputSpaceUnavailable("Immersive unavailable")
        }
    }
}

private extension View {
    func inspectorTabBody() -> some View {
        ScrollView(.vertical) {
            self
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.visible)
    }
}
#endif
