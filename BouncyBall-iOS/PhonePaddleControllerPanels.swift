import SwiftUI

struct PhonePaddleConnectionCard: View {
    let model: PhonePaddleControllerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Code \(model.pairingID)", systemImage: "network")
                    .font(.headline)
                Spacer()
                Text(model.status.compactPhonePaddleLabel)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 12) {
                PhonePaddleMetric("Latency", model.latencyMilliseconds.map { "\(Int($0)) ms" } ?? "--")
                PhonePaddleMetric("Rate", "\(Int(model.sampleRate.rounded())) Hz")
                PhonePaddleMetric("Samples", "\(model.samplesSent)")
            }

            Label(model.lastCommand, systemImage: "paperplane")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let warning = model.networkWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct PhonePaddleMotionCard: View {
    let model: PhonePaddleControllerModel

    var body: some View {
        VStack(spacing: 16) {
            paddleStateGlyph
            Button(action: toggleMotion) {
                Label(model.isMotionRunning ? "Stop Motion" : "Start Motion", systemImage: model.isMotionRunning ? "stop.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
    }

    private var paddleStateGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(.black)
            Image(systemName: "figure.table.tennis")
                .font(.system(size: 96, weight: .semibold))
                .foregroundStyle(model.isMotionRunning ? .green : .white.opacity(0.42))
        }
        .aspectRatio(1.4, contentMode: .fit)
    }

    private func toggleMotion() {
        if model.isMotionRunning {
            model.stopMotion()
        } else {
            model.startMotion()
        }
    }
}

struct PhonePaddleCommandGrid: View {
    let model: PhonePaddleControllerModel

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                PhonePaddleCommandButton(title: "Calibrate", image: "scope", action: model.sendCalibrate)
                PhonePaddleCommandButton(title: "Serve", image: "play.fill", action: model.sendServe)
            }
            GridRow {
                PhonePaddleCommandButton(title: "Reset", image: "arrow.counterclockwise", action: model.sendReset)
                PhonePaddleCommandButton(title: "Pause", image: "pause.fill", action: model.sendPause)
            }
        }
    }
}

struct PhonePaddleCommandButton: View {
    let title: String
    let image: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: image)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
    }
}

struct PhonePaddleMetric: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension BouncyPaddleConnectionStatus {
    var compactPhonePaddleLabel: String {
        switch self {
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
}
