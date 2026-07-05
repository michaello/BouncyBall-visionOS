import CoreMotion
import Foundation

extension PhonePaddleControllerModel {
    func startMotion() {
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
    }

    func stopMotion(source: String = "unknown") {
        PaddleControllerDebugLog.append("motion stopping source=\(source)")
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
