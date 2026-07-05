#if !os(visionOS)
import SwiftUI

struct iPadCameraStatusView: View {
    let model: iPadTableTennisHostModel
    let isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? 10 : 0) {
            if isExpanded {
                expandedCameraStatus
            } else {
                compactCameraStatus
            }
        }
    }

    private var compactCameraStatus: some View {
        HStack(alignment: .top, spacing: 10) {
            iPadCameraPreviewView(session: model.cameraInput.captureSession)
                .frame(width: 90, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("cameraPreviewCompact")
            VStack(alignment: .leading, spacing: 7) {
                Text(model.cameraInput.status)
                    .font(.caption.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: 240, alignment: .leading)
                HStack(spacing: 8) {
                    iPadMetric("Conf", "\(Int((model.handConfidence * 100).rounded()))%", width: 58)
                    iPadMetric("Depth", model.handDepthAvailable ? "Approx" : "2D approx", width: 78)
                    iPadMetric("Age", model.handSampleAgeMilliseconds.map { "\(Int($0)) ms" } ?? "----", width: 72)
                }
                if let warning = model.cameraInput.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
        }
    }

    private var expandedCameraStatus: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                iPadCameraPreviewView(session: model.cameraInput.captureSession)
                    .frame(width: 140, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.cameraInput.status)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: 132, alignment: .leading)
                    HStack(spacing: 10) {
                        iPadMetric("Source", model.cameraInput.latestSample?.source ?? "None", width: 116)
                        iPadMetric("Confidence", "\(Int((model.handConfidence * 100).rounded()))%", width: 96)
                        iPadMetric("Depth", model.handDepthAvailable ? "Approx Z" : "2D approx", width: 96)
                        iPadMetric("6DOF", "Approx", width: 72)
                        iPadMetric("Seq", "\(model.cameraInput.sampleCounter)", width: 104)
                        iPadMetric("Age", model.handSampleAgeMilliseconds.map { "\(Int($0)) ms" } ?? "----", width: 104)
                    }
                    if let warning = model.cameraInput.warning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            iPadCameraDebugOverlay(frame: model.debugFrame)
                .frame(width: 420, height: 250)
                .accessibilityIdentifier("cameraDebugOverlay")
            iPadFrameVectorMetrics(frame: model.debugFrame, hitResult: model.lastCameraHitResult)
        }
    }
}
#endif
