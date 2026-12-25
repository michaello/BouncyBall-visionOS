import XCTest
import RealityKit
@testable import TableTennisPresentation

final class TableTennisPresentationTests: XCTestCase {
    func testPresetsSelectExpectedBudgetsAndFallbacks() {
        XCTAssertEqual(TableTennisPresentationConfiguration.visionPro.performanceProfile, .balanced)
        XCTAssertFalse(TableTennisPresentationConfiguration.visionPro.usesVirtualLighting)
        XCTAssertEqual(TableTennisPresentationConfiguration.desktopPreview.performanceProfile, .quality)
        XCTAssertEqual(TableTennisPresentationConfiguration.phonePreview.performanceProfile, .thermalReduced)
        XCTAssertFalse(TableTennisPresentationConfiguration.phonePreview.prefersAuthoredTable)
        XCTAssertEqual(TableTennisPresentationConfiguration.phonePreview.effectPoolCapacity, 16)
        XCTAssertEqual(TableTennisPresentationConfiguration.desktopPreview.targetSurface, .wall)
    }

    func testTargetSurfaceCompatibilityAndMarkerPositions() {
        var configuration = TableTennisPresentationConfiguration(targetSurface: .table)
        XCTAssertFalse(configuration.showsTargetWall)
        XCTAssertNotNil(configuration.targetMarkerPosition(for: 0))
        XCTAssertEqual(configuration.targetMarkerPosition(for: 4)?.y, 0.007)
        XCTAssertNil(configuration.targetMarkerPosition(for: 9))

        configuration.showsTargetWall = true
        XCTAssertEqual(configuration.targetSurface, .wall)
        XCTAssertEqual(configuration.targetMarkerPosition(for: 4)?.x, configuration.tableLength * 0.5 + 0.32)

        configuration.showsTargetWall = false
        XCTAssertEqual(configuration.targetSurface, .hidden)
        XCTAssertNil(configuration.targetMarkerPosition(for: 4))
    }

    func testVisualStateSupportsMultipleTargetsAndLegacyIndex() {
        var state = TableTennisVisualState(
            activeTargetIndex: 4,
            activeTargetIndices: [1, 4, 1, -1],
            availableTargetIndices: [0, 1, 4, 4, -2]
        )
        XCTAssertEqual(state.activeTargetIndices, [1, 4])
        XCTAssertEqual(state.availableTargetIndices, [0, 1, 4])
        XCTAssertEqual(state.activeTargetIndex, 1)

        state.activeTargetIndex = 7
        XCTAssertEqual(state.activeTargetIndices, [7])
    }

    func testPerformanceProfilesExposeDeterministicBudgets() {
        XCTAssertEqual(TableTennisPerformanceProfile.thermalReduced.maximumTrajectoryMarkers, 12)
        XCTAssertEqual(TableTennisPerformanceProfile.balanced.maximumTrajectoryMarkers, 24)
        XCTAssertEqual(TableTennisPerformanceProfile.quality.maximumTrajectoryMarkers, 32)
        XCTAssertEqual(TableTennisPerformanceProfile.thermalReduced.maximumActiveEffects, 8)
        XCTAssertFalse(TableTennisPerformanceProfile.thermalReduced.enablesDynamicLighting)
    }

    func testScenarioStateIsDeterministic() {
        for scenario in TableTennisVisualScenario.allCases {
            XCTAssertEqual(scenario.state(time: 2.5), scenario.state(time: 2.5), scenario.rawValue)
            XCTAssertEqual(scenario.events, scenario.events, scenario.rawValue)
        }
    }

    func testScenarioCoversReactiveStates() {
        XCTAssertEqual(TableTennisVisualScenario.targetPractice.state().activeTargetIndex, 4)
        XCTAssertEqual(TableTennisVisualScenario.targetPractice.state().activeTargetIndices, [4, 8])
        XCTAssertEqual(TableTennisVisualScenario.tableTargetPractice.configuration.targetSurface, .table)
        XCTAssertEqual(TableTennisVisualScenario.tableTargetPractice.state().activeTargetIndices, [1, 4, 7])
        XCTAssertEqual(TableTennisVisualScenario.targetsHidden.configuration.targetSurface, .hidden)
        XCTAssertEqual(TableTennisVisualScenario.pointCelebration.state().robotMood, .celebrating)
        XCTAssertEqual(TableTennisVisualScenario.thermalReduced.state().projectedTrajectory.count, 12)
        XCTAssertFalse(TableTennisVisualScenario.proceduralFallback.configuration.prefersAuthoredTable)
        XCTAssertEqual(TableTennisVisualScenario.paddleImpact.events.count, 1)
    }

