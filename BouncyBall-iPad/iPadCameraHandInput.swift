#if !os(visionOS)
import AVFoundation
import SwiftUI
import UIKit
import Vision
import os
import simd

@Observable
final class iPadCameraHandInputModel {
    static let sampleHoldMilliseconds: Double = 1_200

    var status = "Off"
    var warning: String?
    var isRunning = false
    var permissionDenied = false
    var depthAvailable = false
    var handVisible = false
    var confidence: Float = 0
    var sampleAgeMilliseconds: Double?
    var latestSample: iPadCameraHandSample?
    var sampleCounter: UInt64 = 0

    @ObservationIgnored var onDiagnostics: ((String) -> Void)?
    @ObservationIgnored let captureSession = AVCaptureSession()
    @ObservationIgnored let sessionQueue = DispatchQueue(label: "BouncyBall.iPad.Camera")
    @ObservationIgnored let frameQueue = DispatchQueue(label: "BouncyBall.iPad.CameraFrames", qos: .userInitiated)
    @ObservationIgnored let frameDelegate = iPadCameraFrameDelegate()
    @ObservationIgnored var isConfigured = false
    @ObservationIgnored var videoOutputConnection: AVCaptureConnection?
    @ObservationIgnored private var orientationObserver: NSObjectProtocol?
    @ObservationIgnored var lastApplyLogTime: TimeInterval = 0

    init() {
        frameDelegate.onSample = { [weak self] sample in
            DispatchQueue.main.async {
                self?.apply(sample)
            }
        }
        frameDelegate.onDepthAvailabilityChanged = { [weak self] available in
            DispatchQueue.main.async {
                self?.depthAvailable = available
            }
        }
        frameDelegate.onDiagnostics = { [weak self] note in
            DispatchQueue.main.async {
                self?.onDiagnostics?(note)
            }
        }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCaptureOrientation()
        }
    }

    deinit {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
        }
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            status = "Requesting camera"
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureAndStart()
                    } else {
                        self.permissionDenied = true
                        self.status = "Camera denied"
                        self.warning = "Camera permission denied"
                    }
                }
            }
        case .denied, .restricted:
            permissionDenied = true
            status = "Camera denied"
            warning = "Camera permission denied"
        @unknown default:
            status = "Camera unavailable"
            warning = "Unknown camera authorization state"
        }
    }

    func stop() {
        sessionQueue.async { [captureSession] in
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
        isRunning = false
        handVisible = false
        latestSample = nil
        sampleAgeMilliseconds = nil
        status = "Off"
    }

    func updateSampleAge(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        guard let latestSample else {
            if isRunning {
                handVisible = false
                status = "Searching"
            }
            sampleAgeMilliseconds = nil
            return
        }

        let age = max(0, now - latestSample.timestamp) * 1000
        sampleAgeMilliseconds = age
        if age > Self.sampleHoldMilliseconds {
            handVisible = false
            status = "Hand stale"
        } else {
            handVisible = latestSample.confidence >= 0.12
        }
    }
}
#endif
