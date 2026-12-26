#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

enum TableTennisControlTab: String, CaseIterable, Identifiable {
    case match = "Match"
    case controller = "Controller"
    case training = "Training"
    case replays = "Replays"
    case physics = "Physics"
    case diagnostics = "Diagnostics"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .match: "figure.table.tennis"
        case .controller: "iphone.gen3.radiowaves.left.and.right"
        case .training: "target"
        case .replays: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .physics: "slider.horizontal.3"
        case .diagnostics: "chart.xyaxis.line"
        }
    }
}

enum TableTennisPaddleMode: String, CaseIterable, Identifiable {
    case autoRally = "Auto"
    case handController = "Hand"
    case phoneHeldController = "Phone Held"
    case manualHit = "Manual"
    case phoneController = "Phone"
    case manipulate = "Manipulate"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .autoRally: "repeat"
        case .handController: "hand.raised.fill"
        case .phoneHeldController: "iphone.gen3.radiowaves.left.and.right"
        case .manualHit: "hand.tap.fill"
        case .phoneController: "iphone.gen3"
        case .manipulate: "hand.draw.fill"
        }
    }

    var usesPhoneMotion: Bool {
        self == .phoneController || self == .phoneHeldController
    }

    var usesMountedHandInput: Bool {
        self == .handController || self == .phoneHeldController
    }

    var usesHandMatchFlow: Bool {
        self == .handController || self == .phoneHeldController
    }
}

enum TableTennisDropSurface: String, CaseIterable, Identifiable {
    case table = "Table"
    case floor = "Floor"

    var id: String { rawValue }
}

enum TableTennisVisualQuality: String, CaseIterable, Identifiable {
    case off = "Off"
    case balanced = "Balanced"
    case high = "High"
    case diagnostic = "Diagnostic"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .off: "eye.slash"
        case .balanced: "dial.medium"
        case .high: "sparkles"
        case .diagnostic: "wrench.and.screwdriver"
        }
    }

    var enablesFallbackShadows: Bool {
        self != .off
    }

    var enablesTrainingProjectionFallback: Bool {
        self == .high || self == .diagnostic
    }

    var showsPaddleHitBox: Bool {
        self == .diagnostic
    }
}
#endif
