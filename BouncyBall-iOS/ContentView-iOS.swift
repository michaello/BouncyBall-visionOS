import BouncyBallCore
import SwiftUI

struct PhonePaddleControllerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PhonePaddleControllerModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PhonePaddleConnectionCard(model: model)
                    PhonePaddleMotionCard(model: model)
                    PhonePaddleCommandGrid(model: model)
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Bouncy Paddle")
            .onAppear(perform: model.start)
            .onDisappear(perform: model.shutdown)
            .onChange(of: scenePhase) { _, phase in
                SessionRecorder.shared.event("app.phase", tags: ["phase": String(describing: phase)])
                if phase == .active {
                    model.start()
                } else {
                    model.shutdown()
                    SessionRecorder.shared.flush()
                }
            }
        }
    }
}

#Preview {
    PhonePaddleControllerView()
}
