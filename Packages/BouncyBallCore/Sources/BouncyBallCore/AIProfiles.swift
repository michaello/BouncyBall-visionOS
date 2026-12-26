import Foundation

public enum AIArchetype: String, Codable, CaseIterable, Identifiable, Sendable {
    case coach
    case trickster
    case rival

    public var id: String { rawValue }
}

public enum AIShotStyle: String, Codable, CaseIterable, Sendable {
    case drive
    case loop
    case drop
    case lob
}

public enum AIShotFault: String, Codable, Equatable, Sendable {
    case miss
    case net
    case out
}

public struct AIShotIntent: Codable, Equatable, Sendable {
    public var style: AIShotStyle
    public var fault: AIShotFault?
    public var reactionDelay: Double
    public var targetJitter: Double
    public var paceScale: Double
    public var spinScale: Double

    public init(
        style: AIShotStyle,
        fault: AIShotFault?,
        reactionDelay: Double,
        targetJitter: Double,
        paceScale: Double,
        spinScale: Double
    ) {
        self.style = style
        self.fault = fault
        self.reactionDelay = reactionDelay
        self.targetJitter = targetJitter
        self.paceScale = paceScale
        self.spinScale = spinScale
    }
}

public struct TableTennisAIProfile: Codable, Equatable, Identifiable, Sendable {
    public var archetype: AIArchetype
    public var missChance: Double
    public var netFaultChance: Double
    public var outFaultChance: Double
    public var reactionDelay: ScalarRange
    public var targetJitter: Double
    public var paceScale: ScalarRange
    public var spinScale: ScalarRange
    public var styleWeights: [AIShotStyle: Double]

    public var id: AIArchetype { archetype }

    public init(
        archetype: AIArchetype,
        missChance: Double,
        netFaultChance: Double,
        outFaultChance: Double,
        reactionDelay: ScalarRange,
        targetJitter: Double,
        paceScale: ScalarRange,
        spinScale: ScalarRange,
        styleWeights: [AIShotStyle: Double]
    ) {
        self.archetype = archetype
        self.missChance = missChance
        self.netFaultChance = netFaultChance
        self.outFaultChance = outFaultChance
        self.reactionDelay = reactionDelay
        self.targetJitter = targetJitter
        self.paceScale = paceScale
        self.spinScale = spinScale
        self.styleWeights = styleWeights
    }

    public static let coach = TableTennisAIProfile(
        archetype: .coach,
        missChance: 0.08,
        netFaultChance: 0.03,
        outFaultChance: 0.03,
        reactionDelay: ScalarRange(0.40, 0.62),
        targetJitter: 0.12,
        paceScale: ScalarRange(0.85, 1.00),
        spinScale: ScalarRange(0.55, 0.85),
        styleWeights: [.drive: 0.50, .loop: 0.30, .drop: 0.20, .lob: 0]
    )

    public static let trickster = TableTennisAIProfile(
        archetype: .trickster,
        missChance: 0.13,
        netFaultChance: 0.07,
        outFaultChance: 0.08,
        reactionDelay: ScalarRange(0.32, 0.56),
        targetJitter: 0.22,
        paceScale: ScalarRange(0.78, 1.18),
        spinScale: ScalarRange(0.75, 1.35),
        styleWeights: [.drive: 0.25, .loop: 0.25, .drop: 0.30, .lob: 0.20]
    )

    public static let rival = TableTennisAIProfile(
        archetype: .rival,
        missChance: 0.035,
        netFaultChance: 0.02,
        outFaultChance: 0.025,
        reactionDelay: ScalarRange(0.22, 0.40),
        targetJitter: 0.06,
        paceScale: ScalarRange(0.98, 1.18),
        spinScale: ScalarRange(1.00, 1.40),
        styleWeights: [.drive: 0.42, .loop: 0.38, .drop: 0.12, .lob: 0.08]
    )

    public static func profile(for archetype: AIArchetype) -> TableTennisAIProfile {
        switch archetype {
        case .coach: .coach
        case .trickster: .trickster
        case .rival: .rival
        }
    }

    public func makeShotIntent(using random: inout SeededRandomNumberGenerator) -> AIShotIntent {
        let faultRoll = random.nextUnitDouble()
        let fault: AIShotFault?
        if faultRoll < missChance {
            fault = .miss
        } else if faultRoll < missChance + netFaultChance {
            fault = .net
        } else if faultRoll < missChance + netFaultChance + outFaultChance {
            fault = .out
        } else {
            fault = nil
        }

        let style = weightedStyle(using: &random)
        return AIShotIntent(
            style: style,
            fault: fault,
            reactionDelay: random.next(in: reactionDelay.lowerBound...reactionDelay.upperBound),
            targetJitter: random.next(in: -targetJitter...targetJitter),
            paceScale: random.next(in: paceScale.lowerBound...paceScale.upperBound),
            spinScale: random.next(in: spinScale.lowerBound...spinScale.upperBound)
        )
    }

    private func weightedStyle(using random: inout SeededRandomNumberGenerator) -> AIShotStyle {
        let total = AIShotStyle.allCases.reduce(0) { $0 + max(styleWeights[$1] ?? 0, 0) }
        guard total > 0 else { return .drive }
        let selection = random.next(in: 0...total)
        var cursor = 0.0
        for style in AIShotStyle.allCases {
            cursor += max(styleWeights[style] ?? 0, 0)
            if selection <= cursor {
                return style
            }
        }
        return .drive
    }
}
