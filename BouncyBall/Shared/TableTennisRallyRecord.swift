import Foundation
import simd

// One applied shot inside a rally: the full ball state right after the hit.
// Re-seeding the simulation with these states replays the rally exactly.
struct TableTennisRallyShotRecord: Codable {
    var time: Double
    var label: String
    var position: SIMD3<Float>
    var velocity: SIMD3<Float>
    var angularVelocity: SIMD3<Float>
}

struct TableTennisRallyRecord: Codable, Identifiable {
    var id: UUID
    var startedAt: Date
    var shots: [TableTennisRallyShotRecord]
    var outcome: String
    // physics the rally was recorded with. shots are in table space: origin at the
    // table surface center, net along x = 0. any device replays with this exact
    // configuration, so the ball behaves the same everywhere
    var ballRadius: Float = 0.02

    enum CodingKeys: String, CodingKey {
        case id, startedAt, shots, outcome, ballRadius
    }

    init(id: UUID, startedAt: Date, shots: [TableTennisRallyShotRecord], outcome: String, ballRadius: Float) {
        self.id = id
        self.startedAt = startedAt
        self.shots = shots
        self.outcome = outcome
        self.ballRadius = ballRadius
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        shots = try container.decode([TableTennisRallyShotRecord].self, forKey: .shots)
        outcome = try container.decode(String.self, forKey: .outcome)
        ballRadius = try container.decodeIfPresent(Float.self, forKey: .ballRadius) ?? 0.04
    }

    var physicsConfiguration: TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: ballRadius,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: 0.1525,
            netHalfWidth: 1.525 * 0.5 + 0.04,
            netHalfThickness: 0.009,
            tableHalfLength: 2.74 * 0.5,
            tableHalfWidth: 1.525 * 0.5,
            floorY: -0.76
        )
    }
}

final class TableTennisRallyRecordStore {
    private let directory: URL
    private let maxRecords = 24

    init(folderName: String = "BouncyBallRallies") {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func save(_ record: TableTennisRallyRecord) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return }
        let url = directory.appendingPathComponent("\(fileTimestamp(record.startedAt))-\(record.id.uuidString).json")
        try? data.write(to: url, options: .atomic)
        pruneOldRecords()
    }

    func loadLatest() -> TableTennisRallyRecord? {
        guard let url = sortedRecordURLs().last else { return nil }
        return load(url: url)
    }

    func loadAll() -> [TableTennisRallyRecord] {
        sortedRecordURLs().compactMap(load(url:))
    }

    var recordCount: Int {
        sortedRecordURLs().count
    }

    private func load(url: URL) -> TableTennisRallyRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TableTennisRallyRecord.self, from: data)
    }

    private func sortedRecordURLs() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func pruneOldRecords() {
        let urls = sortedRecordURLs()
        guard urls.count > maxRecords else { return }
        for url in urls.prefix(urls.count - maxRecords) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fileTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date).replacingOccurrences(of: ":", with: "-")
    }
}

enum TableTennisReplayEventKind: String, Codable, CaseIterable {
    case serve
    case paddleHit
    case tableBounce
    case netContact
    case point
    case gameCompleted
    case status
}

struct TableTennisReplayEvent: Codable, Equatable, Identifiable {
    var id: UUID
    var time: Double
    var kind: TableTennisReplayEventKind
    var label: String

    init(id: UUID = UUID(), time: Double, kind: TableTennisReplayEventKind, label: String) {
        self.id = id
        self.time = time
        self.kind = kind
        self.label = label
    }
}

struct TableTennisReplayPose: Codable, Equatable {
    var position: SIMD3<Float>
    var orientation: SIMD4<Float>
    var scale: SIMD3<Float>
    var isVisible: Bool

    init(
        position: SIMD3<Float>,
        orientation: simd_quatf,
        scale: SIMD3<Float> = SIMD3<Float>(repeating: 1),
        isVisible: Bool = true
    ) {
        self.position = position
        self.orientation = orientation.vector
        self.scale = scale
        self.isVisible = isVisible
    }

