#if !os(visionOS)
import SwiftUI

@main
struct BouncyBallIPadApp: App {
    var body: some Scene {
        WindowGroup {
            iPadTableTennisHostView()
        }
    }
}
#endif
