#if os(visionOS)
import XCTest
import simd
@testable import BouncyBall

@MainActor
final class UnifiedTableTennisPhysicsTests: XCTestCase {
    func testBoundedTableSeparatesTableAndFloorContacts() {
        let configuration = regulationConfiguration()
        var tableBall = TableTennisPhysicsController(
            configuration: configuration,
            position: SIMD3<Float>(0, 0.30, 0),
            velocity: SIMD3<Float>(0, -1.0, 0)
        )
        var floorBall = TableTennisPhysicsController(
            configuration: configuration,
            position: SIMD3<Float>(1.80, 0.30, 0),
            velocity: SIMD3<Float>(0, -1.0, 0)
        )

        let tableContacts = collectContacts(from: &tableBall)
        let floorContacts = collectContacts(from: &floorBall)

        XCTAssertTrue(tableContacts.contains(.table))
        XCTAssertFalse(tableContacts.contains(.floor))
        XCTAssertTrue(floorContacts.contains(.floor))
        XCTAssertFalse(floorContacts.contains(.table))
    }

    func testPostHitStateReplacesVelocityWhileImpulseAddsVelocity() {
        let configuration = regulationConfiguration()
        var ball = TableTennisPhysicsController(
            configuration: configuration,
            position: SIMD3<Float>(0, 0.30, 0),
            velocity: SIMD3<Float>(1, 2, 3)
        )

        ball.setPostHitState(velocity: SIMD3<Float>(2, 1, -1), spin: SIMD3<Float>(4, 5, 6))
        XCTAssertEqual(ball.velocity, SIMD3<Float>(2, 1, -1))
        XCTAssertEqual(ball.angularVelocity, SIMD3<Float>(4, 5, 6))

        ball.applyImpulse(direction: SIMD3<Float>(1, 0, 0), speed: 1.5, spin: SIMD3<Float>(1, 0, 0))
        XCTAssertEqual(ball.velocity, SIMD3<Float>(3.5, 1, -1))
        XCTAssertEqual(ball.angularVelocity, SIMD3<Float>(5, 5, 6))
    }

    func testVisionCompatibilityAdapterUsesSharedPhysics() {
        let start = SIMD3<Float>(-0.82, TableTennisMatchSimulation.tableHeight + 0.34, 0.12)
        let velocity = SIMD3<Float>(2.8, 0.72, -0.18)
        let spin = SIMD3<Float>(-24, 5, 9)
        var vision = TableTennisMatchSimulation()
        vision.reset(position: start, velocity: velocity, angularVelocity: spin)
        var shared = TableTennisPhysicsController(
            configuration: regulationConfiguration(),
            position: start - SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0),
            velocity: velocity,
            angularVelocity: spin
        )

        for _ in 0..<120 {
            _ = vision.step(dt: 1.0 / 120.0)
            _ = shared.step(dt: 1.0 / 120.0)
        }