    var quaternion: simd_quatf {
        simd_normalize(simd_quatf(vector: orientation))
    }
}

struct TableTennisReplayTarget: Codable, Equatable, Identifiable {
    var id: String
    var x: Double
    var z: Double
    var shape: String
    var primarySize: Double
    var secondarySize: Double
}

struct TableTennisReplayGameState: Codable, Equatable {
    var mode: String
    var phase: String
    var score: Int
    var secondaryScore: Int
    var streak: Int
    var bestStreak: Int
    var multiplier: Int
    var remainingTime: Double?
    var attemptsRemaining: Int?
    var activeTargets: [TableTennisReplayTarget]
    var prompt: String?
}

struct TableTennisReplayAnnouncement: Codable, Equatable {
    var winnerLabel: String
    var winnerIsLeft: Bool
    var reason: String
    var score: String
}

struct TableTennisGameReplayFrame: Codable, Equatable {
    var time: Double
    var ball: TableTennisReplayPose
    var ballVelocity: SIMD3<Float>
    var ballAngularVelocity: SIMD3<Float>
    var leftPaddle: TableTennisReplayPose?
    var rightPaddle: TableTennisReplayPose?
    var gameplay: TableTennisReplayGameState
    var leftScore: Int
    var rightScore: Int
    var rallyShotCount: Int
    var rallyStatus: String
    var lastContact: String
    var contactCount: Int
    var projectedReceiver: String?
    var projectedShotSucceeds: Bool?
    var pointAnnouncement: TableTennisReplayAnnouncement?
    var netImpactFlashRemaining: Float
}

struct TableTennisGameReplaySummary: Codable, Equatable, Identifiable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    var mode: String
    var inputSource: String
    var opponent: String?
    var outcome: String
    var score: String
    var duration: Double
    var frameCount: Int
    var isLegacy: Bool
}

struct TableTennisGameReplay: Codable, Equatable, Identifiable {
    static let currentVersion = 2

    var version: Int
    var summary: TableTennisGameReplaySummary
    var frames: [TableTennisGameReplayFrame]
    var events: [TableTennisReplayEvent]

    var id: UUID { summary.id }
    var duration: Double { summary.duration }
}

struct TableTennisGameReplayRecorder {
    static let captureInterval = 1.0 / 60.0

    private(set) var replay: TableTennisGameReplay?
    private var lastCapturedTime = -Double.greatestFiniteMagnitude

    var isRecording: Bool { replay != nil }

    mutating func begin(
        mode: String,
        inputSource: String,
        opponent: String?,
        startedAt: Date = Date()
    ) {
        let id = UUID()
        replay = TableTennisGameReplay(
            version: TableTennisGameReplay.currentVersion,
            summary: TableTennisGameReplaySummary(
                id: id,
                startedAt: startedAt,
                endedAt: startedAt,
                mode: mode,
                inputSource: inputSource,
                opponent: opponent,
                outcome: "In progress",
                score: "0-0",
                duration: 0,
                frameCount: 0,
                isLegacy: false
            ),
            frames: [],
            events: []
        )
        lastCapturedTime = -Double.greatestFiniteMagnitude
    }

    @discardableResult
    mutating func append(_ frame: TableTennisGameReplayFrame, force: Bool = false) -> Bool {
        guard var replay else { return false }
        guard force || frame.time - lastCapturedTime >= Self.captureInterval - 0.000_001 else { return false }
        replay.frames.append(frame)
        replay.summary.duration = max(replay.summary.duration, frame.time)
        replay.summary.frameCount = replay.frames.count
        self.replay = replay
        lastCapturedTime = frame.time
        return true
    }

    mutating func mark(time: Double, kind: TableTennisReplayEventKind, label: String) {
        guard var replay else { return }
        if let previous = replay.events.last,
           previous.kind == kind,
           previous.label == label,
           abs(previous.time - time) < 0.01 {
            return
        }
        replay.events.append(.init(time: time, kind: kind, label: label))
        self.replay = replay
    }

