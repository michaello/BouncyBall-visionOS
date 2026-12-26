#if os(watchOS)
import Foundation
import WatchConnectivity

enum WatchPaddleTransportState: Equatable {
    case unavailable
    case activating
    case active(reachable: Bool)
    case failed(String)
}

final class WatchConnectivityTransport: NSObject, WCSessionDelegate {
    private let session: WCSession?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    var onStateChange: ((WatchPaddleTransportState) -> Void)?
    var onMessage: ((BouncyPaddleMessage) -> Void)?

    override init() {
        session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    var isReachable: Bool {
        session?.activationState == .activated && session?.isReachable == true
    }

    func activate() {
        guard let session else {
            publishState(.unavailable)
            return
        }
        session.delegate = self
        switch session.activationState {
        case .notActivated, .inactive:
            publishState(.activating)
            session.activate()
        case .activated:
            publishState(.active(reachable: session.isReachable))
        @unknown default:
            publishState(.activating)
            session.activate()
        }
    }

    @discardableResult
    func send(_ message: BouncyPaddleMessage) -> Bool {
        guard let session, session.activationState == .activated, session.isReachable else {
            publishState(.active(reachable: false))
            return false
        }
        do {
            let data = try encoder.encode(message)
            session.sendMessageData(data, replyHandler: nil) { [weak self] error in
                self?.publishState(.failed(error.localizedDescription))
            }
            return true
        } catch {
            publishState(.failed(error.localizedDescription))
            return false
        }
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            publishState(.failed(error.localizedDescription))
            return
        }
        publishState(.active(reachable: activationState == .activated && session.isReachable))
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        publishState(.active(reachable: session.activationState == .activated && session.isReachable))
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        do {
            let message = try decoder.decode(BouncyPaddleMessage.self, from: messageData)
            DispatchQueue.main.async { [weak self] in
                self?.onMessage?(message)
            }
        } catch {
            publishState(.failed("Decode failed: \(error.localizedDescription)"))
        }
    }

    private func publishState(_ state: WatchPaddleTransportState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }
}
#endif
