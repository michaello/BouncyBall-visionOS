import Foundation
import simd

enum BouncyPaddleRole: String, Codable, Sendable {
    case phoneController
    case watchController
    case visionReceiver
    case ipadReceiver
    case iphoneReceiver
    case macReplay
}

enum BouncyPaddleControllerEvent: String, Codable, Sendable {
    case calibrate
    case serve
    case reset
    case pause
    case disconnect
}

struct BouncyPaddleQuaternion: Codable, Equatable, Sendable {
    var ix: Float
    var iy: Float
    var iz: Float
    var r: Float

    init(ix: Float, iy: Float, iz: Float, r: Float) {
        self.ix = ix
        self.iy = iy
        self.iz = iz
        self.r = r
    }

    init(_ quaternion: simd_quatf) {
        self.init(
            ix: quaternion.imag.x,
            iy: quaternion.imag.y,
            iz: quaternion.imag.z,
            r: quaternion.real
        )
    }

    var simdValue: simd_quatf {
        simd_quatf(ix: ix, iy: iy, iz: iz, r: r)
    }
}

struct BouncyPaddleVector3: Codable, Equatable, Sendable {
    var x: Float
    var y: Float
    var z: Float

    init(x: Float, y: Float, z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    init(_ vector: SIMD3<Float>) {
        self.init(x: vector.x, y: vector.y, z: vector.z)
    }

    var simdValue: SIMD3<Float> {
        SIMD3<Float>(x, y, z)
    }
}

struct BouncyPaddleHandshake: Codable, Equatable, Sendable {
    var role: BouncyPaddleRole
    var deviceName: String
    var sentTimestamp: TimeInterval
    var protocolVersion: Int
}

struct BouncyPaddleControllerState: Codable, Equatable, Sendable {
    var deviceName: String
    var sampleRate: Double
    var batteryState: String?
    var motionRunning: Bool
}

struct BouncyPaddleMotionSample: Codable, Equatable, Sendable {
    var sequence: UInt64
    var timestamp: TimeInterval
    var attitudeQuaternion: BouncyPaddleQuaternion
    var rotationRate: BouncyPaddleVector3
    var userAcceleration: BouncyPaddleVector3
    var gravity: BouncyPaddleVector3
    // Optional so older receivers and existing recordings keep their raw IMU data.
    var calibratedLateral: Float? = nil
    var neutralGravity: BouncyPaddleVector3? = nil
    var sweepCenter: BouncyPaddleQuaternion? = nil
}

extension BouncyPaddleMotionSample {
    /// Core Motion uses Z up. At the near end of the table, right is +Z,
    /// up is +Y and the display faces the player along -X. Only heading
    /// comes from calibration. The phone's top edge always points up the blade.
    func paddleOrientation(reference: simd_quatf?) -> simd_quatf {
        let current = simd_normalize(attitudeQuaternion.simdValue)
        let center = simd_normalize(sweepCenter?.simdValue ?? reference ?? current)
        let up = SIMD3<Float>(0, 0, 1)
        let screen = center.act([0, 0, 1])
        var right = simd_cross(up, screen)
        if simd_length_squared(right) < 0.04 {
            // When the screen faces the ceiling its normal has no useful heading.
            let edge = center.act([1, 0, 0])
            right = [edge.x, edge.y, 0]
        }
        right = simd_normalize(right)
        let upright = simd_quatf(simd_float3x3(columns: (right, up, simd_cross(right, up))))
        let player = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        return simd_normalize(player * upright.inverse * current)
    }
}

struct BouncyPaddleLatencyProbe: Codable, Equatable, Sendable {
    var sequence: UInt64
    var sentTimestamp: TimeInterval
    var isReply: Bool
}

struct BouncyPaddleHapticPulse: Codable, Equatable, Sendable {
    var intensity: Float
}

enum BouncyPaddleInputSource: String, Codable, CaseIterable, Sendable {
    case iphoneMotion
    case appleWatchMotion
    case visionHand
    case replay
}

enum BouncyPaddleCoordinateConvention: String, Codable, Sendable {
    case iphoneDeviceV1
    case appleWatchDeviceV1
    case visionTableV1
    case replayCanonicalV1
}

enum BouncyPaddleCapability: String, Codable, CaseIterable, Sendable {
    case motion
    case batchedMotion
    case commands
    case commandResults
    case haptics
    case calibration
    case replay
}

struct BouncyPaddleStreamDescriptor: Codable, Equatable, Sendable {
    var streamID: UUID
    var source: BouncyPaddleInputSource
    var deviceName: String
    var nominalSampleRate: Double
    var coordinateConvention: BouncyPaddleCoordinateConvention
    var capabilities: Set<BouncyPaddleCapability>
    var protocolVersion: Int

    init(
        streamID: UUID,
        source: BouncyPaddleInputSource,
        deviceName: String,
        nominalSampleRate: Double,
        coordinateConvention: BouncyPaddleCoordinateConvention,
        capabilities: Set<BouncyPaddleCapability>,
        protocolVersion: Int = BouncyPaddleProtocol.version2
    ) {
        self.streamID = streamID
        self.source = source
        self.deviceName = deviceName
        self.nominalSampleRate = nominalSampleRate
        self.coordinateConvention = coordinateConvention
        self.capabilities = capabilities
        self.protocolVersion = protocolVersion
    }
}

struct BouncyPaddleInputFrame: Codable, Equatable, Sendable {
    var streamID: UUID
    var source: BouncyPaddleInputSource
    var sequence: UInt64
    var sourceTimestamp: TimeInterval
    var relayTimestamp: TimeInterval?
    var attitudeQuaternion: BouncyPaddleQuaternion
    var rotationRate: BouncyPaddleVector3
    var userAcceleration: BouncyPaddleVector3
    var gravity: BouncyPaddleVector3

