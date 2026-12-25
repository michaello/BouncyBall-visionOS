#if os(iOS)
import BouncyBallCore
import CoreMotion
import Foundation
import RealityKit
import SwiftUI
import TableTennisPresentation

struct TouchOpponent: View {
    let onExit: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var player = TouchPlayer()
    @FocusState private var editingRoom: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.20), .black],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                RealityView { content in
                    content.camera = .virtual
                    player.configureCamera(geometry.size)
                    content.add(player.camera)
                    content.add(player.scene.rootEntity)
                }
                .onChange(of: geometry.size) { _, size in player.configureCamera(size) }
                .contentShape(Rectangle())
                .gesture(stroke(in: geometry.size))
                .onTapGesture { editingRoom = false }
                VStack {
                    header
                    Spacer(minLength: 4)
                    footer
                }
                .padding(geometry.size.width < 600 ? 12 : 20)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                player.present()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { player.disconnect() }
        }
        .onDisappear { player.disconnect() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: onExit) { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                .accessibilityLabel("Back")
                .accessibilityIdentifier("match.back")
            Spacer(minLength: 0)
            score("Host", player.left, serving: !player.youServe)
            Text("·").foregroundStyle(.secondary)
            score("You", player.right, serving: player.youServe)
            Spacer(minLength: 0)
            if player.live || player.searching {
                Button { player.disconnect() } label: {
                    Image(systemName: "wifi.slash").frame(width: 32, height: 32)
                }
                .accessibilityLabel("Disconnect")
                .accessibilityIdentifier("match.disconnect")
            } else {
                Image(systemName: "person.2").frame(width: 32, height: 32).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .padding(10)
        .frame(maxWidth: 680)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func score(_ title: String, _ value: Int, serving: Bool) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 5) {
                if serving && player.live {
                    Circle().fill(.orange).frame(width: 6, height: 6)
                }
                Text(title).font(.caption.weight(.medium))
            }
            Text("\(value)").font(.title2.bold().monospacedDigit())
        }
        .frame(minWidth: 54)
        .accessibilityElement(children: .combine)
        .accessibilityValue(serving && player.live ? "Serving" : "")
    }

    private var footer: some View {
        VStack(spacing: 12) {
            Text(player.status)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("match.status")
            if player.live {
                HStack(spacing: 12) {
                    Menu {
                        ForEach(TouchStroke.allCases) { option in
                            Button { player.select(option) } label: {
                                if option == player.mode {
                                    Label(option.rawValue.capitalized, systemImage: "checkmark")
                                } else {
                                    Text(option.rawValue.capitalized)
                                }
                            }
                        }
                    } label: {
                        Label(player.mode.rawValue.capitalized, systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("match.mode")
                    Button {
                        player.attempt(horizontal: player.aim, vertical: 0, speed: 0.5, source: "button")
                    } label: {
                        Text("Return").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.mint)
                    .foregroundStyle(.black)
                    .accessibilityIdentifier("match.return")
                    .disabled(player.finished)
                }
                .controlSize(.large)
            } else if player.searching {
                ProgressView()
            } else {
                HStack(spacing: 10) {
                    TextField("Room name", text: $player.room)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .textFieldStyle(.roundedBorder)
                        .focused($editingRoom)
                        .accessibilityIdentifier("match.room")
                    Button(player.hasJoined ? "Rejoin" : "Join") {
                        editingRoom = false
                        player.join()
                    }
                    .disabled(player.room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(player.hasJoined ? "match.rejoin" : "match.join")
                }
            }
            if player.scene.diagnosticsSnapshot().assetSource != .authored {
                Text("Table asset unavailable. Using the practice model.").font(.caption)
            }
        }
        .padding(16)
        .frame(maxWidth: 560)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private func stroke(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                // A player facing -X sees -Z on the right.
                player.aim = max(-1, min(1, 1 - Float(2 * value.location.x / max(1,size.width))))
            }
            .onEnded { value in
                let velocity = hypot(value.velocity.width, value.velocity.height)
                let vertical = Float(value.translation.height / max(1,size.height * 0.5))
                player.attempt(horizontal: player.aim, vertical: vertical,
                               speed: min(1,Float(velocity / 1200)), source: "gesture")
            }
    }
}

@Observable @MainActor
private final class TouchPlayer {
    private struct Attempt {
        let time: Double
        let horizontal, vertical, speed: Float
        let mode: TouchStroke
    }

    var room = ProcessInfo.processInfo.environment["REVIVAL_ROOM"] ?? "Rally"
    var status = "Enter the room name shown on Vision Pro."
    var mode: TouchStroke = .assisted
    var live = false
    var searching = false
    var finished = false
    var hasJoined = false
    var youServe = false
    var left = 0
    var right = 0
    let camera = PerspectiveCamera()
    let scene: TableTennisSceneRenderer
    @ObservationIgnored var aim: Float = 0
    @ObservationIgnored private var replica = MatchReplica()
    @ObservationIgnored private let link = MatchTransport()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var attempt: Attempt?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var latestTime = 0.0
    @ObservationIgnored private var lastStrike = -Double.infinity
    @ObservationIgnored private var lastZ: Float = 0
    @ObservationIgnored private var displayed = SIMD3<Float>(-1.02,0.34,0)

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init() {
        var config = TableTennisPresentationConfiguration.tabletPreview
        config.tableAsset = .folding
        config.targetSurface = .hidden
        config.showsRobot = false
        scene = TableTennisSceneRenderer(configuration: config)
        link.connected = { [weak self] in
            guard let self else { return }
            self.send(.join(self.replica.player))
        }
        link.received = { [weak self] data in
            do { self?.receive(try MatchPacket.decode(data)) }
            catch { self?.disconnect(reason: "The host sent an unreadable update.") }
        }
        link.disconnected = { [weak self] in self?.disconnect(reason: "Connection lost. Rejoin to continue.") }
    }

    func configureCamera(_ size: CGSize) {
        let portrait = size.height > size.width
        let pitch: Float = portrait ? 0.27 : 0.32
        let radius: Float = portrait ? 3.55 : 3.42
        let eye = SIMD3<Float>(radius*cos(pitch),0.10+radius*sin(pitch),0)
        camera.camera.fieldOfViewOrientation = .horizontal
        camera.camera.fieldOfViewInDegrees = portrait ? 48 : 60
        camera.look(at: [0,0.10,0], from: eye, relativeTo: nil)
        log("camera", ["eye":[eye.x,eye.y,eye.z],"pitch":pitch,"width":size.width,"height":size.height])
    }

    func join() {
        room = room.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !room.isEmpty else { return }
        log(hasJoined ? "rejoin" : "join")
        status = "Looking for \(room)…"
        searching = true
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            self?.disconnect(reason: "Room unavailable. Check the name and local network.")
        }
        #if DEBUG && targetEnvironment(simulator)
        if let port = UInt16(ProcessInfo.processInfo.environment["REVIVAL_PORT"] ?? "") {
            link.join(host: "127.0.0.1", port: port)
            return
        }
        #endif
        link.join(name: room)
    }

    func disconnect(reason: String = "Disconnected. Rejoin to continue.") {
        guard live || searching else { return }
        timeout?.cancel()
        link.stop()
        motion.stopDeviceMotionUpdates()
        attempt = nil
        live = false
        searching = false
        status = reason
        log("disconnect", ["reason":reason])
    }

    private func send(_ packet: MatchPacket) {
        do { link.send(try packet.data) }
        catch { disconnect(reason: "Unable to send the stroke.") }
    }

    private func receive(_ packet: MatchPacket) {
        switch packet {
        case .start(let id,let state,let acknowledged):
            timeout?.cancel()
            hasJoined = true
            searching = false
            live = true
            finished = false
            attempt = nil
            replica.start(id,state,acknowledged)
            displayed = state.position
            update(state)
            select(mode)
            log("start", ["session":id.uuidString])
        case .state(let state):
            guard live, replica.reconcile(state) else { return }
            update(state)
        case .finished(let state):
            guard live else { return }
            if replica.reconcile(state) { update(state) }
            send(.complete(state.point))
            finished = true
            attempt = nil
            status = right > left ? "You won" : (right < left ? "Host won" : "Match finished")
            log("finish")
        default: break
        }
    }

    private func update(_ state: LocalMatch.Snapshot) {
        latestTime = now
        youServe = state.server == .right
        if left != state.score.leftPoints || right != state.score.rightPoints {
            left = state.score.leftPoints
            right = state.score.rightPoints
            attempt = nil
            status = youServe ? "Your serve" : "Host serves"
            log("score", ["server":state.server.rawValue])
        }
        if state.events.contains("hit-right") {
            status = "Returned"
            log("returned")
        }
        if state.events.contains(where: { $0.hasPrefix("serve-") }) {
            displayed = state.position
            if attempt == nil { status = hint }
        }
        if let winner = state.winner {
            finished = true
            attempt = nil
            status = winner == .right ? "You won" : "Host won"
        }
        sendIfReady()
    }

    private var hint: String {
        switch mode {
        case .assisted: "Tap Return or swipe to aim."
        case .swipe: "Swipe toward your target."
        case .drag: "Drag the paddle to meet the ball."
        case .timed: "Tap Return as the ball bounces."
        case .motion: motion.isDeviceMotionAvailable ? "Tilt to aim and tap Return." : "Motion unavailable. Swipe to aim."
        }
    }

    func select(_ value: TouchStroke) {
        mode = value
        attempt = nil
        motion.stopDeviceMotionUpdates()
        if mode == .motion && motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1/60
            motion.startDeviceMotionUpdates()
        }
        if !finished { status = hint }
    }

    func attempt(horizontal: Float, vertical: Float, speed: Float, source: String) {
        guard live, !finished else { return }
        var x = horizontal
        var effort = speed
        if mode == .motion, let sample = motion.deviceMotion {
            x = min(1,max(-1,Float(-sample.attitude.roll)))
            effort = min(1,Float(abs(sample.rotationRate.y))/5)
        }
        attempt = Attempt(time: now,horizontal: x,vertical: vertical,speed: effort,mode: mode)
        log("touch", ["horizontal":x,"vertical":vertical,"speed":effort,"source":source])
        status = "Return ready"
        sendIfReady()
    }

    private func sendIfReady() {
        guard let input = attempt else { return }
        guard now-input.time <= 1.5 else {
            attempt = nil
            status = "Try the next bounce."
            log("expired")
            return
        }
        guard let state = replica.authoritative, state.ready == .right,
              state.velocity.x > 0, state.position.x > 0.79 || (state.velocity.y < 0 && state.position.y < 0.10) else { return }
        let shot = input.mode.resolve(horizontal:input.horizontal,vertical:input.vertical,
                                      speed:input.speed,ballZ:state.position.z)
        guard let stroke = replica.stroke(lateral:shot.lateral,aim:shot.aim,pace:shot.pace,now:input.time) else { return }
        attempt = nil
        lastStrike = now
        lastZ = shot.lateral
        send(.stroke(stroke))
        log("sent", ["aim":shot.aim,"lateral":shot.lateral,"pace":shot.pace,"touchTime":input.time])
    }

    func present() {
        let time = now
        if live, !finished, let state = replica.authoritative {
            let extrapolate = min(12,Int((time-latestTime)*120))
            replica.predict(through:state.tick+extrapolate)
            if let predicted = replica.predicted {
                displayed += (predicted.position-displayed)*0.45
            }
        }
        let strokeAge = Float(time-lastStrike)
        let phase = max(0,1-abs(strokeAge-0.09)/0.14)
        let z = strokeAge < 0.25 ? lastZ : aim*0.76
        let rotation = simd_quatf(angle: -.pi/2 + 0.45*phase,axis: [0,1,0])
        let pose = TableTennisPose(position: [1.19-0.39*phase,0.10,z],orientation:rotation,scale:.init(repeating:0.65))
        scene.apply(.init(time:time,ball:.init(position:displayed),rightPaddle:pose,leftPaddleVisible:false))
    }

    private func log(_ kind: String, _ values: [String:Any] = [:]) {
        #if DEBUG && targetEnvironment(simulator)
        var row = values
        row["kind"] = kind
        row["time"] = now
        row["sequence"] = replica.sequence
        row["tick"] = replica.authoritative?.tick ?? 0
        row["point"] = replica.authoritative?.point ?? 0
        row["right"] = right
        row["left"] = left
        row["mode"] = mode.rawValue
        let file = URL.documentsDirectory.appendingPathComponent("match-touch.jsonl")
        do {
            var data = try JSONSerialization.data(withJSONObject:row)
            data.append(10)
            if !FileManager.default.fileExists(atPath:file.path) { try data.write(to:file) }
            else {
                let handle = try FileHandle(forWritingTo:file)
                defer { try? handle.close() }
                _ = try handle.seekToEnd()
                try handle.write(contentsOf:data)
            }
        } catch { print("Touch match trace failed",error) }
        #endif
    }
}
#endif
