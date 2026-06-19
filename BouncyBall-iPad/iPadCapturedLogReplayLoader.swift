#if !os(visionOS)
import Foundation
import simd

extension iPadCapturedLogReplay {
    static func loadFrames() -> [iPadCapturedReplayFrame] {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = documents.appendingPathComponent("TrackingLogs", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let sortedURLs = urls
            .filter { $0.pathExtension == "jsonl" }
            .sorted { lhs, rhs in
                lhs.lastPathComponent < rhs.lastPathComponent
            }

        var corpus: [iPadCapturedReplayFrame] = []
        for url in sortedURLs {
            let frames = loadFrames(from: url)
            if frames.count >= 48 {
                corpus.append(contentsOf: stressWindow(from: frames))
            }
        }
        return corpus
    }

    private static func loadFrames(from url: URL) -> [iPadCapturedReplayFrame] {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        let logLabel = shortLogLabel(from: url)
        var bySequence: [UInt64: iPadCapturedReplayFrame] = [:]
        for line in text.split(separator: "\n") {
            guard let lineData = String(line).data(using: .utf8),
                  let record = try? decoder.decode(iPadCapturedLogRecord.self, from: lineData),
                  record.kind == "cameraFrame",
                  record.scenario == "Live camera",
                  record.source?.hasPrefix("Hand") == true,
                  let sequence = record.sequence,
                  let raw = record.rawPoint else { continue }

            let confidence = record.confidence ?? 0.5
            let originalSource = record.source ?? "Live"
            let velocity = SIMD2<Float>(
                record.velocity?.x ?? 0,
                record.velocity?.y ?? 0
            )
            bySequence[sequence] = iPadCapturedReplayFrame(
                rawPoint: SIMD3<Float>(raw.x, raw.y, raw.z),
                velocity: velocity,
                confidence: confidence,
                source: "ReplayCorpus",
                segment: replaySegment(source: originalSource, logLabel: logLabel)
            )
        }
        return bySequence.keys.sorted().compactMap { bySequence[$0] }
    }

    private static func replaySegment(source: String, logLabel: String) -> String {
        if source.contains("Body") {
            return "Legacy \(logLabel)"
        }
        if source.hasPrefix("Hand") {
            return "Hand \(logLabel)"
        }
        return "Log \(logLabel)"
    }

    private static func shortLogLabel(from url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let pieces = name.split(separator: "-")
        guard pieces.count >= 7 else { return "Log" }
        return "\(pieces[4])-\(pieces[5])"
    }

    private static func stressWindow(from frames: [iPadCapturedReplayFrame]) -> [iPadCapturedReplayFrame] {
        let windowSize = min(180, frames.count)
        guard frames.count > windowSize else { return frames }
        var bestStart = 0
        var bestScore: Float = -1
        for start in 0...(frames.count - windowSize) {
            var score: Float = 0
            for index in (start + 1)..<(start + windowSize) {
                let delta = frames[index].rawPoint - frames[index - 1].rawPoint
                score += min(length(delta), 1.0)
                if frames[index].confidence < 0.30 {
                    score += 0.12
                }
            }
            if score > bestScore {
                bestScore = score
                bestStart = start
            }
        }
        return Array(frames[bestStart..<(bestStart + windowSize)])
    }
}
#endif
