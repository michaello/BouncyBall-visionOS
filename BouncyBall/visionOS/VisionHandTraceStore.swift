#if os(visionOS)
import Foundation
import simd

nonisolated struct VisionHandTraceVector3: Codable, Equatable, Sendable {
    var x: Float
    var y: Float
    var z: Float

    init(_ value: SIMD3<Float>) {
        x = value.x
        y = value.y
        z = value.z
    }

    var simdValue: SIMD3<Float> {
        SIMD3<Float>(x, y, z)
    }
}

nonisolated struct VisionHandTraceQuaternion: Codable, Equatable, Sendable {
    var x: Float
    var y: Float
    var z: Float
    var w: Float

    init(_ value: simd_quatf) {
        x = value.imag.x
        y = value.imag.y
        z = value.imag.z
        w = value.real
    }

    var simdValue: simd_quatf {
        simd_normalize(simd_quatf(ix: x, iy: y, iz: z, r: w))
    }
}

nonisolated struct VisionHandTraceMatrix4x4: Codable, Equatable, Sendable {
    var values: [Float]

    init(_ matrix: simd_float4x4) {
        values = [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z, matrix.columns.0.w,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z, matrix.columns.1.w,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z, matrix.columns.2.w,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z, matrix.columns.3.w
        ]
    }
}

nonisolated struct VisionHandTraceJoint: Codable, Equatable, Sendable {
    var name: String
    var position: VisionHandTraceVector3

    init(name: String, position: SIMD3<Float>) {
        self.name = name
        self.position = VisionHandTraceVector3(position)
    }
}

nonisolated struct VisionHandTraceRecord: Codable, Sendable {
    var kind: String
    var wallTime: TimeInterval
    var appTime: TimeInterval
    var mode: String
    var source: String?
    var sequence: UInt64?
    var status: String?
    var handTracked: Bool? = nil
    var handSampleTime: TimeInterval? = nil
    var rawPaddlePosition: VisionHandTraceVector3?
    var rawPaddleOrientation: VisionHandTraceQuaternion?
    var renderedPaddlePosition: VisionHandTraceVector3?
    var renderedPaddleOrientation: VisionHandTraceQuaternion?
    var palmPosition: VisionHandTraceVector3?
    var velocity: VisionHandTraceVector3?
    var speed: Float?
    var ballPosition: VisionHandTraceVector3?
    var hitDirection: VisionHandTraceVector3?
    var hitSpin: VisionHandTraceVector3?
    var hitSpeed: Float?
    var hitDistance: Float?
    var joints: [VisionHandTraceJoint]?
    var note: String?
    var mappedPaddlePosition: VisionHandTraceVector3? = nil
    var mappedPaddleOrientation: VisionHandTraceQuaternion? = nil
    var ballVelocity: VisionHandTraceVector3? = nil
    var ballAngularVelocity: VisionHandTraceVector3? = nil
    var paddleAngularSpeed: Float? = nil
    var swingEnergy: Float? = nil
    var paddleStep: Float? = nil
    var hitRejectReason: String? = nil
    var expectedLandingSide: String? = nil
    var receiverReadySide: String? = nil
    var lastHitterSide: String? = nil
    var rallyState: String? = nil
    var isPaused: Bool? = nil
    var isArmed: Bool? = nil
    var hitPaddlePosition: VisionHandTraceVector3? = nil
    var hitPaddleOrientation: VisionHandTraceQuaternion? = nil
    var paddleFaceNormal: VisionHandTraceVector3? = nil
    var palmSideAxis: VisionHandTraceVector3? = nil
    var palmFingerAxis: VisionHandTraceVector3? = nil
    var palmFaceAxis: VisionHandTraceVector3? = nil
    var rawToRenderedDistance: Float? = nil
    var rawToHitDistance: Float? = nil
    var rawToRenderDistance: Float? = nil
    var mappedToRenderedDistance: Float? = nil
    var normalContinuityDot: Float? = nil
    var poseStream: String? = nil
    var hitPoseIsPredicted: Bool? = nil
    var handSampleInterval: TimeInterval? = nil
    var filterAlphaPosition: Float? = nil
    var filterAlphaRotation: Float? = nil
    var tableWorldTransform: VisionHandTraceMatrix4x4? = nil
    var hitObbHalfExtents: VisionHandTraceVector3? = nil
    var guidedSessionId: String? = nil
    var guidedStepId: String? = nil
    var guidedStepName: String? = nil
    var guidedPhase: String? = nil
    var guidedStepIndex: Int? = nil
    var guidedStepCount: Int? = nil
    var guidedExpectedPrimaryAxis: String? = nil
    var guidedExpectedDirection: Int? = nil
    var guidedExpectedBehavior: String? = nil
    var guidedInstructionElapsed: TimeInterval? = nil
}

