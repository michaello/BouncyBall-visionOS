import Foundation
import simd

enum BouncyPaddleInputFrameValidation: Equatable, Sendable {
    case accepted
    case acceptedNewStream
    case rejectedInvalidValues
    case rejectedStreamMismatch
    case rejectedSourceMismatch
    case rejectedDuplicate
    case rejectedOutOfOrder
}

struct BouncyPaddleInputHealthThresholds: Equatable, Sendable {
    var liveMilliseconds: Double = 150
    var delayedMilliseconds: Double = 300
    var frozenMilliseconds: Double = 600

    static let standard = BouncyPaddleInputHealthThresholds()
}

enum BouncyPaddleInputHealth: Equatable, Sendable {
    case unavailable
    case live(ageMilliseconds: Double)
    case delayed(ageMilliseconds: Double)
    case frozen(ageMilliseconds: Double)
    case stale(ageMilliseconds: Double)

    var permitsHits: Bool {
        switch self {
        case .live, .delayed:
            true
        case .unavailable, .frozen, .stale:
            false
        }
    }

    var ageMilliseconds: Double? {
        switch self {
        case .unavailable:
            nil
        case .live(let age), .delayed(let age), .frozen(let age), .stale(let age):
            age
        }
    }
}

struct BouncyPaddleInputStreamValidator: Sendable {
    private(set) var streamID: UUID?
    private(set) var source: BouncyPaddleInputSource?
    private(set) var lastSequence: UInt64?
    private(set) var lastSourceTimestamp: TimeInterval?

    mutating func begin(_ descriptor: BouncyPaddleStreamDescriptor) {
        streamID = descriptor.streamID
        source = descriptor.source
        lastSequence = nil
        lastSourceTimestamp = nil
    }

    mutating func reset() {
        streamID = nil
        source = nil
        lastSequence = nil
        lastSourceTimestamp = nil
    }

    mutating func validate(_ frame: BouncyPaddleInputFrame) -> BouncyPaddleInputFrameValidation {
        guard Self.hasValidValues(frame) else {
            return .rejectedInvalidValues
        }

        let startsNewStream = streamID == nil
        if startsNewStream {
            streamID = frame.streamID
            source = frame.source
        }
        guard streamID == frame.streamID else {
            return .rejectedStreamMismatch
        }
        guard source == frame.source else {
            return .rejectedSourceMismatch
        }
        if let lastSequence {
            if frame.sequence == lastSequence {
                return .rejectedDuplicate
            }
            if frame.sequence < lastSequence {
                return .rejectedOutOfOrder
            }
        }
        if let lastSourceTimestamp, frame.sourceTimestamp < lastSourceTimestamp {
            return .rejectedOutOfOrder
        }

        lastSequence = frame.sequence
        lastSourceTimestamp = frame.sourceTimestamp
        return startsNewStream ? .acceptedNewStream : .accepted
    }

    private static func hasValidValues(_ frame: BouncyPaddleInputFrame) -> Bool {
        let quaternion = frame.attitudeQuaternion
        let quaternionNormSquared = quaternion.ix * quaternion.ix +
            quaternion.iy * quaternion.iy +
            quaternion.iz * quaternion.iz +
            quaternion.r * quaternion.r
        return frame.sourceTimestamp.isFinite &&
            (frame.relayTimestamp?.isFinite ?? true) &&
            quaternionNormSquared.isFinite &&
            quaternionNormSquared > 0.0001 &&
            isFinite(frame.rotationRate) &&
            isFinite(frame.userAcceleration) &&
            isFinite(frame.gravity)
    }

    private static func isFinite(_ vector: BouncyPaddleVector3) -> Bool {
        vector.x.isFinite && vector.y.isFinite && vector.z.isFinite
    }
}

struct BouncyPaddleInputBuffer: Sendable {
    private struct StoredFrame: Sendable {
        var frame: BouncyPaddleInputFrame
        var arrivalTimestamp: TimeInterval
    }

    let retentionDuration: TimeInterval
    let maximumPredictionDuration: TimeInterval
    let healthThresholds: BouncyPaddleInputHealthThresholds

    private var validator = BouncyPaddleInputStreamValidator()
    private var storedFrames: [StoredFrame] = []

    init(
        retentionDuration: TimeInterval = 0.250,
        maximumPredictionDuration: TimeInterval = 0.030,
        healthThresholds: BouncyPaddleInputHealthThresholds = .standard
    ) {
        self.retentionDuration = retentionDuration
        self.maximumPredictionDuration = maximumPredictionDuration
        self.healthThresholds = healthThresholds
    }

    var streamID: UUID? {
        validator.streamID
    }

    var latestFrame: BouncyPaddleInputFrame? {
        storedFrames.last?.frame
    }

    var frameCount: Int {
        storedFrames.count
    }

    mutating func begin(_ descriptor: BouncyPaddleStreamDescriptor) {
        validator.begin(descriptor)
        storedFrames.removeAll(keepingCapacity: true)
    }

    mutating func reset() {
        validator.reset()
        storedFrames.removeAll(keepingCapacity: true)
    }

