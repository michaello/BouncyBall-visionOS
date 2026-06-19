#if !os(visionOS)
import SwiftUI

struct iOSSingleBallStatusPanel: View {
    let appModel: AppModel
    @Bindable var phoneReceiver: PhonePaddleReceiverModel
    let finalBounceCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhonePaddleReceiverPanel(receiver: phoneReceiver)
            physicsConfig
            Divider()
            bounceStats
            peakHeights
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var physicsConfig: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Physics Config")
                .font(.headline)
            Text("Drop: \(String(format: "%.2f", appModel.dropHeight))m")
                .font(.caption)
            Text("Restitution: \(String(format: "%.2f", appModel.restitution))")
                .font(.caption)
            Text("Scale: \(Int(appModel.physicsManager.worldScale))x")
                .font(.caption)
        }
    }

    private var bounceStats: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Bounce Stats")
                .font(.headline)
            if let finalBounceCount {
                Text("STOPPED: \(finalBounceCount) bounces")
                    .font(.subheadline)
                    .foregroundColor(.green)
            } else {
                Text("Bounces: \(appModel.physicsManager.bounceCount)")
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private var peakHeights: some View {
        if !appModel.physicsManager.peakHeights.isEmpty {
            Text("Peak Heights (m):")
                .font(.caption)
            Text(appModel.physicsManager.peakHeights.prefix(5).map { String(format: "%.3f", $0) }.joined(separator: ", "))
                .font(.caption2)
                .lineLimit(2)
        }
    }
}
#endif
