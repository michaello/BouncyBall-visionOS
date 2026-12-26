import Foundation

public enum TableTennisGameMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case arcadeMatch
    case freeWall
    case targetPractice
    case precisionGrid
    case comboRush
    case spinLab
    case servePractice

    public var id: String { rawValue }

    public var isPlayground: Bool {
        self != .arcadeMatch
    }
}

public enum SessionPhase: String, Codable, Equatable, Sendable {
    case idle
    case playing
    case paused
    case betweenPoints
    case betweenGames
    case completed
}

public enum SemanticSurface: String, Codable, Equatable, Sendable {
    case table
    case floor
    case net
    case endWall
    case sideWall
}

public struct SemanticContact: Codable, Equatable, Sendable {
    public var surface: SemanticSurface
    public var point: CourtPoint
    public var impactSpeed: Double

    public init(surface: SemanticSurface, point: CourtPoint, impactSpeed: Double) {
        self.surface = surface
        self.point = point
        self.impactSpeed = impactSpeed
    }
}

public struct ShotMetrics: Codable, Equatable, Sendable {
    public var hitter: CourtSide
    public var speed: Double
    public var spin: Vector3
    public var paddleVelocity: Vector3
    public var intendedLanding: CourtPoint?
    public var actualLanding: CourtPoint?

    public init(
        hitter: CourtSide,
        speed: Double,
        spin: Vector3,
        paddleVelocity: Vector3 = .zero,
        intendedLanding: CourtPoint? = nil,
        actualLanding: CourtPoint? = nil
    ) {
        self.hitter = hitter
        self.speed = speed
        self.spin = spin
        self.paddleVelocity = paddleVelocity
        self.intendedLanding = intendedLanding
        self.actualLanding = actualLanding
    }
}

public enum TargetShape: Codable, Equatable, Sendable {
    case circle(radius: Double)
    case rectangle(halfWidth: Double, halfDepth: Double)
}

public struct TargetZone: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var center: CourtPoint
    public var shape: TargetShape
    public var basePoints: Int

    public init(id: String, center: CourtPoint, shape: TargetShape, basePoints: Int = 100) {
        self.id = id
        self.center = center
        self.shape = shape
        self.basePoints = basePoints
    }

    public func normalizedDistance(from point: CourtPoint) -> Double {
        switch shape {
        case .circle(let radius):
            guard radius > 0 else { return .infinity }
            return center.vector.distance(to: point.vector) / radius
        case .rectangle(let halfWidth, let halfDepth):
            guard halfWidth > 0, halfDepth > 0 else { return .infinity }
            let dx = abs(point.x - center.x) / halfWidth
            let dz = abs(point.z - center.z) / halfDepth
            return max(dx, dz)
        }
    }

    public func contains(_ point: CourtPoint) -> Bool {
        normalizedDistance(from: point) <= 1
    }
}

public struct TargetHit: Codable, Equatable, Sendable {
    public var targetID: String
    public var point: CourtPoint
    public var normalizedDistance: Double

    public init(targetID: String, point: CourtPoint, normalizedDistance: Double) {
        self.targetID = targetID
        self.point = point
        self.normalizedDistance = normalizedDistance
    }
}

public enum FeedPolicy: Codable, Equatable, Sendable {
    case manual
    case afterDeadBall(delay: Double)
    case continuous(delay: Double)
    case timed(interval: Double)
    case limitedBalls(Int)
}

public struct FeedRequest: Codable, Equatable, Sendable {
    public var policy: FeedPolicy
    public var destination: CourtPoint?
    public var spin: Vector3

    public init(policy: FeedPolicy, destination: CourtPoint? = nil, spin: Vector3 = .zero) {
        self.policy = policy
        self.destination = destination
        self.spin = spin
    }
}

public struct WallReturnProfile: Codable, Equatable, Sendable {
    public var distanceBeyondBaseline: Double
    public var restitution: Double
    public var lift: Double
    public var spinRetention: Double
    public var feedPolicy: FeedPolicy

    public init(
        distanceBeyondBaseline: Double = 0.35,
        restitution: Double = 0.82,
        lift: Double = 0.18,
        spinRetention: Double = 0.70,
        feedPolicy: FeedPolicy = .continuous(delay: 0.65)
    ) {
        self.distanceBeyondBaseline = distanceBeyondBaseline
        self.restitution = restitution
        self.lift = lift
        self.spinRetention = spinRetention
        self.feedPolicy = feedPolicy
    }

    public static let arcade = WallReturnProfile()
}

public enum DeadBallReason: String, Codable, Equatable, Sendable {
    case floor
    case outLong
    case outWide
    case settled
    case missedTarget
    case illegalServe
}

public enum PointReason: String, Codable, Equatable, Sendable {
    case secondBounce
    case netFault
    case wrongSide
    case outOfPlay
    case ballSettled
    case targetHit
    case targetMiss
    case legalServe
    case illegalServe
}

public enum FeedbackCue: String, Codable, Equatable, Sendable {
    case positive
    case perfect
    case comboUp
    case miss
    case letServe
    case gameWon
    case matchWon
}

public enum SpinPrompt: String, Codable, CaseIterable, Equatable, Sendable {
    case topspin
    case backspin
    case leftSidespin
    case rightSidespin
}

public enum GameplayEvent: Codable, Equatable, Sendable {
    case sessionStarted
    case pauseChanged(Bool)
    case tick(delta: Double)
    case serveStarted(server: CourtSide)
    case paddleHit(ShotMetrics)
    case contact(SemanticContact)
    case netCrossed(clearance: Double)
    case targetHit(TargetHit)
    case targetMiss
    case wallReturned
    case ballDead(DeadBallReason)
}

public enum GameplayEffect: Codable, Equatable, Sendable {
    case feed(FeedRequest)
    case configureWall(WallReturnProfile?)
    case activateTargets([TargetZone])
    case scoreChanged
    case announce(String)
    case feedback(FeedbackCue)
    case replayServe
    case sessionCompleted(SessionResult)
}

public struct SessionResult: Codable, Equatable, Sendable {
    public var mode: TableTennisGameMode
    public var score: Int
    public var bestStreak: Int
    public var winner: CourtSide?
    public var message: String

    public init(mode: TableTennisGameMode, score: Int, bestStreak: Int = 0, winner: CourtSide? = nil, message: String) {
        self.mode = mode
        self.score = score
        self.bestStreak = bestStreak
        self.winner = winner
        self.message = message
    }
}
