#if !os(visionOS)
import SwiftUI
import simd

struct iPadFrameVectorMetrics: View {
    let frame: iPadCameraDebugFrame?
    let hitResult: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                iPadMetric("Raw", vector3(frame?.rawPoint), width: 152)
                iPadMetric("Filt", vector3(frame?.filteredPoint), width: 152)
                iPadMetric("Vel", vector2(frame?.velocity), width: 116)
                iPadMetric("Rot", rotation2(frame), width: 116)
            }
            HStack(spacing: 10) {
                iPadMetric("Paddle", vector3(frame?.renderedPaddle), width: 152)
                iPadMetric("Ball", vector3(frame?.ball), width: 152)
                iPadMetric("Depth", depthText(frame), width: 116)
                iPadMetric("Step", frame.map { String(format: "%.3f", $0.renderedStep) } ?? "0.000", width: 84)
                iPadMetric("Hit", hitResult, width: 112)
            }
        }
    }

    private func vector2(_ value: SIMD2<Float>?) -> String {
        guard let value else { return "0.00,0.00" }
        return String(format: "%.2f,%.2f", value.x, value.y)
    }

    private func vector3(_ value: SIMD3<Float>?) -> String {
        guard let value else { return "0.00,0.00,0.00" }
        return String(format: "%.2f,%.2f,%.2f", value.x, value.y, value.z)
    }

    private func rotation2(_ frame: iPadCameraDebugFrame?) -> String {
        guard let frame else { return "0.00,0.00" }
        return String(format: "%.2f,%.2f", frame.yaw, frame.pitch)
    }

    private func depthText(_ frame: iPadCameraDebugFrame?) -> String {
        guard let frame else { return "0.00,0.00" }
        return String(format: "%.2f,%.2f", frame.filteredPoint.z, frame.depthDelta)
    }
}
#endif
