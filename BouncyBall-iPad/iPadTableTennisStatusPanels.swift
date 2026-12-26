#if !os(visionOS)
import Foundation
import SwiftUI
import RealityKit
import BouncyBallCore

struct iPadHostStatusPanel: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("BouncyBall", systemImage: "figure.table.tennis")
                    .font(.headline)
                Menu {
                    Picker("Mode", selection: Binding(get: {
                        model.gameplay.selectedMode
                    }, set: model.selectGameMode)) {
                        ForEach(TableTennisGameMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.systemImage)
                                .tag(mode)
                                .accessibilityIdentifier("gameModeOption.\(mode.rawValue)")
                        }
                    }
                } label: {
                    Label(model.gameplay.selectedMode.displayName, systemImage: model.gameplay.selectedMode.systemImage)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("gameModePicker")

                if model.gameplay.selectedMode == .arcadeMatch {
                    Picker("AI", selection: Binding(get: {
                        model.gameplay.selectedAI
                    }, set: { model.gameplay.selectedAI = $0 })) {
                        ForEach(AIArchetype.allCases) { profile in
                            Text(profile.rawValue.capitalized)
                                .tag(profile)
                                .accessibilityIdentifier("aiArchetypeOption.\(profile.rawValue)")
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 110)
                    .accessibilityIdentifier("aiArchetypePicker")
                }
            }
            HStack(spacing: 12) {
                iPadMetric("Input", model.inputMode.rawValue, width: 72)
                iPadMetric("Status", model.status, width: 76)
                iPadMetric("Contact", model.lastContact, width: 74)
                iPadMetric("Game", model.gameplay.scoreLabel, width: 62)
                iPadMetric("Detail", model.gameplay.detailLabel, width: 72)
                iPadMetric("Bounces", "\(model.bounceCount)", width: 56)
            }
            if model.showBallDebugHUD {
                Divider()
                iPadBallDebugHUD(model: model)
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

            if model.gameplay.isPlayground {
                iPadPlaygroundStatusView(model: model)
            } else {
                switch model.inputMode {
                case .twoPlayer:
                    iPadTwoPlayerStatusView(model: model)
                case .debug:
                    iPadDebugStatusView(model: model, isExpanded: inputDetailsExpanded)
                case .phone:
                    iPadPhoneStatusView(model: model)
                case .cameraHand:
                    iPadCameraStatusView(model: model, isExpanded: inputDetailsExpanded)
                case .manual:
                    Text("Touch Hit or connect a motion controller to play.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !model.gameplay.isPlayground && (model.inputMode == .debug || model.inputMode == .cameraHand) {
                Divider()
                iPadGuidedCapturePanel(model: model)
            }

            if model.inputMode == .debug || model.inputMode == .cameraHand {
                Divider()
                iPadBallDebugConfigPanel(model: model)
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
            .frame(width: 360)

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

struct iPadPlaygroundStatusView: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Playground", systemImage: model.gameplay.selectedMode.systemImage)
                .font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                iPadMetric("Score", model.gameplay.scoreLabel, width: 70)
                iPadMetric("Streak", "\(currentStreak)", width: 70)
                iPadMetric("Best", "\(model.gameplay.snapshot.bestStreak)", width: 70)
                if let time = model.gameplay.snapshot.remainingTime {
                    iPadMetric("Time", String(format: "%.0fs", time), width: 70)
                }
            }
            Text(model.gameplay.lastAnnouncement)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.cyan)
            Text(playgroundInstruction)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(width: 340, alignment: .leading)
        }
    }

    private var currentStreak: Int {
        model.gameplay.selectedMode == .freeWall
            ? model.gameplay.snapshot.score
            : model.gameplay.snapshot.streak
    }

    private var playgroundInstruction: String {
        switch model.gameplay.selectedMode {
        case .arcadeMatch: ""
        case .freeWall: "Keep the ball alive against the wall and build your longest return streak."
        case .targetPractice: "Aim for the glowing wall target before the timer expires."
        case .precisionGrid: "Clear all nine wall zones with accurate returns."
        case .comboRush: "Chain accurate hits to raise the multiplier and trigger bigger effects."
        case .spinLab: "Match the requested spin using your paddle angle and swing path."
        case .servePractice: "Land legal serves inside the highlighted service target."
        }
    }
}

