#if os(visionOS)
import Foundation
import simd

struct VisionHandTraceReplayFrame: Equatable, Sendable {
    var time: TimeInterval
    var source: String
    var sequence: UInt64
    var rawPaddlePosition: SIMD3<Float>
    var rawPaddleOrientation: simd_quatf
    var palmPosition: SIMD3<Float>
    var velocity: SIMD3<Float>
    var joints: [String: SIMD3<Float>]
    var sideAxis: SIMD3<Float>?
    var fingerAxis: SIMD3<Float>?
    var faceAxis: SIMD3<Float>?
    var faceNormal: SIMD3<Float>?
    var normalContinuityDot: Float?
    var handTracked: Bool?
    var handSampleTime: TimeInterval?
}

struct VisionHandTraceReplayLoadResult: Equatable, Sendable {
    var fileURL: URL?
    var frames: [VisionHandTraceReplayFrame]
}

extension VisionHandTraceStore {
    static func latestReplay(excluding excludedURL: URL?) -> VisionHandTraceReplayLoadResult {
        let directory = traceDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return .init(fileURL: nil, frames: [])
        }

        let candidates = files
            .filter { $0.pathExtension == "jsonl" && $0.lastPathComponent != excludedURL?.lastPathComponent }
            .sorted { lhs, rhs in
                let leftDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rightDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return leftDate > rightDate
            }

        for file in candidates {
            let frames = replayFrames(from: file)
            if frames.count >= 3 {
                return .init(fileURL: file, frames: frames)
            }
        }

        return .init(fileURL: nil, frames: [])
    }

    private static func replayFrames(from fileURL: URL) -> [VisionHandTraceReplayFrame] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        var frames: [VisionHandTraceReplayFrame] = []
        var firstWallTime: TimeInterval?

        for line in text.split(separator: "\n") {
            guard let data = String(line).data(using: .utf8),
                  let record = try? decoder.decode(VisionHandTraceRecord.self, from: data),
                  record.kind == "handPose",
                  record.source != "Trace replay",
                  let rawPosition = record.rawPaddlePosition?.simdValue,
                  let rawOrientation = record.rawPaddleOrientation?.simdValue else {
                continue
            }

            let origin = firstWallTime ?? record.wallTime
            firstWallTime = origin
            let joints = Dictionary(uniqueKeysWithValues: (record.joints ?? []).map { ($0.name, $0.position.simdValue) })
            frames.append(.init(
                time: max(0, record.wallTime - origin),
                source: record.source ?? "Captured trace",
                sequence: record.sequence ?? UInt64(frames.count + 1),
                rawPaddlePosition: rawPosition,
                rawPaddleOrientation: rawOrientation,
                palmPosition: record.palmPosition?.simdValue ?? rawPosition,
                velocity: record.velocity?.simdValue ?? .zero,
                joints: joints,
                sideAxis: record.palmSideAxis?.simdValue,
                fingerAxis: record.palmFingerAxis?.simdValue,
                faceAxis: record.palmFaceAxis?.simdValue,
                faceNormal: record.paddleFaceNormal?.simdValue,
                normalContinuityDot: record.normalContinuityDot,
                handTracked: record.handTracked,
                handSampleTime: record.handSampleTime
            ))
        }

        return frames
    }
}
#endif
