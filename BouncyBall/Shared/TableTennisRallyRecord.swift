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
    var ballRadius: Float = 0.04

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
            netHalfThickness: 0.009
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