struct iPadTwoPlayerStatusView: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Two-player rally", systemImage: "person.2.fill")
                .font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                iPadMetric("Left", "\(model.leftScore)", width: 62)
                iPadMetric("Right", "\(model.rightScore)", width: 62)
                iPadMetric("Rally", "\(model.twoPlayerRallyCount)", width: 68)
            }
            Text("AI paddles rally from both ends. Use Serve to restart the point.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(width: 340, alignment: .leading)
        }
    }
}

struct iPadBallDebugHUD: View {
    let model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Ball", systemImage: "circle.fill")
                .font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                iPadMetric("Pos", vector(model.ballDebugPosition), width: 118)
                iPadMetric("Vel", vector(model.ballDebugVelocity), width: 118)
                iPadMetric("Speed", String(format: "%.2fm/s", model.ballDebugSpeed), width: 74)
                iPadMetric("Size", String(format: "%.2fcm", model.activeBallRadius * 100), width: 68)
            }
        }
    }

    private func vector(_ value: SIMD3<Float>) -> String {
        String(format: "%.2f %.2f %.2f", value.x, value.y, value.z)
    }
}

struct iPadBallDebugConfigPanel: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ball debug", systemImage: "scope")
                .font(.caption.weight(.semibold))

            HStack(spacing: 14) {
                Toggle(isOn: $model.showProjectedTrajectory) {
                    Label("Prediction", systemImage: "point.3.connected.trianglepath.dotted")
                }
                Toggle(isOn: $model.showBallDebugHUD) {
                    Label("HUD", systemImage: "rectangle.inset.filled")
                }
            }
            .font(.caption)

            iPadFloatSliderRow(
                title: "Ball size",
                value: $model.ballRadiusScale,
                range: 0.55...1.85,
                step: 0.05,
                valueText: String(format: "%.0f%%", model.ballRadiusScale * 100)
            )
            iPadFloatSliderRow(
                title: "Hit speed",
                value: $model.hitSpeedScale,
                range: 0.55...1.55,
                step: 0.05,
                valueText: String(format: "%.0f%%", model.hitSpeedScale * 100)
            )
        }
    }
}

struct iPadFloatSliderRow: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let valueText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption)
                Spacer()
                Text(valueText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

struct iPadGuidedCapturePanel: View {
    @Bindable var model: iPadTableTennisHostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Guided capture", systemImage: "target")
                .font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                iPadMetric("Step", model.guidedCaptureProgressLabel, width: 58)
                iPadMetric("Phase", model.guidedCapturePhase.rawValue.capitalized, width: 78)
                iPadMetric("Result", model.guidedCaptureLastResult, width: 120)
            }
            Text(model.guidedCaptureInstruction)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(width: 340, alignment: .leading)

            HStack(spacing: 8) {
                Button(action: primaryAction) {
                    Label(primaryTitle, systemImage: primaryIcon)
                        .frame(width: 138)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(action: model.repeatGuidedCaptureStep) {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.guidedCapturePhase == .idle || model.guidedCapturePhase == .complete)
                .accessibilityLabel("Repeat guided step")

                Button(action: model.advanceGuidedCaptureStep) {
                    Image(systemName: "chevron.right")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.guidedCapturePhase == .idle || model.guidedCapturePhase == .complete)
                .accessibilityLabel("Next guided step. Stops current recording first and waits.")

                Button(action: model.endGuidedCaptureSession) {
                    Image(systemName: "xmark.circle")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.guidedCapturePhase == .idle)
                .accessibilityLabel("End guided session")
            }
        }
    }

    private var primaryTitle: String {
        switch model.guidedCapturePhase {
        case .idle, .complete:
            "Record"
        case .ready:
            "Record"
        case .recording:
            "Stop"
        }
    }

    private var primaryIcon: String {
        switch model.guidedCapturePhase {
        case .idle, .complete:
            "record.circle"
        case .ready:
            "record.circle"
        case .recording:
            "stop.fill"
        }
    }

    private func primaryAction() {
        switch model.guidedCapturePhase {
        case .idle, .complete:
            model.startGuidedCaptureRecording()
        case .ready:
            model.startGuidedCaptureRecording()
        case .recording:
            model.stopGuidedCaptureRecording()
        }
    }
}

#endif
