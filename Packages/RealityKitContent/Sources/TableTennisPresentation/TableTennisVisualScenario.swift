import Foundation
import simd

public enum TableTennisVisualScenario: String, CaseIterable, Codable, Sendable {
    case beautyIdle
    case rallyMidpoint
    case paddleImpact
    case tableBounce
    case netTouch
    case targetPractice
    case tableTargetPractice
    case targetsHidden
    case pointCelebration
    case thermalReduced
    case proceduralFallback

    public var configuration: TableTennisPresentationConfiguration {
        switch self {
        case .thermalReduced:
            var configuration = TableTennisPresentationConfiguration.phonePreview
            configuration.showsTargetWall = true
            return configuration
        case .proceduralFallback:
            var configuration = TableTennisPresentationConfiguration.desktopPreview
            configuration.prefersAuthoredTable = false
            return configuration
        case .tableTargetPractice:
            var configuration = TableTennisPresentationConfiguration.desktopPreview
            configuration.targetSurface = .table
            return configuration
        case .targetsHidden:
            var configuration = TableTennisPresentationConfiguration.desktopPreview
            configuration.targetSurface = .hidden
            return configuration
        default:
            return .desktopPreview
        }
    }

    public func state(time: TimeInterval = 1) -> TableTennisVisualState {
        let leftOrientation = simd_quatf(angle: .pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        let rightOrientation = simd_quatf(angle: -.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        let leftPaddle = TableTennisPose(position: SIMD3<Float>(-1.18, 0.25, -0.08), orientation: leftOrientation)
        let rightPaddle = TableTennisPose(position: SIMD3<Float>(1.18, 0.28, 0.10), orientation: rightOrientation)

        switch self {
        case .beautyIdle, .proceduralFallback, .targetsHidden:
            return TableTennisVisualState(time: time, leftPaddle: leftPaddle, rightPaddle: rightPaddle)
        case .rallyMidpoint:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(0.12, 0.34, -0.08)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                trajectory: arc(from: SIMD3<Float>(-1.0, 0.12, 0.16), to: SIMD3<Float>(0.12, 0.34, -0.08), count: 18),
                projectedTrajectory: arc(from: SIMD3<Float>(0.12, 0.34, -0.08), to: SIMD3<Float>(0.92, 0.02, -0.20), count: 24),
                projectedShotSucceeds: true,
                leftScore: 6,
                rightScore: 5,
                robotMood: .focused
            )
        case .paddleImpact:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(-1.04, 0.28, -0.06), scale: SIMD3<Float>(1.16, 0.92, 0.92)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                activeTargetIndex: 4,
                robotMood: .focused
            )
        case .tableBounce:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(0.54, 0.025, 0.18), scale: SIMD3<Float>(1.10, 0.82, 1.10)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle
            )
        case .netTouch:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(0.01, 0.12, 0.04)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                robotMood: .focused
            )
        case .targetPractice:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(1.52, 0.48, 0)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                projectedTrajectory: arc(from: SIMD3<Float>(-0.9, 0.24, 0.08), to: SIMD3<Float>(1.52, 0.48, 0), count: 28),
                projectedShotSucceeds: true,
                activeTargetIndices: [4, 8],
                availableTargetIndices: [0, 2, 4, 6, 8],
                robotMood: .focused
            )
        case .tableTargetPractice:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(0.78, 0.10, 0)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                projectedTrajectory: arc(from: SIMD3<Float>(-0.9, 0.24, 0.08), to: SIMD3<Float>(0.78, 0.007, 0), count: 24),
                projectedShotSucceeds: true,
                activeTargetIndices: [1, 4, 7],
                availableTargetIndices: [1, 3, 4, 5, 7],
                robotMood: .focused
            )
        case .pointCelebration:
            return TableTennisVisualState(
                time: time,
                ball: TableTennisPose(position: SIMD3<Float>(0.80, 0.18, -0.24)),
                leftPaddle: leftPaddle,
                rightPaddle: rightPaddle,
                activeTargetIndex: 2,
                leftScore: 7,
                rightScore: 5,
                robotMood: .celebrating
            )
        case .thermalReduced:
            var state = TableTennisVisualScenario.rallyMidpoint.state(time: time)
            state.trajectory = Array(state.trajectory.prefix(8))
            state.projectedTrajectory = Array(state.projectedTrajectory.prefix(12))
            return state
        }
    }

    public var events: [TableTennisPresentationEvent] {
        switch self {
        case .paddleImpact:
            [.paddleHit(position: SIMD3<Float>(-1.04, 0.28, -0.06), intensity: 0.9, time: 1)]
        case .tableBounce:
            [.tableBounce(position: SIMD3<Float>(0.54, 0.01, 0.18), intensity: 0.65, time: 1)]
        case .netTouch:
            [.netContact(position: SIMD3<Float>(0, 0.12, 0.04), intensity: 0.55, time: 1)]
        case .targetPractice:
            [.targetHit(index: 4, position: SIMD3<Float>(1.52, 0.48, 0), intensity: 1, time: 1)]
        case .tableTargetPractice:
            [.targetHit(index: 4, position: SIMD3<Float>(0.78, 0.007, 0), intensity: 1, time: 1)]
        case .pointCelebration:
            [.pointAwarded(side: .left, position: SIMD3<Float>(0, 0.72, 0), time: 1)]
        default:
            []
        }
    }

    private func arc(from start: SIMD3<Float>, to end: SIMD3<Float>, count: Int) -> [SIMD3<Float>] {
        guard count > 1 else { return [start] }
        return (0..<count).map { index in
            let t = Float(index) / Float(count - 1)
            let linear = start + (end - start) * t
            let lift = sin(t * .pi) * 0.28
            return linear + SIMD3<Float>(0, lift, 0)
        }
    }
}
