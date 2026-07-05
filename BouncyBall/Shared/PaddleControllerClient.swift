import Foundation
import Network
import os

final class BouncyPaddleClient {
    private let queue = DispatchQueue(label: "BouncyPaddleClient.Network")
    private var browser: NWBrowser?
    private var peer: BouncyPaddlePeerConnection?
    private var connectedEndpoint: NWEndpoint?
    private var connectedEndpointDescription: String?
    private var connectionAttemptID: UInt64 = 0
    private var peerIsReady = false
    private var latestBrowseResults: Set<NWBrowser.Result> = []
    private var suppressedEndpointDescriptions: [String: TimeInterval] = [:]
    private let endpointSuppressionDuration: TimeInterval = 18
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
        PaddleControllerDebugLog.append("client browsing \(BouncyPaddleProtocol.serviceType)")
        let browser = NWBrowser(for: .bonjour(type: BouncyPaddleProtocol.serviceType, domain: nil), using: Self.makeParameters())
        browser.stateUpdateHandler = { [weak self] state in
            PaddleControllerDebugLog.append("browser state \(Self.status(from: state).label)")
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
                    PaddleControllerDebugLog.append("client found peer \(result.endpoint.debugDescription)")
                    guard !self.isEndpointSuppressed(result.endpoint.debugDescription) else {
                        PaddleControllerDebugLog.append("client ignoring suppressed peer \(result.endpoint.debugDescription)")
                        continue
                    }
                    if self.connectedEndpoint == nil {
                        self.connect(to: result.endpoint)
                    } else if !self.peerIsReady,
                              self.connectedEndpointDescription != result.endpoint.debugDescription {
                        self.replaceStalePeer(with: result.endpoint, reason: "new browse result")
                    }
                    return
                }
            }
            if self.connectedEndpoint == nil, let first = self.firstAvailableBrowseResult() {
                paddleNetworkLogger.info("client using first peer \(first.endpoint.debugDescription, privacy: .public)")
                PaddleControllerDebugLog.append("client using first peer \(first.endpoint.debugDescription)")
                self.connect(to: first.endpoint)
            }
        }
        browser.start(queue: queue)
        self.browser = browser
        onStateChange?(.browsing)
    }

    func disconnect() {
        if browser != nil || peer != nil {
            PaddleControllerDebugLog.append("client disconnect")
        }
        peer?.cancel()
        peer = nil
        connectedEndpoint = nil
        connectedEndpointDescription = nil
        peerIsReady = false
        connectionAttemptID += 1
        latestBrowseResults = []
        suppressedEndpointDescriptions = [:]
        browser?.cancel()
        browser = nil
    }

    func send(_ message: BouncyPaddleMessage) {
        peer?.send(message)
    }

    private func connect(to endpoint: NWEndpoint) {
        guard connectedEndpoint == nil else { return }
        guard !isEndpointSuppressed(endpoint.debugDescription) else {
            PaddleControllerDebugLog.append("client skipped suppressed peer \(endpoint.debugDescription)")
            return
        }
        paddleNetworkLogger.info("client connecting \(endpoint.debugDescription, privacy: .public)")
        PaddleControllerDebugLog.append("client connecting \(endpoint.debugDescription)")
        connectedEndpoint = endpoint
        connectedEndpointDescription = endpoint.debugDescription
        peerIsReady = false
        connectionAttemptID += 1
        let attemptID = connectionAttemptID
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
            guard self.peer === newPeer else {
                PaddleControllerDebugLog.append("client ignored stale peer state \(status.label)")
                return
            }
            switch status {
            case .connected:
                self.peerIsReady = true
                self.onStateChange?(status)
            case .failed(let reason), .waiting(let reason):
                self.peerIsReady = false
                self.onWarning?(reason)
                if !self.peerIsReady, let description = self.connectedEndpointDescription {
                    self.suppressEndpoint(description, reason: status.label)
                }
                self.peer = nil
                self.connectedEndpoint = nil
                self.connectedEndpointDescription = nil
                self.onStateChange?(self.browser == nil ? status : .browsing)
                self.queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.connectToFirstAvailablePeer()
                }
            case .disconnected:
                if !self.peerIsReady, let description = self.connectedEndpointDescription {
                    self.suppressEndpoint(description, reason: "disconnected before ready")
                }
                self.peerIsReady = false
                self.peer = nil
                self.connectedEndpoint = nil
                self.connectedEndpointDescription = nil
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
        queue.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self,
                  self.connectionAttemptID == attemptID,
                  !self.peerIsReady,
                  self.connectedEndpointDescription == endpoint.debugDescription else { return }
            PaddleControllerDebugLog.append("client connection timeout \(endpoint.debugDescription)")
            self.suppressEndpoint(endpoint.debugDescription, reason: "connection timeout")
            self.peer?.cancel()
            self.peer = nil
            self.connectedEndpoint = nil
            self.connectedEndpointDescription = nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onStateChange?(self.browser == nil ? .disconnected : .browsing)
            }
            self.connectToFirstAvailablePeer(excluding: endpoint.debugDescription)
        }
    }

    private func replaceStalePeer(with endpoint: NWEndpoint, reason: String) {
        PaddleControllerDebugLog.append("client replacing stale peer \(connectedEndpointDescription ?? "none") with \(endpoint.debugDescription) reason=\(reason)")
        peer?.cancel()
        peer = nil
        connectedEndpoint = nil
        connectedEndpointDescription = nil
        peerIsReady = false
        connect(to: endpoint)
    }

    private func connectToFirstAvailablePeer(excluding excludedEndpointDescription: String? = nil) {
        guard connectedEndpoint == nil else { return }
        let preferred = latestBrowseResults.first { result in
            let description = result.endpoint.debugDescription
            return description != excludedEndpointDescription && !isEndpointSuppressed(description)
        } ?? firstAvailableBrowseResult()
        guard let endpoint = preferred?.endpoint else { return }
        connect(to: endpoint)
    }

    private func firstAvailableBrowseResult() -> NWBrowser.Result? {
        latestBrowseResults.first { result in
            !isEndpointSuppressed(result.endpoint.debugDescription)
        }
    }

    private func suppressEndpoint(_ description: String, reason: String) {
        suppressedEndpointDescriptions[description] = Date().timeIntervalSinceReferenceDate + endpointSuppressionDuration
        PaddleControllerDebugLog.append("client suppressed peer \(description) reason=\(reason)")
    }

    private func isEndpointSuppressed(_ description: String) -> Bool {
        guard let expiresAt = suppressedEndpointDescriptions[description] else { return false }
        if Date().timeIntervalSinceReferenceDate < expiresAt {
            return true
        }
        suppressedEndpointDescriptions.removeValue(forKey: description)
        return false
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
