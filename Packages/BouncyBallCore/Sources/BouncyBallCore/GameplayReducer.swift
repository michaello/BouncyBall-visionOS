import Foundation

public struct GameplayReducer: Codable, Equatable, Sendable {
    public private(set) var state: GameplaySessionState

    public init(state: GameplaySessionState) {
        self.state = state
    }

    public init(
        mode: TableTennisGameMode,
        seed: UInt64 = 0xB0_0C_EB_A1,
        matchConfiguration: MatchConfiguration = .arcade
    ) {
        state = GameplaySessionState(mode: mode, seed: seed, matchConfiguration: matchConfiguration)
    }

    @discardableResult
    public mutating func reduce(_ event: GameplayEvent) -> [GameplayEffect] {
        if case .pauseChanged(let paused) = event {
            if state.phase != .completed {
                state.phase = paused ? .paused : .playing
            }
            return []
        }

        var effects: [GameplayEffect]
        switch state.modeState {
        case .arcadeMatch(var match):
            effects = ArcadeMatchRules.reduce(event, match: &match, phase: &state.phase)
            state.modeState = .arcadeMatch(match)
        case .freeWall(var wall):
            effects = PlaygroundRules.reduceFreeWall(event, wall: &wall, phase: &state.phase)
            state.modeState = .freeWall(wall)
        case .targetPractice(var target):
            effects = PlaygroundRules.reduceTargetPractice(event, target: &target, phase: &state.phase, random: &state.random)
            state.modeState = .targetPractice(target)
        case .precisionGrid(var grid):
            effects = PlaygroundRules.reducePrecisionGrid(event, grid: &grid, phase: &state.phase)
            state.modeState = .precisionGrid(grid)
        case .comboRush(var combo):
            effects = PlaygroundRules.reduceComboRush(event, combo: &combo, phase: &state.phase, random: &state.random)
            state.modeState = .comboRush(combo)
        case .spinLab(var spin):
            effects = PlaygroundRules.reduceSpinLab(event, spin: &spin, phase: &state.phase)
            state.modeState = .spinLab(spin)
        case .servePractice(var serve):
            effects = PlaygroundRules.reduceServePractice(event, serve: &serve, phase: &state.phase)
            state.modeState = .servePractice(serve)
        }
        return effects
    }
}
