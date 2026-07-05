#if !os(visionOS)
import SwiftUI
import RealityKit

struct iPadTableTennisHostView: View {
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
                iPadTableTennisTopBar(model: model, inputDetailsExpanded: $inputDetailsExpanded)
                Spacer()
                iPadTableTennisBottomBar(model: model)
            }
            .padding(18)
        }
        .preferredColorScheme(.dark)
        .task {
            model.activateCurrentInputMode()
        }
    }
}

#Preview {
    iPadTableTennisHostView()
}
#endif
