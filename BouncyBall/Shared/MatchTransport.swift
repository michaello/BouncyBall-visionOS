import Foundation
import Network

/// One ordered, bidirectional byte stream per match. The listener remains
/// advertised while a peer is connected so the same room can be rejoined.
@MainActor
final class MatchTransport {
    var received: ((Data) -> Void)?
    var connected: (() -> Void)?
    var disconnected: (() -> Void)?
    var report: ((String) -> Void)?
    var port: UInt16? { listener?.port?.rawValue }

    private let serviceType: String
    private let tls: (() -> NWProtocolTLS.Options)?
    private static let maxPayload = 1_048_576
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var peer: NWConnection?
    private var ready = false
    private var buffered = Data()
    private var pendingBytes = 0

    init(serviceType: String = "_bbmatch._tcp", tls: (() -> NWProtocolTLS.Options)? = nil) {
        self.serviceType = serviceType
        self.tls = tls
    }

    private func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: tls?(), tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    func host(name: String) throws {
        stop()
        let service = try NWListener(using: parameters())
        var advertisement = NWListener.Service(name: name, type: serviceType)
        advertisement.noAutoRename = true
        service.service = advertisement
        listener = service
        service.stateUpdateHandler = { [weak self, weak service] state in
            MainActor.assumeIsolated {
                guard let self, let service, self.listener === service else { return }
                switch state {
                case .ready: self.report?("Listening \(name) port \(self.port ?? 0)")
                case .waiting(let error): self.report?("Listener waiting \(error)")
                case .failed(let error):
                    self.stop()
                    self.report?("Listener failed \(error)")
                    self.disconnected?()
                default: break
                }
            }
        }
        service.newConnectionHandler = { [weak self, weak service] connection in
            MainActor.assumeIsolated {
                guard let self, let service, self.listener === service, self.peer == nil else {
                    connection.cancel()
                    return
                }
                self.attach(connection)
            }
        }
        service.start(queue: .main)
    }

    func join(name: String) {
        stop()
        let search = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: parameters())
        browser = search
        search.stateUpdateHandler = { [weak self, weak search] state in
            MainActor.assumeIsolated {
                guard let self, let search, self.browser === search else { return }
                switch state {
                case .ready: self.report?("Browsing for \(name)")
                case .waiting(let error): self.report?("Browser waiting \(error)")
                case .failed(let error):
                    self.stop()
                    self.report?("Discovery failed \(error)")
                    self.disconnected?()
                default: break
                }
            }
        }
        search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
            MainActor.assumeIsolated {
                guard let self, let search, self.browser === search else { return }
                for result in results {
                    guard case let .service(candidate, _, _, _) = result.endpoint, candidate == name else { continue }
                    self.browser = nil
                    search.cancel()
                    self.attach(NWConnection(to: result.endpoint, using: self.parameters()))
                    self.report?("Discovered \(name)")
                    break
                }
            }
        }
        search.start(queue: .main)
    }

    func join(host: String, port: UInt16) {
        stop()
        guard port != 0, let endpoint = NWEndpoint.Port(rawValue: port) else {
            report?("Invalid match port")
            return
        }
        attach(NWConnection(host: .init(host), port: endpoint, using: parameters()))
    }

    private func attach(_ connection: NWConnection) {
        peer = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            MainActor.assumeIsolated {
                guard let self, let connection, self.peer === connection else { return }
                switch state {
                case .ready:
                    guard !self.ready else { return }
                    self.ready = true
                    self.read(connection)
                    self.connected?()
                case .waiting(let error):
                    self.report?("Connection waiting \(error)")
                case .failed(let error):
                    self.close(connection, reason: "Connection failed \(error)")
                case .cancelled:
                    self.close(connection, reason: "Connection cancelled")
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func send(_ data: Data) {
        guard let peer, ready else { return }
        guard (1...Self.maxPayload).contains(data.count),
              pendingBytes + data.count <= 4 * Self.maxPayload else {
            close(peer, reason: "Match payload or queue limit exceeded")
            return
        }
        var length = UInt32(data.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        frame.append(data)
        let count = frame.count
        pendingBytes += count
        peer.send(content: frame, completion: .contentProcessed { [weak self, weak peer] error in
            MainActor.assumeIsolated {
                guard let self, let peer, self.peer === peer else { return }
                self.pendingBytes -= count
                if let error { self.close(peer, reason: "Send failed \(error)") }
            }
        })
    }

    private func read(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak connection] data, _, eof, error in
            MainActor.assumeIsolated {
                guard let self, let connection, self.peer === connection else { return }
                if let data { self.buffered.append(data) }
                while self.buffered.count >= 4 {
                    let size = self.buffered.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
                    guard (1...Self.maxPayload).contains(size) else {
                        self.close(connection, reason: "Invalid match frame")
                        return
                    }
                    guard self.buffered.count >= size + 4 else { break }
                    let payload = Data(self.buffered.dropFirst(4).prefix(size))
                    self.buffered.removeFirst(size + 4)
                    self.received?(payload)
                    guard self.peer === connection else { return }
                }
                if let error { self.close(connection, reason: "Receive failed \(error)") }
                else if eof { self.close(connection, reason: "Peer disconnected") }
                else { self.read(connection) }
            }
        }
    }

    private func clearPeer() {
        let previous = peer
        peer = nil
        ready = false
        pendingBytes = 0
        buffered.removeAll()
        previous?.cancel()
    }

    private func close(_ connection: NWConnection, reason: String) {
        guard peer === connection else { return }
        clearPeer()
        report?(reason)
        disconnected?()
    }

    func stop() {
        let previousListener = listener
        let previousBrowser = browser
        listener = nil
        browser = nil
        clearPeer()
        previousListener?.cancel()
        previousBrowser?.cancel()
    }
}
