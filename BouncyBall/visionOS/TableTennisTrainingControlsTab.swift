#if os(visionOS)
import SwiftUI

struct TableTennisTrainingControlsTab: View {
    @Bindable var model: TableTennisExperienceModel
    let onToggleHandInputSpace: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            dropSurfacePicker
            TableTennisSliderRow(title: "Drop clearance", value: $model.dropClearance, range: 0.05...1.20, step: 0.005, unit: "m")
            dropButton
            clearancePresetButtons

            Divider()
            manualHitButton
            handInputControls
            simulatedHandControls
        }
        .padding(.top, 10)
    }

    private var dropSurfacePicker: some View {
        Picker("Target", selection: $model.dropSurface) {
            ForEach(TableTennisDropSurface.allCases) { surface in
                Text(surface.rawValue).tag(surface)
            }
        }
        .pickerStyle(.segmented)
    }

    private var dropButton: some View {
        Button(action: model.drop) {
            Label("Drop one ball", systemImage: "arrow.down.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private var clearancePresetButtons: some View {
        HStack(spacing: 10) {
            Button("0.10m") { setDropClearance(0.10) }
            Button("0.305m") { setDropClearance(0.305) }
            Button("0.50m") { setDropClearance(0.50) }
            Button("1.00m") { setDropClearance(1.00) }
        }
        .buttonStyle(.bordered)
    }

    private var manualHitButton: some View {
        Button(action: model.scriptedHandHit) {
            Label("Manual hit", systemImage: "hand.tap.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private var handInputControls: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Real hand input")
                    .font(.headline)
                Text(model.handTrackingStatus)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("\(model.handTrackingSourceLabel) - \(model.handPaddleMounted ? "Paddle mounted" : "No paddle")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button(action: onToggleHandInputSpace) {
                Label(model.handInputSpaceOpen ? "Disable" : "Enable", systemImage: "hand.point.up.left.fill")
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var simulatedHandControls: some View {
        #if targetEnvironment(simulator)
        Toggle(isOn: Binding(get: {
            model.simulatedHandInputEnabled
        }, set: { enabled in
            model.setSimulatedHandInputEnabled(enabled)
        })) {
            Label("Simulated right hand", systemImage: "hand.raised.fill")
        }

        Button(action: model.triggerSimulatedHandSwing) {
            Label("Sim swing", systemImage: "waveform.path.ecg")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        #endif
    }

    private func setDropClearance(_ value: Float) {
        model.dropClearance = value
        model.drop()
    }
}
#endif
