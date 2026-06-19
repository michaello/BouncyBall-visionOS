#if !os(visionOS)
import AVFoundation
import Foundation

extension iPadCameraHandInputModel {
    func configureAndStart() {
        status = "Starting camera"
        warning = nil
        let initialOrientation = iPadCameraOrientation.currentVideoOrientation()
        frameDelegate.videoOrientation = initialOrientation
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession(videoOrientation: initialOrientation)
            }
            guard self.isConfigured else { return }
            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = true
                self.status = "Searching"
            }
        }
    }

    func configureSession(videoOrientation: AVCaptureVideoOrientation) {
        captureSession.beginConfiguration()
        captureSession.sessionPreset = .vga640x480
        defer { captureSession.commitConfiguration() }

        guard let camera = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            DispatchQueue.main.async {
                self.status = "No front camera"
                self.warning = "Front camera unavailable"
            }
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: camera)
            if captureSession.canAddInput(input) {
                captureSession.addInput(input)
            }
        } catch {
            DispatchQueue.main.async {
                self.status = "Camera failed"
                self.warning = error.localizedDescription
            }
            return
        }

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.setSampleBufferDelegate(frameDelegate, queue: frameQueue)
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }
        if let connection = videoOutput.connection(with: .video) {
            configureVideoConnection(connection, orientation: videoOrientation)
            videoOutputConnection = connection
        }

        let depthOutput = AVCaptureDepthDataOutput()
        depthOutput.isFilteringEnabled = true
        depthOutput.setDelegate(frameDelegate, callbackQueue: frameQueue)
        if camera.activeDepthDataFormat != nil, captureSession.canAddOutput(depthOutput) {
            captureSession.addOutput(depthOutput)
            frameDelegate.onDepthAvailabilityChanged?(true)
        } else {
            frameDelegate.onDepthAvailabilityChanged?(false)
        }

        isConfigured = true
    }

    func updateCaptureOrientation() {
        let orientation = iPadCameraOrientation.currentVideoOrientation()
        frameDelegate.videoOrientation = orientation
        sessionQueue.async { [weak self] in
            guard let self, let connection = self.videoOutputConnection else { return }
            self.configureVideoConnection(connection, orientation: orientation)
        }
    }

    func configureVideoConnection(_ connection: AVCaptureConnection, orientation: AVCaptureVideoOrientation) {
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = orientation
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}
#endif
