import Foundation

public struct MatchConfiguration: Codable, Equatable, Sendable {
    public var pointsToWin: Int
    public var winBy: Int
    public var bestOfGames: Int
    public var servesPerTurn: Int

    public init(pointsToWin: Int = 7, winBy: Int = 2, bestOfGames: Int = 3, servesPerTurn: Int = 2) {
        precondition(pointsToWin > 0)
        precondition(winBy > 0)
        precondition(bestOfGames > 0 && bestOfGames % 2 == 1)
        precondition(servesPerTurn > 0)
        self.pointsToWin = pointsToWin
        self.winBy = winBy
        self.bestOfGames = bestOfGames
        self.servesPerTurn = servesPerTurn
    }

    public static let arcade = MatchConfiguration()
}

public struct MatchScore: Codable, Equatable, Sendable {
    public var leftPoints: Int = 0
    public var rightPoints: Int = 0
    public var leftGames: Int = 0
    public var rightGames: Int = 0

    public init(leftPoints: Int = 0, rightPoints: Int = 0, leftGames: Int = 0, rightGames: Int = 0) {
        self.leftPoints = leftPoints
        self.rightPoints = rightPoints
        self.leftGames = leftGames
        self.rightGames = rightGames
    }

    public func points(for side: CourtSide) -> Int {
        side == .left ? leftPoints : rightPoints
    }

    public func games(for side: CourtSide) -> Int {
        side == .left ? leftGames : rightGames
    }
}

public struct RallyState: Codable, Equatable, Sendable {
    public var lastHitter: CourtSide?
    public var expectedLandingSide: CourtSide?
    public var receiverReadySide: CourtSide?
    public var serveNeedsOwnBounce = false
    public var crossedNetSinceHit = false
    public var clearedNetSinceHit = false
    public var netTouchedSinceHit = false
    public var currentHitIsServe = false
    public var shotCount = 0

    public init() {}

    public mutating func reset() {
        self = RallyState()
    }
}

public struct ArcadeMatchState: Codable, Equatable, Sendable {
    public var configuration: MatchConfiguration
    public var score: MatchScore
    public var rally: RallyState
    public var server: CourtSide
    public var startingServer: CourtSide
    public var winner: CourtSide?

    public init(configuration: MatchConfiguration = .arcade, startingServer: CourtSide = .left) {
        self.configuration = configuration
        score = MatchScore()
        rally = RallyState()
        server = startingServer
        self.startingServer = startingServer
    }
}

public struct FreeWallState: Codable, Equatable, Sendable {
    public var currentStreak = 0
    public var bestStreak = 0
    public var wallReturns = 0
    public var awaitingPlayerReturn = false
    public var wallProfile: WallReturnProfile = .arcade

    public init() {}
}

public struct TargetPracticeState: Codable, Equatable, Sendable {
    public var score = 0
    public var remainingTime = 60.0
    public var attempts = 0
    public var hits = 0
    public var activeTarget: TargetZone?

    public init() {}
}

public struct PrecisionGridState: Codable, Equatable, Sendable {
    public var score = 0
    public var ballsRemaining = 18
    public var clearedTargetIDs: Set<String> = []
    public var targets: [TargetZone] = []

    public init() {}
}

public struct ComboRushState: Codable, Equatable, Sendable {
    public var score = 0
    public var remainingTime = 45.0
    public var streak = 0
    public var bestStreak = 0
    public var multiplier = 1
    public var activeTarget: TargetZone?

    public init() {}
}

public struct SpinLabState: Codable, Equatable, Sendable {
    public var score = 0
    public var attempts = 0
    public var successes = 0
    public var promptIndex = 0

    public init() {}

    public var prompt: SpinPrompt {
        SpinPrompt.allCases[promptIndex % SpinPrompt.allCases.count]
    }
}

