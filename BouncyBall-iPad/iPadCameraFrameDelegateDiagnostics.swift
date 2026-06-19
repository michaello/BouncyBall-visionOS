#if !os(visionOS)
import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision
import os
import simd

extension iPadCameraFrameDelegate {
    func logFrameDiagnostics(timestamp: TimeInterval) {
        guard timestamp - lastDiagnosticLogTime >= 1 else { return }
        lastDiagnosticLogTime = timestamp
        let note = String(
            format: "frames=%llu hand=%llu skipped=%llu motion=%llu rejected=%llu errors=%llu handResults=%d roi=(%.2f,%.2f,%.2f,%.2f) motionChanged=%d motionWeight=%.1f visionMs=%.1f videoOrientation=%@ visionOrientation=%@ reason=%@",
            frameCount,
            handFrameCount,
            skippedAnalysisFrameCount,
            motionFrameCount,
            rejectedFrameCount,
            visionErrorFrameCount,
            lastHandResultCount,
            Float(lastHandRegionOfInterest.origin.x),
            Float(lastHandRegionOfInterest.origin.y),
            Float(lastHandRegionOfInterest.width),
            Float(lastHandRegionOfInterest.height),
            lastMotionChangedCount,
            lastMotionTotalWeight,
            lastVisionDurationMilliseconds,
            orientationDescription(videoOrientation),
            orientationDescription(lastVisionOrientation),
            lastDiagnosticReason
        )
        onDiagnostics?(note)
        NSLog(
            "[BouncyBallCamera] %@",
            note
        )
    }

    func orientationDescription(_ orientation: AVCaptureVideoOrientation) -> String {
        switch orientation {
        case .portrait:
            return "portrait"
        case .portraitUpsideDown:
            return "portraitUpsideDown"
        case .landscapeLeft:
            return "landscapeLeft"
        case .landscapeRight:
            return "landscapeRight"
        @unknown default:
            return "unknown"
        }
    }

    func orientationDescription(_ orientation: CGImagePropertyOrientation) -> String {
        switch orientation {
        case .up:
            return "up"
        case .upMirrored:
            return "upMirrored"
        case .down:
            return "down"
        case .downMirrored:
            return "downMirrored"
        case .left:
            return "left"
        case .leftMirrored:
            return "leftMirrored"
        case .right:
            return "right"
        case .rightMirrored:
            return "rightMirrored"
        }
    }

    func depthDataOutput(_ output: AVCaptureDepthDataOutput, didOutput depthData: AVDepthData, timestamp: CMTime, connection: AVCaptureConnection) {
        latestDepthData = depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
        onDepthAvailabilityChanged?(true)
    }

    func recognizedPoint(
        _ joint: VNHumanHandPoseObservation.JointName,
        in observation: VNHumanHandPoseObservation,
        minimumConfidence: VNConfidence = 0.18
    ) -> VNRecognizedPoint? {
        guard let point = try? observation.recognizedPoint(joint), point.confidence > minimumConfidence else {
            return nil
        }
        return point
    }

    func depthMeters(at normalizedPoint: SIMD2<Float>) -> Float? {
        guard let depthMap = latestDepthData?.depthDataMap else { return nil }
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(depthMap) else { return nil }
        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(depthMap)
        let x = max(0, min(Int(normalizedPoint.x * Float(width - 1)), width - 1))
        let y = max(0, min(Int((1 - normalizedPoint.y) * Float(height - 1)), height - 1))
        let row = baseAddress.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float32.self)
        let value = Float(row[x])
        guard value.isFinite, value > 0.08, value < 4.0 else { return nil }
        return value
    }
}
#endif
