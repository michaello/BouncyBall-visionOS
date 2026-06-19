#if os(visionOS)
import RealityKit
import SwiftUI

struct TableTennisSceneView: View {
    let model: TableTennisExperienceModel

    var body: some View {
        RealityView { content in
            model.setupScene(in: content)
        } update: { _ in
            model.applySceneSettings()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onEnded { value in
                    model.hitFromDrag(value.translation)
                }
        )
    }
}
#endif
