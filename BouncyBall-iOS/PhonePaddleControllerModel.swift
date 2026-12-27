import BouncyBallCore
import simd
import CoreMotion
import SwiftUI
import UIKit

@MainActor
@Observable
final class PhonePaddleControllerModel {
    var status: BouncyPaddleConnectionStatus = .idle
    var isMotionRunning = false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored var simulatedMotion: Task<Void, Never>?
    var simulatedTilt: Float = 0
    @ObservationIgnored var proofStart: TimeInterval?
    #endif
    enum Step: String {
        case center = "Set center"
        case left = "Set left"
        case right = "Set right"

        var prompt: String {
            switch self {
            case .center: "Face the iPad and hold the phone in your usual playing position."
            case .left: "Sweep left, turning your wrist slightly. Hold at your comfortable limit."
            case .right: "Sweep past center to the right. Turn your wrist and hold at your limit."
            }
        }
    }

    var step: Step?
    var range: PaddleSweep?
    var calibrationHint: String?
    @ObservationIgnored var latest: BouncyPaddleMotionSample?
    @ObservationIgnored var centerPose: BouncyPaddleMotionSample?
    @ObservationIgnored var leftPose: simd_quatf?
    var samplesSent: UInt64 = 0
    var sampleRate: Double = 0
    var latencyMilliseconds: Double?
    var lastCommand = "None"
    var networkWarning: String?

    let server: BouncyPaddleServer
    let motionManager = CMMotionManager()
    let hitHapticGenerator = UIImpactFeedbackGenerator(style: .heavy)
    @ObservationIgnored var lastSensorTimestamp: TimeInterval?
    var lastRateTimestamp = ProcessInfo.processInfo.systemUptime
    var lastRateSequence: UInt64 = 0
    private var stateTimer: Timer?
    var nextLatencyProbeSequence: UInt64 = 1
    var pendingLatencyProbes: [UInt64: TimeInterval] = [:]
    private var controllerStarted = false

    let deviceName: String
    let pairingID: String

    init(deviceName: String? = nil) {
        let resolvedDeviceName = deviceName ?? UIDevice.current.name
        self.deviceName = resolvedDeviceName
        pairingID = String(UUID().uuidString.prefix(6)).uppercased()
        server = BouncyPaddleServer(serviceName: "\(resolvedDeviceName)-\(pairingID)")
        UIDevice.current.isBatteryMonitoringEnabled = true

        server.onStateChange = { [weak self] status in
            PaddleControllerDebugLog.append("phone status \(status.label)")
            // Use the compact status only. Full labels can contain endpoint names.
            SessionRecorder.shared.event("network.state", tags: ["state": status.compactPhonePaddleLabel])
            self?.status = status
            if self?.isConnected == false {
                self?.resetProbes()
                self?.clearCalibration()
            }
            switch status {
            case .failed(let reason), .waiting(let reason):
                self?.networkWarning = Self.shortNetworkReason(reason)
            case .listening, .connected:
                self?.networkWarning = nil
            default:
                break
            }
            if case .connected = status {
                PaddleControllerDebugLog.append("phone connected - sending handshake and controller state")
                self?.networkWarning = nil
                self?.sendHandshake()
                self?.sendControllerState()
                self?.sendLatencyProbe()
            }
        }
        server.onWarning = { [weak self] reason in
            SessionRecorder.shared.event("network.warning")
            self?.networkWarning = Self.shortNetworkReason(reason)
        }
        server.onMessage = { [weak self] message in
            self?.handle(message)
        }
    }

    func shutdown() {
        if controllerStarted { SessionRecorder.shared.event("controller.shutdown") }
        resetProbes()
        PaddleControllerDebugLog.append("phone shutdown")
        controllerStarted = false
        stateTimer?.invalidate()
        stateTimer = nil
        stopMotion(source: "shutdown")
        server.stop()
    }

