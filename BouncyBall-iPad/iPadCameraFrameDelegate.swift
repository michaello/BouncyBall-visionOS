#if !os(visionOS)
import AVFoundation
import CoreGraphics
import Foundation
import Vision
import simd

final class iPadCameraFrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureDepthDataOutputDelegate {
    var onSample: ((iPadCameraHandSample?) -> Void)?
    var onDepthAvailabilityChanged: ((Bool) -> Void)?
    var onDiagnostics: ((String) -> Void)?
    var videoOrientation: AVCaptureVideoOrientation = .landscapeRight {
        didSet {
            if oldValue != videoOrientation {
                lastSuccessfulVisionOrientation = nil
                lastPoint = nil
                lastHandRegionOfInterest = Self.fullRegionOfInterest
            }
        }
    }

    let request = VNDetectHumanHandPoseRequest()
    var latestDepthData: AVDepthData?
    var lastPoint: SIMD2<Float>?
    var lastTimestamp: TimeInterval?
    var sequence: UInt64 = 0
    var previousMotionGrid: [UInt8]?
    var previousMotionGridSize = SIMD2<Int>(0, 0)
    var frameCount: UInt64 = 0
    var handFrameCount: UInt64 = 0
    var motionFrameCount: UInt64 = 0
    var rejectedFrameCount: UInt64 = 0
    var visionErrorFrameCount: UInt64 = 0
    var skippedAnalysisFrameCount: UInt64 = 0
    var lastDiagnosticLogTime: TimeInterval = 0
    var lastDiagnosticReason = "starting"
    var lastVisionOrientation: CGImagePropertyOrientation = .up
    var lastSuccessfulVisionOrientation: CGImagePropertyOrientation?
    var lastVisionAnalysisTimestamp: TimeInterval?
    var lastFullOrientationSearchTimestamp: TimeInterval?
    var lastVisionDurationMilliseconds: Double = 0
    var lastHandResultCount = 0
    var lastMotionChangedCount = 0
    var lastMotionTotalWeight: Float = 0
    var lastHandRegionOfInterest = CGRect(x: 0, y: 0, width: 1, height: 1)
    let trackedJoints: [VNHumanHandPoseObservation.JointName] = [
        .wrist,
        .thumbCMC, .thumbMP, .thumbIP, .thumbTip,
        .indexMCP, .indexPIP, .indexDIP, .indexTip,
        .middleMCP, .middlePIP, .middleDIP, .middleTip,
        .ringMCP, .ringPIP, .ringDIP, .ringTip,
        .littleMCP, .littlePIP, .littleDIP, .littleTip
    ]

    override init() {
        super.init()
        request.maximumHandCount = 1
    }

    static var fullRegionOfInterest: CGRect {
        CGRect(x: 0, y: 0, width: 1, height: 1)
    }
}
#endif