    @discardableResult
    mutating func append(
        _ frame: BouncyPaddleInputFrame,
        arrivalTimestamp: TimeInterval
    ) -> BouncyPaddleInputFrameValidation {
        guard arrivalTimestamp.isFinite else {
            return .rejectedInvalidValues
        }
        let result = validator.validate(frame)
        guard result == .accepted || result == .acceptedNewStream else {
            return result
        }
        if result == .acceptedNewStream {
            storedFrames.removeAll(keepingCapacity: true)
        }
        storedFrames.append(.init(frame: frame, arrivalTimestamp: arrivalTimestamp))
        prune(relativeTo: frame.sourceTimestamp)
        return result
    }

    func health(at localTimestamp: TimeInterval) -> BouncyPaddleInputHealth {
        guard let latest = storedFrames.last else { return .unavailable }
        let age = max(0, localTimestamp - latest.arrivalTimestamp) * 1_000
        if age <= healthThresholds.liveMilliseconds {
            return .live(ageMilliseconds: age)
        }
        if age <= healthThresholds.delayedMilliseconds {
            return .delayed(ageMilliseconds: age)
        }
        if age <= healthThresholds.frozenMilliseconds {
            return .frozen(ageMilliseconds: age)
        }
        return .stale(ageMilliseconds: age)
    }

    func interpolatedFrame(atSourceTimestamp timestamp: TimeInterval) -> BouncyPaddleInputFrame? {
        guard let first = storedFrames.first?.frame else { return nil }
        guard timestamp > first.sourceTimestamp else { return first }
        guard let last = storedFrames.last?.frame else { return first }
        guard timestamp < last.sourceTimestamp else { return last }

        guard let upperIndex = storedFrames.firstIndex(where: { $0.frame.sourceTimestamp >= timestamp }),
              upperIndex > 0 else {
            return last
        }
        let lower = storedFrames[upperIndex - 1].frame
        let upper = storedFrames[upperIndex].frame
        let interval = max(upper.sourceTimestamp - lower.sourceTimestamp, 0.000_001)
        let amount = Float(max(0, min((timestamp - lower.sourceTimestamp) / interval, 1)))
        return Self.interpolate(lower, upper, amount: amount, timestamp: timestamp)
    }

    func predictedLatestFrame(at localTimestamp: TimeInterval) -> BouncyPaddleInputFrame? {
        guard var predicted = storedFrames.last?.frame,
              let arrivalTimestamp = storedFrames.last?.arrivalTimestamp else {
            return nil
        }
        let duration = Float(max(0, min(localTimestamp - arrivalTimestamp, maximumPredictionDuration)))
        guard duration > 0 else { return predicted }

        let angularVelocity = predicted.rotationRate.simdValue
        let angularSpeed = length(angularVelocity)
        guard angularSpeed > 0.0001 else { return predicted }
        let delta = simd_quatf(angle: angularSpeed * duration, axis: angularVelocity / angularSpeed)
        let attitude = simd_normalize(predicted.attitudeQuaternion.simdValue * delta)
        predicted.attitudeQuaternion = BouncyPaddleQuaternion(attitude)
        predicted.sourceTimestamp += TimeInterval(duration)
        return predicted
    }

    private mutating func prune(relativeTo newestSourceTimestamp: TimeInterval) {
        let cutoff = newestSourceTimestamp - retentionDuration
        if let firstRetained = storedFrames.firstIndex(where: { $0.frame.sourceTimestamp >= cutoff }), firstRetained > 0 {
            storedFrames.removeFirst(firstRetained)
        }
    }

    private static func interpolate(
        _ lower: BouncyPaddleInputFrame,
        _ upper: BouncyPaddleInputFrame,
        amount: Float,
        timestamp: TimeInterval
    ) -> BouncyPaddleInputFrame {
        let attitude = simd_normalize(simd_slerp(
            lower.attitudeQuaternion.simdValue,
            upper.attitudeQuaternion.simdValue,
            amount
        ))
        return BouncyPaddleInputFrame(
            streamID: upper.streamID,
            source: upper.source,
            sequence: upper.sequence,
            sourceTimestamp: timestamp,
            relayTimestamp: interpolate(lower.relayTimestamp, upper.relayTimestamp, amount: amount),
            attitudeQuaternion: BouncyPaddleQuaternion(attitude),
            rotationRate: BouncyPaddleVector3(mix(lower.rotationRate.simdValue, upper.rotationRate.simdValue, amount)),
            userAcceleration: BouncyPaddleVector3(mix(lower.userAcceleration.simdValue, upper.userAcceleration.simdValue, amount)),
            gravity: BouncyPaddleVector3(mix(lower.gravity.simdValue, upper.gravity.simdValue, amount))
        )
    }

    private static func interpolate(_ lower: TimeInterval?, _ upper: TimeInterval?, amount: Float) -> TimeInterval? {
        guard let lower, let upper else { return upper ?? lower }
        return lower + (upper - lower) * TimeInterval(amount)
    }

    private static func mix(_ lower: SIMD3<Float>, _ upper: SIMD3<Float>, _ amount: Float) -> SIMD3<Float> {
        lower + (upper - lower) * amount
    }
}
