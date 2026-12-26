import simd
import CoreMotion
import Foundation

extension PhonePaddleControllerModel {
    #if DEBUG && targetEnvironment(simulator)
    func toggleSimulatedMotion() {
        if isMotionRunning {
            stopMotion(source: "simulator")
            return
        }
        isMotionRunning = true
        lastRateTimestamp = Date().timeIntervalSinceReferenceDate
        lastRateSequence = samplesSent
        sendControllerState()
        simulatedMotion = Task { [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                self?.sendSimulatedMotion(elapsed: ProcessInfo.processInfo.systemUptime - start)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func sendSimulatedMotion(elapsed: TimeInterval) {
        let phase = Float(elapsed) * 2.4
        var angle: Float = switch step {
        case .center: 0.04
        case .left: -0.21
        case .right: 0.32
        case nil: 0.28 * sin(phase)
        }
        if let proofStart, step == nil {
            switch ProcessInfo.processInfo.systemUptime - proofStart {
            case 2..<4: angle = .pi / 2
            case 6..<8: angle = -.pi / 4
            default: angle = 0
            }
        }
        // The handset is upright in the Z-up Core Motion reference frame.
        let portrait = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let pose = portrait * simd_quatf(angle: -angle, axis: [0, 0, 1])
        // A short forward swing each time the handset crosses the middle.
        let sweep: Float = step == nil ? cos(phase) : 0
        let forward = pow(abs(sweep), 8) * 1.6
        simulatedTilt = angle
        samplesSent += 1
        let sample = BouncyPaddleMotionSample(
            sequence: samplesSent,
            timestamp: Date().timeIntervalSinceReferenceDate,
            attitudeQuaternion: .init(pose),
            rotationRate: .init(x: 0, y: 0, z: -0.28 * 2.4 * sweep),
            userAcceleration: .init(x: 0, y: 0, z: -forward),
            gravity: .init(x: sin(angle), y: -cos(angle), z: 0)
        )
        transmit(sample)
    }
    #endif

    func startMotion() {
        #if DEBUG && targetEnvironment(simulator)
        // Motion is opt-in on the simulator so a disconnected sensor never looks live.
        return
        #else
        guard motionManager.isDeviceMotionAvailable else {
            networkWarning = "Device motion is unavailable"
            PaddleControllerDebugLog.append("motion unavailable")
            return
        }

        if motionManager.isDeviceMotionActive {
            isMotionRunning = true
            PaddleControllerDebugLog.append("motion start ignored because updates are already active")
            sendControllerState()
            return
        }

        motionManager.deviceMotionUpdateInterval = 1.0 / 100.0
        lastRateTimestamp = Date().timeIntervalSinceReferenceDate
        lastRateSequence = samplesSent
        PaddleControllerDebugLog.append("motion starting interval=100Hz")
        motionManager.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: .main) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                self.networkWarning = error.localizedDescription
                PaddleControllerDebugLog.append("motion update failed \(error.localizedDescription)")
                return
            }
            guard let motion else { return }
            self.sendMotion(motion)
        }
        isMotionRunning = true
        sendControllerState()
        #endif
    }

    func stopMotion(source: String = "unknown") {
        PaddleControllerDebugLog.append("motion stopping source=\(source)")
        #if DEBUG && targetEnvironment(simulator)
        simulatedMotion?.cancel()
        simulatedMotion = nil
        proofStart = nil
        simulatedTilt = 0
        #endif
        clearCalibration()
        latest = nil
        motionManager.stopDeviceMotionUpdates()
        isMotionRunning = false
        sendControllerState()
    }

    func sendMotion(_ motion: CMDeviceMotion) {
        samplesSent += 1
        let sample = BouncyPaddleMotionSample(
            sequence: samplesSent,
            timestamp: Date().timeIntervalSinceReferenceDate,
            attitudeQuaternion: .init(ix: Float(motion.attitude.quaternion.x), iy: Float(motion.attitude.quaternion.y), iz: Float(motion.attitude.quaternion.z), r: Float(motion.attitude.quaternion.w)),
            rotationRate: .init(x: Float(motion.rotationRate.x), y: Float(motion.rotationRate.y), z: Float(motion.rotationRate.z)),
            userAcceleration: .init(x: Float(motion.userAcceleration.x), y: Float(motion.userAcceleration.y), z: Float(motion.userAcceleration.z)),
            gravity: .init(x: Float(motion.gravity.x), y: Float(motion.gravity.y), z: Float(motion.gravity.z))
        )
        transmit(sample)
    }

    private func transmit(_ raw: BouncyPaddleMotionSample) {
        latest = raw
        var sample = raw
        if step != nil {
            sample.rotationRate = .init(x: 0, y: 0, z: 0)
            sample.userAcceleration = .init(x: 0, y: 0, z: 0)
            sample.calibratedLateral = 0
            server.send(.motionSample(sample))
            return
        }
        if let range {
            sample.calibratedLateral = range.axis(raw.attitudeQuaternion.simdValue)
            sample.neutralGravity = range.center.gravity
            sample.sweepCenter = range.center.attitudeQuaternion
        }
        server.send(.motionSample(sample))
    }

    func updateSampleRate() {
        let now = Date().timeIntervalSinceReferenceDate
        let elapsed = max(now - lastRateTimestamp, 0.001)
        let count = samplesSent - lastRateSequence
        sampleRate = Double(count) / elapsed
        lastRateTimestamp = now
        lastRateSequence = samplesSent
    }
}

// Fit a signed axis in the player's own reference frame. Unlike gravity.x
// this also sees a horizontal turn around the vertical axis.
struct PaddleSweep {
    let center: BouncyPaddleMotionSample
    private let direction: SIMD3<Float>
    private let negative: Float
    private let positive: Float

    static func offset(_ pose: simd_quatf, from base: simd_quatf) -> SIMD3<Float> {
        let relative = simd_normalize(base.inverse * pose)
        return relative.imag * (relative.real < 0 ? -2 : 2)
    }

    init?(center: BouncyPaddleMotionSample, left: simd_quatf, right: simd_quatf) {
        let base = center.attitudeQuaternion.simdValue
        let l = Self.offset(left, from: base)
        let r = Self.offset(right, from: base)
        guard simd_length(l) >= 0.10, simd_length(r) >= 0.10,
              simd_dot(simd_normalize(l), simd_normalize(r)) < -0.45 else { return nil }
        direction = simd_normalize(r - l)
        negative = -simd_dot(l, direction)
        positive = simd_dot(r, direction)
        self.center = center
    }

    func axis(_ pose: simd_quatf) -> Float {
        let projection = simd_dot(Self.offset(pose, from: center.attitudeQuaternion.simdValue), direction)
        let fraction = projection / (projection < 0 ? negative : positive)
        let travel = min(1, max(0, (abs(fraction) - 0.045) / 0.955))
        return fraction < 0 ? -travel : travel
    }
}
