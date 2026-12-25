#if os(visionOS)
import Foundation
import SwiftUI
import RealityKit
import BouncyBallCore

@MainActor @Observable
final class RallyMonitor {
    static let shared = RallyMonitor()
    private(set) var code = ""
    private(set) var connected = false
    private(set) var status = ""
    @ObservationIgnored private var link: MatchTransport?
    @ObservationIgnored private weak var model: TableTennisExperienceModel?
    @ObservationIgnored private weak var court: RallyCourt?
    private var began = 0.0
    private var last = 0.0
    private var frames = 0
    private var total = 0
    private var prior: SIMD3<Float>?
    private var trial: Trial?
    private var lastSample = 0.0
    private var previousHandHit = 0.0
    private var failures = 0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    #if targetEnvironment(simulator)
    private let device = "Vision Pro Simulator"
    #else
    private let device = "Apple Vision Pro"
    #endif

    private struct Trial {
        let name: String
        let start, duration, memory: Double
        let mode: TableTennisPaddleMode
        let simulated, autoSwing: Bool
        var hits = 0
        var severe = false
        var intervals = [Double]()
    }

    func enable(_ model: TableTennisExperienceModel, _ court: RallyCourt) {
        disable()
        self.model = model
        self.court = court
        code = String(Int.random(in: 10000000...99999999))
        failures = 0
        let channel = MonitorLink.make(code)
        link = channel
        channel.connected = { [weak self] in
            guard let self else { return }
            began = now
            last = began
            lastSample = began
            frames = 0
            total = 0
            prior = nil
            connected = true
            status = "Mac connected"
            link?.publish(.event("Connected to " + device))
        }
        channel.received = { [weak self] data in
            guard let self, connected, data.count < 256,
                  case .command(let action) = try? JSONDecoder().decode(MonitorPacket.self, from:data) else { return }
            command(action)
        }
        channel.report = { [weak self] text in
            if text.hasPrefix("Listener failed") || text.hasPrefix("Listener waiting") {
                self?.status = "Check Local Network access"
            }
        }
        channel.disconnected = { [weak self] in
            guard let self else { return }
            if connected { disable() }
            else {
                failures += 1
                if failures >= 5 { disable() }
            }
        }
        status = "Pair on Mac"
        do { try channel.host(name: MonitorLink.name(code)) }
        catch { disable(); status = "Could not start Mac monitor" }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["RALLY_PROBE"] == "1" {
            try? code.write(to: URL.documentsDirectory.appendingPathComponent("rally-probe"), atomically:true, encoding:.utf8)
        }
        #endif
    }

    func disable() {
        finish(cancelled:true)
        link?.stop()
        link = nil
        connected = false
        code = ""
        status = ""
    }

    private func command(_ action: String) {
        guard let model, let court else { return }
        if action == "stop" {
            finish(cancelled:true)
        } else if trial != nil {
            link?.publish(.event("Stop the running test first"))
            return
        } else if court.active {
            switch action {
            case "serve": court.start()
            case "swing": court.requestReturn()
            default: link?.publish(.event("Use volume play for this command")); return
            }
        } else {
            guard model.rootEntity != nil, !model.gameReplayActive else {
                link?.publish(.event("Return to live play first")); return
            }
            switch action {
            case "serve": model.send(.serve)
            case "pause": model.send(.togglePause)
            case "reset": model.send(.resetBall)
            case "rally":
                model.simulatedHandAutoRally = false
                model.send(.setSimulatedHandEnabled(false))
                model.send(.setPaddleMode(.autoRally))
                model.serve()
            case "swing": model.triggerSimulatedHandSwing()
            case "test", "endurance":
                let short = action == "test"
                trial = Trial(name: short ? "Contact" : "Endurance", start: now, duration: short ? 30 : 1800,
                              memory: memory(), mode: model.paddleMode,
                              simulated: model.simulatedHandInputEnabled, autoSwing: model.simulatedHandAutoRally)
                previousHandHit = model.lastMountedHandHitTime
                model.setSimulatedHandInputEnabled(true)
                model.simulatedHandAutoRally = true
                model.serveHumanMatchFeed()
            default: return
            }
        }
        link?.publish(.event("Command · " + action))
    }

