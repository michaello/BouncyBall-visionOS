#if !os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import os
import simd

enum iPadPaddleInputMode: String, CaseIterable, Identifiable {
    case debug = "Debug"
    case phone = "Phone"
    case cameraHand = "Camera"
    case manual = "Manual"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .debug: "chart.xyaxis.line"
        case .phone: "iphone.gen3.radiowaves.left.and.right"
        case .cameraHand: "camera.viewfinder"
        case .manual: "hand.tap.fill"
        }
    }
}
#endif
