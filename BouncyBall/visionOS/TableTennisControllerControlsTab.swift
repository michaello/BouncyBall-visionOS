#if os(visionOS)
import SwiftUI

struct TableTennisControllerControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            paddleModePicker
            controllerStatus
            browsingButtons
            controllerModeButtons

            Text("Last contact: \(model.lastContact)")
                .font(.headline)
        }
        .padding(.top, 10)
    }

    private var paddleModePicker: some View {
        Picker("Paddle mode", selection: Binding(get: {
            model.paddleMode
        }, set: { newMode in
            model.setPaddleMode(newMode)
        })) {
            ForEach(TableTennisPaddleMode.allCases) { mode in
                Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    private var controllerStatus: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                TableTennisMetric("Status", model.controllerStatus.label)
                TableTennisMetric("Sample age", model.lastControllerSampleAgeMilliseconds.map { "\(Int($0))ms" } ?? "--")
            }
            HStack(spacing: 14) {
                TableTennisMetric("Latency", model.controllerLatencyMilliseconds.map { "\(Int($0))ms" } ?? "--")
                TableTennisMetric("Rate", "\(Int(model.controllerSampleRate.rounded()))Hz")
            }
            HStack(spacing: 14) {
                TableTennisMetric("Calibration", model.controllerCalibrated ? "Set" : "Missing")
                TableTennisMetric("Sample", "\(model.lastControllerSequence)")
            }
            Text(model.controllerDeviceName)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let battery = model.controllerBatteryState {
                Label(battery, systemImage: "battery.75")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let warning = model.controllerWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
    }

    private var browsingButtons: some View {
        HStack(spacing: 10) {
            Button(action: model.startPhoneControllerBrowsing) {
                Label("Browse", systemImage: "dot.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button(action: model.disconnectPhoneController) {
                Label("Disconnect", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var controllerModeButtons: some View {
        HStack(spacing: 10) {
            Button(action: model.calibratePhoneController) {
                Label("Calibrate", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(action: selectPhoneController) {
                Label("Phone paddle", systemImage: "iphone.gen3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func selectPhoneController() {
        model.setPaddleMode(.phoneController)
    }
}
#endif
