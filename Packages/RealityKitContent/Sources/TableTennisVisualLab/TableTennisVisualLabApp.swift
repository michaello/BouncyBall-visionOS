#if os(macOS)
import RealityKit
import SwiftUI
import TableTennisPresentation

@main
struct TableTennisVisualLabApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup("BouncyBall Visual Lab") {
            TableTennisVisualLabView()
                .frame(minWidth: 960, minHeight: 680)
        }
        .defaultSize(width: 1180, height: 760)
    }
}

@MainActor
private struct TableTennisVisualLabView: View {
    @State private var scenario = TableTennisVisualScenario.rallyMidpoint
    @State private var performance = TableTennisPerformanceProfile.quality
    private let renderer = TableTennisSceneRenderer(configuration: .desktopPreview)

    var body: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                RealityView { content in
                    content.camera = .virtual
                    let camera = PerspectiveCamera()
                    camera.look(
                        at: SIMD3<Float>(0, 0.12, 0),
                        from: SIMD3<Float>(-2.45, 1.65, 2.75),
                        relativeTo: nil
                    )
                    content.add(camera)
                    content.add(renderer.rootEntity)
                } update: { _ in
                    var state = scenario.state(time: time)
                    state.time = time
                    renderer.setPerformanceProfile(performance)
                    renderer.apply(state)
                }
            }

            controls
                .padding(18)
        }
        .background(Color.black)
        .onChange(of: scenario, initial: true) { _, newScenario in
            renderer.rebuild(configuration: newScenario.configuration)
            let now = Date().timeIntervalSinceReferenceDate
            for event in newScenario.events {
                renderer.handle(event.withTime(now))
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("BouncyBall Visual Lab", systemImage: "visionpro")
                .font(.title2.weight(.semibold))

            Picker("Scenario", selection: $scenario) {
                ForEach(TableTennisVisualScenario.allCases, id: \.self) { scenario in
                    Text(scenario.rawValue.spacedWords).tag(scenario)
                }
            }
            .frame(width: 260)

            Picker("Performance", selection: $performance) {
                ForEach(TableTennisPerformanceProfile.allCases, id: \.self) { profile in
                    Text(profile.rawValue.spacedWords).tag(profile)
                }
            }
            .frame(width: 260)

            let diagnostics = renderer.diagnosticsSnapshot()
            Text("\(diagnostics.entityCount) entities - \(diagnostics.activeEffectCount) active effects")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private extension TableTennisPresentationEvent {
    func withTime(_ time: TimeInterval) -> TableTennisPresentationEvent {
        switch self {
        case .paddleHit(let position, let intensity, _): .paddleHit(position: position, intensity: intensity, time: time)
        case .tableBounce(let position, let intensity, _): .tableBounce(position: position, intensity: intensity, time: time)
        case .wallBounce(let position, let intensity, _): .wallBounce(position: position, intensity: intensity, time: time)
        case .netContact(let position, let intensity, _): .netContact(position: position, intensity: intensity, time: time)
        case .targetHit(let index, let position, let intensity, _): .targetHit(index: index, position: position, intensity: intensity, time: time)
        case .pointAwarded(let side, let position, _): .pointAwarded(side: side, position: position, time: time)
        case .serve(let position, _): .serve(position: position, time: time)
        }
    }
}

private extension String {
    var spacedWords: String {
        unicodeScalars.reduce(into: "") { result, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar), !result.isEmpty {
                result.append(" ")
            }
            result.append(Character(scalar))
        }.capitalized
    }
}
#endif
