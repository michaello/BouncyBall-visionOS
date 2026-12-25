import Foundation
import Observation

@MainActor @Observable
final class Monitor {
    var code = ""
    private(set) var status = "Not connected"
    private(set) var connected = false
    private(set) var connecting = false
    private(set) var latest: Telemetry?
    private(set) var history = [Telemetry]()
    private(set) var events = [String]()
    private(set) var results = [String]()
    @ObservationIgnored private var link: MatchTransport?
    @ObservationIgnored private var watchdog: Task<Void,Never>?
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var recording: FileHandle?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private static let directory = URL.applicationSupportDirectory.appending(path:"Rally Monitor/Sessions")
    private(set) var sessions = [URL]()
    private(set) var replaying = false
    private(set) var playing = false
    private(set) var duration = 0.0
    @ObservationIgnored private var cursor = 0.0
    @ObservationIgnored private var playbackTask: Task<Void,Never>?
    @ObservationIgnored private var samples = [Telemetry]()
    @ObservationIgnored private var markers = [(time:Double, text:String)]()

    init() { refreshSessions() }

    private func refreshSessions() {
        let files = try? FileManager.default.contentsOfDirectory(at:Self.directory,includingPropertiesForKeys:nil)
        sessions = (files ?? []).filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func replay(_ url: URL) {
        guard !connecting, !connected, sessions.contains(url) else { return }
        disconnect()
        results.removeAll()
        events.removeAll()
        do {
            let decoder = JSONDecoder()
            for line in try Data(contentsOf:url).split(separator:10) {
                let time = samples.last?.time ?? 0
                let stamp = String(format:"%02d:%02d  ",Int(time)/60,Int(time)%60)
                switch try decoder.decode(MonitorPacket.self,from:Data(line)) {
                case .frame(let sample):
                    guard sample.time >= time else { throw CocoaError(.fileReadCorruptFile) }
                    samples.append(sample)
                case .event(let message): markers.append((time,stamp+message))
                case .result(let message): results.insert(stamp+message,at:0)
                case .command: break
                }
            }
            guard let end = samples.last?.time, end > 0 else { throw CocoaError(.fileReadCorruptFile) }
            replaying = true
            status = "Replay"
            duration = end
            seek(0)
            togglePlayback()
        } catch {
            disconnect()
            status = "Unreadable session"
        }
    }

    private func upperBound<T>(_ items: [T], time: Double, at: (T)->Double) -> Int {
        var lo = 0, hi = items.count
        while lo < hi {
            let mid = (lo+hi)/2
            if at(items[mid]) <= time { lo = mid+1 } else { hi = mid }
        }
        return lo
    }

    func seek(_ time: Double) {
        guard replaying else { return }
        cursor = time
        let end = max(1,upperBound(samples,time:time) { $0.time })
        latest = samples[end-1]
        history = Array(samples[max(0,end-300)..<end])
        let count = upperBound(markers,time:time) { $0.time }
        events = markers[max(0,count-200)..<count].reversed().map(\.text)
    }

    func togglePlayback() {
        guard replaying else { return }
        playing.toggle()
        playbackTask?.cancel()
        guard playing else { return }
        if latest?.time == duration { seek(0) }
        playbackTask = Task { [weak self] in
            var tick = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                cursor += now-tick
                tick = now
                seek(cursor)
                if cursor >= duration { playing=false; return }
            }
        }
    }

    func connect() {
        guard !connected, !connecting, !replaying, code.utf8.count == 8,
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { return }
        let transport = MonitorLink.make(code)
        link = transport
        results.removeAll()
        events.removeAll()
        connecting = true
        status = "Searching for Vision Pro"
        last = now
        transport.report = { [weak self] text in
            if text.hasPrefix("Browser waiting") { self?.status = "Check Local Network access" }
        }
        transport.disconnected = { [weak self] in
            guard let self else { return }
            let reason = connected ? "Disconnected · request a new code" : "Pairing failed · check the code"
            disconnect()
            status = reason
        }
        transport.connected = { [weak self] in
            self?.status = "Waiting for live frames"
        }
        transport.received = { [weak self] data in
            guard let self, let packet = try? JSONDecoder().decode(MonitorPacket.self,from:data) else { return }
            receive(packet,data:data)
        }
        transport.join(name:MonitorLink.name(code))
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(1))
                guard let self, !Task.isCancelled else { return }
                if now-last > 20 {
                    disconnect()
                    status = "No stream · check Wi-Fi and headset"
                    return
                }
                if connected && now-last > 2 { status = "Stream stalled" }
            }
        }
    }

    private func receive(_ packet: MonitorPacket, data: Data) {
        switch packet {
        case .frame(let frame):
            if !connected {
                connected = true
                connecting = false
                code = ""
                history.removeAll()
                beginRecording()
            }
            last = now
            status = "Live · " + frame.device
            latest = frame
            history.append(frame)
            if history.count > 300 { history.removeFirst() }
        case .event(let message):
            events.insert(timestamp(message),at:0)
            if events.count > 200 { events.removeLast() }
        case .result(let message):
            results.insert(timestamp(message),at:0)
            if results.count > 100 { results.removeLast() }
        case .command: return
        }
        do { try recording?.write(contentsOf:data + Data([10])) }
        catch {
            try? recording?.close()
            recording = nil
            events.insert(timestamp("Could not save session"),at:0)
        }
    }

    private func timestamp(_ text: String) -> String {
        Date().formatted(date:.omitted,time:.standard) + "  " + text
    }

    private func beginRecording() {
        let directory = Self.directory
        do {
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let url = directory.appending(path:Date().ISO8601Format().replacingOccurrences(of:":",with:"-")+"-"+UUID().uuidString.prefix(6)+".jsonl")
            try Data().write(to:url,options:.withoutOverwriting)
            recording = try FileHandle(forWritingTo:url)
        } catch {
            events.insert(timestamp("Recording unavailable"),at:0)
        }
    }

    func send(_ command: String) {
        guard connected,now-last<2 else { return }
        link?.publish(.command(command))
    }

    func disconnect() {
        playbackTask?.cancel()
        playbackTask = nil
        replaying = false
        playing = false
        samples.removeAll()
        markers.removeAll()
        watchdog?.cancel()
        watchdog = nil
        link?.stop()
        link = nil
        try? recording?.close()
        recording = nil
        refreshSessions()
        connected = false
        connecting = false
        status = "Not connected"
        latest = nil
        code = ""
    }
}
