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
    #endif
    var samplesSent: UInt64 = 0
    var sampleRate: Double = 0
    var latencyMilliseconds: Double?
    var lastCommand = "None"
    var networkWarning: String?

    let server: BouncyPaddleServer
    let motionManager = CMMotionManager()
    let hitHapticGenerator = UIImpactFeedbackGenerator(style: .heavy)
    var lastRateTimestamp = Date().timeIntervalSinceReferenceDate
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
            self?.status = status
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
            self?.networkWarning = Self.shortNetworkReason(reason)
        }
        server.onMessage = { [weak self] message in
            self?.handle(message)
        }
    }

    func shutdown() {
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
        PaddleControllerDebugLog.append("phone stop")
        controllerStarted = false
        stopMotion(source: "controller stop")
        server.stop()
        stateTimer?.invalidate()
        stateTimer = nil
        status = .disconnected
    }

    func sendCalibrate() {
        sendCommand(.calibrate, label: "Calibrate")
    }

    func sendServe() {
        sendCommand(.serve, label: "Serve")
    }

    func sendReset() {
        sendCommand(.reset, label: "Reset")
    }

    func sendPause() {
        sendCommand(.pause, label: "Pause")
    }

    private func sendCommand(_ event: BouncyPaddleControllerEvent, label: String) {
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
