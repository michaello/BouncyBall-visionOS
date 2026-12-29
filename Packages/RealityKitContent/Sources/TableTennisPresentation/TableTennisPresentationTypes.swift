import Foundation
import simd

public enum TableTennisVisualTier: String, CaseIterable, Codable, Sendable {
    case baseline
    case enhanced27
    case diagnostic

    public var resolvedForCurrentPlatform: TableTennisVisualTier {
        guard self == .enhanced27 else { return self }
        #if compiler(>=6.4)
        if #available(visionOS 27.0, iOS 27.0, macOS 27.0, *) {
            return .enhanced27
        }
        #endif
        return .baseline
    }
}

public enum TableTennisPerformanceProfile: String, CaseIterable, Codable, Sendable {
    case balanced
    case quality
    case thermalReduced
    case snapshot

    public var maximumTrajectoryMarkers: Int {
        switch self {
        case .balanced: 24
        case .quality, .snapshot: 32
        case .thermalReduced: 12
        }
    }

    public var maximumActiveEffects: Int {
        switch self {
        case .balanced: 20
        case .quality, .snapshot: 32
        case .thermalReduced: 8
        }
    }

    public var enablesDecorativeDetails: Bool {
        self != .thermalReduced
    }

    public var enablesDynamicLighting: Bool {
        self != .thermalReduced
    }
}

public enum TableTennisTargetSurface: String, CaseIterable, Codable, Sendable {
    case hidden
    case wall
    case table
}

public struct TableTennisSceneBounds: Codable, Equatable, Sendable {
    public var minimum: SIMD3<Float>
    public var maximum: SIMD3<Float>

    public init(minimum: SIMD3<Float>, maximum: SIMD3<Float>) {
        self.minimum = minimum
        self.maximum = maximum
    }

    public var size: SIMD3<Float> {
        maximum - minimum
    }

    public func contains(_ point: SIMD3<Float>) -> Bool {
        point.x >= minimum.x && point.x <= maximum.x &&
            point.y >= minimum.y && point.y <= maximum.y &&
            point.z >= minimum.z && point.z <= maximum.z
    }
}

public struct TableTennisPresentationConfiguration: Codable, Equatable, Sendable {
    public static let targetSlotCount = 9

    public var tableLength: Float
    public var tableWidth: Float
    public var tableHeight: Float
    public var tableThickness: Float
    public var netHeight: Float
    public var ballRadius: Float
    public var visualTier: TableTennisVisualTier
    public var performanceProfile: TableTennisPerformanceProfile
    public enum TableAsset: String, Sendable, CaseIterable, Codable {
        case original = "AuthoredTable"
        case folding = "FoldingTable"
        case bridge = "BridgeTable"
    }

    public var tableAsset: TableAsset?
    public var prefersAuthoredTable: Bool
    public var targetSurface: TableTennisTargetSurface
    public var showsRobot: Bool
    public var usesVirtualLighting: Bool
    public var showsGrounding: Bool
    public var effectPoolCapacity: Int

    public init(
        tableLength: Float = 2.74,
        tableWidth: Float = 1.525,
        tableHeight: Float = 0.76,
        tableThickness: Float = 0.045,
        netHeight: Float = 0.1525,
        ballRadius: Float = 0.02,
        visualTier: TableTennisVisualTier = .baseline,
        performanceProfile: TableTennisPerformanceProfile = .balanced,
        prefersAuthoredTable: Bool = true,
        showsTargetWall: Bool? = nil,
        targetSurface: TableTennisTargetSurface = .wall,
        showsRobot: Bool = true,
        usesVirtualLighting: Bool = true,
        showsGrounding: Bool = true,
        effectPoolCapacity: Int = 32
    ) {
        self.tableLength = tableLength
        self.tableWidth = tableWidth
        self.tableHeight = tableHeight
        self.tableThickness = tableThickness
        self.netHeight = netHeight
        self.ballRadius = ballRadius
        self.visualTier = visualTier
        self.performanceProfile = performanceProfile
        self.prefersAuthoredTable = prefersAuthoredTable
        self.targetSurface = showsTargetWall.map { $0 ? .wall : .hidden } ?? targetSurface
        self.showsRobot = showsRobot
        self.usesVirtualLighting = usesVirtualLighting
        self.showsGrounding = showsGrounding
        self.effectPoolCapacity = max(8, effectPoolCapacity)
    }

    /// Compatibility view for callers that only distinguish a wall from no
    /// target presentation. Table targets intentionally report `false`.
    public var showsTargetWall: Bool {
        get { targetSurface == .wall }
        set { targetSurface = newValue ? .wall : .hidden }
    }

    public static let visionPro = TableTennisPresentationConfiguration(
        visualTier: .baseline,
        performanceProfile: .balanced,
        prefersAuthoredTable: true,
        usesVirtualLighting: false
    )

