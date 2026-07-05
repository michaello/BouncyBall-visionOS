#if os(visionOS)
import SwiftUI
import simd

struct TableTennisPhysicsControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TableTennisSliderRow(title: "Hit speed", value: $model.hitSpeed, range: 1.0...5.2, step: 0.1, unit: "m/s")
            TableTennisSliderRow(title: "Lift", value: $model.hitLift, range: 0.15...0.95, step: 0.01, unit: "")
            TableTennisSliderRow(title: "Topspin", value: $model.topSpin, range: -60...60, step: 1, unit: "rad/s")
            TableTennisSliderRow(title: "Sidespin", value: $model.sideSpin, range: -40...40, step: 1, unit: "rad/s")

            Toggle(isOn: $model.showTrajectory) {
                Label("Trail dots", systemImage: "point.3.connected.trianglepath.dotted")
            }

            Divider()
            ballDebugControls
            Divider()
            ballDebugMetrics
            Divider()
            TableTennisPeakList(peakHeights: model.peakHeights)
        }
        .padding(.top, 10)
    }

    private var ballDebugControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ball debug")
                .font(.headline)
            Toggle(isOn: $model.showProjectedTrajectory) {
                Label("Projected trajectory", systemImage: "scope")
            }
            Toggle(isOn: $model.showBallDebugHUD) {
                Label("Corner telemetry", systemImage: "rectangle.inset.filled")
            }
            TableTennisSliderRow(title: "Ball size", value: $model.ballRadiusScale, range: 0.55...1.85, step: 0.05, unit: "x")
            TableTennisSliderRow(title: "Speed scale", value: $model.hitSpeedScale, range: 0.55...1.55, step: 0.05, unit: "x")
        }
    }

    private var ballDebugMetrics: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ], alignment: .leading, spacing: 8) {
            TableTennisMetric("Pos", vector(model.ballDebugPosition))
            TableTennisMetric("Vel", vector(model.ballDebugVelocity))
            TableTennisMetric("Spin", vector(model.ballDebugAngularVelocity))
            TableTennisMetric("Radius", String(format: "%.3fm", model.activeBallRadius))
        }
    }

    private func vector(_ value: SIMD3<Float>) -> String {
        String(format: "%.2f %.2f %.2f", value.x, value.y, value.z)
    }
}

struct TableTennisDiagnosticsControlsTab: View {
    @Bindable var model: TableTennisExperienceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            diagnosticsButtons
            Divider()
            scoreSummary
            Divider()
            visualQualityControls
            Divider()
            guidedCaptureControls
            Divider()
            handTraceControls
        }
        .padding(.top, 10)
    }

    private var diagnosticsButtons: some View {
        VStack(spacing: 10) {
            Button(action: showTableSimulation) {
                Label("Show table simulation", systemImage: "tablecells")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button(action: showBounceDiagnostics) {
                Label("Show bounce diagnostics", systemImage: "chart.xyaxis.line")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var scoreSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            TableTennisMetric("Score", "\(model.leftScore)-\(model.rightScore)")
            TableTennisMetric("Shots", "\(model.rallyShotCount)")
            Text(model.rallyStatus)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
    }

    private var visualQualityControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Visual quality", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button(action: model.rebuildVisualOnlyEntities) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .help("Rebuild visual-only entities")
            }

            Picker("Quality", selection: $model.visualQuality) {
                ForEach(TableTennisVisualQuality.allCases) { quality in
                    Label(quality.rawValue, systemImage: quality.systemImage)
                        .tag(quality)
                }
            }
            .pickerStyle(.segmented)

            Toggle(isOn: $model.showProceduralTableVisual) {
                Label("Procedural table compare", systemImage: "square.split.2x1")
            }
            .disabled(!model.authoredTableVisualLoaded)
            .help(model.authoredTableVisualLoaded ? "Switch between authored USD and procedural fallback visuals" : "Authored USD table did not load")

            Text(model.visualFeatureStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], alignment: .leading, spacing: 8) {
                visualStatusTile("Fallback", model.visualShadowStatus)
                visualStatusTile("Native", model.visualNativeShadowStatus)
                visualStatusTile("Asset", model.visualAssetStatus)
                visualStatusTile("Lightmap", model.visualLightmapStatus)
                visualStatusTile("Projection", model.visualProjectionStatus)
                visualStatusTile("Room light", model.visualPhysicalLightingStatus)
                visualStatusTile("Thermal", model.visualThermalStatus.replacingOccurrences(of: "Thermal ", with: ""))
                visualStatusTile("LOD", model.visualLodStatus)
                visualStatusTile("Audio", model.spatialAudioStatus)
                visualStatusTile("Paddle track", model.objectTrackingStatus)
            }

            Text(model.realityKit27VisualAPIsAvailable
                 ? "xrOS 27 native visual APIs are compiled in; active paths are shown above."
                 : "Fallback build: native soft shadows, projective textures, room lighting, and lightmap APIs require the xrOS 27 SDK.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func visualStatusTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var guidedCaptureControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guided troubleshooting")
                        .font(.headline)
                    Text(model.currentGuidedCaptureStep.name)
                        .font(.callout.weight(.semibold))
                }
                Spacer()
                Text(model.guidedCaptureProgressLabel)
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 64, alignment: .trailing)
            }

            HStack(spacing: 12) {
                TableTennisMetric("Phase", model.guidedCapturePhase.rawValue.capitalized)
                TableTennisMetric("Result", model.guidedCaptureLastResult)
                TableTennisMetric("Recorded", "\(model.guidedCaptureRecordedStepCount)")
            }

            Text(model.guidedCaptureInstruction)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Text(model.guidedCaptureStatusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            Button(action: model.performGuidedCapturePrimaryAction) {
                Label(model.guidedCapturePrimaryTitle, systemImage: model.guidedCapturePrimaryIcon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            HStack(spacing: 8) {
                Button(action: model.repeatGuidedCaptureStep) {
                    Label("Repeat", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.guidedCapturePhase == .idle || model.guidedCapturePhase == .complete)
                .help("Repeat current guided step. Stops recording if active.")

                Button(action: model.endGuidedCaptureSession) {
                    Label("End", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.guidedCapturePhase == .idle)
                .help("End guided session")
            }
        }
    }

    private var handTraceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hand trace")
                .font(.headline)
            HStack(spacing: 12) {
                TableTennisMetric("Samples", "\(model.handTraceSampleCount)")
                TableTennisMetric("Events", "\(model.handTraceEventCount)")
                TableTennisMetric("Replay", "\(model.handTraceReplayFrameCount)")
            }
            Text(model.handTraceFileName)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Toggle(isOn: $model.handTraceRecordingEnabled) {
                Label("Record pose trace", systemImage: "record.circle")
            }

            Button(action: model.loadLatestHandTraceReplay) {
                Label("Load latest trace", systemImage: "doc.text.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Toggle(isOn: Binding(get: {
                model.handTraceReplayEnabled
            }, set: { enabled in
                model.setHandTraceReplayEnabled(enabled)
            })) {
                Label("Replay loaded trace", systemImage: "play.rectangle.on.rectangle")
            }

            Text(model.handTraceReplayStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func showTableSimulation() {
        model.showDiagnostics = false
    }

    private func showBounceDiagnostics() {
        model.showDiagnostics = true
    }
}
#endif
