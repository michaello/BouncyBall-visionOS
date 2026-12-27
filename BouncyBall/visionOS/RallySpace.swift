#if os(visionOS)
import ARKit
import BouncyBallCore
import RealityKit
import SwiftUI
import TableTennisPresentation

@Observable @MainActor
final class RallyCourt {
    enum Mode: String, CaseIterable { case wall = "Wall", bot = "Bot", friend = "Friend" }
    var active = false
    var immersive = ProcessInfo.processInfo.arguments.contains("-street")
    let trial = ProcessInfo.processInfo.arguments.contains("-rally-test")
    @ObservationIgnored var venue: Street?
    #if HK_MARKET
    @ObservationIgnored private var updateMarket: ((Float) -> Void)?
    @ObservationIgnored private var marketTracker: WorldTrackingProvider?
    #endif
    private var trialHits = 0
    private var settled = false
    var mode = Mode.wall
    var placement = CourtPlacement()
    var score = "0 : 0"
    var status = "Check your space, then serve."
    var hand = false
    var playing = false
    var roomName = ""
    var fallback = false
    @ObservationIgnored private var scene: TableTennisSceneRenderer?
    @ObservationIgnored private var practice: PracticeSession?
    @ObservationIgnored private var room: MatchRoom?
    @ObservationIgnored private var board: ModelEntity?
    @ObservationIgnored private var assistance = AssistedStroke()
    @ObservationIgnored private var pending = 0.0
    @ObservationIgnored private var handPose: TableTennisPose?
    @ObservationIgnored private var lastHand = 0.0
    @ObservationIgnored private var previous: TableTennisPose?
    @ObservationIgnored private var ball = SIMD3<Float>(-1,0.34,0)
    @ObservationIgnored private var monitorUpdate: EventSubscription?
    @ObservationIgnored private var monitorPaddle: SIMD3<Float>?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func install(_ content: RealityViewContent) async {
        var config = TableTennisPresentationConfiguration.visionPro
        config.tableAsset = .folding
        if immersive {
            config.usesVirtualLighting = true
            do {
                let folder = Bundle.main.bundleURL
                let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
                let spec = try JSONDecoder().decode(Venue.self, from: data)
                #if HK_MARKET && !targetEnvironment(simulator)
                let street = try await makeStreet(spec, folder)
                #else
                let street = try await Street(spec, folder)
                #endif
                street.root.position = [0,0,-1.89]
                street.root.orientation = placement.rotation
                street.apply(0)
                content.add(street.root)
                street.audio?.play()
                venue = street
            } catch { print("AB venue error", error) }
        }
        config.targetSurface = .hidden
        config.showsRobot = false
        let renderer = TableTennisSceneRenderer(configuration:config)
        if let venue {
            do { try await venue.dressCourt(renderer.rootEntity) }
            catch { print("AB court finish error", error) }
        }
        scene = renderer
        fallback = renderer.diagnosticsSnapshot().assetSource != .authored
        content.add(renderer.rootEntity)
        monitorUpdate = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            guard let self, RallyMonitor.shared.connected else { return }
            RallyMonitor.shared.room(self, frame: practice?.snapshot ?? room?.snapshot, paddle: monitorPaddle)
        }
        let wall = ModelEntity(mesh:.generateBox(size:[0.024,1.37,1.525]),
                               materials:[SimpleMaterial(color:.systemTeal,isMetallic:false)])
        wall.position = [PracticeSession.wallX+0.012,0.685,0]
        renderer.rootEntity.addChild(wall)
        board = wall
        active = true
        place()
        select(immersive || trial ? .bot : .wall)
        if trial {
            print("AB authored", !fallback, "street", venue != nil)
            start()
        }
    }

    #if HK_MARKET && !targetEnvironment(simulator)
    private func makeStreet(_ spec: Venue, _ folder: URL) async throws -> Street {
        if #available(visionOS 27, *), ProcessInfo.processInfo.arguments.contains("-market") {
            do {
                let base = folder.appendingPathComponent("TempleStreet.bundle")
                let market = try await MarketStage(base, stage: 9, shaders: base)
                let street = try await Street(spec, folder, market: true)
                street.root.addChild(market.root)
                let initial = SIMD3<Float>(-1.89,1.59,0)
                _ = try market.update(eye: initial, time: 0)
                var last: Float = -1
                updateMarket = { [weak self, weak street] time in
                    guard let self, let street, time < last || time-last >= 1/60 else { return }
                    last = time
                    var eye = initial
                    if let tracker = self.marketTracker, tracker.state == .running,
                       let anchor = tracker.queryDeviceAnchor(atTimestamp: self.now) {
                        let p = anchor.originFromAnchorTransform.columns.3
                        eye = street.root.convert(position: [p.x,p.y,p.z], from: nil)
                    }
                    do { _ = try market.update(eye: eye, time: time) }
                    catch {
                        print("Market reflection update stopped",error)
                        self.updateMarket = nil
                    }
                }
                return street
            } catch { print("Market unavailable, using baked street",error) }
        }
        return try await Street(spec, folder)
    }
    #endif

    func place() {
        scene?.rootEntity.transform = Transform(scale:.init(repeating:placement.scale),
            rotation:placement.rotation,translation:placement.center)
        previous = nil
        handPose = nil
    }

    func select(_ newMode: Mode) {
        stop()
        mode = newMode
        board?.isEnabled = mode == .wall
        score = "0 : 0"
        status = "Check your space, then serve."
        scene?.apply(.init(rightPaddleVisible:false))
    }

    func stop() {
        room?.stop()
        room = nil
        practice = nil
        roomName = ""
        monitorPaddle = nil
        playing = false
        assistance = AssistedStroke()
        pending = 0
        previous = nil
    }

    func start() {
        select(mode)
        playing = true
        if mode == .friend {
            let host = MatchRoom(seed:UInt64.random(in:1...UInt64.max))
            room = host
            roomName = "Rally-" + String(Int.random(in:1000...9999))
            status = "Join on iPhone or iPad"
            host.onStatus = { [weak self,weak host] text in
                guard let self, self.room === host else { return }
                status = text
            }
            host.onState = { [weak self] in self?.render($0) }
            do { try host.start(name:roomName) }
            catch { stop(); status = "Network unavailable. Select Bot to play offline." }
        } else {
            practice = mode == .wall ? PracticeSession(mode:.wall) : .offline(handAllowed:hand)
            practice?.setHandAccess(hand)
            status = mode == .wall ? "Board hits : misses" : "You : Bot"
        }
    }

    func simulate() async {
        var last = now
        var bank = 0.0
        while !Task.isCancelled {
            try? await Task.sleep(for:.milliseconds(5))
            let t = now
            bank += min(t-last,0.1)
            last = t
            let atmosphereTime = Float(t.truncatingRemainder(dividingBy: 600))
            venue?.apply(atmosphereTime)
            #if HK_MARKET
            updateMarket?(atmosphereTime)
            #endif
            while bank >= 1.0/120 {
                bank -= 1.0/120
                if let practice {
                    let frame = practice.step()
                    if trial {
                        if frame.ready == .left && trialHits < 2 { requestReturn() }
                        if !frame.events.isEmpty && frame.events != ["settled"] {
                            if settled { print("AB reset"); settled = false }
                            print("AB tick",frame.tick,frame.events)
                        }
                        if frame.events.contains("hit-left") { trialHits += 1 }
                        if frame.events.contains("settled") { settled = true; trialHits = 0 }
                    }
                    render(frame)
                }
            }
        }
    }

    func leave() {
        venue?.audio?.stop()
        venue = nil
        #if HK_MARKET
        updateMarket = nil
        marketTracker = nil
        #endif
        monitorUpdate?.cancel()
        monitorUpdate = nil
        stop()
        active = false
    }

    func requestReturn() { pending = now+1.25 }

    private func render(_ frame: LocalMatch.Snapshot) {
        let time = now
        let p = frame.position
        let tracked = time-lastHand < 0.09 ? handPose : nil
        let button = CourtPlacement.assisted(frame, pending: pending > time)
        let pose = tracked ?? TableTennisPose(position:AssistedStroke.ready,
            orientation:simd_quatf(angle: -.pi/2,axis:[0,1,0]))
        var display = pose
        var assistedHit = false
        if frame.ready == .left {
            let old = previous ?? pose
            let contact = tracked != nil && PaddleSweep.contact(ballStart:ball,ballEnd:p,
                start:old.position,end:pose.position,from:simd_quatf(vector:old.orientation),to:simd_quatf(vector:pose.orientation),
                half:[0.082,0.09,0.008],radius:0.02) != nil
            if contact || button {
                let z = button ? p.z : pose.position.z
                let aim = max(-0.5,min(0.5,-z*0.6))
                if (practice?.strike(lateral:z,aim:aim,pace:1.05) ??
                    room?.strike(lateral:z,aim:aim,pace:1.05)) == true {
                    pending = 0
                    assistedHit = button
                }
            }
        }
        let predicted = assistance.update(tick:frame.tick,ball:p,velocity:frame.velocity,didReturn:assistedHit)
        if tracked == nil { display.position = predicted }
        monitorPaddle = display.position
        for event in frame.events where ["hit-left","hit-right","table","net","practiceWall","edge","floor"].contains(event) {
            RallyMonitor.shared.contact(event,speed:length(frame.velocity))
        }
        previous = tracked
        ball = p
        let value = "\(frame.score.leftPoints) : \(frame.score.rightPoints)"
        if score != value { score = value }
        if let winner = frame.winner { status = winner == .left ? "You won" : "Opponent won" }
        scene?.apply(.init(time:time,ball:.init(position:p),leftPaddle:display,rightPaddleVisible:false))
    }

    func track(_ model: TableTennisExperienceModel) async {
        let session = ARKitSession()
        defer {
            session.stop()
            hand = false
            handPose = nil
            practice?.setHandAccess(false)
        }
        guard HandTrackingProvider.isSupported,
              await session.requestAuthorization(for:[.handTracking])[.handTracking] == .allowed else { return }
        let hands = HandTrackingProvider()
        #if HK_MARKET && !targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-market"), WorldTrackingProvider.isSupported {
            let tracker=WorldTrackingProvider()
            do {
                try await session.run([hands,tracker])
                marketTracker=tracker
            } catch {
                do { try await session.run([hands]) } catch { return }
            }
        } else {
            do { try await session.run([hands]) } catch { return }
        }
        #else
        do { try await session.run([hands]) } catch { return }
        #endif
        hand = true
        practice?.setHandAccess(true)
        for await event in hands.anchorUpdates {
            if Task.isCancelled { break }
            let anchor = event.anchor
            guard anchor.chirality == .right else { continue }
            guard anchor.isTracked, let pose = model.mountedHandPose(from:anchor) else {
                handPose = nil
                continue
            }
            handPose = .init(position:placement.local(pose.position),
                             orientation:placement.rotation.inverse * pose.orientation)
            lastHand = now
        }
    }
}

