import XCTest

final class Rotate: XCTestCase {
    func testLandscape() {
        let app = XCUIApplication(bundleIdentifier: "com.test.BouncyBall")
        app.activate()
        XCUIDevice.shared.orientation = .landscapeRight
        let ready = expectation(for: NSPredicate { _,_ in
            app.frame.width > app.frame.height
        }, evaluatedWith: app)
        wait(for: [ready], timeout: 12)
    }
}
