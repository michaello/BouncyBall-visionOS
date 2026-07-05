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
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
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
                DispatchQueue.main.async {
                    self.onStateChange?(Self.status(from: state))
                }
            }
            listener.start(queue: queue)
            self.listener = listener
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
        paddleNetworkLogger.info("server accepted peer \(connection.endpoint.debugDescription, privacy: .public)")
        PaddleControllerDebugLog.append("server accepted peer \(connection.endpoint.debugDescription)")
        peer?.cancel()
        let acceptedPeer = BouncyPaddlePeerConnection(connection: connection, queue: queue)
        acceptedPeer.onMessage = { [weak self] message in
            self?.onMessage?(message)
        }
        acceptedPeer.onStateChange = { [weak self] status in
            guard let self else { return }
            switch status {
            case .connected:
                self.onStateChange?(status)
            case .failed(let reason), .waiting(let reason):
                if self.peer === acceptedPeer {
                    self.peer = nil
                }
                if self.listenerIsReady {
                    PaddleControllerDebugLog.append("peer dropped while listener ready \(reason)")
                    self.onStateChange?(.listening)
                } else {
                    self.onWarning?(reason)
                    self.onStateChange?(status)
                }
            case .disconnected:
                if self.peer === acceptedPeer {
                    self.peer = nil
                }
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
