import Foundation

@main @MainActor
struct Probe {
    static func main() async throws {
        let monitor = Monitor()
        if CommandLine.arguments[1]=="--replay" {
            try await checkReplay(monitor)
            return
        }
        let pin = try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8)
        func wait(_ label:String, _ seconds:Double=15, until condition:()->Bool) async throws {
            let start=ProcessInfo.processInfo.systemUptime
            while !condition() {
                if ProcessInfo.processInfo.systemUptime-start>seconds {
                    print("Timeout",label,monitor.status,monitor.events.prefix(4),monitor.results.prefix(2))
                    exit(1)
                }
                try await Task.sleep(for:.milliseconds(100))
            }
            print("Verified",label)
        }
        monitor.code = String(pin.dropLast()) + (pin.hasSuffix("0") ? "1" : "0")
        monitor.connect()
        try await wait("wrong code rejected",25) { !monitor.connecting }
        guard !monitor.connected,monitor.history.isEmpty else { exit(2) }
        monitor.code = pin
        monitor.connect()
        try await wait("encrypted discovery and frames",25) { monitor.history.count>=3 }
        for command in ["reset","serve","pause","pause","rally","swing","endurance","stop","test"] {
            let count = monitor.events.filter { $0.hasSuffix("Command · "+command) }.count
            monitor.send(command)
            try await wait(command) { monitor.events.filter { $0.hasSuffix("Command · "+command) }.count > count }
            try await Task.sleep(for:.milliseconds(450))
            if command=="reset" { guard monitor.latest?.paused==true else { exit(3) } }
            if command=="serve" { guard monitor.latest?.paused==false else { exit(4) } }
        }
        try await wait("30 second test",40) { monitor.results.count>=2 }
        print(monitor.results)
        let frames=monitor.history
        guard frames.count>150,frames.allSatisfy({$0.memoryMB>0 && $0.fps>0 && $0.frameMS>0}),
              frames.contains(where:{$0.paddleTracked && $0.paddleVelocity != .zero}),
              Set(frames.map(\.ball)).count>20,frames.contains(where:{$0.spin != .zero}),
              (frames.last?.contacts ?? 0)>0,monitor.results[0].contains("Contact · Pass"),
              monitor.results[1].contains("Endurance · Stopped") else { exit(5) }
        print(frames.count,"samples",frames.last!.contacts,"contacts",frames.last!.thermal)
        monitor.disconnect()
        guard !monitor.connected && monitor.latest == nil else { exit(6) }
        try await checkReplay(monitor)
        print("Monitor PASS")
    }

    static func checkReplay(_ monitor: Monitor) async throws {
        guard let url=monitor.sessions.first else { exit(7) }
        let previousCount=monitor.sessions.count
        monitor.replay(url)
        guard monitor.replaying, !monitor.connected, let start = monitor.latest else { exit(8) }
        try await Task.sleep(for:.milliseconds(550))
        monitor.togglePlayback()
        guard !monitor.playing, monitor.latest!.time > start.time else { exit(9) }
        monitor.seek(monitor.duration)
        guard monitor.results.contains(where: { $0.contains("Contact · Pass") }),
              monitor.latest?.time==monitor.duration,monitor.history.count>150,!monitor.events.isEmpty else { exit(10) }
        print("Replay",monitor.duration,monitor.history.count,monitor.results.count)
        monitor.seek(0)
        guard monitor.latest?.time==start.time else { exit(11) }
        monitor.disconnect()
        guard !monitor.replaying,monitor.sessions.count==previousCount else { exit(12) }
        print("Replay PASS")
    }
}
