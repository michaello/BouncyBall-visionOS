import SwiftUI

@main
struct RallyMonitorApp: App {
    @State private var monitor = Monitor()
    var body: some Scene {
        Window("Rally Monitor",id:"monitor") {
            DashboardView(monitor:monitor)
                .onDisappear { monitor.disconnect() }
        }
        .defaultSize(width:1260,height:810)
        .windowResizability(.contentMinSize)
    }
}
