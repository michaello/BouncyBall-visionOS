#if !os(visionOS)
import SwiftUI
import RealityKit

struct iPadHostStatusPanel: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("BouncyBall iPad", systemImage: "ipad.landscape")
                .font(.headline)
            HStack(spacing: 12) {
                iPadMetric("Input", model.inputMode.rawValue, width: 74)
                iPadMetric("Status", model.status, width: 92)
                iPadMetric("Contact", model.lastContact, width: 94)
                iPadMetric("Bounces", "\(model.bounceCount)", width: 64)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct iPadInputPanel: View {
    @Bindable var model: iPadTableTennisHostModel
    @Binding var inputDetailsExpanded: Bool

    private var canExpandInputDetails: Bool {
        model.inputMode == .debug || model.inputMode == .cameraHand
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            inputModePicker

            switch model.inputMode {
            case .debug:
                iPadDebugStatusView(model: model, isExpanded: inputDetailsExpanded)
            case .phone:
                iPadPhoneStatusView(model: model)
            case .cameraHand:
                iPadCameraStatusView(model: model, isExpanded: inputDetailsExpanded)
            case .manual:
                Text("Manual")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: inputDetailsExpanded ? 660 : 380, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var inputModePicker: some View {
        HStack(spacing: 8) {
            Picker("Input", selection: Binding(get: {
                model.inputMode
            }, set: { mode in
                model.inputMode = mode
            })) {
                ForEach(iPadPaddleInputMode.allCases) { mode in
                    Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 320)

            if canExpandInputDetails {
                Button(action: toggleInputDetails) {
                    Image(systemName: inputDetailsExpanded ? "chevron.up" : "chevron.down")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("toggleInputDetails")
                .accessibilityLabel(inputDetailsExpanded ? "Collapse camera details" : "Expand camera details")
            }
        }
    }

    private func toggleInputDetails() {
        withAnimation(.easeInOut(duration: 0.18)) {
            inputDetailsExpanded.toggle()
        }
    }
}

#endif
