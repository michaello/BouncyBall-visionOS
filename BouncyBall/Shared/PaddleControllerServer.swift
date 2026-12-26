import Foundation
import Network
import os

final class BouncyPaddleServer {
    private let serviceName: String
    private let queue = DispatchQueue(label: "BouncyPaddleServer.Network")
    private var listener: NWListener?
    private var peer: BouncyPaddlePeerConnection?
    private var listenerIsReady = false

    var onStateChange: ((BouncyPaddleConnectionStatus) -> Void)?
    var onWarning: ((String) -> Void)?
    var onMessage: ((BouncyPaddleMessage) -> Void)?

    init(serviceName: String) {
        self.serviceName = serviceName
    }

    func start() {
        if listener != nil {
            PaddleControllerDebugLog.append("server start ignored because listener already exists ready=\(listenerIsReady)")
            onStateChange?(listenerIsReady ? .listening : .idle)
            return
        }
        stop()
        paddleNetworkLogger.info("server starting \(self.serviceName, privacy: .public)")
        PaddleControllerDebugLog.append("server starting \(serviceName)")

        do {
            let listener = try NWListener(using: Self.makeParameters())
            listener.service = NWListener.Service(name: serviceName, type: BouncyPaddleProtocol.serviceType)
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, let listener, self.listener === listener else {
                    connection.cancel()
                    return
                }
                self.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    self.listenerIsReady = true
                case .failed, .cancelled:
                    self.listenerIsReady = false
                    self.peer?.cancel()
                    self.peer = nil
                default:
                    break
                }
                PaddleControllerDebugLog.append("listener state \(Self.status(from: state).label)")
                self.onStateChange?(Self.status(from: state))
            }
            self.listener = listener
            // Own listener and peer selection on the same queue as start/stop.
            listener.start(queue: .main)
        } catch {
            onStateChange?(.failed(error.localizedDescription))
        }
    }

    func stop() {
        if listener != nil || peer != nil {
            PaddleControllerDebugLog.append("server stopping")
        }
        peer?.cancel()
        peer = nil
        listener?.cancel()
        listener = nil
        listenerIsReady = false
    }

    func send(_ message: BouncyPaddleMessage) {
        peer?.send(message)
    }

    private func accept(_ connection: NWConnection) {
        // Bonjour can race Wi-Fi and peer-to-peer paths to the same phone.
        // A losing connection must never evict the active paddle receiver.
        guard peer == nil else {
            PaddleControllerDebugLog.append("ignored additional paddle connection")
            connection.cancel()
            return
        }
        paddleNetworkLogger.info("server accepted peer \(connection.endpoint.debugDescription, privacy: .public)")
        PaddleControllerDebugLog.append("server accepted peer \(connection.endpoint.debugDescription)")
        let acceptedPeer = BouncyPaddlePeerConnection(connection: connection, queue: queue)
        acceptedPeer.onMessage = { [weak self, weak acceptedPeer] message in
            guard let self, let acceptedPeer, self.peer === acceptedPeer else { return }
            self.onMessage?(message)
        }
        acceptedPeer.onStateChange = { [weak self, weak acceptedPeer] status in
            guard let self, let acceptedPeer, self.peer === acceptedPeer else { return }
            switch status {
            case .connected:
                self.onStateChange?(status)
            case .failed(let reason), .waiting(let reason):
                self.peer = nil
                acceptedPeer.cancel()
                if self.listenerIsReady {
                    PaddleControllerDebugLog.append("peer dropped while listener ready \(reason)")
                    self.onStateChange?(.listening)
                } else {
                    self.onWarning?(reason)
                    self.onStateChange?(status)
                }
            case .disconnected:
                self.peer = nil
                acceptedPeer.cancel()
                self.onStateChange?(self.listenerIsReady ? .listening : .disconnected)
            default:
                self.onStateChange?(status)
            }
        }
        peer = acceptedPeer
        acceptedPeer.start()
    }

    private static func status(from state: NWListener.State) -> BouncyPaddleConnectionStatus {
        switch state {
        case .setup:
            .idle
        case .waiting(let error):
            .waiting(error.localizedDescription)
        case .ready:
            .listening
        case .failed(let error):
            .failed(error.localizedDescription)
        case .cancelled:
            .disconnected
        @unknown default:
            .failed("Unknown listener state")
        }
    }

    private static func makeParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.allowLocalEndpointReuse = true
        return parameters
    }
}
