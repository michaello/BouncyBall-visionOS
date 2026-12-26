#if os(watchOS)
import Observation
import WatchKit

@MainActor
@Observable
final class WatchControllerModel {
    private let transport = WatchConnectivityTransport()
    private let motionCapture = WatchMotionCapture()

    var transportState: WatchPaddleTransportState = .activating
    var isStreaming = false
    var status = "Activating"
    var lastCommandResult: BouncyPaddleCommandResult?
    var lastError: String?

    init() {
        transport.onStateChange = { [weak self] state in
            self?.applyTransportState(state)
        }
        transport.onMessage = { [weak self] message in
            self?.handle(message)
        }
        motionCapture.onMessage = { [weak self] message in
            guard let self else { return }
            if !self.transport.send(message), case .motionBatch = message {
                self.status = "iPhone unreachable"
            }
        }
        motionCapture.onFailure = { [weak self] reason in
            self?.lastError = reason
            self?.status = reason
            self?.isStreaming = false
        }
        transport.activate()
    }

    var isReachable: Bool {
        transport.isReachable
    }

    func startStreaming() {
        guard transport.isReachable else {
            status = "Open BouncyBall on iPhone"
            WKInterfaceDevice.current().play(.failure)
            return
        }
        guard motionCapture.start() != nil else { return }
        isStreaming = true
        status = "Streaming 50 Hz"
        WKInterfaceDevice.current().play(.start)
    }

    func stopStreaming(reason: BouncyPaddleStreamEndReason = .userStopped) {
        guard isStreaming || motionCapture.isRunning else { return }
        motionCapture.stop(reason: reason)
        isStreaming = false
        status = "Stopped"
        WKInterfaceDevice.current().play(.stop)
    }

    func send(_ event: BouncyPaddleControllerEvent) {
        let command = BouncyPaddleCommand(streamID: motionCapture.streamID, event: event)
        if !transport.send(.command(command)) {
            status = "Command not sent"
            WKInterfaceDevice.current().play(.failure)
        }
    }

    func handleLifecycle(_ phase: BouncyPaddleInputLifecyclePhase) {
        switch phase {
        case .active:
            transport.activate()
        case .inactive:
            stopStreaming(reason: .appInactive)
        case .background:
            stopStreaming(reason: .appInactive)
        }
    }

    private func applyTransportState(_ state: WatchPaddleTransportState) {
        transportState = state
        switch state {
        case .unavailable:
            status = "WatchConnectivity unavailable"
        case .activating:
            status = "Activating"
        case .active(let reachable):
            status = reachable ? (isStreaming ? "Streaming 50 Hz" : "Ready") : "Open BouncyBall on iPhone"
            if !reachable, isStreaming {
                stopStreaming(reason: .disconnected)
            }
        case .failed(let reason):
            lastError = reason
            status = reason
        }
    }

    private func handle(_ message: BouncyPaddleMessage) {
        switch message {
        case .commandResult(let result):
            lastCommandResult = result
            status = result.message ?? (result.applied ? "Command applied" : "Command rejected")
            WKInterfaceDevice.current().play(result.applied ? .success : .failure)
        case .hapticPulse(let pulse):
            WKInterfaceDevice.current().play(pulse.intensity >= 0.7 ? .click : .directionUp)
        case .handshake, .controllerState, .motionSample, .controllerEvent, .latencyProbe,
             .streamStarted, .motionBatch, .streamEnded, .command:
            break
        }
    }
}
#endif