    func testSceneBoundsContainPresentationExtents() {
        let configuration = TableTennisPresentationConfiguration.desktopPreview
        let bounds = configuration.sceneBounds
        XCTAssertTrue(bounds.contains(.zero))
        XCTAssertTrue(bounds.contains(SIMD3<Float>(configuration.tableLength * 0.5, 0, configuration.tableWidth * 0.5)))
        XCTAssertTrue(bounds.contains(SIMD3<Float>(configuration.tableLength * 0.5 + 0.32, 0.66, 0.235)))
        XCTAssertGreaterThan(bounds.size.x, configuration.tableLength)
        XCTAssertGreaterThan(bounds.size.z, configuration.tableWidth)
        XCTAssertGreaterThan(bounds.size.y, configuration.tableHeight)
    }

    func testDiagnosticsRoundTrip() throws {
        let diagnostics = TableTennisPresentationDiagnostics(
            requestedTier: .enhanced27,
            resolvedTier: .baseline,
            performanceProfile: .snapshot,
            assetSource: .procedural,
            entityCount: 80,
            modelEntityCount: 72,
            targetCount: 9,
            effectPoolCapacity: 32,
            activeEffectCount: 4,
            cachedMeshCount: 23,
            cachedMaterialCount: 23,
            hasStaticNet: true,
            hasRobot: true,
            hasSpatialAudioHooks: true,
            sceneBounds: .init(minimum: SIMD3<Float>(-1, -1, -1), maximum: SIMD3<Float>(1, 1, 1)),
            targetSurface: .table,
            availableTargetCount: 5,
            activeTargetCount: 2
        )
        let data = try JSONEncoder().encode(diagnostics)
        XCTAssertEqual(try JSONDecoder().decode(TableTennisPresentationDiagnostics.self, from: data), diagnostics)
    }

    @MainActor
    func testRendererBuildsFallbackSceneAndReportsDiagnostics() {
        var configuration = TableTennisPresentationConfiguration.desktopPreview
        configuration.prefersAuthoredTable = false
        configuration.effectPoolCapacity = 12
        let renderer = TableTennisSceneRenderer(configuration: configuration)

        var diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertEqual(diagnostics.assetSource, .procedural)
        XCTAssertEqual(diagnostics.targetCount, 9)
        XCTAssertEqual(diagnostics.targetSurface, .wall)
        XCTAssertEqual(diagnostics.availableTargetCount, 9)
        XCTAssertEqual(diagnostics.activeTargetCount, 0)
        XCTAssertEqual(diagnostics.effectPoolCapacity, 12)
        XCTAssertTrue(diagnostics.hasStaticNet)
        XCTAssertTrue(diagnostics.hasRobot)
        XCTAssertTrue(diagnostics.hasSpatialAudioHooks)
        XCTAssertGreaterThan(diagnostics.cachedMeshCount, 10)
        XCTAssertEqual(diagnostics.cachedMaterialCount, 23)

        renderer.handle(.paddleHit(position: SIMD3<Float>(0, 0.2, 0), intensity: 1, time: 3))
        diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertGreaterThan(diagnostics.activeEffectCount, 0)
        XCTAssertLessThanOrEqual(diagnostics.activeEffectCount, configuration.performanceProfile.maximumActiveEffects)

        renderer.apply(.init(time: 4))
        XCTAssertEqual(renderer.diagnosticsSnapshot().activeEffectCount, 0)

        renderer.apply(.init(time: 5, activeTargetIndices: [1, 4], availableTargetIndices: [1, 2, 4]))
        diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertEqual(diagnostics.availableTargetCount, 3)
        XCTAssertEqual(diagnostics.activeTargetCount, 2)
        XCTAssertFalse(renderer.rootEntity.findEntity(named: "Wall Target 0")?.isEnabled ?? true)
        XCTAssertTrue(renderer.rootEntity.findEntity(named: "Wall Target 1")?.isEnabled ?? false)
    }

