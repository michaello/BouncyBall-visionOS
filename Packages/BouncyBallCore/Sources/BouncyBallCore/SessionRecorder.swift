import Darwin
import Foundation

/// Local, bounded telemetry. Pass stable metric names and categorical tags only.
/// Do not include user input, network endpoints, hand joints, or head positions.
public final class SessionRecorder: @unchecked Sendable {
    public static let shared = SessionRecorder(directory: URL.documentsDirectory
        .appendingPathComponent("RallyDiagnostics", isDirectory: true))

    private struct Event: Sendable {
        let wall = Date().timeIntervalSince1970
        let uptime = ProcessInfo.processInfo.systemUptime
        let kind: String
        let values: [String: Double]
        let tags: [String: String]
    }

    private struct Summary: Codable {
        let count: Int
        let min, mean, max, p50, p95, p99: Double

        init(_ samples: [Double]) {
            let sorted = samples.sorted()
            let n = sorted.count
            count = n
            min = sorted[0]
            max = sorted[n - 1]
            let average = sorted.reduce(0, +) / Double(n)
            mean = average.isFinite ? average : sorted.reduce(0) { $0 + $1 / Double(n) }
            p50 = sorted[(n * 50 - 1) / 100]
            p95 = sorted[(n * 95 - 1) / 100]
            p99 = sorted[(n * 99 - 1) / 100]
        }
    }

    private struct Record: Encodable {
        let v = 1
        let session: String
        let seq: Int
        let wall, uptime: Double
        let role, kind: String
        let values: [String: Double]
        let tags: [String: String]
        let metrics: [String: Summary]?
    }

    // Only the short producer-side operations use this lock. Sorting, encoding,
    // opening files and syncing run on the serial writer, outside the lock.
    private struct Window {
        var samples: [String: [Double]] = [:]
        var events: [Event] = []
        var dropped = 0
    }
    private let lock = NSLock()
    private var window = Window()
    private var started = false
    private var drainScheduled = false

    // Everything below is immutable or confined to writer.
    private let writer = DispatchQueue(label: "BouncyBall.RallyDiagnostics", qos: .utility)
    private let directory: URL
    private let partLimit, partCount: Int
    private let session = UUID().uuidString
    private let encoder = JSONEncoder()
    private let metadata = SessionRecorder.metadata()
    private var timer: DispatchSourceTimer?
    private var role = ""
    private var sequence = 0
    private var part = 0
    private var file: FileHandle?
    private var bytes = 0
    private var pending: [Data] = []
    private var pendingBytes = 0
    private var failures = 0

    init(directory: URL, partLimit: Int = 4 * 1024 * 1024, partCount: Int = 16) {
        self.directory = directory
        self.partLimit = partLimit
        self.partCount = max(1, partCount)
    }

    deinit {
        timer?.cancel()
        try? file?.close()
    }