    public static let desktopPreview = TableTennisPresentationConfiguration(
        performanceProfile: .quality,
        prefersAuthoredTable: true,
        usesVirtualLighting: true
    )

    public static let tabletPreview = TableTennisPresentationConfiguration(
        performanceProfile: .balanced,
        prefersAuthoredTable: true,
        usesVirtualLighting: true
    )

    public static let phonePreview = TableTennisPresentationConfiguration(
        performanceProfile: .thermalReduced,
        prefersAuthoredTable: false,
        usesVirtualLighting: true,
        effectPoolCapacity: 16
    )

    public var sceneBounds: TableTennisSceneBounds {
        let horizontalReach = tableLength * 0.5 + (targetSurface == .wall ? 0.56 : 0.18)
        let lateralReach = tableWidth * 0.5 + (showsRobot ? 0.62 : 0.18)
        return TableTennisSceneBounds(
            minimum: SIMD3<Float>(-horizontalReach, -tableHeight - 0.08, -lateralReach),
            maximum: SIMD3<Float>(horizontalReach, 1.12, lateralReach)
        )
    }

    public func targetMarkerPosition(for index: Int) -> SIMD3<Float>? {
        guard (0..<Self.targetSlotCount).contains(index) else { return nil }
        let row = index / 3
        let column = index % 3
        switch targetSurface {
        case .hidden:
            return nil
        case .wall:
            return SIMD3<Float>(
                tableLength * 0.5 + 0.32,
                0.19 + Float(2 - row) * 0.235,
                (Float(column) - 1) * 0.235
            )
        case .table:
            return SIMD3<Float>(
                tableLength * 0.15 + Float(row) * tableLength * 0.13,
                0.007,
                (Float(column) - 1) * tableWidth * 0.25
            )
        }
    }
}

public struct TableTennisPose: Equatable, Sendable {
    public var position: SIMD3<Float>
    public var orientation: SIMD4<Float>
    public var scale: SIMD3<Float>

    public init(
        position: SIMD3<Float> = .zero,
        orientation: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1),
        scale: SIMD3<Float> = SIMD3<Float>(repeating: 1)
    ) {
        self.position = position
        self.orientation = orientation
        self.scale = scale
    }

    public init(position: SIMD3<Float>, orientation: simd_quatf, scale: SIMD3<Float> = SIMD3<Float>(repeating: 1)) {
        self.init(position: position, orientation: orientation.vector, scale: scale)
    }

    public var quaternion: simd_quatf {
        simd_quatf(vector: orientation)
    }
}

public enum TableTennisRobotMood: String, CaseIterable, Codable, Sendable {
    case cheerful
    case focused
    case celebrating
}

public struct TableTennisVisualState: Equatable, Sendable {
    public var time: TimeInterval
    public var ball: TableTennisPose
    public var leftPaddle: TableTennisPose
    public var rightPaddle: TableTennisPose
    public var ballVisible: Bool
    public var leftPaddleVisible: Bool
    public var rightPaddleVisible: Bool
    public var trajectory: [SIMD3<Float>]
    public var projectedTrajectory: [SIMD3<Float>]
    public var projectedShotSucceeds: Bool?
    public var activeTargetIndices: [Int]
    public var availableTargetIndices: [Int]
    public var leftScore: Int
    public var rightScore: Int
    public var robotMood: TableTennisRobotMood

    public init(
        time: TimeInterval = 0,
        ball: TableTennisPose = TableTennisPose(position: SIMD3<Float>(0, 0.24, 0)),
        leftPaddle: TableTennisPose = TableTennisPose(position: SIMD3<Float>(-1.22, 0.25, 0)),
        rightPaddle: TableTennisPose = TableTennisPose(position: SIMD3<Float>(1.22, 0.25, 0)),
        ballVisible: Bool = true,
        leftPaddleVisible: Bool = true,
        rightPaddleVisible: Bool = true,
        trajectory: [SIMD3<Float>] = [],
        projectedTrajectory: [SIMD3<Float>] = [],
        projectedShotSucceeds: Bool? = nil,
        activeTargetIndex: Int? = nil,
        activeTargetIndices: [Int] = [],
        availableTargetIndices: [Int] = Array(0..<TableTennisPresentationConfiguration.targetSlotCount),
        leftScore: Int = 0,
        rightScore: Int = 0,
        robotMood: TableTennisRobotMood = .cheerful
    ) {
        self.time = time
        self.ball = ball
        self.leftPaddle = leftPaddle
        self.rightPaddle = rightPaddle
        self.ballVisible = ballVisible
        self.leftPaddleVisible = leftPaddleVisible
        self.rightPaddleVisible = rightPaddleVisible
        self.trajectory = trajectory
        self.projectedTrajectory = projectedTrajectory
        self.projectedShotSucceeds = projectedShotSucceeds
        var combinedActiveTargets = activeTargetIndices
        if let activeTargetIndex, !combinedActiveTargets.contains(activeTargetIndex) {
            combinedActiveTargets.append(activeTargetIndex)
        }
        self.activeTargetIndices = Self.uniqueNonnegative(combinedActiveTargets)
        self.availableTargetIndices = Self.uniqueNonnegative(availableTargetIndices)
        self.leftScore = leftScore
        self.rightScore = rightScore
        self.robotMood = robotMood
    }

