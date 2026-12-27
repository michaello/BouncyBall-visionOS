import Foundation
import Testing
@testable import BouncyBallCore

@Suite("Durable rally diagnostics")
struct SessionRecorderTests {
    private struct Line: Decodable {
        let v: Int
        let session: UUID
        let seq: Int
        let wall, uptime: Double
        let role, kind: String
        let values: [String: Double]
        let tags: [String: String]
        let metrics: [String: [String: Double]]?
    }

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func parts() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("rally-") && !$0.lastPathComponent.contains("notes") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func records() throws -> [Line] {
        try parts().flatMap { url in
            let data = try Data(contentsOf: url)
            #expect(data.last == 10)
            return try data.split(separator: 10).map { try JSONDecoder().decode(Line.self, from: $0) }
        }
    }

    @Test func earlyEventsAndRestart() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = SessionRecorder(directory: directory)
        first.event("entered", ["distance": 3], tags: ["mode": "bot"])
        first.sample("step_ms", 11)
        first.flush()
        first.start(role: "vision")
        first.start(role: "ignored")
        #expect(try records().map(\.kind) == ["session_start", "entered"])
        first.flush()
        let saved = try records()
        #expect(saved.map(\.seq) == [0,1,2])
        #expect(saved.allSatisfy { $0.role == "vision" && $0.v == 1 && $0.wall > 0 && $0.uptime > 0 })
        #expect(saved.first?.tags["model"]?.isEmpty == false)
        #expect(saved[1].values["distance"] == 3)
        #expect(saved[1].tags["mode"] == "bot")
        #expect(saved[2].metrics?["step_ms"]?["count"] == 1)
        #expect(saved[2].tags["thermal"] != nil)
        #expect((saved[2].values["memory_mib"] ?? 0) > 0)
        let restarted = SessionRecorder(directory: directory)
        restarted.start(role: "vision")
        let after = try records()
        #expect(Set(after.map(\.session)).count == 2)
        #expect(after.filter { $0.kind == "session_start" }.allSatisfy { $0.seq == 0 })
        #expect(after.filter { $0.kind == "entered" }.count == 1)
    }

    @Test func automaticWindows() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = SessionRecorder(directory: directory)
        recorder.start(role: "vision")
        for i in (1...100).reversed() { recorder.sample("frame_ms", Double(i)) }
        try await Task.sleep(for: .milliseconds(1350))
        let lines = try records()
        let values = lines.compactMap { $0.metrics?["frame_ms"] }
        let summary = try #require(values.first)
        #expect(summary == ["count":100, "min":1, "mean":50.5, "max":100, "p50":50, "p95":95, "p99":99])
        recorder.sample("frame_ms", 9)
        recorder.flush()
        #expect(try records().last?.metrics?["frame_ms"]?["mean"] == 9)
    }

    @Test func concurrentProducers() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = SessionRecorder(directory: directory)
        recorder.start(role: "phone")
        DispatchQueue.concurrentPerform(iterations: 10) { i in
            for _ in 0..<100 { recorder.sample("motion", Double(i)) }
            recorder.event("worker", ["index": Double(i)])
        }
        recorder.flush()
        let lines = try records()
        #expect(lines.map(\.seq) == Array(lines.indices))
        #expect(lines.filter { $0.kind == "worker" }.count == 10)
        #expect(lines.compactMap { $0.metrics?["motion"]?["count"] }.reduce(0,+) == 1000)
    }

    @Test func boundedAndInvalidInput() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = SessionRecorder(directory: directory)
        for _ in 0..<2050 { recorder.sample("valid", 4) }
        recorder.sample("invalid", .infinity)
        recorder.event("serve", ["valid": 9, "bad": .nan])
        recorder.start(role: "phone")
        recorder.flush()
        let lines = try records()
        #expect(lines[1].values == ["valid": 9])
        #expect(lines.last?.metrics?["valid"]?["count"] == 2048)
        #expect(lines.last?.metrics?["invalid"] == nil)
        #expect(lines.last?.values["dropped"] == 3)
    }

    @Test func rotation() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let keep = directory.appendingPathComponent("rally-archived-notes.jsonl")
        try Data("keep".utf8).write(to: keep)
        let recorder = SessionRecorder(directory: directory, partLimit: 1024, partCount: 3)
        recorder.start(role: "vision")
        for i in 1...60 { recorder.event("sample", ["index":Double(i)]) }
        recorder.flush()
        let files = try parts()
        #expect(files.count == 3)
        for file in files { #expect(try Data(contentsOf:file).count <= 1024) }
        let lines = try records()
        #expect((lines.first?.seq ?? 0) > 0)
        #expect(lines.last?.tags["model"] != nil)
        #expect(lines.last?.seq == 61)
        #expect(lines.last?.kind == "summary")
        #expect(try Data(contentsOf: keep) == Data("keep".utf8))
    }

    @Test func failedWriteThenRecovery() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("not a directory".utf8).write(to: directory)
        let recorder = SessionRecorder(directory: directory)
        recorder.start(role: "phone")
        recorder.event("first")
        recorder.flush()
        try FileManager.default.removeItem(at: directory)
        recorder.event("second")
        recorder.flush()
        let lines = try records()
        #expect(lines.map(\.kind) == ["session_start", "first", "summary", "second", "summary"])
        #expect((lines.last?.values["write_failures"] ?? 0) >= 1)
        #expect(lines.map(\.seq) == Array(lines.indices))
    }
}