    init(
        streamID: UUID,
        source: BouncyPaddleInputSource,
        sequence: UInt64,
        sourceTimestamp: TimeInterval,
        relayTimestamp: TimeInterval? = nil,
        attitudeQuaternion: BouncyPaddleQuaternion,
        rotationRate: BouncyPaddleVector3,
        userAcceleration: BouncyPaddleVector3,
        gravity: BouncyPaddleVector3
    ) {
        self.streamID = streamID
        self.source = source
        self.sequence = sequence
        self.sourceTimestamp = sourceTimestamp
        self.relayTimestamp = relayTimestamp
        self.attitudeQuaternion = attitudeQuaternion
        self.rotationRate = rotationRate
        self.userAcceleration = userAcceleration
        self.gravity = gravity
    }

    init(
        legacy sample: BouncyPaddleMotionSample,
        streamID: UUID,
        source: BouncyPaddleInputSource = .iphoneMotion
    ) {
        self.init(
            streamID: streamID,
            source: source,
            sequence: sample.sequence,
            sourceTimestamp: sample.timestamp,
            relayTimestamp: sample.timestamp,
            attitudeQuaternion: sample.attitudeQuaternion,
            rotationRate: sample.rotationRate,
            userAcceleration: sample.userAcceleration,
            gravity: sample.gravity
        )
    }

    var legacySample: BouncyPaddleMotionSample {
        BouncyPaddleMotionSample(
            sequence: sequence,
            timestamp: relayTimestamp ?? sourceTimestamp,
            attitudeQuaternion: attitudeQuaternion,
            rotationRate: rotationRate,
            userAcceleration: userAcceleration,
            gravity: gravity
        )
    }
}

struct BouncyPaddleMotionBatch: Codable, Equatable, Sendable {
    var streamID: UUID
    var frames: [BouncyPaddleInputFrame]

    init(streamID: UUID, frames: [BouncyPaddleInputFrame]) {
        self.streamID = streamID
        self.frames = frames
    }
}

enum BouncyPaddleStreamEndReason: String, Codable, Sendable {
    case userStopped
    case appInactive
    case sourceUnavailable
    case sourceChanged
    case disconnected
}

struct BouncyPaddleStreamEnd: Codable, Equatable, Sendable {
    var streamID: UUID
    var reason: BouncyPaddleStreamEndReason
    var finalSequence: UInt64?
}

struct BouncyPaddleCommand: Codable, Equatable, Sendable {
    var id: UUID
    var streamID: UUID?
    var event: BouncyPaddleControllerEvent
    var sentTimestamp: TimeInterval

    init(
        id: UUID = UUID(),
        streamID: UUID? = nil,
        event: BouncyPaddleControllerEvent,
        sentTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate
    ) {
        self.id = id
        self.streamID = streamID
        self.event = event
        self.sentTimestamp = sentTimestamp
    }
}

struct BouncyPaddleCommandResult: Codable, Equatable, Sendable {
    var commandID: UUID
    var streamID: UUID?
    var applied: Bool
    var message: String?
    var completedTimestamp: TimeInterval

    init(
        commandID: UUID,
        streamID: UUID? = nil,
        applied: Bool,
        message: String? = nil,
        completedTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate
    ) {
        self.commandID = commandID
        self.streamID = streamID
        self.applied = applied
        self.message = message
        self.completedTimestamp = completedTimestamp
    }
}

enum BouncyPaddleMessage: Codable, Equatable, Sendable {
    case handshake(BouncyPaddleHandshake)
    case controllerState(BouncyPaddleControllerState)
    case motionSample(BouncyPaddleMotionSample)
    case controllerEvent(BouncyPaddleControllerEvent)
    case latencyProbe(BouncyPaddleLatencyProbe)
    case hapticPulse(BouncyPaddleHapticPulse)
    case streamStarted(BouncyPaddleStreamDescriptor)
    case motionBatch(BouncyPaddleMotionBatch)
    case streamEnded(BouncyPaddleStreamEnd)
    case command(BouncyPaddleCommand)
    case commandResult(BouncyPaddleCommandResult)
}

enum BouncyPaddleConnectionStatus: Equatable, Sendable {
    case idle
    case browsing
    case listening
    case connecting(String)
    case connected(String)
    case waiting(String)
    case failed(String)
    case disconnected

    var label: String {
        switch self {
        case .idle:
            "Idle"
        case .browsing:
            "Browsing"
        case .listening:
            "Listening"
        case .connecting(let peer):
            "Connecting \(peer)"
        case .connected(let peer):
            "Connected \(peer)"
        case .waiting(let reason):
            "Waiting \(reason)"
        case .failed(let reason):
            "Failed \(reason)"
        case .disconnected:
            "Disconnected"
        }
    }
}

enum BouncyPaddleProtocol {
    static let serviceType = "_bouncy-paddle._tcp"
    // Existing callers continue to advertise v1 until their message switches handle v2.
    static let protocolVersion = 1
    static let version2 = 2
    static let supportedVersions = 1...2
}
