import Foundation
import Network
import os
#if os(iOS) && canImport(BouncyBallCore) && !targetEnvironment(macCatalyst)
import BouncyBallCore
#endif

private nonisolated func transportMetric(_ key: String, _ value: Double = 1) {
    #if os(iOS) && canImport(BouncyBallCore) && !targetEnvironment(macCatalyst)
    SessionRecorder.shared.sample(key, value)
    #endif
}

let paddleNetworkLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
    category: "PhonePaddleNetwork"
)

enum PaddleControllerDebugLog {
    private static let queue = DispatchQueue(label: "BouncyPaddleDebugLog.File")
    private static let maxBytes: UInt64 = 2_000_000

    static var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("BouncyPaddleNetwork.log")
    }

    static func append(_ message: String) {
        print("[PhonePaddleNetwork] \(message)")
        queue.async {
            guard let fileURL else { return }
            let timestamp = String(format: "%.3f", Date().timeIntervalSinceReferenceDate)
            let line = "\(timestamp) \(message)\n"
            let fileManager = FileManager.default
            do {
                try fileManager.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if let size = try? fileManager
                    .attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber,
                   size.uint64Value > maxBytes {
                    try Data().write(to: fileURL, options: .atomic)
                }
                if !fileManager.fileExists(atPath: fileURL.path) {
                    fileManager.createFile(atPath: fileURL.path, contents: nil)
                }
                let handle = try FileHandle(forWritingTo: fileURL)
                try handle.seekToEnd()
                handle.write(Data(line.utf8))
                try handle.close()
            } catch {
                print("[PhonePaddleNetwork] file log failed \(error.localizedDescription)")
            }
        }
    }
}

