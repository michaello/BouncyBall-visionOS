import Foundation
import simd

struct BouncyPaddleCalibrationMetadata: Codable, Equatable, Sendable {
    var streamID: UUID
    var source: BouncyPaddleInputSource
    var coordinateConvention: BouncyPaddleCoordinateConvention
    var neutralAttitude: BouncyPaddleQuaternion
    var neutralGravity: BouncyPaddleVector3
    var createdTimestamp: TimeInterval
    var handedness: String?
    var transformVersion: Int

    init(
        streamID: UUID,
        source: BouncyPaddleInputSource,
        coordinateConvention: BouncyPaddleCoordinateConvention,
        neutralAttitude: BouncyPaddleQuaternion,
        neutralGravity: BouncyPaddleVector3,
        createdTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate,
        handedness: String? = nil,
        transformVersion: Int = 1
    ) {
        self.streamID = streamID
        self.source = source
        self.coordinateConvention = coordinateConvention
        self.neutralAttitude = neutralAttitude
        self.neutralGravity = neutralGravity
        self.createdTimestamp = createdTimestamp
        self.handedness = handedness
        self.transformVersion = transformVersion
    }
}

struct BouncyPaddleCalibration: Equatable, Sendable {
    let metadata: BouncyPaddleCalibrationMetadata

    init(metadata: BouncyPaddleCalibrationMetadata) {
        self.metadata = metadata
    }

    init(
        frame: BouncyPaddleInputFrame,
        coordinateConvention: BouncyPaddleCoordinateConvention,
        handedness: String? = nil,
        createdTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate
    ) {
        metadata = BouncyPaddleCalibrationMetadata(
            streamID: frame.streamID,
            source: frame.source,
            coordinateConvention: coordinateConvention,
            neutralAttitude: frame.attitudeQuaternion,
            neutralGravity: frame.gravity,
            createdTimestamp: createdTimestamp,
            handedness: handedness
        )
    }

    func applies(to frame: BouncyPaddleInputFrame) -> Bool {
        metadata.streamID == frame.streamID && metadata.source == frame.source
    }

    func calibratedAttitude(for frame: BouncyPaddleInputFrame) -> simd_quatf? {
        guard applies(to: frame) else { return nil }
        let neutral = simd_normalize(metadata.neutralAttitude.simdValue)
        let current = simd_normalize(frame.attitudeQuaternion.simdValue)
        return simd_normalize(current * neutral.inverse)
    }

    func calibratedGravity(for frame: BouncyPaddleInputFrame) -> SIMD3<Float>? {
        guard let attitude = calibratedAttitude(for: frame) else { return nil }
        let gravityDelta = frame.gravity.simdValue - metadata.neutralGravity.simdValue
        return attitude.act(gravityDelta)
    }

    func calibratedUserAcceleration(for frame: BouncyPaddleInputFrame) -> SIMD3<Float>? {
        guard let attitude = calibratedAttitude(for: frame) else { return nil }
        return attitude.act(frame.userAcceleration.simdValue)
    }
}

enum BouncyPaddleInputLifecyclePhase: String, Codable, Sendable {
    case active
    case inactive
    case background
}

enum BouncyPaddleInputState: Equatable, Sendable {
    case idle
    case activating
    case awaitingCalibration(streamID: UUID, source: BouncyPaddleInputSource)
    case ready(streamID: UUID, source: BouncyPaddleInputSource)
    case delayed(streamID: UUID, ageMilliseconds: Double)
    case frozen(streamID: UUID, ageMilliseconds: Double)
    case stale(streamID: UUID, ageMilliseconds: Double)
    case disconnected(reason: String?)

    var permitsHits: Bool {
        switch self {
        case .ready, .delayed:
            true
        case .idle, .activating, .awaitingCalibration, .frozen, .stale, .disconnected:
            false
        }
    }
}

struct BouncyPaddleInputStateMachine: Sendable {
    private(set) var state: BouncyPaddleInputState = .idle
    private(set) var descriptor: BouncyPaddleStreamDescriptor?
    private(set) var calibration: BouncyPaddleCalibration?

    mutating func activate() {
        state = .activating
    }

    @discardableResult
    mutating func beginStream(_ descriptor: BouncyPaddleStreamDescriptor) -> Bool {
        guard BouncyPaddleProtocol.supportedVersions.contains(descriptor.protocolVersion) else {
            state = .disconnected(reason: "Unsupported protocol version \(descriptor.protocolVersion)")
            self.descriptor = nil
            calibration = nil
            return false
        }
        self.descriptor = descriptor
        calibration = nil
        state = .awaitingCalibration(streamID: descriptor.streamID, source: descriptor.source)
        return true
    }

    @discardableResult
    mutating func calibrate(using frame: BouncyPaddleInputFrame, handedness: String? = nil) -> Bool {
        guard let descriptor,
              descriptor.streamID == frame.streamID,
              descriptor.source == frame.source else {
            return false
        }
        calibration = BouncyPaddleCalibration(
            frame: frame,
            coordinateConvention: descriptor.coordinateConvention,
            handedness: handedness
        )
        state = .ready(streamID: descriptor.streamID, source: descriptor.source)
        return true
    }

    mutating func updateHealth(_ health: BouncyPaddleInputHealth) {
        guard let descriptor else {
            state = .idle
            return
        }
        if calibration == nil {
            state = .awaitingCalibration(streamID: descriptor.streamID, source: descriptor.source)
            return
        }
        switch health {
        case .unavailable:
            state = .stale(streamID: descriptor.streamID, ageMilliseconds: .infinity)
        case .live:
            state = .ready(streamID: descriptor.streamID, source: descriptor.source)
        case .delayed(let age):
            state = .delayed(streamID: descriptor.streamID, ageMilliseconds: age)
        case .frozen(let age):
            state = .frozen(streamID: descriptor.streamID, ageMilliseconds: age)
        case .stale(let age):
            state = .stale(streamID: descriptor.streamID, ageMilliseconds: age)
        }
    }

    mutating func endStream(_ end: BouncyPaddleStreamEnd) {
        guard descriptor?.streamID == end.streamID else { return }
        descriptor = nil
        calibration = nil
        state = .disconnected(reason: end.reason.rawValue)
    }

    mutating func disconnect(reason: String? = nil) {
        descriptor = nil
        calibration = nil
        state = .disconnected(reason: reason)
    }

    mutating func reset() {
        descriptor = nil
        calibration = nil
        state = .idle
    }
}