extension VisionHandTraceRecord {
    mutating func applyGuidedCapture(_ metadata: TableTennisExperienceModel.GuidedCaptureTraceMetadata?) {
        guard let metadata else { return }
        guidedSessionId = metadata.sessionId
        guidedStepId = metadata.stepId
        guidedStepName = metadata.stepName
        guidedPhase = metadata.phase
        guidedStepIndex = metadata.stepIndex
        guidedStepCount = metadata.stepCount
        guidedExpectedPrimaryAxis = metadata.expectedPrimaryAxis
        guidedExpectedDirection = metadata.expectedDirection
        guidedExpectedBehavior = metadata.expectedBehavior
        guidedInstructionElapsed = metadata.instructionElapsed
    }
}

final class VisionHandTraceStore {
    let fileURL: URL

    private let isDisabled: Bool
    private let queue = DispatchQueue(label: "BouncyBall.VisionHandTrace")
    private let encoder = JSONEncoder()
    let appStart = Date().timeIntervalSinceReferenceDate
    private var handle: FileHandle?
    private var recordsSinceFlush = 0

    init() {
        isDisabled = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if isDisabled {
            fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("vision-hand-unit-test-disabled.jsonl")
            return
        }

        let directory = Self.traceDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yy-MM-dd-HH-mm-ss"
        fileURL = directory.appendingPathComponent("vision-hand-\(formatter.string(from: Date())).jsonl")
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        handle = try? FileHandle(forWritingTo: fileURL)

        NSLog("[BouncyBallVisionTrace] file=%@", fileURL.path)
        append(.init(
            kind: "sessionStart",
            wallTime: appStart,
            appTime: 0,
            mode: "startup",
            source: nil,
            sequence: nil,
            status: nil,
            rawPaddlePosition: nil,
            rawPaddleOrientation: nil,
            renderedPaddlePosition: nil,
            renderedPaddleOrientation: nil,
            palmPosition: nil,
            velocity: nil,
            speed: nil,
            ballPosition: nil,
            hitDirection: nil,
            hitSpin: nil,
            hitSpeed: nil,
            hitDistance: nil,
            joints: nil,
            note: fileURL.path
        ))
    }

    deinit {
        guard !isDisabled else { return }
        queue.sync {
            try? handle?.close()
            handle = nil
        }
    }

    static func traceDirectory() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return documents.appendingPathComponent("VisionHandTraces", isDirectory: true)
    }

    func append(_ record: VisionHandTraceRecord) {
        guard !isDisabled else { return }
        queue.async { [weak self] in
            guard let self else { return }
            do {
                let data = try encoder.encode(record)
                guard let newline = "\n".data(using: .utf8) else { return }
                if handle == nil {
                    handle = try FileHandle(forWritingTo: fileURL)
                    try handle?.seekToEnd()
                }
                try handle?.write(contentsOf: data)
                try handle?.write(contentsOf: newline)
                recordsSinceFlush += 1
                if record.kind != "handPose" || recordsSinceFlush >= 30 {
                    try handle?.synchronize()
                    recordsSinceFlush = 0
                }
            } catch {
                NSLog("[BouncyBallVisionTrace] write failed %@", error.localizedDescription)
            }
        }
    }

    func flush() {
        queue.sync {
            do {
                try handle?.synchronize()
                recordsSinceFlush = 0
            } catch {
                NSLog("[BouncyBallVisionTrace] flush failed %@", error.localizedDescription)
            }
        }
    }
}
#endif