    private func finish(cancelled: Bool) {
        guard let run = trial, let model else { return }
        trial = nil
        model.simulatedHandAutoRally = run.autoSwing
        model.setSimulatedHandInputEnabled(run.simulated)
        model.setPaddleMode(run.mode)
        model.resetBall()
        let sorted = run.intervals.sorted()
        let p95 = sorted.isEmpty ? 0 : sorted[Int(Double(sorted.count - 1) * 0.95)] * 1000
        let rate = Double(sorted.count) / max(now-run.start, 0.001)
        let gap = sorted.last ?? 0
        let ok = run.hits > 0 && gap < 1 && !run.severe
        let verdict = cancelled ? "Stopped" : (ok ? "Pass" : "Fail")
        link?.publish(.result(String(format:"%@ · %@ · %.0fs · %d hits · %.1f FPS · p95 %.1f ms · %+.1f MB%@%@",
            run.name,verdict,now-run.start,run.hits,rate,p95,memory()-run.memory,
            run.severe ? " · thermal alert" : "",gap >= 1 ? " · frame gap" : "")))
    }

    private func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to:&info) {
            $0.withMemoryRebound(to:integer_t.self, capacity:Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint)/1048576 : 0
    }

    func contact(_ label: String, speed: Float) {
        guard connected else { return }
        total += 1
        link?.publish(.event(String(format:"%@ · %.2f m/s",label,speed)))
    }

    func volume(_ source: TableTennisExperienceModel) {
        guard connected, source === model, court?.active == false else { return }
        let t = now
        if trial != nil {
            trial?.intervals.append(t-lastSample)
            if source.lastMountedHandHitTime > previousHandHit {
                trial?.hits += 1
                previousHandHit = source.lastMountedHandHitTime
            }
        }
        lastSample = t
        frames += 1
        guard t-last >= 0.095 else { return }
        let offset = SIMD3<Float>(0,TableTennisMatchSimulation.tableHeight,0)
        let proxy = source.paddleProxyEntity
        let visible = proxy?.isEnabled == true ? proxy : source.leftIdlePaddleEntity
        let point = source.handPaddleMounted ? source.mountedHandPaddlePosition : visible?.position
        sample(t, mode:source.paddleMode.rawValue, paused:source.paused,
               ball:source.simulation.position-offset, velocity:source.simulation.velocity,
               spin:source.simulation.angularVelocity, paddle:point.map { $0-offset },
               left:source.leftScore,right:source.rightScore)
    }

    func room(_ source: RallyCourt, frame: LocalMatch.Snapshot?, paddle: SIMD3<Float>?) {
        guard connected, source === court, source.active else { return }
        if trial != nil { finish(cancelled:true) }
        frames += 1
        let t = now
        guard t-last >= 0.095 else { return }
        sample(t,mode:"Room · "+source.mode.rawValue,paused:!source.playing,
               ball:frame?.position ?? [0,0.24,0],velocity:frame?.velocity ?? .zero,
               spin:frame?.spin ?? .zero,paddle:paddle,left:frame?.score.leftPoints ?? 0,
               right:frame?.score.rightPoints ?? 0)
    }

    private func sample(_ t: Double, mode: String, paused: Bool, ball: SIMD3<Float>, velocity: SIMD3<Float>,
                        spin: SIMD3<Float>, paddle: SIMD3<Float>?, left: Int, right: Int) {
        let dt = t-last
        let heat = ProcessInfo.processInfo.thermalState
        let thermal: String
        switch heat {
        case .nominal: thermal = "Nominal"
        case .fair: thermal = "Fair"
        case .serious: thermal = "Serious"; trial?.severe = true
        case .critical: thermal = "Critical"; trial?.severe = true
        @unknown default: thermal = "Unknown"
        }
        var test = ""
        if let run = trial {
            let remaining = Int(ceil(run.duration-(t-run.start)))
            if remaining <= 0 { finish(cancelled:false) }
            else { test = String(format:"%@ %02d:%02d",run.name,remaining/60,remaining%60) }
        }
        let speed = (paddle ?? .zero) - (prior ?? paddle ?? .zero)
        link?.publish(.frame(Telemetry(time:t-began,fps:Double(frames)/dt,frameMS:1000*dt/Double(frames),
            memoryMB:memory(),thermal:thermal,ball:ball,velocity:velocity,spin:spin,paddle:paddle ?? .zero,
            paddleVelocity:paddle == nil ? .zero : speed/Float(dt),paddleTracked:paddle != nil,
            mode:mode,paused:paused,device:device,contacts:total,test:test,left:left,right:right)))
        prior = paddle
        last = t
        frames = 0
    }
}

struct MonitorButton: View {
    let model: TableTennisExperienceModel
    let court: RallyCourt
    private let hub = RallyMonitor.shared
    var body: some View {
        Button {
            if hub.code.isEmpty { hub.enable(model,court) } else { hub.disable() }
        } label: {
            Label(hub.code.isEmpty ? "Mac monitor" : hub.connected ? "Disconnect Mac" : "Stop · "+hub.code,
                  systemImage:"desktopcomputer")
                .monospacedDigit()
        }
        .accessibilityIdentifier("monitor.toggle")
        if !hub.status.isEmpty { Text(hub.status).font(.caption) }
    }
}
#endif
