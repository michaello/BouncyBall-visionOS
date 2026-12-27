//
//  AppDelegate.swift
//  BouncyBall-iOS
//
//  Created by Mike Pyrka on 14.08.2025.
//

import BouncyBallCore
import UIKit
import SwiftUI

@main
struct BouncyPaddleControllerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            PhonePaddleControllerView()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        SessionRecorder.shared.start(role: "phone")
        PaddleControllerDebugLog.append("app did finish launching")
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        SessionRecorder.shared.event("app.terminate")
        SessionRecorder.shared.flush()
    }

    func applicationWillResignActive(_ application: UIApplication) {
        PaddleControllerDebugLog.append("app will resign active")
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        PaddleControllerDebugLog.append("app did enter background")
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        PaddleControllerDebugLog.append("app will enter foreground")
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        PaddleControllerDebugLog.append("app did become active")
    }
}