    func start() {
        if controllerStarted {
            PaddleControllerDebugLog.append("phone start ignored because controller is already running")
            if !isMotionRunning {
                startMotion()
            }
            scheduleStateTimer()
            return
        }
        controllerStarted = true
        SessionRecorder.shared.event("controller.start")
        PaddleControllerDebugLog.append("phone start pairing=\(pairingID)")
        server.start()
        startMotion()
        scheduleStateTimer()
    }

    private func scheduleStateTimer() {
        stateTimer?.invalidate()
        stateTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.updateSampleRate()
                self?.sendControllerState()
                self?.sendLatencyProbe()
            }
        }
    }

    func stop() {
        SessionRecorder.shared.event("controller.stop")
        resetProbes()
        PaddleControllerDebugLog.append("phone stop")
        controllerStarted = false
        stopMotion(source: "controller stop")
        server.stop()
        stateTimer?.invalidate()
        stateTimer = nil
        status = .disconnected
    }

    func clearCalibration() {
        step = nil
        range = nil
        centerPose = nil
        leftPose = nil
        calibrationHint = nil
    }

    func sendCalibrate() {
        guard isConnected, isMotionRunning else { return }
        guard let step else {
            SessionRecorder.shared.event("calibration.start")
            self.step = .center
            calibrationHint = nil
            return
        }
        guard let sample = latest, Date().timeIntervalSinceReferenceDate - sample.timestamp < 0.25,
              simd_length(sample.rotationRate.simdValue) < 0.65 else {
            SessionRecorder.shared.event("calibration.reject", tags: ["reason": "stale_or_moving"])
            calibrationHint = "Hold still for a moment and tap again."
            return
        }
        calibrationHint = nil
        let pose = sample.attitudeQuaternion.simdValue
        switch step {
        case .center:
            centerPose = sample
            sendCommand(.calibrate, label: "Calibrate")
            self.step = .left
        case .left:
            guard let centerPose, simd_length(PaddleSweep.offset(pose, from: centerPose.attitudeQuaternion.simdValue)) >= 0.10 else {
                SessionRecorder.shared.event("calibration.reject", tags: ["reason": "left_range"])
                calibrationHint = "Turn the phone a little farther left and tap again."
                return
            }
            leftPose = pose
            self.step = .right
        case .right:
            guard let centerPose, let leftPose,
                  let sweep = PaddleSweep(center: centerPose, left: leftPose, right: pose) else {
                SessionRecorder.shared.event("calibration.reject", tags: ["reason": "right_range"])
                calibrationHint = "Turn farther right, opposite your left pose, and tap again."
                return
            }
            SessionRecorder.shared.event("calibration.complete")
            range = sweep
            self.step = nil
            lastCommand = "Range set"
        }
    }

    func sendServe() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--orientation-proof") {
            proofStart = ProcessInfo.processInfo.systemUptime
        }
        #endif
        sendCommand(.serve, label: "Serve")
    }

    func sendReset() {
        sendCommand(.reset, label: "Reset")
    }

    func sendPause() {
        sendCommand(.pause, label: "Pause")
    }

    private func sendCommand(_ event: BouncyPaddleControllerEvent, label: String) {
        SessionRecorder.shared.event("controller.command", tags: [
            "action": event.rawValue,
            "result": isConnected ? "submitted" : "disconnected"
        ])
        guard isConnected else {
            lastCommand = "\(label) not sent"
            networkWarning = "No receiver connected"
            PaddleControllerDebugLog.append("command \(event.rawValue) not sent because receiver is not connected")
            return
        }

        lastCommand = "\(label) sent"
        networkWarning = nil
        PaddleControllerDebugLog.append("command \(event.rawValue) sent")
        if !isMotionRunning {
            startMotion()
        }
        server.send(.controllerEvent(event))
    }

    var isConnected: Bool {
        if case .connected = status {
            return true
        }
        return false
    }
}
