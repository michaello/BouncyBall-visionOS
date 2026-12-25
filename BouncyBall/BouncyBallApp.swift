//
//  BouncyBallApp.swift
//  BouncyBall
//
//  Created by Mike Pyrka on 08.07.2025.
//

import SwiftUI

@main
struct BouncyBallApp: App {
    #if os(visionOS)
    @State private var tableTennisModel = TableTennisExperienceModel()
    #endif
    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init() {
        #if DEBUG
        MatchFixture.requestedReplay()
        #endif
        #if os(visionOS)
        TableTennisECS.register()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if os(visionOS)
            if Self.isRunningUnitTests {
                EmptyView()
            } else {
                TableTennisAppView(model: tableTennisModel)
            }
            #else
            // iOS: Use AR view with single simulation
            ContentView()
            #endif
        }
        #if os(visionOS)
        .windowStyle(.volumetric)
        .defaultSize(width: 1.25, height: 0.85, depth: 1.15, in: .meters)
        .windowResizability(.contentSize)
        #endif

        #if os(visionOS)
        ImmersiveSpace(id: "HandInputSpace") {
            TableTennisHandInputSpace(model: tableTennisModel)
        }
        #endif
    }
}
