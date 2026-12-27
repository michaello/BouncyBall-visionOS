import BouncyBallCore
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

            Text(model.isConnected
                 ? "Calibrate your reach, then tap Serve. Turn to aim and swing forward to hit."
                 : "On the same Wi-Fi, select Phone on iPad. Allow Local Network on both devices.")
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
            if let step = model.step {
                VStack(spacing: 12) {
                    Image(systemName: step == .center ? "scope" : (step == .left ? "arrow.left" : "arrow.right"))
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    Text(model.calibrationHint ?? step.prompt)
                        .multilineTextAlignment(.center)
                    Button(step.rawValue, action: model.sendCalibrate)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    Button("Cancel") {
                        SessionRecorder.shared.event("calibration.cancel")
                        model.step = nil
                        model.calibrationHint = nil
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                paddleStateGlyph
            }
            #if DEBUG && targetEnvironment(simulator)
            Button(action: model.toggleSimulatedMotion) {
                Label(model.isMotionRunning ? "Stop simulated tilt" : "Simulate tilt",
                      systemImage: model.isMotionRunning ? "stop.fill" : "iphone.gen3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            #else
            Button(action: startMotion) {
                Label(model.isMotionRunning ? "Motion Active" : "Start Motion", systemImage: model.isMotionRunning ? "checkmark.circle.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isMotionRunning)
            #endif
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
    }

    private var paddleStateGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(.black)
            #if DEBUG && targetEnvironment(simulator)
            Image(systemName: "iphone.gen3")
                .font(.system(size: 90))
                .foregroundStyle(model.isMotionRunning ? .green : .secondary)
                .rotationEffect(.radians(Double(model.simulatedTilt)))
                .offset(x: CGFloat(max(-0.30, min(0.30, model.simulatedTilt))) * 230)
            #else
            Image(systemName: "figure.table.tennis")
                .font(.system(size: 96, weight: .semibold))
                .foregroundStyle(model.isMotionRunning ? .green : .white.opacity(0.42))
            #endif
        }
        .aspectRatio(2.2, contentMode: .fit)
    }

    private func startMotion() {
        model.startMotion()
    }
}

struct PhonePaddleCommandGrid: View {
    let model: PhonePaddleControllerModel

    var body: some View {
        if model.step == nil {
            controls
        }
    }

    private var controls: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                PhonePaddleCommandButton(title: "Calibrate", image: "scope", action: model.sendCalibrate)
                    .disabled(!model.isConnected || !model.isMotionRunning)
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

extension BouncyPaddleConnectionStatus {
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
