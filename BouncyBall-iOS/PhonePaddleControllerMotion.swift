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
        let angle = 0.28 * sin(phase)
        // A short forward swing each time the handset crosses the middle.
        let sweep = cos(phase)
        let forward = pow(abs(sweep), 8) * 1.6
        simulatedTilt = angle
        samplesSent += 1
        let sample = BouncyPaddleMotionSample(
            sequence: samplesSent,
            timestamp: Date().timeIntervalSinceReferenceDate,
            attitudeQuaternion: .init(ix: 0, iy: 0, iz: -sin(angle / 2), r: cos(angle / 2)),
            rotationRate: .init(x: 0, y: 0, z: -0.28 * 2.4 * sweep),
            userAcceleration: .init(x: 0, y: 0, z: -forward),
            gravity: .init(x: sin(angle), y: -cos(angle), z: 0)
        )
        server.send(.motionSample(sample))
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
        simulatedTilt = 0
        #endif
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