        let visionTableSpace = vision.position - SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)
        XCTAssertLessThan(simd_distance(visionTableSpace, shared.position), 0.0001)
        XCTAssertLessThan(simd_distance(vision.velocity, shared.velocity), 0.0001)
        XCTAssertEqual(vision.tableBounceCount, shared.tableBounceCount)
    }

    func testPlayableFeedBoundaryMatrixCrossesNetBeforeReceiverBounce() {
        let configuration = regulationConfiguration()
        let minimumClearance: Float = 0.065
        let cases = [
            PlayableFeedCase(
                name: "near left to near left",
                start: SIMD3<Float>(1.13, 0.27, -0.20),
                spin: SIMD3<Float>(-14, -6, -8),
                targetZ: -0.24
            ),
            PlayableFeedCase(
                name: "near left to near right",
                start: SIMD3<Float>(1.13, 0.27, -0.20),
                spin: SIMD3<Float>(-24, 6, 8),
                targetZ: 0.24
            ),
            PlayableFeedCase(
                name: "near right to near right",
                start: SIMD3<Float>(1.13, 0.27, 0.20),
                spin: SIMD3<Float>(-14, 6, -8),
                targetZ: 0.24
            ),
            PlayableFeedCase(
                name: "near right to near left",
                start: SIMD3<Float>(1.13, 0.27, 0.20),
                spin: SIMD3<Float>(-24, -6, 8),
                targetZ: -0.24
            )
        ]

        for feedCase in cases {
            let plan = TableTennisRallyPlanner.planPlayableFeed(
                configuration: configuration,
                from: feedCase.start,
                spin: feedCase.spin,
                forwardX: -1,
                targetZ: feedCase.targetZ,
                receiverPlaneX: -1.10
            )
            guard let plan else {
                XCTFail("No playable plan for \(feedCase.name)")
                continue
            }

            let trace = traceFeed(
                configuration: configuration,
                start: feedCase.start,
                plan: plan
            )

            XCTAssertGreaterThanOrEqual(plan.netClearance, minimumClearance, feedCase.name)
            XCTAssertTrue(trace.crossedNet, feedCase.name)
            XCTAssertFalse(trace.hitNet, feedCase.name)
            XCTAssertEqual(trace.tableContactsBeforeNet, 0, feedCase.name)
            XCTAssertNotNil(trace.firstTableContactX, feedCase.name)
            XCTAssertGreaterThan((trace.firstTableContactX ?? 1) * -1, 0.02, feedCase.name)
            XCTAssertGreaterThan(plan.landing.x * -1, 0.02, feedCase.name)
            XCTAssertGreaterThanOrEqual(
                trace.netClearance ?? -.greatestFiniteMagnitude,
                minimumClearance - 0.003,
                feedCase.name
            )
        }
    }

    func testPracticeServeEnvelopesProduceTwoLegalTargetedBounces() {
        let configuration = regulationConfiguration()
        let targets: [SIMD2<Float>] = [
            SIMD2<Float>(0.40, -0.38),
            SIMD2<Float>(0.40, 0.38),
            SIMD2<Float>(1.08, -0.38),
            SIMD2<Float>(1.08, 0.38)
        ]

        for target in targets {
            let serve = TableTennisRallyPlanner.legalPracticeServe(targetX: target.x, targetZ: target.y)
            var ball = TableTennisPhysicsController(
                configuration: configuration,
                position: SIMD3<Float>(-1.02, 0.34, 0),
                velocity: serve.velocity,
                angularVelocity: serve.spin
            )
            var tableContacts: [SIMD3<Float>] = []
            var hitNet = false
            var crossedNet = false
            var previousX = ball.position.x

            for _ in 0..<960 {
                let events = ball.step(dt: 1.0 / 240.0)
                hitNet = hitNet || events.contacts.contains { $0.kind == .net }
                if previousX < 0, ball.position.x >= 0 {
                    crossedNet = ball.position.y > configuration.netHeight + configuration.radius
                }
                previousX = ball.position.x
                if events.contacts.contains(where: { $0.kind == .table }) {
                    tableContacts.append(ball.position)
                    if tableContacts.count == 2 { break }
                }
            }

            XCTAssertFalse(hitNet, "target \(target)")
            XCTAssertTrue(crossedNet, "target \(target)")
            XCTAssertEqual(tableContacts.count, 2, "target \(target)")
            guard tableContacts.count == 2 else { continue }
            XCTAssertLessThan(tableContacts[0].x, -0.02, "target \(target)")
            XCTAssertGreaterThan(tableContacts[1].x, 0.02, "target \(target)")
            XCTAssertLessThanOrEqual(abs(tableContacts[1].x - target.x), 0.08, "target \(target)")
            XCTAssertLessThanOrEqual(abs(tableContacts[1].z - target.y), 0.08, "target \(target)")
        }
    }

    func testPracticeWallPlannerHitsEveryVisualTargetFromRecordedContactRange() {
        var configuration = regulationConfiguration()
        configuration.practiceWallX = 2.74 * 0.5 + 0.32
        let starts: [SIMD3<Float>] = [
            SIMD3<Float>(-1.12, 0.12, 0.20),
            SIMD3<Float>(-1.35, 0.38, 0),
            SIMD3<Float>(-1.54, 0.59, -0.20)
        ]
        let rows: [Float] = [0.66, 0.425, 0.19]
        let columns: [Float] = [-0.235, 0, 0.235]

        for start in starts {
            for row in rows {
                for column in columns {
                    let plan = TableTennisRallyPlanner.planPracticeWallShot(
                        configuration: configuration,
                        from: start,
                        spin: SIMD3<Float>(-22, 2, 7),
                        targetWallY: row,
                        targetWallZ: column
                    )
                    guard let plan else {
                        XCTFail("No wall plan from \(start) to y=\(row) z=\(column)")
                        continue
                    }

                    XCTAssertGreaterThanOrEqual(plan.netClearance, 0.05)
                    XCTAssertLessThanOrEqual(plan.targetError, 0.055)
                    XCTAssertLessThanOrEqual(abs(plan.wallContact.y - row), 0.055)
                    XCTAssertLessThanOrEqual(abs(plan.wallContact.z - column), 0.055)
                    XCTAssertGreaterThanOrEqual(length(plan.velocity), 3.7)
                    XCTAssertLessThanOrEqual(length(plan.velocity), 6.25)
                }
            }
        }
    }

    func testPracticeWallReboundReturnsEveryVisualTargetToPlayerStrikeZone() {
        var configuration = regulationConfiguration()
        configuration.practiceWallX = 2.74 * 0.5 + 0.32
        let wallX = configuration.practiceWallX! - configuration.radius
        let rows: [Float] = [0.66, 0.425, 0.19]
        let columns: [Float] = [-0.235, 0, 0.235]

        for row in rows {
            for column in columns {
                let plan = TableTennisRallyPlanner.planCourtShot(
                    configuration: configuration,
                    from: SIMD3<Float>(wallX, row, column),
                    spin: SIMD3<Float>(18, -2, -6),
                    forwardX: -1,
                    targetZ: column * 0.25,
                    receiverPlaneX: -0.96,
                    arrivalHeightRange: 0.10...0.62,
                    minNetClearance: 0.055,
                    preferredDepth: 0.82,
                    paceScale: 0.90
                )
                guard let plan, let arrival = plan.arrivalPosition else {
                    XCTFail("No return plan from wall y=\(row) z=\(column)")
                    continue
                }

                XCTAssertGreaterThanOrEqual(plan.netClearance, 0.055)
                XCTAssertLessThan(plan.velocity.x, -0.45)
                XCTAssertTrue((0.10...0.62).contains(arrival.y))
                XCTAssertLessThanOrEqual(abs(arrival.z), 0.62)
                XCTAssertLessThanOrEqual(abs(arrival.x + 0.96), 0.18)
            }
        }
    }

    func testGameReplayPlayerSeeksInterpolatesAndStopsAtEnd() throws {
        let replay = makeReplay(frameTimes: [0, 1, 2], eventTimes: [0.5, 1.5])
        var player = TableTennisGameReplayPlayer(replay: replay, startsPlaying: true)

        let midpoint = try XCTUnwrap(player.seek(to: 0.5))
        XCTAssertEqual(midpoint.time, 0.5, accuracy: 0.0001)
        XCTAssertEqual(midpoint.ball.position.x, 0.5, accuracy: 0.0001)

        _ = player.seekToNextEvent()
        XCTAssertEqual(player.elapsed, 1.5, accuracy: 0.0001)
        _ = player.seekToPreviousEvent()
        XCTAssertEqual(player.elapsed, 0.5, accuracy: 0.0001)

        player.setPlaybackRate(2)
        player.setPlaying(true)
        _ = player.step(dt: 1)
        XCTAssertEqual(player.elapsed, 2, accuracy: 0.0001)
        XCTAssertFalse(player.isPlaying)
    }

    func testGameReplayRecorderSamplesAtSixtyHertzAndFinalizesMetadata() throws {
        var recorder = TableTennisGameReplayRecorder()
        let start = Date(timeIntervalSince1970: 100)
        recorder.begin(mode: "arcadeMatch", inputSource: "hands", opponent: "club", startedAt: start)

        XCTAssertTrue(recorder.append(makeReplayFrame(time: 0)))
        XCTAssertFalse(recorder.append(makeReplayFrame(time: 0.005)))
        XCTAssertTrue(recorder.append(makeReplayFrame(time: 1.0 / 60.0)))
        recorder.mark(time: 0.01, kind: .serve, label: "Serve")
        recorder.mark(time: 0.011, kind: .serve, label: "Serve")

        let finished = try XCTUnwrap(recorder.finish(
            outcome: "Left won",
            score: "11-7",
            endedAt: Date(timeIntervalSince1970: 120)
        ))
        XCTAssertEqual(finished.frames.count, 2)
        XCTAssertEqual(finished.events.count, 1)
        XCTAssertEqual(finished.summary.outcome, "Left won")
        XCTAssertEqual(finished.summary.score, "11-7")
        XCTAssertFalse(recorder.isRecording)
    }

    func testGameReplayStoreRoundTripsPrunesAndRecoversPartialGame() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BouncyBallReplayTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TableTennisGameReplayStore(directory: directory, maxRecords: 2)

        var first = makeReplay(frameTimes: [0, 1], eventTimes: [0.5])
        first.summary.startedAt = Date(timeIntervalSince1970: 1)
        XCTAssertTrue(store.save(first))
        XCTAssertEqual(store.load(id: first.id), first)

        var second = makeReplay(frameTimes: [0, 1], eventTimes: [])
        second.summary.startedAt = Date(timeIntervalSince1970: 2)
        XCTAssertTrue(store.save(second))
        var third = makeReplay(frameTimes: [0, 1], eventTimes: [])
        third.summary.startedAt = Date(timeIntervalSince1970: 3)
        XCTAssertTrue(store.save(third))
        XCTAssertEqual(store.recordCount, 2)

        var interrupted = makeReplay(frameTimes: [0, 0.25], eventTimes: [])
        interrupted.summary.outcome = "In progress"
        interrupted.frames[1].gameplay.score = 4
        interrupted.frames[1].gameplay.secondaryScore = 3
        XCTAssertTrue(store.savePartial(interrupted))
        XCTAssertEqual(store.recoverInterrupted(), 1)
        let recovered = try XCTUnwrap(store.load(id: interrupted.id))
        XCTAssertEqual(recovered.summary.outcome, "Interrupted")
        XCTAssertEqual(recovered.summary.score, "4-3")
        XCTAssertEqual(recovered.summary.frameCount, 2)
    }

    private func makeReplay(frameTimes: [Double], eventTimes: [Double]) -> TableTennisGameReplay {
        let id = UUID()
        let frames = frameTimes.map(makeReplayFrame(time:))
        return TableTennisGameReplay(
            version: TableTennisGameReplay.currentVersion,
            summary: TableTennisGameReplaySummary(
                id: id,
                startedAt: Date(timeIntervalSince1970: 0),
                endedAt: Date(timeIntervalSince1970: frameTimes.last ?? 0),
                mode: "arcadeMatch",
                inputSource: "hands",
                opponent: "club",
                outcome: "Test",
                score: "1-0",
                duration: frameTimes.last ?? 0,
                frameCount: frames.count,
                isLegacy: false
            ),
            frames: frames,
            events: eventTimes.map { TableTennisReplayEvent(time: $0, kind: .paddleHit, label: "Hit") }
        )
    }

    private func makeReplayFrame(time: Double) -> TableTennisGameReplayFrame {
        TableTennisGameReplayFrame(
            time: time,
            ball: TableTennisReplayPose(
                position: SIMD3<Float>(Float(time), 0.25, 0),
                orientation: simd_quatf(angle: Float(time), axis: SIMD3<Float>(0, 1, 0))
            ),
            ballVelocity: SIMD3<Float>(1, 0, 0),
            ballAngularVelocity: SIMD3<Float>(0, 1, 0),
            leftPaddle: nil,
            rightPaddle: nil,
            gameplay: TableTennisReplayGameState(
                mode: "arcadeMatch",
                phase: "playing",
                score: 1,
                secondaryScore: 0,
                streak: 1,
                bestStreak: 1,
                multiplier: 1,
                remainingTime: nil,
                attemptsRemaining: nil,
                activeTargets: [],
                prompt: nil
            ),
            leftScore: 1,
            rightScore: 0,
            rallyShotCount: 2,
            rallyStatus: "Playing",
            lastContact: "Paddle",
            contactCount: 2,
            projectedReceiver: "right",
            projectedShotSucceeds: true,
            pointAnnouncement: nil,
            netImpactFlashRemaining: 0
        )
    }

    private func regulationConfiguration() -> TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: 0.02,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: 0.1525,
            netHalfWidth: 1.525 * 0.5 + 0.04,
            netHalfThickness: 0.009,
            tableHalfLength: 2.74 * 0.5,
            tableHalfWidth: 1.525 * 0.5,
            floorY: -0.76
        )
    }

    private func collectContacts(
        from ball: inout TableTennisPhysicsController,
        maxSteps: Int = 360
    ) -> [TableTennisPhysicsController.SurfaceKind] {
        var contacts: [TableTennisPhysicsController.SurfaceKind] = []
        for _ in 0..<maxSteps {
            let events = ball.step(dt: 1.0 / 120.0)
            contacts.append(contentsOf: events.contacts.map(\.kind))
            if !contacts.isEmpty { break }
        }
        return contacts
    }

    private func traceFeed(
        configuration: TableTennisPhysicsController.Configuration,
        start: SIMD3<Float>,
        plan: TableTennisShotPlan
    ) -> PlayableFeedTrace {
        var ball = TableTennisPhysicsController(
            configuration: configuration,
            position: start,
            velocity: plan.velocity,
            angularVelocity: plan.spin
        )
        var trace = PlayableFeedTrace()
        var previousPosition = ball.position

        for _ in 0..<720 {
            let events = ball.step(dt: 1.0 / 240.0)
            let currentPosition = ball.position
            let netX = configuration.netCenterX

            if !trace.crossedNet,
               (previousPosition.x - netX) * (currentPosition.x - netX) <= 0,
               previousPosition.x != currentPosition.x {
                let fraction = (netX - previousPosition.x) / (currentPosition.x - previousPosition.x)
                let centerY = previousPosition.y + (currentPosition.y - previousPosition.y) * fraction
                let netTopForBallCenter = configuration.netBaseY + configuration.netHeight + configuration.radius
                trace.crossedNet = true
                trace.netClearance = centerY - netTopForBallCenter
            }

            for contact in events.contacts {
                if contact.kind == .net {
                    trace.hitNet = true
                }
                if contact.kind == .table {
                    if !trace.crossedNet {
                        trace.tableContactsBeforeNet += 1
                    }
                    if trace.firstTableContactX == nil {
                        trace.firstTableContactX = currentPosition.x
                    }
                }
            }

            if trace.firstTableContactX != nil || events.didStop {
                break
            }
            previousPosition = currentPosition
        }

        return trace
    }

    private struct PlayableFeedCase {
        var name: String
        var start: SIMD3<Float>
        var spin: SIMD3<Float>
        var targetZ: Float
    }

    private struct PlayableFeedTrace {
        var crossedNet = false
        var hitNet = false
        var tableContactsBeforeNet = 0
        var firstTableContactX: Float?
        var netClearance: Float?
    }
}
#endif
