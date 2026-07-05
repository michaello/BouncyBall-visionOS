#if os(visionOS)
import ARKit
import RealityKit
import Spatial
import simd

// Tracks a physical paddle when a Create ML reference object is bundled as
// PaddleReference.referenceobject. Without that asset this only reports status.
extension TableTennisExperienceModel {
    func startPaddleObjectTracking() {
        objectTrackingTask?.cancel()
        objectTrackingTask = nil

        guard let referenceURL = Bundle.main.url(forResource: "PaddleReference", withExtension: "referenceobject") else {
            objectTrackingStatus = "No paddle reference object bundled"
            return
        }
        guard ObjectTrackingProvider.isSupported else {
            objectTrackingStatus = "Object tracking unsupported"
            return
        }

        objectTrackingStatus = "Loading paddle reference"
        objectTrackingTask = Task { @MainActor [weak self] in
            do {
                let referenceObject = try await Self.loadPaddleReferenceObject(from: referenceURL)
                guard let self, !Task.isCancelled else { return }
                let provider = ObjectTrackingProvider(referenceObjects: [referenceObject])
                _ = await self.objectTrackingSession.requestAuthorization(for: [.worldSensing])
                try await self.objectTrackingSession.run([provider])
                self.objectTrackingStatus = "Waiting for paddle"
                for await update in provider.anchorUpdates {
                    guard !Task.isCancelled else { break }
                    self.processPaddleObjectAnchor(update.anchor)
                }
            } catch {
                self?.objectTrackingStatus = "Object tracking failed: \(error.localizedDescription)"
            }
        }
    }

    func stopPaddleObjectTracking() {
        guard objectTrackingTask != nil else { return }
        objectTrackingTask?.cancel()
        objectTrackingTask = nil
        objectTrackingSession.stop()
        trackedPaddleMetricTransform = nil
        trackedPaddleRenderedTransform = nil
        objectTrackingStatus = "Object tracking stopped"
    }

    func processPaddleObjectAnchor(_ anchor: ObjectAnchor) {
        guard anchor.isTracked else {
            trackedPaddleMetricTransform = nil
            trackedPaddleRenderedTransform = nil
            objectTrackingStatus = "Paddle lost"
            return
        }
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            // Physics reads want the raw metric pose. The display-corrected pose is only for drawing.
            trackedPaddleMetricTransform = anchor.coordinateSpace(correction: .none).ancestorFromSpaceTransformFloat().matrix
            trackedPaddleRenderedTransform = anchor.coordinateSpace(correction: .rendered).ancestorFromSpaceTransformFloat().matrix
        } else {
            trackedPaddleMetricTransform = anchor.originFromAnchorTransform
            trackedPaddleRenderedTransform = anchor.originFromAnchorTransform
        }
        #else
        trackedPaddleMetricTransform = anchor.originFromAnchorTransform
        trackedPaddleRenderedTransform = anchor.originFromAnchorTransform
        #endif
        objectTrackingStatus = "Tracking paddle"
    }

    static func loadPaddleReferenceObject(from url: URL) async throws -> ReferenceObject {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            var configuration = ReferenceObject.Configuration()
            configuration.highFrameRateTrackingEnabled = true
            return try await ReferenceObject(from: url, configuration: configuration)
        }
        #endif
        return try await ReferenceObject(from: url)
    }
}
#endif
