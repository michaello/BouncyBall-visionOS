#if os(iOS) && canImport(WatchConnectivity)
import Foundation
import Observation

@MainActor
@Observable
final class WatchPaddleInputRelay {
    private let receiver: WatchConnectivityReceiver
    private var buffer = BouncyPaddleInputBuffer()
    private var stateMachine = BouncyPaddleInputStateMachine()
    private var processedCommandResults: [UUID: BouncyPaddleCommandResult] = [:]
    private var processedCommandOrder: [UUID] = []

    private(set) var receiverState: WatchPaddleReceiverState = .activating
    private(set) var inputState: BouncyPaddleInputState = .idle
    private(set) var latestFrame: BouncyPaddleInputFrame?
    private(set) var health: BouncyPaddleInputHealth = .unavailable
    private(set) var acceptedFrameCount: UInt64 = 0
    private(set) var rejectedFrameCount: UInt64 = 0
    private(set) var status = "Activating Apple Watch"

    var onFrame: ((BouncyPaddleInputFrame) -> Void)?
    var onCommand: ((BouncyPaddleCommand) -> BouncyPaddleCommandResult)?

    init(receiver: WatchConnectivityReceiver = WatchConnectivityReceiver()) {
        self.receiver = receiver
        receiver.onStateChange = { [weak self] state in
            self?.applyReceiverState(state)
        }
        receiver.onMessage = { [weak self] message in
            self?.handle(message)
        }
    }

    func start() {
        stateMachine.activate()
        inputState = stateMachine.state
        receiver.activate()
    }

    func handleLifecycle(_ phase: BouncyPaddleInputLifecyclePhase) {
        receiver.setLifecycle(phase)
        switch phase {
        case .active:
            if case .idle = stateMachine.state {
                stateMachine.activate()
            }
        case .inactive, .background:
            buffer.reset()
            stateMachine.disconnect(reason: phase.rawValue)
            latestFrame = nil
            health = .unavailable
            inputState = stateMachine.state
            status = "Apple Watch paused"
        }
    }

    func update(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        health = buffer.health(at: now)
        stateMachine.updateHealth(health)
        inputState = stateMachine.state
        if let age = health.ageMilliseconds {
            switch health {
            case .live:
                status = "Apple Watch live \(Int(age)) ms"
            case .delayed:
                status = "Apple Watch delayed \(Int(age)) ms"
            case .frozen:
                status = "Apple Watch frozen \(Int(age)) ms"
            case .stale:
                status = "Apple Watch stale \(Int(age)) ms"
            case .unavailable:
                status = "Waiting for Apple Watch"
            }
        }
    }

    func predictedFrame(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> BouncyPaddleInputFrame? {
        buffer.predictedLatestFrame(at: now)
    }

    @discardableResult
    func calibrateLatest(
        commandID: UUID? = nil,
        handedness: String? = nil
    ) -> BouncyPaddleCommandResult {
        let id = commandID ?? UUID()
        guard let latestFrame else {
            let result = BouncyPaddleCommandResult(
                commandID: id,
                streamID: buffer.streamID,
                applied: false,
                message: "Waiting for watch motion"
            )
            receiver.send(.commandResult(result))
            return result
        }
        let applied = stateMachine.calibrate(using: latestFrame, handedness: handedness)
        inputState = stateMachine.state
        let result = BouncyPaddleCommandResult(
            commandID: id,
            streamID: latestFrame.streamID,
            applied: applied,
            message: applied ? "Apple Watch calibrated" : "Calibration rejected"
        )
        receiver.send(.commandResult(result))
        return result
    }

    func sendHaptic(intensity: Float) {
        receiver.send(.hapticPulse(.init(intensity: max(0, min(intensity, 1)))))
    }

    private func handle(_ message: BouncyPaddleMessage) {
        switch message {
        case .streamStarted(let descriptor):
            guard descriptor.source == .appleWatchMotion,
                  stateMachine.beginStream(descriptor) else {
                stateMachine.disconnect(reason: "Invalid watch stream")
                inputState = stateMachine.state
                status = "Watch stream rejected"
                return
            }
            buffer.begin(descriptor)
            latestFrame = nil
            acceptedFrameCount = 0
            rejectedFrameCount = 0
            inputState = stateMachine.state
            status = "Hold neutral and calibrate"
        case .motionBatch(let batch):
            receive(batch)
        case .streamEnded(let end):
            buffer.reset()
            stateMachine.endStream(end)
            latestFrame = nil
            health = .unavailable
            inputState = stateMachine.state
            status = "Watch stream ended"
        case .command(let command):
            handle(command)
        case .handshake, .controllerState, .motionSample, .controllerEvent, .latencyProbe,
             .hapticPulse, .commandResult:
            break
        }
    }

    private func receive(_ batch: BouncyPaddleMotionBatch) {
        guard batch.streamID == buffer.streamID else {
            rejectedFrameCount += UInt64(batch.frames.count)
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        for var frame in batch.frames {
            guard frame.streamID == batch.streamID else {
                rejectedFrameCount += 1
                continue
            }
            frame.relayTimestamp = now
            let validation = buffer.append(frame, arrivalTimestamp: now)
            switch validation {
            case .accepted, .acceptedNewStream:
                acceptedFrameCount += 1
                latestFrame = frame
                onFrame?(frame)
            case .rejectedInvalidValues, .rejectedStreamMismatch, .rejectedSourceMismatch,
                 .rejectedDuplicate, .rejectedOutOfOrder:
                rejectedFrameCount += 1
            }
        }
        update(now: now)
    }

    private func handle(_ command: BouncyPaddleCommand) {
        if let previous = processedCommandResults[command.id] {
            receiver.send(.commandResult(previous))
            return
        }

        let result: BouncyPaddleCommandResult
        if command.event == .calibrate {
            result = calibrateLatest(commandID: command.id)
        } else if let onCommand {
            result = onCommand(command)
            receiver.send(.commandResult(result))
        } else {
            result = BouncyPaddleCommandResult(
                commandID: command.id,
                streamID: buffer.streamID,
                applied: false,
                message: "Host command handler unavailable"
            )
            receiver.send(.commandResult(result))
        }
        remember(result)
    }

    private func remember(_ result: BouncyPaddleCommandResult) {
        processedCommandResults[result.commandID] = result
        processedCommandOrder.append(result.commandID)
        while processedCommandOrder.count > 32 {
            let removed = processedCommandOrder.removeFirst()
            processedCommandResults.removeValue(forKey: removed)
        }
    }

    private func applyReceiverState(_ state: WatchPaddleReceiverState) {
        receiverState = state
        switch state {
        case .unavailable:
            status = "WatchConnectivity unavailable"
        case .activating:
            status = "Activating Apple Watch"
        case .active(let paired, let installed, let reachable):
            if !paired {
                status = "No paired Apple Watch"
            } else if !installed {
                status = "Install the BouncyBall Watch app"
            } else if !reachable {
                status = "Open BouncyBall on Apple Watch"
            } else if buffer.latestFrame == nil {
                status = "Apple Watch connected"
            }
        case .inactive:
            status = "Apple Watch inactive"
        case .failed(let reason):
            status = reason
        }
    }
}
#endif