    /// Compatibility view for single-target callers. Assigning replaces the
    /// active set, while reading returns its first deterministic member.
    public var activeTargetIndex: Int? {
        get { activeTargetIndices.first }
        set { activeTargetIndices = newValue.map { [$0] } ?? [] }
    }

    private static func uniqueNonnegative(_ indices: [Int]) -> [Int] {
        var seen: Set<Int> = []
        return indices.filter { index in
            index >= 0 && seen.insert(index).inserted
        }
    }

    public static let idle = TableTennisVisualState()
}

public enum TableTennisSide: String, Codable, Sendable {
    case left
    case right
}

public enum TableTennisPresentationEvent: Equatable, Sendable {
    case paddleHit(position: SIMD3<Float>, intensity: Float, time: TimeInterval)
    case tableBounce(position: SIMD3<Float>, intensity: Float, time: TimeInterval)
    case wallBounce(position: SIMD3<Float>, intensity: Float, time: TimeInterval)
    case netContact(position: SIMD3<Float>, intensity: Float, time: TimeInterval)
    case targetHit(index: Int, position: SIMD3<Float>, intensity: Float, time: TimeInterval)
    case pointAwarded(side: TableTennisSide, position: SIMD3<Float>, time: TimeInterval)
    case serve(position: SIMD3<Float>, time: TimeInterval)

    public var position: SIMD3<Float> {
        switch self {
        case .paddleHit(let position, _, _),
             .tableBounce(let position, _, _),
             .wallBounce(let position, _, _),
             .netContact(let position, _, _),
             .targetHit(_, let position, _, _),
             .pointAwarded(_, let position, _),
             .serve(let position, _):
            position
        }
    }

    public var time: TimeInterval {
        switch self {
        case .paddleHit(_, _, let time),
             .tableBounce(_, _, let time),
             .wallBounce(_, _, let time),
             .netContact(_, _, let time),
             .targetHit(_, _, _, let time),
             .pointAwarded(_, _, let time),
             .serve(_, let time):
            time
        }
    }
}

public enum TableTennisAssetSource: String, Codable, Sendable {
    case authored
    case procedural
}

public struct TableTennisPresentationDiagnostics: Codable, Equatable, Sendable {
    public var requestedTier: TableTennisVisualTier
    public var resolvedTier: TableTennisVisualTier
    public var performanceProfile: TableTennisPerformanceProfile
    public var assetSource: TableTennisAssetSource
    public var entityCount: Int
    public var modelEntityCount: Int
    public var targetCount: Int
    public var effectPoolCapacity: Int
    public var activeEffectCount: Int
    public var cachedMeshCount: Int
    public var cachedMaterialCount: Int
    public var hasStaticNet: Bool
    public var hasRobot: Bool
    public var hasSpatialAudioHooks: Bool
    public var sceneBounds: TableTennisSceneBounds
    public var targetSurface: TableTennisTargetSurface
    public var availableTargetCount: Int
    public var activeTargetCount: Int

    public init(
        requestedTier: TableTennisVisualTier,
        resolvedTier: TableTennisVisualTier,
        performanceProfile: TableTennisPerformanceProfile,
        assetSource: TableTennisAssetSource,
        entityCount: Int,
        modelEntityCount: Int,
        targetCount: Int,
        effectPoolCapacity: Int,
        activeEffectCount: Int,
        cachedMeshCount: Int,
        cachedMaterialCount: Int,
        hasStaticNet: Bool,
        hasRobot: Bool,
        hasSpatialAudioHooks: Bool,
        sceneBounds: TableTennisSceneBounds,
        targetSurface: TableTennisTargetSurface = .wall,
        availableTargetCount: Int = 0,
        activeTargetCount: Int = 0
    ) {
        self.requestedTier = requestedTier
        self.resolvedTier = resolvedTier
        self.performanceProfile = performanceProfile
        self.assetSource = assetSource
        self.entityCount = entityCount
        self.modelEntityCount = modelEntityCount
        self.targetCount = targetCount
        self.effectPoolCapacity = effectPoolCapacity
        self.activeEffectCount = activeEffectCount
        self.cachedMeshCount = cachedMeshCount
        self.cachedMaterialCount = cachedMaterialCount
        self.hasStaticNet = hasStaticNet
        self.hasRobot = hasRobot
        self.hasSpatialAudioHooks = hasSpatialAudioHooks
        self.sceneBounds = sceneBounds
        self.targetSurface = targetSurface
        self.availableTargetCount = availableTargetCount
        self.activeTargetCount = activeTargetCount
    }
}
