import Foundation
import Network
import os

final class BouncyPaddleClient {
    private let queue = DispatchQueue(label: "BouncyPaddleClient.Network")
    private var browser: NWBrowser?
    private var peer: BouncyPaddlePeerConnection?
    private var connectedEndpoint: NWEndpoint?
    private var latestBrowseResults: Set<NWBrowser.Result> = []
    private let receiverRole: BouncyPaddleRole
    private let receiverDeviceName: String

    var onStateChange: ((BouncyPaddleConnectionStatus) -> Void)?
    var onWarning: ((String) -> Void)?
    var onMessage: ((BouncyPaddleMessage) -> Void)?

    init(receiverRole: BouncyPaddleRole = .visionReceiver, deviceName: String = "Vision Pro") {
        self.receiverRole = receiverRole
        self.receiverDeviceName = deviceName
    }

    func startBrowsing() {
        disconnect()
        paddleNetworkLogger.info("client browsing \(BouncyPaddleProtocol.serviceType, privacy: .public)")
        print("[PhonePaddleNetwork] client browsing \(BouncyPaddleProtocol.serviceType)")
        let browser = NWBrowser(for: .bonjour(type: BouncyPaddleProtocol.serviceType, domain: nil), using: Self.makeParameters())
        browser.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                self?.onStateChange?(Self.status(from: state))
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, changes in
            guard let self else { return }
            self.latestBrowseResults = results
            for change in changes {
                if case .added(let result) = change {
                    paddleNetworkLogger.info("client found peer \(result.endpoint.debugDescription, privacy: .public)")
                    print("[PhonePaddleNetwork] client found peer \(result.endpoint.debugDescription)")
                    self.connect(to: result.endpoint)
                    return
                }
            }
            if self.connectedEndpoint == nil, let first = results.first {
                paddleNetworkLogger.info("client using first peer \(first.endpoint.debugDescription, privacy: .public)")
                print("[PhonePaddleNetwork] client using first peer \(first.endpoint.debugDescription)")
                self.connect(to: first.endpoint)
            }
        }
        browser.start(queue: queue)
        self.browser = browser
        onStateChange?(.browsing)
    }

    func disconnect() {
        peer?.cancel()
        peer = nil
        connectedEndpoint = nil
        latestBrowseResults = []
        browser?.cancel()
        browser = nil
    }

    func send(_ message: BouncyPaddleMessage) {
        peer?.send(message)
    }

    private func connect(to endpoint: NWEndpoint) {
        guard connectedEndpoint == nil else { return }
        paddleNetworkLogger.info("client connecting \(endpoint.debugDescription, privacy: .public)")
        print("[PhonePaddleNetwork] client connecting \(endpoint.debugDescription)")
        connectedEndpoint = endpoint
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(.connecting(endpoint.debugDescription))
        }
        let connection = NWConnection(to: endpoint, using: Self.makeParameters())
        let newPeer = BouncyPaddlePeerConnection(connection: connection, queue: queue)
        newPeer.onMessage = { [weak self] message in
            self?.onMessage?(message)
        }
        newPeer.onStateChange = { [weak self] status in
            guard let self else { return }
            switch status {
            case .connected:
                self.onStateChange?(status)
            case .failed(let reason), .waiting(let reason):
                self.onWarning?(reason)
                self.peer = nil
                self.connectedEndpoint = nil
                self.onStateChange?(self.browser == nil ? status : .browsing)
                self.queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.connectToFirstAvailablePeer()
                }
            case .disconnected:
                self.peer = nil
                self.connectedEndpoint = nil
                self.onStateChange?(self.browser == nil ? .disconnected : .browsing)
            default:
                self.onStateChange?(status)
            }
            if case .connected = status {
                self.sendHandshake()
            }
        }
        peer = newPeer
        newPeer.start()
    }

    private func connectToFirstAvailablePeer() {
        guard connectedEndpoint == nil, let endpoint = latestBrowseResults.first?.endpoint else { return }
        connect(to: endpoint)
    }

    private func sendHandshake() {
        send(.handshake(.init(
            role: receiverRole,
            deviceName: receiverDeviceName,
            sentTimestamp: Date().timeIntervalSinceReferenceDate,
            protocolVersion: BouncyPaddleProtocol.protocolVersion
        )))
    }

    private static func status(from state: NWBrowser.State) -> BouncyPaddleConnectionStatus {
        switch state {
        case .setup:
            .idle
        case .ready:
            .browsing
        case .failed(let error):
            .failed(error.localizedDescription)
        case .cancelled:
            .disconnected
        case .waiting(let error):
            .waiting(error.localizedDescription)
        @unknown default:
            .failed("Unknown browser state")
        }
    }

    private static func makeParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.allowLocalEndpointReuse = true
        return parameters
    }
}