    mutating func finish(outcome: String, score: String, endedAt: Date = Date()) -> TableTennisGameReplay? {
        guard var replay else { return nil }
        replay.summary.endedAt = endedAt
        replay.summary.outcome = outcome
        replay.summary.score = score
        replay.summary.frameCount = replay.frames.count
        replay.summary.duration = replay.frames.last?.time ?? replay.summary.duration
        self.replay = nil
        lastCapturedTime = -Double.greatestFiniteMagnitude
        return replay.frames.isEmpty ? nil : replay
    }
}

final class TableTennisGameReplayStore {
    private let directory: URL
    private let maxRecords: Int
    private let maxTotalBytes: Int

    init(
        folderName: String = "BouncyBallGameReplays",
        maxRecords: Int = 50,
        maxTotalBytes: Int = 500 * 1_024 * 1_024
    ) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = base.appendingPathComponent(folderName, isDirectory: true)
        self.maxRecords = maxRecords
        self.maxTotalBytes = maxTotalBytes
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    init(directory: URL, maxRecords: Int = 50, maxTotalBytes: Int = 500 * 1_024 * 1_024) {
        self.directory = directory
        self.maxRecords = maxRecords
        self.maxTotalBytes = maxTotalBytes
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    @discardableResult
    func save(_ replay: TableTennisGameReplay) -> Bool {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(replay) else { return false }
        do {
            try data.write(to: url(for: replay.id), options: .atomic)
            try? FileManager.default.removeItem(at: partialURL(for: replay.id))
            pruneIfNeeded()
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func savePartial(_ replay: TableTennisGameReplay) -> Bool {
        guard !replay.frames.isEmpty else { return false }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(replay) else { return false }
        do {
            try data.write(to: partialURL(for: replay.id), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func recoverInterrupted() -> Int {
        var recovered = 0
        for partialURL in partialURLs() {
            guard var replay = load(url: partialURL), !replay.frames.isEmpty else {
                try? FileManager.default.removeItem(at: partialURL)
                continue
            }
            replay.summary.endedAt = Date()
            replay.summary.outcome = "Interrupted"
            replay.summary.duration = replay.frames.last?.time ?? replay.summary.duration
            replay.summary.frameCount = replay.frames.count
            if let lastFrame = replay.frames.last {
                replay.summary.score = "\(lastFrame.gameplay.score)-\(lastFrame.gameplay.secondaryScore)"
            }
            if save(replay) {
                recovered += 1
            }
        }
        return recovered
    }

    func load(id: UUID) -> TableTennisGameReplay? {
        load(url: url(for: id))
    }

    func loadLatest() -> TableTennisGameReplay? {
        guard let summary = loadSummaries().first else { return nil }
        return load(id: summary.id)
    }

    func loadSummaries() -> [TableTennisGameReplaySummary] {
        replayURLs()
            .compactMap(load(url:))
            .map(\.summary)
            .sorted { $0.startedAt > $1.startedAt }
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        let replayURL = url(for: id)
        let partialURL = partialURL(for: id)
        let existed = FileManager.default.fileExists(atPath: replayURL.path)
            || FileManager.default.fileExists(atPath: partialURL.path)
        try? FileManager.default.removeItem(at: replayURL)
        try? FileManager.default.removeItem(at: partialURL)
        return existed
    }

    var recordCount: Int { replayURLs().count }

    private func load(url: URL) -> TableTennisGameReplay? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(TableTennisGameReplay.self, from: data)
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).replay")
    }

    private func partialURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).partial")
    }

    private func replayURLs() -> [URL] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { $0.pathExtension == "replay" }
    }

    private func partialURLs() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { $0.pathExtension == "partial" }
    }

    private func pruneIfNeeded() {
        var entries = replayURLs().map { url -> (URL, Date, Int) in
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return (url, values?.contentModificationDate ?? .distantPast, values?.fileSize ?? 0)
        }.sorted { $0.1 < $1.1 }

        while entries.count > maxRecords || entries.reduce(0, { $0 + $1.2 }) > maxTotalBytes {
            guard let oldest = entries.first else { break }
            try? FileManager.default.removeItem(at: oldest.0)
            entries.removeFirst()
        }
    }
}
