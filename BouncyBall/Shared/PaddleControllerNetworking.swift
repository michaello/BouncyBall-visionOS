import Foundation
import Network
import os

let paddleNetworkLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.MP.BouncyBall",
    category: "PhonePaddleNetwork"
)

final class BouncyPaddlePeerConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue

    var onMessage: ((BouncyPaddleMessage) -> Void)?
    var onStateChange: ((BouncyPaddleConnectionStatus) -> Void)?

    init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            paddleNetworkLogger.info("peer state \(Self.status(from: state, endpoint: self.connection.endpoint).label, privacy: .public)")
            print("[PhonePaddleNetwork] peer state \(Self.status(from: state, endpoint: self.connection.endpoint).label)")
            DispatchQueue.main.async {
                self.onStateChange?(Self.status(from: state, endpoint: self.connection.endpoint))
            }
            if case .ready = state {
                self.receiveNextMessage()
            }
        }
        connection.start(queue: queue)
    }

    func send(_ message: BouncyPaddleMessage) {
        do {
            let data = try JSONEncoder().encode(message)
            var byteCount = UInt32(data.count).bigEndian
            let header = Data(bytes: &byteCount, count: MemoryLayout<UInt32>.size)
            connection.send(content: header + data, contentContext: .defaultStream, isComplete: false, completion: .contentProcessed { [weak self] error in
                guard let error else { return }
                DispatchQueue.main.async {
                    self?.onStateChange?(.failed(error.localizedDescription))
                }
            })
        } catch {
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
                DispatchQueue.main.async {
                    self.onStateChange?(.failed(error.localizedDescription))
                }
                return
            }

            guard let header, header.count == MemoryLayout<UInt32>.size else {
                DispatchQueue.main.async {
                    self.onStateChange?(.disconnected)
                }
                return
            }

            let byteCount = header.reduce(UInt32(0)) { partial, byte in
                (partial << 8) | UInt32(byte)
            }
            guard byteCount > 0, byteCount <= 128_000 else {
                DispatchQueue.main.async {
                    self.onStateChange?(.failed("Invalid message length"))
                }
                return
            }

            self.receiveExactLength(Int(byteCount)) { [weak self] data, error in
                guard let self else { return }
                if let error {
                    DispatchQueue.main.async {
                        self.onStateChange?(.failed(error.localizedDescription))
                    }
                    return
                }

                guard let data, !data.isEmpty else {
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