final class BouncyPaddlePeerConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private var isReady = false
    private var pendingSends = 0
    private var droppedMotionSamples: UInt64 = 0

    var onMessage: ((BouncyPaddleMessage) -> Void)?
    var onStateChange: ((BouncyPaddleConnectionStatus) -> Void)?

    init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            let status = Self.status(from: state, endpoint: self.connection.endpoint)
            if case .ready = state {
                self.isReady = true
            } else {
                self.isReady = false
            }
            if case .failed = state {
                self.pendingSends = 0
            }
            if case .cancelled = state {
                self.pendingSends = 0
            }
            paddleNetworkLogger.info("peer state \(status.label, privacy: .public)")
            PaddleControllerDebugLog.append("peer state \(status.label)")
            DispatchQueue.main.async {
                self.onStateChange?(status)
            }
            if case .ready = state {
                self.receiveNextMessage()
            }
        }
        connection.start(queue: queue)
    }

    func send(_ message: BouncyPaddleMessage) {
        let isMotion = Self.isMotionSample(message)
        guard isReady else {
            transportMetric("transport.not_ready")
            if !isMotion {
                PaddleControllerDebugLog.append("drop \(Self.messageName(message)) because peer is not ready")
            }
            return
        }
        if isMotion, pendingSends > 8 {
            transportMetric("transport.motion_backlog_drop")
            droppedMotionSamples += 1
            if droppedMotionSamples == 1 || droppedMotionSamples.isMultiple(of: 60) {
                PaddleControllerDebugLog.append("drop motion sample backlog=\(pendingSends) totalDropped=\(droppedMotionSamples)")
            }
            return
        }

        do {
            let data = try JSONEncoder().encode(message)
            var byteCount = UInt32(data.count).bigEndian
            let header = Data(bytes: &byteCount, count: MemoryLayout<UInt32>.size)
            pendingSends += 1
            transportMetric("transport.pending", Double(pendingSends))
            let bytes = header.count + data.count
            let started = ProcessInfo.processInfo.systemUptime
            connection.send(content: header + data, contentContext: .defaultStream, isComplete: false, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                self.pendingSends = max(0, self.pendingSends - 1)
                guard let error else {
                    // Local transport completion only. Remote response time is measured by probes.
                    transportMetric("transport.send_ms", (ProcessInfo.processInfo.systemUptime - started) * 1000)
                    transportMetric("transport.bytes", Double(bytes))
                    if isMotion { transportMetric("transport.motion_written") }
                    return
                }
                transportMetric("transport.send_error")
                PaddleControllerDebugLog.append("send \(Self.messageName(message)) failed \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.onStateChange?(.failed(error.localizedDescription))
                }
            })
        } catch {
            transportMetric("transport.encode_error")
            PaddleControllerDebugLog.append("encode \(Self.messageName(message)) failed \(error.localizedDescription)")
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?(.failed(error.localizedDescription))
            }
        }
    }

    func cancel() {
        connection.cancel()
    }

    private func receiveNextMessage() {
        receiveExactLength(MemoryLayout<UInt32>.size) { [weak self] header, error in
            guard let self else { return }
            if let error {
                PaddleControllerDebugLog.append("receive header failed \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.onStateChange?(.failed(error.localizedDescription))
                }
                return
            }

            guard let header, header.count == MemoryLayout<UInt32>.size else {
                PaddleControllerDebugLog.append("receive header disconnected")
                DispatchQueue.main.async {
                    self.onStateChange?(.disconnected)
                }
                return
            }

            let byteCount = header.reduce(UInt32(0)) { partial, byte in
                (partial << 8) | UInt32(byte)
            }
            guard byteCount > 0, byteCount <= 128_000 else {
                PaddleControllerDebugLog.append("receive invalid message length \(byteCount)")
                DispatchQueue.main.async {
                    self.onStateChange?(.failed("Invalid message length"))
                }
                return
            }

            self.receiveExactLength(Int(byteCount)) { [weak self] data, error in
                guard let self else { return }
                if let error {
                    PaddleControllerDebugLog.append("receive body failed \(error.localizedDescription)")
                    DispatchQueue.main.async {
                        self.onStateChange?(.failed(error.localizedDescription))
                    }
                    return
                }

                guard let data, !data.isEmpty else {
                    PaddleControllerDebugLog.append("receive body disconnected")
                    DispatchQueue.main.async {
                        self.onStateChange?(.disconnected)
                    }
                    return
                }

                DispatchQueue.main.async {
                    do {
                        let message = try JSONDecoder().decode(BouncyPaddleMessage.self, from: data)
                        self.onMessage?(message)
                    } catch {
                        PaddleControllerDebugLog.append("decode message failed \(error.localizedDescription)")
                        self.onStateChange?(.failed(error.localizedDescription))
                    }
                }

                self.receiveNextMessage()
            }
        }
    }

    private func receiveExactLength(_ length: Int, completion: @escaping (Data?, NWError?) -> Void) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { data, _, isComplete, error in
            if let error {
                completion(nil, error)
                return
            }
            if isComplete && (data == nil || data?.isEmpty == true) {
                completion(nil, nil)
                return
            }
            completion(data, nil)
        }
    }

    private static func isMotionSample(_ message: BouncyPaddleMessage) -> Bool {
        switch message {
        case .motionSample, .motionBatch:
            return true
        default:
            return false
        }
    }

    private static func messageName(_ message: BouncyPaddleMessage) -> String {
        switch message {
        case .handshake:
            "handshake"
        case .controllerState:
            "controllerState"
        case .motionSample:
            "motionSample"
        case .controllerEvent(let event):
            "controllerEvent.\(event.rawValue)"
        case .latencyProbe:
            "latencyProbe"
        case .hapticPulse:
            "hapticPulse"
        case .streamStarted:
            "streamStarted"
        case .motionBatch:
            "motionBatch"
        case .streamEnded:
            "streamEnded"
        case .command(let command):
            "command.\(command.event.rawValue)"
        case .commandResult:
            "commandResult"
        }
    }

    private static func status(from state: NWConnection.State, endpoint: NWEndpoint) -> BouncyPaddleConnectionStatus {
        switch state {
        case .setup:
            return .idle
        case .waiting(let error):
            return .waiting(error.localizedDescription)
        case .preparing:
            return .connecting(endpoint.debugDescription)
        case .ready:
            return .connected(endpoint.debugDescription)
        case .failed(let error):
            let reason = error.localizedDescription
            if reason.contains("Connection reset by peer") || reason.contains("DefunctConnection") {
                return .disconnected
            } else {
                return .failed(reason)
            }
        case .cancelled:
            return .disconnected
        @unknown default:
            return .failed("Unknown connection state")
        }
    }
}
