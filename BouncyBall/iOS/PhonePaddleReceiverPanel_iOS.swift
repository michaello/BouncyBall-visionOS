#if !os(visionOS)
import SwiftUI

struct PhonePaddleReceiverPanel: View {
    @Bindable var receiver: PhonePaddleReceiverModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            metrics
            deviceName
            warningLabel
            controls
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Paddle", systemImage: "iphone.gen3.radiowaves.left.and.right")
                .font(.headline)
            Text(compactStatus)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            metric("Rate", "\(Int(receiver.sampleRate.rounded())) Hz")
            metric("Age", receiver.sampleAgeMilliseconds.map { "\(Int($0)) ms" } ?? "--")
            metric("Hits", "\(receiver.hitCounter)")
        }
    }

    private var deviceName: some View {
        Text(receiver.controllerDeviceName)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private var warningLabel: some View {
        if let warning = receiver.warning {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: receiver.startBrowsing) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Browse for phone paddle")
            .help("Browse")

            Button(action: receiver.calibrate) {
                Image(systemName: "scope")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(receiver.calibrated ? "Phone paddle calibrated" : "Calibrate phone paddle")
            .help(receiver.calibrated ? "Calibrated" : "Calibrate")

            Button(action: receiver.disconnect) {
                Image(systemName: "xmark.circle")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Disconnect phone paddle")
            .help("Disconnect")
        }
        .controlSize(.small)
    }

    private var compactStatus: String {
        switch receiver.status {
        case .idle:
            "Idle"
        case .browsing:
            "Browsing"
        case .listening:
            "Listening"
        case .connecting:
            "Connecting"
        case .connected:
            "Connected"
        case .waiting:
            "Waiting"
        case .failed:
            "Failed"
        case .disconnected:
            "Disconnected"
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