    @MainActor
    func testRendererHonorsOptionalPresentationModules() {
        var configuration = TableTennisPresentationConfiguration.phonePreview
        configuration.showsTargetWall = false
        configuration.showsRobot = false
        configuration.showsGrounding = false
        let renderer = TableTennisSceneRenderer(configuration: configuration)
        let diagnostics = renderer.diagnosticsSnapshot()

        XCTAssertEqual(diagnostics.targetCount, 0)
        XCTAssertEqual(diagnostics.targetSurface, .hidden)
        XCTAssertEqual(diagnostics.availableTargetCount, 0)
        XCTAssertFalse(diagnostics.hasRobot)
        XCTAssertEqual(diagnostics.performanceProfile, .thermalReduced)
        XCTAssertEqual(diagnostics.resolvedTier, configuration.visualTier.resolvedForCurrentPlatform)
    }

    @MainActor
    func testRendererLoadsBundledAuthoredTable() {
        var configuration = TableTennisPresentationConfiguration.desktopPreview
        configuration.prefersAuthoredTable = true
        let renderer = TableTennisSceneRenderer(configuration: configuration)

        XCTAssertEqual(renderer.diagnosticsSnapshot().assetSource, .authored)
        XCTAssertEqual(renderer.rootEntity.findEntity(named: "Procedural Table")?.isEnabled, false)
        XCTAssertEqual(renderer.rootEntity.findEntity(named: "Authored Table")?.isEnabled, true)
        XCTAssertNil(renderer.rootEntity.findEntity(named: "Static Net"), "The authored table already contains a woven net")
        XCTAssertTrue(renderer.diagnosticsSnapshot().hasStaticNet)
    }

    @MainActor
    func testTournamentMeshesHaveOneVisibleSurface() throws {
        for choice in [TableTennisPresentationConfiguration.TableAsset.folding, .bridge] {
            var config = TableTennisPresentationConfiguration.desktopPreview
            config.tableAsset = choice
            let renderer = TableTennisSceneRenderer(configuration: config)
            let root = renderer.rootEntity
            let table = try XCTUnwrap(root.findEntity(named: "Authored Table"))
            XCTAssertTrue(table.isEnabled)
            XCTAssertEqual(root.findEntity(named: "Procedural Table")?.isEnabled, false)
            XCTAssertNil(root.findEntity(named: "Static Net"))
            let blade = try XCTUnwrap(table.findEntity(named: "Top_leaf"))
            let tape = try XCTUnwrap(table.findEntity(named: "Net_tape"))
            let bounds = blade.visualBounds(relativeTo: root)
            XCTAssertEqual(bounds.extents.x, 2.74, accuracy: 0.001)
            XCTAssertEqual(bounds.extents.z, 1.525, accuracy: 0.001)
            XCTAssertEqual(bounds.max.y, 0, accuracy: 0.001)
            XCTAssertEqual(tape.visualBounds(relativeTo: root).max.y, 0.1525, accuracy: 0.001)
            XCTAssertNotNil(table.findEntity(named: choice == .folding ? "Frame_truck" : "Frame_keel"))
        }
    }

    @MainActor
    func testRendererBuildsTableTargetsAndSwitchesSurfaces() {
        var configuration = TableTennisPresentationConfiguration.desktopPreview
        configuration.targetSurface = .table
        let renderer = TableTennisSceneRenderer(configuration: configuration)

        renderer.apply(TableTennisVisualScenario.tableTargetPractice.state())
        var diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertEqual(diagnostics.targetSurface, .table)
        XCTAssertEqual(diagnostics.targetCount, 9)
        XCTAssertEqual(diagnostics.availableTargetCount, 5)
        XCTAssertEqual(diagnostics.activeTargetCount, 3)
        XCTAssertNotNil(renderer.rootEntity.findEntity(named: "Table Target Surface"))
        XCTAssertNotNil(renderer.rootEntity.findEntity(named: "Table Target 4"))

        renderer.setTargetSurface(.hidden)
        diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertEqual(diagnostics.targetSurface, .hidden)
        XCTAssertEqual(diagnostics.targetCount, 0)

        renderer.setTargetSurface(.wall)
        diagnostics = renderer.diagnosticsSnapshot()
        XCTAssertEqual(diagnostics.targetSurface, .wall)
        XCTAssertEqual(diagnostics.targetCount, 9)
    }
}
