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
    case physics = "Physics"
    case diagnostics = "Diagnostics"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .match: "figure.table.tennis"
        case .controller: "iphone.gen3.radiowaves.left.and.right"
        case .training: "target"
        case .physics: "slider.horizontal.3"
        case .diagnostics: "chart.xyaxis.line"
        }
    }
}

enum TableTennisPaddleMode: String, CaseIterable, Identifiable {
    case autoRally = "Auto"
    case handController = "Hand"
    case manualHit = "Manual"
    case phoneController = "Phone"
    case manipulate = "Manipulate"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .autoRally: "repeat"
        case .handController: "hand.raised.fill"
        case .manualHit: "hand.tap.fill"
        case .phoneController: "iphone.gen3"
        case .manipulate: "hand.draw.fill"
        }
    }
}

enum TableTennisDropSurface: String, CaseIterable, Identifiable {
    case table = "Table"
    case floor = "Floor"

    var id: String { rawValue }
}
#endif
