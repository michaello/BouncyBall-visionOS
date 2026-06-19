#if !os(visionOS)
import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision
import os
import simd

struct iPadCameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.setSession(session)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.setSession(session)
        uiView.updateOrientation()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }

        private var lastOrientation: AVCaptureVideoOrientation?
        private var lastMirrored: Bool?

        override func layoutSubviews() {
            super.layoutSubviews()
            updateOrientation()
        }

        func setSession(_ session: AVCaptureSession) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            if previewLayer.session !== session {
                previewLayer.session = session
            }
            if previewLayer.videoGravity != .resizeAspectFill {
                previewLayer.videoGravity = .resizeAspectFill
            }
        }

        func updateOrientation() {
            guard let connection = previewLayer.connection else { return }
            let orientation = iPadCameraOrientation.currentVideoOrientation()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            if connection.isVideoOrientationSupported, lastOrientation != orientation {
                connection.videoOrientation = orientation
                lastOrientation = orientation
            }
            if connection.isVideoMirroringSupported, lastMirrored != true {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
                lastMirrored = true
            }
        }
    }
}

enum iPadCameraOrientation {
    static func currentVideoOrientation() -> AVCaptureVideoOrientation {
        if Thread.isMainThread {
            return videoOrientation(from: currentInterfaceOrientation())
        }

        var orientation: AVCaptureVideoOrientation = .landscapeRight
        DispatchQueue.main.sync {
            orientation = videoOrientation(from: currentInterfaceOrientation())
        }
        return orientation
    }

    static func visionImageOrientation(for orientation: AVCaptureVideoOrientation, mirrored: Bool) -> CGImagePropertyOrientation {
        switch orientation {
        case .portrait:
            return mirrored ? .leftMirrored : .right
        case .portraitUpsideDown:
            return mirrored ? .rightMirrored : .left
        case .landscapeLeft:
            return mirrored ? .downMirrored : .up
        case .landscapeRight:
            return mirrored ? .upMirrored : .down
        @unknown default:
            return mirrored ? .upMirrored : .up
        }
    }

    static func candidateVisionOrientations(
        preferred: CGImagePropertyOrientation,
        lastSuccessful: CGImagePropertyOrientation?,
        forceFullSearch: Bool
    ) -> [CGImagePropertyOrientation] {
        var orientations: [CGImagePropertyOrientation] = []
        func appendUnique(_ orientation: CGImagePropertyOrientation?) {
            guard let orientation, !orientations.contains(orientation) else { return }
            orientations.append(orientation)
        }

        appendUnique(lastSuccessful)
        appendUnique(preferred)
        guard forceFullSearch else { return orientations }
        appendUnique(.up)
        appendUnique(.right)
        appendUnique(.left)
        return orientations
    }

    static func currentInterfaceOrientation() -> UIInterfaceOrientation {
        let orientation = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .interfaceOrientation

        if let orientation, orientation != .unknown {
            return orientation
        }

        return .landscapeRight
    }

    static func videoOrientation(from interfaceOrientation: UIInterfaceOrientation) -> AVCaptureVideoOrientation {
        switch interfaceOrientation {
        case .portrait:
            return .portrait
        case .portraitUpsideDown:
            return .portraitUpsideDown
        case .landscapeLeft:
            return .landscapeLeft
        case .landscapeRight:
            return .landscapeRight
        case .unknown:
            return .landscapeRight
        @unknown default:
            return .landscapeRight
        }
    }
}
#endif
