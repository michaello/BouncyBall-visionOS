#if !os(visionOS)
import Foundation
import simd

extension iPadTableTennisHostModel {
    func cameraPoint(from sample: iPadCameraHandSample) -> SIMD3<Float> {
        let fallbackDepth: Float = 0.62
        let rawDepth = sample.depthMeters ?? fallbackDepth
        if sample.source.hasPrefix("Hand") || sample.source == "Wrist" || sample.source.hasPrefix("Replay") {
            return SIMD3<Float>(sample.wristX, sample.wristY, rawDepth)
        }
        return SIMD3<Float>(sample.centerX, sample.centerY, rawDepth)
    }

    func shapedAxis(_ value: Float) -> Float {
        let clamped = max(-1, min(value, 1))
        let magnitude = pow(abs(clamped), 0.72)
        return clamped >= 0 ? magnitude : -magnitude
    }

    func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        a + (b - a) * max(0, min(t, 1))
    }
}
#endif
