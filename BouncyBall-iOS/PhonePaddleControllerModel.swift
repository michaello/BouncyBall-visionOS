import CoreMotion
import SwiftUI
import UIKit

@MainActor
@Observable
final class PhonePaddleControllerModel {
    var status: BouncyPaddleConnectionStatus = .idle
    var isMotionRunning = false
    var samplesSent: UInt64 = 0
    var sampleRate: Double = 0
    var latencyMilliseconds: Double?
    var lastCommand = "None"
    var networkWarning: String?

    let server: BouncyPaddleServer
    let motionManager = CMMotionManager()
    var lastRateTimestamp = Date().timeIntervalSinceReferenceDate
    var lastRateSequence: UInt64 = 0
    private var stateTimer: Timer?
    var nextLatencyProbeSequence: UInt64 = 1
    var pendingLatencyProbes: [UInt64: TimeInterval] = [:]

    let deviceName: String
    let pairingID: String

    init(deviceName: String? = nil) {
        let resolvedDeviceName = deviceName ?? UIDevice.current.name
        self.deviceName = resolvedDeviceName
        pairingID = String(UUID().uuidString.prefix(6)).uppercased()
        server = BouncyPaddleServer(serviceName: "\(resolvedDeviceName)-\(pairingID)")
        UIDevice.current.isBatteryMonitoringEnabled = true

        server.onStateChange = { [weak self] status in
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
        stateTimer?.invalidate()
        stateTimer = nil
        motionManager.stopDeviceMotionUpdates()
        server.stop()
    }

    func start() {
        server.start()
        startMotion()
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
        stopMotion()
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
            networkWarning = "Simulator not connected"
            return
        }

        lastCommand = "\(label) sent"
        networkWarning = nil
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
