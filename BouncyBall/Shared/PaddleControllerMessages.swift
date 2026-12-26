import Foundation
import simd

enum BouncyPaddleRole: String, Codable, Sendable {
    case phoneController
    case visionReceiver
    case ipadReceiver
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

struct BouncyPaddleLatencyProbe: Codable, Equatable, Sendable {
    var sequence: UInt64
    var sentTimestamp: TimeInterval
    var isReply: Bool
}

struct BouncyPaddleHapticPulse: Codable, Equatable, Sendable {
    var intensity: Float
}

enum BouncyPaddleMessage: Codable, Equatable, Sendable {
    case handshake(BouncyPaddleHandshake)
    case controllerState(BouncyPaddleControllerState)
    case motionSample(BouncyPaddleMotionSample)
    case controllerEvent(BouncyPaddleControllerEvent)
    case latencyProbe(BouncyPaddleLatencyProbe)
    case hapticPulse(BouncyPaddleHapticPulse)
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
    static let protocolVersion = 1
}
