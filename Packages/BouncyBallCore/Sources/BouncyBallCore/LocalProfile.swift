import Foundation

public struct ModeProgress: Codable, Equatable, Sendable {
    public var sessionsPlayed: Int
    public var bestScore: Int
    public var bestStreak: Int

    public init(sessionsPlayed: Int = 0, bestScore: Int = 0, bestStreak: Int = 0) {
        self.sessionsPlayed = sessionsPlayed
        self.bestScore = bestScore
        self.bestStreak = bestStreak
    }
}

public struct LocalPlayerProfile: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var playerID: String
    public var displayName: String
    public var preferredAI: AIArchetype
    public var hapticsEnabled: Bool
    public var modeProgress: [TableTennisGameMode: ModeProgress]
    public var updatedAt: Date

    public init(
        version: Int = LocalPlayerProfile.currentVersion,
        playerID: String = UUID().uuidString,
        displayName: String = "Player",
        preferredAI: AIArchetype = .coach,
        hapticsEnabled: Bool = true,
        modeProgress: [TableTennisGameMode: ModeProgress] = [:],
        updatedAt: Date = Date()
    ) {
        self.version = version
        self.playerID = playerID
        self.displayName = displayName
        self.preferredAI = preferredAI
        self.hapticsEnabled = hapticsEnabled
        self.modeProgress = modeProgress
        self.updatedAt = updatedAt
    }

    public mutating func record(_ result: SessionResult, at date: Date = Date()) {
        var progress = modeProgress[result.mode] ?? ModeProgress()
        progress.sessionsPlayed += 1
        progress.bestScore = max(progress.bestScore, result.score)
        progress.bestStreak = max(progress.bestStreak, result.bestStreak)
        modeProgress[result.mode] = progress
        updatedAt = date
    }
}

public enum LocalProfileStoreError: Error, Equatable, Sendable {
    case unsupportedVersion(Int)
    case invalidDirectory
}

public actor LocalProfileStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public init(directory: URL, fileName: String = "BouncyBallProfile.json") {
        fileURL = directory.appendingPathComponent(fileName, isDirectory: false)
    }

    public static func applicationSupport(
        fileManager: FileManager = .default,
        folderName: String = "BouncyBall"
    ) throws -> LocalProfileStore {
        guard let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw LocalProfileStoreError.invalidDirectory
        }
        return LocalProfileStore(directory: base.appendingPathComponent(folderName, isDirectory: true))
    }

    public func load(fileManager: FileManager = .default) throws -> LocalPlayerProfile {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return LocalPlayerProfile()
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(LocalPlayerProfile.self, from: data)
        guard profile.version <= LocalPlayerProfile.currentVersion else {
            throw LocalProfileStoreError.unsupportedVersion(profile.version)
        }
        return migrate(profile)
    }

    public func save(_ profile: LocalPlayerProfile, fileManager: FileManager = .default) throws {
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var current = profile
        current.version = LocalPlayerProfile.currentVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(current)
        try data.write(to: fileURL, options: .atomic)
    }

    private func migrate(_ profile: LocalPlayerProfile) -> LocalPlayerProfile {
        var migrated = profile
        migrated.version = LocalPlayerProfile.currentVersion
        return migrated
    }
}
