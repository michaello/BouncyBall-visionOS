#if !os(visionOS)
import SwiftUI

struct ContentView_iOS: View {
    @State private var showControls = false
    @State private var useMultiSimView = false
    @State private var phoneReceiver = PhonePaddleReceiverModel()

    var body: some View {
        Group {
            if useMultiSimView {
                MultiSimView_iOS()
                    .overlay(alignment: .topTrailing) {
                        Button(action: showSingleBall) {
                            Label("Single Ball", systemImage: "1.circle")
                                .padding(8)
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .padding()
                    }
            } else {
                SingleBallExperienceView_iOS(
                    showControls: $showControls,
                    useMultiSimView: $useMultiSimView,
                    phoneReceiver: phoneReceiver
                )
            }
        }
    }

    private func showSingleBall() {
        useMultiSimView = false
    }
}

#Preview {
    ContentView_iOS()
        .environment(AppModel())
}
#endif
