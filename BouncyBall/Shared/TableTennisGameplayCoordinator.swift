import BouncyBallCore
import Foundation
import Observation

@MainActor
@Observable
final class TableTennisGameplayCoordinator {
    private var reducer: GameplayReducer
    private var random = SeededRandomNumberGenerator(seed: 0xA11CE_B0B)
    private let profileStore: LocalProfileStore?

    private(set) var snapshot: GameplaySnapshot
    private(set) var profile = LocalPlayerProfile()
    private(set) var lastAnnouncement = "Choose a mode and serve"
    private(set) var lastFeedback: FeedbackCue?
    private(set) var wallProfile: WallReturnProfile?
    private(set) var pendingFeed: FeedRequest?
    private(set) var lastResult: SessionResult?
    private(set) var effectSequence: UInt64 = 0

    var selectedMode: TableTennisGameMode
    var selectedAI: AIArchetype {
        didSet {
            profile.preferredAI = selectedAI
            persistProfile()
        }
    }

    init(mode: TableTennisGameMode = .arcadeMatch, seed: UInt64 = 0xB0_0C_EB_A1) {
        let initialReducer = GameplayReducer(mode: mode, seed: seed)
        selectedMode = mode
        selectedAI = .coach
        reducer = initialReducer
        snapshot = initialReducer.state.snapshot
        profileStore = try? LocalProfileStore.applicationSupport()
        Task { await loadProfile() }
    }

    var isPlayground: Bool { selectedMode.isPlayground }
    var usesPracticeWall: Bool {
        selectedMode == .freeWall || selectedMode == .targetPractice || selectedMode == .precisionGrid || selectedMode == .comboRush
    }

    var scoreLabel: String {
        if selectedMode == .arcadeMatch {
            return "\(snapshot.score) : \(snapshot.secondaryScore)"
        }
        return "\(snapshot.score)"
    }

    var detailLabel: String {
        switch selectedMode {
        case .arcadeMatch:
            return selectedAI.rawValue.capitalized
        case .freeWall:
            return "Best \(snapshot.bestStreak)"
        case .targetPractice:
            return snapshot.remainingTime.map { String(format: "%.0fs", $0) } ?? "Aim true"
        case .precisionGrid:
            return snapshot.attemptsRemaining.map { "\($0) balls" } ?? "Clear 3 x 3"
        case .comboRush:
            if snapshot.multiplier > 1 { return "x\(snapshot.multiplier) combo" }
            return snapshot.remainingTime.map { String(format: "%.0fs", $0) } ?? "Build combo"
        case .spinLab:
            return snapshot.prompt?.rawValue.capitalized ?? "Shape the ball"
        case .servePractice:
            return snapshot.attemptsRemaining.map { "\($0) serves" } ?? "Hit the zone"
        }
    }

    @discardableResult
    func selectMode(_ mode: TableTennisGameMode, seed: UInt64 = 0xB0_0C_EB_A1) -> [GameplayEffect] {
        selectedMode = mode
        reducer = GameplayReducer(mode: mode, seed: seed)
        lastResult = nil
        lastFeedback = nil
        lastAnnouncement = mode.displayName
        wallProfile = nil
        pendingFeed = nil
        return send(.sessionStarted)
    }

    @discardableResult
    func start() -> [GameplayEffect] {
        send(.sessionStarted)
    }

    @discardableResult
    func tick(delta: Double) -> [GameplayEffect] {
        send(.tick(delta: delta))
    }

    @discardableResult
    func send(_ event: GameplayEvent) -> [GameplayEffect] {
        let effects = reducer.reduce(event)
        snapshot = reducer.state.snapshot
        apply(effects)
        return effects
    }

    func makeAIShotIntent() -> AIShotIntent {
        TableTennisAIProfile.profile(for: selectedAI).makeShotIntent(using: &random)
    }

    private func apply(_ effects: [GameplayEffect]) {
        guard !effects.isEmpty else { return }
        effectSequence &+= 1
        for effect in effects {
            switch effect {
            case .feed(let request):
                pendingFeed = request
            case .configureWall(let profile):
                wallProfile = profile
            case .activateTargets:
                break
            case .scoreChanged:
                break
            case .announce(let announcement):
                lastAnnouncement = announcement
            case .feedback(let cue):
                lastFeedback = cue
            case .replayServe:
                pendingFeed = FeedRequest(policy: .afterDeadBall(delay: 0.35))
            case .sessionCompleted(let result):
                lastResult = result
                profile.record(result)
                persistProfile()
            }
        }
    }

    private func loadProfile() async {
        guard let profileStore else { return }
        if let loaded = try? await profileStore.load() {
            profile = loaded
            selectedAI = loaded.preferredAI
        }
    }

    private func persistProfile() {
        guard let profileStore else { return }
        let value = profile
        Task { try? await profileStore.save(value) }
    }
}

extension TableTennisGameMode {
    var displayName: String {
        switch self {
        case .arcadeMatch: "Arcade Match"
        case .freeWall: "Free Wall"
        case .targetPractice: "Target Practice"
        case .precisionGrid: "Precision Grid"
        case .comboRush: "Combo Rush"
        case .spinLab: "Spin Lab"
        case .servePractice: "Serve Practice"
        }
    }

    var systemImage: String {
        switch self {
        case .arcadeMatch: "figure.table.tennis"
        case .freeWall: "rectangle.portrait.and.arrow.forward"
        case .targetPractice: "scope"
        case .precisionGrid: "square.grid.3x3.fill"
        case .comboRush: "bolt.fill"
        case .spinLab: "tornado"
        case .servePractice: "arrow.up.and.down.and.arrow.left.and.right"
        }
    }
}
