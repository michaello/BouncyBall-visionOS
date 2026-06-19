#if !os(visionOS)
import SwiftUI

struct iPadPhoneStatusView: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.controllerStatus.label)
                .font(.caption.monospacedDigit())
                .lineLimit(1)
            HStack(spacing: 10) {
                iPadMetric("Rate", "\(Int(model.controllerSampleRate.rounded())) Hz", width: 66)
                iPadMetric("Age", model.controllerSampleAgeMilliseconds.map { "\(Int($0)) ms" } ?? "--", width: 78)
                iPadMetric("Latency", model.controllerLatencyMilliseconds.map { "\(Int($0)) ms" } ?? "--", width: 82)
            }
            Text(model.controllerDeviceName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let warning = model.controllerWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
}
#endif
