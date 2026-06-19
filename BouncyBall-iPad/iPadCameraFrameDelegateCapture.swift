#if !os(visionOS)
import AVFoundation
import Foundation
import Vision

extension iPadCameraFrameDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let timestamp = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        frameCount += 1
        lastMotionChangedCount = 0
        lastMotionTotalWeight = 0
        guard shouldRunVisionAnalysis(at: timestamp) else {
            skippedAnalysisFrameCount += 1
            return
        }

        let analysisStart = Date().timeIntervalSinceReferenceDate
        let preferredOrientation = iPadCameraOrientation.visionImageOrientation(for: videoOrientation, mirrored: true)
        let forceFullSearch = shouldRunFullOrientationSearch(at: timestamp)

        do {
            let orientations = iPadCameraOrientation.candidateVisionOrientations(
                preferred: preferredOrientation,
                lastSuccessful: lastSuccessfulVisionOrientation,
                forceFullSearch: forceFullSearch
            )

            for visionOrientation in orientations {
                lastVisionOrientation = visionOrientation
                request.regionOfInterest = Self.fullRegionOfInterest
                lastHandRegionOfInterest = request.regionOfInterest
                let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: visionOrientation, options: [:])
                try handler.perform([request])

                lastHandResultCount = request.results?.count ?? 0

                if let handSample = makeHandSample(timestamp: timestamp) {
                    handFrameCount += 1
                    lastSuccessfulVisionOrientation = visionOrientation
                    lastDiagnosticReason = "hand"
                    lastVisionDurationMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - analysisStart) * 1000
                    logFrameDiagnostics(timestamp: timestamp)
                    onSample?(handSample)
                    return
                }
            }
        } catch {
            visionErrorFrameCount += 1
            lastDiagnosticReason = "vision-error \(error.localizedDescription)"
            lastVisionDurationMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - analysisStart) * 1000
            logFrameDiagnostics(timestamp: timestamp)
            onSample?(nil)
            return
        }

        rejectedFrameCount += 1
        lastDiagnosticReason = "no-hand"
        lastVisionDurationMilliseconds = max(0, Date().timeIntervalSinceReferenceDate - analysisStart) * 1000
        logFrameDiagnostics(timestamp: timestamp)
        onSample?(nil)
    }

    func shouldRunVisionAnalysis(at timestamp: TimeInterval) -> Bool {
        let minimumFrameInterval: TimeInterval = 1.0 / 30.0
        guard let lastVisionAnalysisTimestamp else {
            lastVisionAnalysisTimestamp = timestamp
            return true
        }
        guard timestamp - lastVisionAnalysisTimestamp >= minimumFrameInterval else {
            return false
        }
        self.lastVisionAnalysisTimestamp = timestamp
        return true
    }

    func shouldRunFullOrientationSearch(at timestamp: TimeInterval) -> Bool {
        let minimumSearchInterval: TimeInterval = lastSuccessfulVisionOrientation == nil ? 0.35 : 0.75
        guard let lastFullOrientationSearchTimestamp else {
            self.lastFullOrientationSearchTimestamp = timestamp
            return true
        }
        guard timestamp - lastFullOrientationSearchTimestamp >= minimumSearchInterval else {
            return false
        }
        self.lastFullOrientationSearchTimestamp = timestamp
        return true
    }
}
#endif