struct RallySpace: View {
    let court: RallyCourt
    let model: TableTennisExperienceModel
    var body: some View {
        RealityView { content in await court.install(content) }
            .task { await court.simulate() }
            .task { await court.track(model) }
            .onDisappear { court.leave() }
    }
}

struct RallyControls: View {
    @Bindable var court: RallyCourt
    @Environment(\.dismissImmersiveSpace) private var dismiss
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Picker("Play",selection:Binding(get:{court.mode},set:{court.select($0)})) {
                    ForEach(RallyCourt.Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(width:330)
                Text(court.score).font(.title.monospacedDigit())
                Button("Exit") { Task { await dismiss() } }.fixedSize()
            }
            if court.fallback { Text("Folding table unavailable. Using procedural table.") }
            Text(court.roomName + " " + court.status)
            if !court.playing {
                HStack {
                    Picker("Size",selection:$court.placement.percent) {
                        ForEach(CourtPlacement.sizes,id:\.self) { Text("\($0)%").tag($0) }
                    }
                    Text("Distance")
                    Slider(value:$court.placement.offset,in:-0.3...0.8).frame(width:210)
                }
                .onChange(of:court.placement.percent) { court.place() }
                .onChange(of:court.placement.offset) { court.place() }
            }
            HStack {
                Text(court.hand ? "Swing right hand or tap Return" : "Hand tracking off. Tap Return.")
                Button(court.playing ? "Restart" : court.mode == .friend ? "Host" : "Serve") { court.start() }
                Button("Return") { court.requestReturn() }.disabled(!court.playing).buttonStyle(.borderedProminent)
            }
        }.padding(20).glassBackgroundEffect()
    }
}
#endif
