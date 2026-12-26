#if os(visionOS)
import XCTest
import RealityKit
import ARKit
import simd
@testable import BouncyBall

@MainActor
final class BouncyBallVisionQualityTests: XCTestCase {
    func testPhonePaddleMirrorsGripAcrossCalibration() {
        let zero = BouncyPaddleVector3(x: 0, y: 0, z: 0)
        let top = SIMD3<Float>(0, 1, 0)
        let screen = SIMD3<Float>(0, 0, 1)
        let right = SIMD3<Float>(1, 0, 0)
        let portrait = simd_quatf(angle: .pi / 2, axis: right)
        for heading: Float in [-2.2, 0, 1.75] {
            let facing = simd_quatf(angle: heading, axis: screen) * portrait
            for roll: Float in [0, -.pi / 2, .pi / 4, .pi] {
                let grip = facing * simd_quatf(angle: roll, axis: screen)
                var sample = BouncyPaddleMotionSample(
                    sequence: 1, timestamp: 0, attitudeQuaternion: .init(grip),
                    rotationRate: zero, userAcceleration: zero, gravity: .init(grip.inverse.act(-screen)))
                // Calibrating with the phone tilted must preserve the physical tilt.
                sample.sweepCenter = .init(grip)
                let paddle = sample.paddleOrientation(reference: facing)
                XCTAssertLessThan(simd_distance(paddle.act(top), [0, cos(roll), -sin(roll)]), 0.0001)
                XCTAssertLessThan(simd_distance(paddle.act(screen), -right), 0.0001)
                sample.attitudeQuaternion = .init(facing)
                XCTAssertLessThan(simd_distance(sample.paddleOrientation(reference: grip).act(top), top), 0.0001)
            }
            for pitch: Float in [-.pi / 2, -0.35, 0.45] {
                let grip = facing * simd_quatf(angle: pitch, axis: right)
                let sample = BouncyPaddleMotionSample(
                    sequence: 1, timestamp: 0, attitudeQuaternion: .init(grip),
                    rotationRate: zero, userAcceleration: zero, gravity: .init(grip.inverse.act(-screen)))
                let paddle = sample.paddleOrientation(reference: facing)
                XCTAssertLessThan(simd_distance(paddle.act(screen), [-cos(pitch), -sin(pitch), 0]), 0.0001)
            }
        }
    }

    func testVisualSceneGraphHasGeneratedLightingAndSingleStrikePaddle() {
        let model = TableTennisExperienceModel()
        let root = Entity()
        root.name = "Table Tennis Scene Root"

        model.buildTable(into: root)
        model.buildBall(into: root)
        model.buildPaddleProxy(into: root)
        model.buildVisualOnlyEntities(into: root)

        XCTAssertNotNil(root.findEntity(named: "Table Tennis Ball"))
        XCTAssertNotNil(root.findEntity(named: "Visual Lighting Root"))
        XCTAssertNotNil(root.findEntity(named: "Generated Ambient IBL"))
        XCTAssertNotNil(model.visualAmbientLightEntity)
        XCTAssertEqual(root.recursiveEntityCount(named: "Strike Paddle"), 1)
        XCTAssertEqual(root.recursiveEntityCount(named: "Hand Mounted Paddle Root"), 0)
    }

    func testRenderCatchUpKeepsRawToRenderDistanceInsideTraceBudget() {
        let model = TableTennisExperienceModel()
        let orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        let samples: [SIMD3<Float>] = [
            SIMD3<Float>(-1.05, TableTennisMatchSimulation.tableHeight + 0.35, 0.00),
            SIMD3<Float>(-0.84, TableTennisMatchSimulation.tableHeight + 0.42, 0.30),
            SIMD3<Float>(-0.68, TableTennisMatchSimulation.tableHeight + 0.50, -0.22),
            SIMD3<Float>(-0.52, TableTennisMatchSimulation.tableHeight + 0.48, 0.24)
        ]

        var maxLag: Float = 0
        for (index, position) in samples.enumerated() {
            let pose = mountedPose(position: position, orientation: orientation)
            let streams = model.mountedHandPoseStreams(
                rawWorldPose: pose,
                rawTablePose: pose,
                timestamp: TimeInterval(index) / 60.0
            )
            maxLag = max(maxLag, streams.rawToRenderDistance)
        }

        XCTAssertLessThanOrEqual(maxLag, 0.30)
    }

    func testSimulatedHandPathIsContinuousDuringSwing() {
        let ballPosition = SIMD3<Float>(-0.25, TableTennisMatchSimulation.tableHeight + 0.16, 0.18)
        var previous: SIMD3<Float>?
        var largestStep: Float = 0

        for frame in 0...120 {
            let elapsed = Float(frame) / 120.0
            let sample = TableTennisExperienceModel.simulatedHandPathSample(
                elapsed: elapsed,
                swingElapsed: elapsed,
                ballPosition: ballPosition
            )
            if let previous {
                largestStep = max(largestStep, simd_length(sample.position - previous))
            }
            previous = sample.position
        }

        XCTAssertLessThan(largestStep, 0.06)
    }

    func testTableMappingAllowsOffTablePaddleTravel() {
        let model = TableTennisExperienceModel()
        model.tableTransformCalibration.update(worldFromTable: matrix_identity_float4x4)
        let orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        let neutral = mountedPose(
            position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.40, 0),
            orientation: orientation,
            palmPosition: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.20, 0)
        )
        _ = model.mountedHandTablePose(from: neutral, source: "Right hand")

        let wide = mountedPose(
            position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.40, 0.78),
            orientation: orientation,
            palmPosition: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.20, 0.78)
        )
        let mapped = model.mountedHandTablePose(from: wide, source: "Right hand")

        XCTAssertGreaterThan(mapped.position.z, TableTennisMatchSimulation.tableWidth * 0.5 + 0.10)
    }

    func testHandPracticeRefeedUsesVisibleMovingArc() {
        let model = TableTennisExperienceModel()
        let state = model.handPracticeRefeedState(
            reason: "wide",
            from: SIMD3<Float>(1.55, 0.04, TableTennisMatchSimulation.tableWidth)
        )

        XCTAssertEqual(state.reason, "wide")
        XCTAssertGreaterThan(state.position.x, 0.90)
        XCTAssertLessThan(state.target.x, 0)
        XCTAssertLessThan(state.velocity.x, 0)
        XCTAssertGreaterThan(simd_length(state.velocity), 1.0)
        XCTAssertEqual(state.angularVelocity, SIMD3<Float>(-18, 2, -8))
    }

    private func mountedPose(
        position: SIMD3<Float>,
        orientation: simd_quatf,
        palmPosition: SIMD3<Float>? = nil
    ) -> TableTennisExperienceModel.MountedHandPose {
        TableTennisExperienceModel.MountedHandPose(
            position: position,
            orientation: orientation,
            palmPosition: palmPosition ?? position,
            debugJoints: [:],
            sideAxis: orientation.act(SIMD3<Float>(1, 0, 0)),
            fingerAxis: orientation.act(SIMD3<Float>(0, 1, 0)),
            faceAxis: orientation.act(SIMD3<Float>(0, 0, 1)),
            faceNormal: orientation.act(SIMD3<Float>(0, 0, -1))
        )
    }
}

private extension Entity {
    func recursiveEntityCount(named targetName: String) -> Int {
        let ownCount = name == targetName ? 1 : 0
        return children.reduce(ownCount) { count, child in
            count + child.recursiveEntityCount(named: targetName)
        }
    }
}
#endif
