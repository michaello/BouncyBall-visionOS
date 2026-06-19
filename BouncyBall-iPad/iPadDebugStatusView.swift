#if !os(visionOS)
import SwiftUI

struct iPadDebugStatusView: View {
    let model: iPadTableTennisHostModel
    let isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? 10 : 0) {
            if isExpanded {
                iPadCameraDebugOverlay(frame: model.debugFrame)
                    .frame(width: 420, height: 250)
                    .accessibilityIdentifier("debugReplayOverlay")
                expandedMetrics
            } else {
                compactMetrics
            }
        }
    }

    private var compactMetrics: some View {
        HStack(spacing: 8) {
            iPadMetric("Replay", model.debugScenario.rawValue, width: 104)
            iPadMetric("Source", model.debugFrame?.source ?? "None", width: 116)
            iPadMetric("Seq", model.debugFrame.map { "\($0.sequence)" } ?? "0", width: 72)
        }
    }

    private var expandedMetrics: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                iPadMetric("Replay", model.debugScenario.rawValue, width: 104)
                iPadMetric("Source", model.debugFrame?.source ?? "None", width: 132)
                iPadMetric("Segment", model.debugFrame?.segment ?? "None", width: 116)
                iPadMetric("Seq", model.debugFrame.map { "\($0.sequence)" } ?? "0", width: 86)
            }
            iPadFrameVectorMetrics(frame: model.debugFrame, hitResult: model.lastCameraHitResult)
        }
    }
}
#endif
