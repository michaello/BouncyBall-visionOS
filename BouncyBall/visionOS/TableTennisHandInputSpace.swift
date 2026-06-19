#if os(visionOS)
import RealityKit
import SwiftUI

struct TableTennisHandInputSpace: View {
    let model: TableTennisExperienceModel

    var body: some View {
        RealityView { content in
            model.setupHandInputScene(in: content)
            model.startHandTracking()
        }
        .onDisappear(perform: stopHandTracking)
    }

    private func stopHandTracking() {
        model.handInputSpaceOpen = false
        model.stopHandTracking()
    }
}
#endif
