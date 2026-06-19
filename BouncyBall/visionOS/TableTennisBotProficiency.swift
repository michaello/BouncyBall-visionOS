#if os(visionOS)
import Foundation

struct BotProficiencyProfile {
    var missChance: Float
    var netFaultChance: Float
    var outFaultChance: Float
    var reactionDelay: ClosedRange<Float>
    var hitDistanceX: ClosedRange<Float>
    var maxPlayableHeight: ClosedRange<Float>
    var targetJitter: Float
    var lateralJitter: Float
    var speedScale: ClosedRange<Float>
    var spinScale: ClosedRange<Float>
}

enum BotProficiency: String, CaseIterable, Identifiable {
    case beginner = "Beginner"
    case intermediate = "Intermediate"
    case advanced = "Advanced"
    case pro = "Pro"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .beginner: "Low"
        case .intermediate: "Med"
        case .advanced: "High"
        case .pro: "Pro"
        }
    }

    var profile: BotProficiencyProfile {
        switch self {
        case .beginner:
            BotProficiencyProfile(
                missChance: 0.24,
                netFaultChance: 0.14,
                outFaultChance: 0.13,
                reactionDelay: 0.48...0.82,
                hitDistanceX: 0.58...0.92,
                maxPlayableHeight: 0.20...0.34,
                targetJitter: 0.30,
                lateralJitter: 0.24,
                speedScale: 0.80...1.16,
                spinScale: 0.35...1.12
            )
        case .intermediate:
            BotProficiencyProfile(
                missChance: 0.12,
                netFaultChance: 0.08,
                outFaultChance: 0.07,
                reactionDelay: 0.38...0.62,
                hitDistanceX: 0.52...0.82,
                maxPlayableHeight: 0.24...0.38,
                targetJitter: 0.18,
                lateralJitter: 0.15,
                speedScale: 0.90...1.10,
                spinScale: 0.65...1.18
            )
        case .advanced:
            BotProficiencyProfile(
                missChance: 0.045,
                netFaultChance: 0.035,
                outFaultChance: 0.035,
                reactionDelay: 0.30...0.50,
                hitDistanceX: 0.48...0.74,
                maxPlayableHeight: 0.27...0.42,
                targetJitter: 0.10,
                lateralJitter: 0.09,
                speedScale: 0.96...1.08,
                spinScale: 0.82...1.26
            )
        case .pro:
            BotProficiencyProfile(
                missChance: 0.012,
                netFaultChance: 0.014,
                outFaultChance: 0.014,
                reactionDelay: 0.24...0.42,
                hitDistanceX: 0.44...0.68,
                maxPlayableHeight: 0.30...0.45,
                targetJitter: 0.045,
                lateralJitter: 0.045,
                speedScale: 0.99...1.06,
                spinScale: 0.94...1.34
            )
        }
    }
}
#endif
