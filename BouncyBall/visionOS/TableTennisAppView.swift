#if os(visionOS)
import SwiftUI

struct TableTennisAppView: View {
    @Bindable var model: TableTennisExperienceModel
    @State private var inspectorVisible = true

    var body: some View {
        Group {
            if model.showDiagnostics {
                MultiSimViewRealism()
            } else {
                TableTennisSceneView(model: model)
            }
        }
        .ornament(visibility: .visible, attachmentAnchor: .scene(.bottom), contentAlignment: .bottom) {
            TableTennisPlayToolbar(model: model, inspectorVisible: $inspectorVisible)
        }
        .ornament(visibility: model.pointAnnouncement == nil ? .hidden : .visible, attachmentAnchor: .scene(.top), contentAlignment: .top) {
            if let announcement = model.pointAnnouncement {
                TableTennisPointAnnouncementView(announcement: announcement)
            }
        }
        .ornament(visibility: inspectorVisible ? .visible : .hidden, attachmentAnchor: .scene(.trailing), contentAlignment: .center) {
            TableTennisControlsOrnament(model: model)
                .frame(width: 520, height: 650)
                .glassBackgroundEffect()
                .rotation3DEffect(.degrees(-8), axis: .y)
        }
        .task {
            model.startPhoneControllerBrowsing()
        }
    }
}

#Preview(windowStyle: .volumetric) {
    TableTennisAppView(model: TableTennisExperienceModel())
}
#endif
