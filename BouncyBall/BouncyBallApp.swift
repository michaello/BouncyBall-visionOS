//
//  BouncyBallApp.swift
//  BouncyBall
//
//  Created by Mike Pyrka on 08.07.2025.
//

import SwiftUI

@main
struct BouncyBallApp: App {
    var body: some Scene {
        WindowGroup {
            // Switch between different test configurations:
            // MultiSimView() // - Tests different restitution and damping values
             MultiSimViewScales() // - Tests worldScale impact on sleep thresholds
            // MultiSimViewRestitution() // - Tests different ball materials
//            MultiSimView()
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 3.0, height: 1.0, depth: 1.0, in: .meters)
        .windowResizability(.contentSize)
    }
}
