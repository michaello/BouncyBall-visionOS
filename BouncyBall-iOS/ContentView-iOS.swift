import SwiftUI

struct PhonePaddleControllerView: View {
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
            .task(startController)
            .onDisappear(perform: shutdownController)
        }
    }

    private func startController() async {
        model.start()
    }

    private func shutdownController() {
        model.shutdown()
    }
}

#Preview {
    PhonePaddleControllerView()
}