public struct ServePracticeState: Codable, Equatable, Sendable {
    public var score = 0
    public var attemptsRemaining = 20
    public var legalServes = 0
    public var lets = 0
    public var server: CourtSide = .left
    public var ownBounceSeen = false
    public var crossedNet = false
    public var netTouched = false
    public var activeTargetIndex = 0
    public var serveInProgress = false

    public init() {}
}

public enum ModeSessionState: Codable, Equatable, Sendable {
    case arcadeMatch(ArcadeMatchState)
    case freeWall(FreeWallState)
    case targetPractice(TargetPracticeState)
    case precisionGrid(PrecisionGridState)
    case comboRush(ComboRushState)
    case spinLab(SpinLabState)
    case servePractice(ServePracticeState)
}

public struct GameplaySessionState: Codable, Equatable, Sendable {
    public var mode: TableTennisGameMode
    public var phase: SessionPhase
    public var modeState: ModeSessionState
    public var random: SeededRandomNumberGenerator

    public init(
        mode: TableTennisGameMode,
        seed: UInt64 = 0xB0_0C_EB_A1,
        matchConfiguration: MatchConfiguration = .arcade
    ) {
        self.mode = mode
        phase = .idle
        random = SeededRandomNumberGenerator(seed: seed)
        switch mode {
        case .arcadeMatch:
            modeState = .arcadeMatch(ArcadeMatchState(configuration: matchConfiguration))
        case .freeWall:
            modeState = .freeWall(FreeWallState())
        case .targetPractice:
            modeState = .targetPractice(TargetPracticeState())
        case .precisionGrid:
            modeState = .precisionGrid(PrecisionGridState())
        case .comboRush:
            modeState = .comboRush(ComboRushState())
        case .spinLab:
            modeState = .spinLab(SpinLabState())
        case .servePractice:
            modeState = .servePractice(ServePracticeState())
        }
    }

    public var snapshot: GameplaySnapshot {
        GameplaySnapshot(state: self)
    }
}

public struct GameplaySnapshot: Codable, Equatable, Sendable {
    public var mode: TableTennisGameMode
    public var phase: SessionPhase
    public var score: Int
    public var secondaryScore: Int
    public var streak: Int
    public var bestStreak: Int
    public var multiplier: Int
    public var remainingTime: Double?
    public var attemptsRemaining: Int?
    public var activeTargets: [TargetZone]
    public var prompt: SpinPrompt?

    public init(state: GameplaySessionState) {
        mode = state.mode
        phase = state.phase
        score = 0
        secondaryScore = 0
        streak = 0
        bestStreak = 0
        multiplier = 1
        remainingTime = nil
        attemptsRemaining = nil
        activeTargets = []
        prompt = nil

        switch state.modeState {
        case .arcadeMatch(let match):
            score = match.score.leftPoints
            secondaryScore = match.score.rightPoints
        case .freeWall(let wall):
            score = wall.currentStreak
            bestStreak = wall.bestStreak
        case .targetPractice(let target):
            score = target.score
            remainingTime = target.remainingTime
            activeTargets = target.activeTarget.map { [$0] } ?? []
        case .precisionGrid(let grid):
            score = grid.score
            attemptsRemaining = grid.ballsRemaining
            activeTargets = grid.targets.filter { !grid.clearedTargetIDs.contains($0.id) }
        case .comboRush(let combo):
            score = combo.score
            streak = combo.streak
            bestStreak = combo.bestStreak
            multiplier = combo.multiplier
            remainingTime = combo.remainingTime
            activeTargets = combo.activeTarget.map { [$0] } ?? []
        case .spinLab(let spin):
            score = spin.score
            secondaryScore = spin.successes
            prompt = spin.prompt
        case .servePractice(let serve):
            score = serve.score
            secondaryScore = serve.legalServes
            attemptsRemaining = serve.attemptsRemaining
            activeTargets = [PlaygroundTargets.serveTargets[serve.activeTargetIndex % PlaygroundTargets.serveTargets.count]]
        }
    }
}
