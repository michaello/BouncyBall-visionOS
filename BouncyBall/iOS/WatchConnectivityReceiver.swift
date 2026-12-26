#if os(iOS) && canImport(WatchConnectivity)
import Foundation
@preconcurrency import WatchConnectivity

enum WatchPaddleReceiverState: Equatable {
    case unavailable
    case activating
    case active(paired: Bool, installed: Bool, reachable: Bool)
    case inactive
    case failed(String)
}

final class WatchConnectivityReceiver: NSObject, WCSessionDelegate {
    private let session: WCSession?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var acceptsMessages = false

    var onStateChange: ((WatchPaddleReceiverState) -> Void)?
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
        acceptsMessages = true
        session.delegate = self
        switch session.activationState {
        case .notActivated, .inactive:
            publishState(.activating)
            session.activate()
        case .activated:
            publishCurrentState()
        @unknown default:
            publishState(.activating)
            session.activate()
        }
    }

    func setLifecycle(_ phase: BouncyPaddleInputLifecyclePhase) {
        switch phase {
        case .active:
            acceptsMessages = true
            activate()
        case .inactive, .background:
            acceptsMessages = false
            publishState(.inactive)
        }
    }

    @discardableResult
    func send(_ message: BouncyPaddleMessage) -> Bool {
        guard let session, session.activationState == .activated, session.isReachable else {
            publishCurrentState()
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
        publishCurrentState()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        publishState(.inactive)
    }

    func sessionDidDeactivate(_ session: WCSession) {
        acceptsMessages = false
        session.activate()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        publishCurrentState()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        publishCurrentState()
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        guard acceptsMessages else { return }
        do {
            let message = try decoder.decode(BouncyPaddleMessage.self, from: messageData)
            DispatchQueue.main.async { [weak self] in
                self?.onMessage?(message)
            }
        } catch {
            publishState(.failed("Decode failed: \(error.localizedDescription)"))
        }
    }

    private func publishCurrentState() {
        guard let session else {
            publishState(.unavailable)
            return
        }
        publishState(.active(
            paired: session.isPaired,
            installed: session.isWatchAppInstalled,
            reachable: session.activationState == .activated && session.isReachable
        ))
    }

    private func publishState(_ state: WatchPaddleReceiverState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }
}
#endif