    /// One session per process. The first event also reaches the queue immediately.
    public func start(role: String) {
        writer.sync {
            guard self.timer == nil else { return }
            self.role = String(role.prefix(64))
            self.lock.withLock { self.started = true }
            self.enqueue(Event(kind: "session_start", values: [:], tags: self.metadata))
            self.drain(summary: false, sync: true)
            let timer = DispatchSource.makeTimerSource(queue: self.writer)
            timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(10))
            timer.setEventHandler { [weak self] in self?.drain(summary: true, sync: true) }
            self.timer = timer
            timer.resume()
        }
    }

    public func event(_ kind: String, _ values: [String: Double] = [:], tags: [String: String] = [:]) {
        let item = Event(kind: String(kind.prefix(96)),
                         values: values.count <= 64 ? values.filter { $0.key.utf8.count <= 96 && $0.value.isFinite } : [:],
                         tags: tags.count <= 24 ? tags.filter { $0.key.utf8.count <= 96 && $0.value.utf8.count <= 192 } : [:])
        let schedule = lock.withLock {
            guard window.events.count < 256 else {
                window.dropped += 1
                return false
            }
            window.events.append(item)
            guard started, !drainScheduled else { return false }
            drainScheduled = true
            return true
        }
        if schedule { writer.async { [weak self] in self?.drain(summary: false, sync: false) } }
    }

    public func sample(_ key: String, _ value: Double) {
        lock.withLock {
            guard value.isFinite, key.utf8.count <= 96,
                  window.samples.count < 64 || window.samples[key] != nil,
                  (window.samples[key]?.count ?? 0) < 2048 else {
                window.dropped += 1
                return
            }
            window.samples[key, default: []].append(value)
        }
    }

    /// Use when the app is about to be suspended or the court closes.
    public func flush() {
        writer.sync {
            guard self.timer != nil else { return }
            self.drain(summary: true, sync: true)
        }
    }

    private func drain(summary: Bool, sync: Bool) {
        let snapshot: Window = lock.withLock {
            drainScheduled = false
            if summary {
                defer { window = Window() }
                return window
            }
            var batch = Window()
            swap(&batch.events, &window.events)
            return batch
        }
        for event in snapshot.events { enqueue(event) }
        if summary {
            var values = ["dropped": Double(snapshot.dropped), "write_failures": Double(failures)]
            if let footprint = Self.memoryMiB() { values["memory_mib"] = footprint }
            // Parts can outlive the original start line after rotation.
            var tags = metadata
            tags["thermal"] = Self.thermal()
            let event = Event(kind: "summary", values: values, tags: tags)
            enqueue(event, metrics: snapshot.samples.mapValues(Summary.init))
        }
        // Retry a storage failure on timer ticks instead of on every frame.
        if sync || file != nil { persist(sync: sync) }
    }

    private func enqueue(_ event: Event, metrics: [String: Summary]? = nil) {
        let record = Record(session: session, seq: sequence, wall: event.wall, uptime: event.uptime,
                            role: role, kind: event.kind, values: event.values, tags: event.tags, metrics: metrics)
        sequence += 1
        guard var line = try? encoder.encode(record), line.count < partLimit,
              pendingBytes + line.count < 512 * 1024 else {
            lock.withLock { window.dropped += 1 }
            return
        }
        line.append(10)
        pendingBytes += line.count
        pending.append(line)
    }

    private func persist(sync: Bool) {
        var written = 0
        defer { pending.removeFirst(written) }
        do {
            for data in pending {
                if file == nil || bytes + data.count > partLimit {
                    try file?.synchronize()
                    try file?.close()
                    file = nil
                    try beginPart()
                }
                guard let file else { throw CocoaError(.fileWriteUnknown) }
                try file.write(contentsOf: data)
                bytes += data.count
                pendingBytes -= data.count
                written += 1
            }
            if sync { try file?.synchronize() }
        } catch {
            // A partial last line is never continued by another record.
            try? file?.truncate(atOffset: UInt64(bytes))
            try? file?.close()
            file = nil
            failures += 1
        }
    }

    private func beginPart() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? folder.setResourceValues(flags)
        let existing = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
            .filter { url in
                let name = url.deletingPathExtension().lastPathComponent
                guard url.pathExtension == "jsonl", name.hasPrefix("rally-"),
                      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      let first = name.dropFirst(6).firstIndex(of: "-"),
                      let last = name.lastIndex(of: "-"), first < last else { return false }
                return Int64(name.dropFirst(6).prefix(upTo: first)) != nil
                    && UUID(uuidString: String(name[name.index(after: first)..<last])) != nil
                    && Int(name.suffix(from: name.index(after: last))) != nil
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in existing.dropLast(partCount - 1) { try fm.removeItem(at: old) }
        part += 1
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let name = "rally-\(now)-\(session)-\(String(format: "%06d", part)).jsonl"
        let url = directory.appendingPathComponent(name)
        try Data().write(to: url, options: .withoutOverwriting)
        file = try FileHandle(forWritingTo: url)
        bytes = 0
    }

    private static func metadata() -> [String: String] {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        let info = Bundle.main.infoDictionary
        return ["model": machine, "os": ProcessInfo.processInfo.operatingSystemVersionString,
                "bundle": Bundle.main.bundleIdentifier ?? "unknown",
                "version": info?["CFBundleShortVersionString"] as? String ?? "unknown",
                "build": info?["CFBundleVersion"] as? String ?? "unknown"]
    }

    private static func thermal() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    private static func memoryMiB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
    }
}
