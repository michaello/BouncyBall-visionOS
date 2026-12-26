#if !os(visionOS)
import SwiftUI

struct iPadPhoneStatusView: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(connectionTitle)
                .font(.caption.monospacedDigit())
                .lineLimit(1)
            HStack(spacing: 10) {
                iPadMetric("Rate", "\(Int(model.controllerSampleRate.rounded())) Hz", width: 66)
                iPadMetric("Age", model.controllerSampleAgeMilliseconds.map { "\(Int($0)) ms" } ?? "--", width: 78)
                iPadMetric("Latency", model.controllerLatencyMilliseconds.map { "\(Int($0)) ms" } ?? "--", width: 82)
            }
            Text(instructions)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if let warning = model.controllerWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
    private var connectionTitle: String {
        switch model.controllerStatus {
        case .connected:
            "Connected to \(model.controllerDeviceName)"
        case .browsing, .connecting:
            "Looking for an iPhone"
        default:
            model.controllerStatus.label
        }
    }

    private var instructions: String {
        if case .connected = model.controllerStatus {
            if model.latestPhoneSample?.sweepCenter != nil {
                return "Range set. Return to center, tap Serve and swing forward to hit."
            }
            return "On iPhone, tap Calibrate and set center, left and right."
        }
        return "Run Bouncy Paddle on iPhone over the same Wi-Fi. Allow Local Network on both devices."
    }
}
#endif
