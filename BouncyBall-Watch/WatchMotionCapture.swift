#if os(watchOS)
import CoreMotion
import Foundation

@MainActor
final class WatchMotionCapture {
    static let requestedSampleRate: Double = 50
    static let batchSize = 2

    private let motionManager = CMMotionManager()
    private(set) var streamID: UUID?
    private(set) var sequence: UInt64 = 0
    private var pendingFrames: [BouncyPaddleInputFrame] = []

    var onMessage: ((BouncyPaddleMessage) -> Void)?
    var onFailure: ((String) -> Void)?

    var isRunning: Bool {
        motionManager.isDeviceMotionActive
    }

    @discardableResult
    func start() -> BouncyPaddleStreamDescriptor? {
        guard motionManager.isDeviceMotionAvailable else {
            onFailure?("Apple Watch motion is unavailable")
            return nil
        }
        if motionManager.isDeviceMotionActive, let streamID {
            return descriptor(streamID: streamID)
        }

        let streamID = UUID()
        self.streamID = streamID
        sequence = 0
        pendingFrames.removeAll(keepingCapacity: true)
        let descriptor = descriptor(streamID: streamID)
        onMessage?(.streamStarted(descriptor))

        motionManager.deviceMotionUpdateInterval = 1.0 / Self.requestedSampleRate
        motionManager.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: .main) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                self.onFailure?(error.localizedDescription)
                self.stop(reason: .sourceUnavailable)
                return
            }
            guard let motion else { return }
            self.capture(motion, streamID: streamID)
        }
        return descriptor
    }

    func stop(reason: BouncyPaddleStreamEndReason) {
        motionManager.stopDeviceMotionUpdates()
        flushPendingFrames()
        if let streamID {
            onMessage?(.streamEnded(.init(
                streamID: streamID,
                reason: reason,
                finalSequence: sequence == 0 ? nil : sequence
            )))
        }
        self.streamID = nil
        pendingFrames.removeAll(keepingCapacity: true)
    }

    private func capture(_ motion: CMDeviceMotion, streamID: UUID) {
        guard self.streamID == streamID else { return }
        sequence += 1
        let quaternion = motion.attitude.quaternion
        let frame = BouncyPaddleInputFrame(
            streamID: streamID,
            source: .appleWatchMotion,
            sequence: sequence,
            sourceTimestamp: motion.timestamp,
            attitudeQuaternion: .init(
                ix: Float(quaternion.x),
                iy: Float(quaternion.y),
                iz: Float(quaternion.z),
                r: Float(quaternion.w)
            ),
            rotationRate: .init(
                x: Float(motion.rotationRate.x),
                y: Float(motion.rotationRate.y),
                z: Float(motion.rotationRate.z)
            ),
            userAcceleration: .init(
                x: Float(motion.userAcceleration.x),
                y: Float(motion.userAcceleration.y),
                z: Float(motion.userAcceleration.z)
            ),
            gravity: .init(
                x: Float(motion.gravity.x),
                y: Float(motion.gravity.y),
                z: Float(motion.gravity.z)
            )
        )
        pendingFrames.append(frame)
        if pendingFrames.count >= Self.batchSize {
            flushPendingFrames()
        }
    }

    private func flushPendingFrames() {
        guard let streamID, !pendingFrames.isEmpty else { return }
        let batch = BouncyPaddleMotionBatch(streamID: streamID, frames: pendingFrames)
        pendingFrames.removeAll(keepingCapacity: true)
        onMessage?(.motionBatch(batch))
    }

    private func descriptor(streamID: UUID) -> BouncyPaddleStreamDescriptor {
        BouncyPaddleStreamDescriptor(
            streamID: streamID,
            source: .appleWatchMotion,
            deviceName: "Apple Watch",
            nominalSampleRate: Self.requestedSampleRate,
            coordinateConvention: .appleWatchDeviceV1,
            capabilities: [.motion, .batchedMotion, .commands, .commandResults, .haptics, .calibration]
        )
    }
}
#endif
