#if os(visionOS)
import ARKit
import BouncyBallCore
import QuartzCore
import RealityKit
import SwiftUI
import TableTennisPresentation

@Observable @MainActor
final class RallyCourt {
    enum Mode: String, CaseIterable { case wall = "Wall", bot = "Bot", friend = "Friend" }
    var active = false
    #if HK_MARKET && !targetEnvironment(simulator)
    var immersive = true
    #else
    var immersive = ProcessInfo.processInfo.arguments.contains("-street")
    #endif
    private let log = SessionRecorder.shared
    @ObservationIgnored private var qualityObserver: EventSubscription?
    @ObservationIgnored private var lastSceneUpdate: Double?
    @ObservationIgnored private var lastAnchorTime: Double?
    @ObservationIgnored private var handIsTracked = false
    private var lastTrackingTime: Double?
    private(set) var trackingCycle = 0
    private var lastTap: Double?
    private var startedAt: Double?
    private var nextStateAt: Double = 0
    let trial = ProcessInfo.processInfo.arguments.contains("-rally-test")
    @ObservationIgnored var venue: Street?
    #if HK_MARKET
    @ObservationIgnored private var updateMarket: ((Float) -> Void)?
    @ObservationIgnored private var marketTracker: WorldTrackingProvider?
    #endif
    private var trialHits = 0
    private var settled = false
    var mode = Mode.wall
    #if HK_MARKET && !targetEnvironment(simulator)
    var placement = CourtPlacement(percent:65)
    #else
    var placement = CourtPlacement()
    #endif
    var startedEntry = false
    var useLeft = false
    var automaticHand = true
    @ObservationIgnored private var otherSwing = SwingAssist()
    @ObservationIgnored private var prompt: Entity?
    var awaitingSwing = false {
        didSet {
            prompt?.isEnabled = awaitingSwing
            if oldValue != awaitingSwing { log.event(awaitingSwing ? "waiting_for_swing" : "feed_resumed") }
        }
    }
    var swingCue: String {
        if !hand { return "Choose Return to play" }
        if automaticHand { return "Hold either hand ready for the feed" }
        return useLeft ? "Hold your left hand ready" : "Hold your right hand ready"
    }
    var edgeAssist = true {
        didSet { log.event("edge_setting",["enabled":edgeAssist ? 1:0]) }
    }
    var weakStrokeAssist = true {
        didSet { log.event("weak_stroke_setting",["enabled":weakStrokeAssist ? 1:0]) }
    }
    @ObservationIgnored private var predictionProbe = HandPredictionProbe()
    @ObservationIgnored private var swing = SwingAssist()
    @ObservationIgnored private var timeline = TimedPaddle()
    @ObservationIgnored private var capture = MissedStroke.Capture()
    private(set) var lastMiss: MissedStroke?
    private(set) var replayBegan: Double?

    func toggleMissReplay() {
        guard lastMiss != nil, playing, mode != .friend else { return }
        replayBegan = replayBegan == nil ? now : nil
        pendingVisual = nil
        capture = .init()
        pending = 0
        lastTap = nil
        resetSwing()
    }

    private func replayIfNeeded(time: Double) -> Bool {
        guard let start = replayBegan, let lastMiss else { return false }
        let i = Int((time-start)*30)
        guard lastMiss.steps.indices.contains(i) else {
            toggleMissReplay()
            return false
        }
        let step = lastMiss.steps[i]
        let pose = step.pose.map { TableTennisPose(position:$0.position,orientation:$0.orientation) }
        scene?.apply(.init(time:time,ball:.init(position:step.ball),leftPaddle:pose ?? readyPose,
                           leftPaddleVisible:pose != nil,rightPaddleVisible:false))
        return true
    }
    @ObservationIgnored private var fitBeforeServe = false
    @ObservationIgnored private var rematchAt: Double?
    private func resetSwing() {
        swing.consume()
        predictionProbe = .init()
        otherSwing.consume()
        timeline = .init()
    }
    var gripStatus = "Looking for hand"
    @ObservationIgnored private var needCenter = true
    @ObservationIgnored private var recovery = CourtRecovery()
    @ObservationIgnored private var nextHeadCheck: Double = 0
    @ObservationIgnored private var pauseForPosition = false
    @ObservationIgnored private var anchorHeadHeight: Float = 1.45
    @ObservationIgnored private var panel: Entity?
    @ObservationIgnored private var renderedIdle = false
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
    @ObservationIgnored private var pendingVisual: (frame:LocalMatch.Snapshot,paddle:TableTennisPose,visible:Bool)?
    @ObservationIgnored private var monitorUpdate: EventSubscription?
    @ObservationIgnored private var monitorPaddle: SIMD3<Float>?
    private var now: Double { CACurrentMediaTime() }

    func install(_ content: RealityViewContent) async {
        let startLoad = now
        var stage = "mixed"
        log.event("court_loading", tags:["style":immersive ? "full":"mixed"])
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
                #if HK_MARKET && !targetEnvironment(simulator)
                stage = street.market ? "market":"baked"
                #else
                stage = "baked"
                #endif
                street.root.position = [0,0,-1.89]
                street.root.orientation = placement.rotation
                street.apply(0)
                content.add(street.root)
                #if HK_MARKET && !targetEnvironment(simulator)
                if #available(visionOS 27,*), let cloud = street.root.findEntity(named:"Temple Street cloud") {
                    qualityObserver = content.subscribe(to:GaussianSplatEvents.RenderingChanged.self,on:cloud) { event in
                        SessionRecorder.shared.event("splat_quality", ["limited":event.isRenderingLimited ? 1:0],
                            tags:["quality":String(describing:event.renderingStatus)])
                    }
                }
                #endif
                street.audio?.play()
                venue = street
            } catch {
                stage = "unavailable"
                log.event("venue_failed",["code":Double((error as NSError).code)])
                print("AB venue error", error)
            }
        }
        config.targetSurface = .hidden
        config.showsRobot = false
        let renderer = TableTennisSceneRenderer(configuration:config)
        let sounds = PracticeAudio()
        renderer.showsTrainingEffects = false
        renderer.spatialAudioHandler = { event, anchor in sounds.play(event,on:anchor) }
        log.event("impact_audio",["ready":sounds.ready ? 1:0])
        if let player = renderer.rootEntity.findEntity(named:"Left Paddle") {
            do { try await TableTennisSceneRenderer.installBlade(on:player) }
            catch { log.event("blade_fallback",["code":Double((error as NSError).code)]) }
        }
        if let venue {
            do { try await venue.dressCourt(renderer.rootEntity) }
            catch {
                log.event("court_finish_failed",["code":Double((error as NSError).code)])
                print("AB court finish error", error)
            }
        }
        scene = renderer
        needCenter = true
        fallback = renderer.diagnosticsSnapshot().assetSource != .authored
        content.add(renderer.rootEntity)
        lastSceneUpdate = nil
        log.event("venue_ready",["load_ms":(now-startLoad)*1000,"authored":fallback ? 0:1],
                  tags:["stage":stage,"input":trial ? "scripted":"interactive"])
        monitorUpdate = content.subscribe(to: SceneEvents.Update.self) { [weak self] update in
            guard let self else { return }
            self.centerIfNeeded()
            let tick = self.now
            self.log.sample("scene_update_ms",update.deltaTime*1000)
            if let old = self.lastSceneUpdate {
                self.log.sample("scene_callback_gap_ms",(tick-old)*1000)
                if tick-old > 0.05 { self.log.event("scene_stall",["gap_ms":(tick-old)*1000]) }
            }
            self.lastSceneUpdate = tick
            self.presentScene(time:tick)
            guard RallyMonitor.shared.connected else { return }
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
        #if HK_MARKET && !targetEnvironment(simulator)
        if !trial { start() }
        #endif
        if trial {
            print("AB authored", !fallback, "street", venue != nil)
            start()
        }
    }

    #if HK_MARKET && !targetEnvironment(simulator)
    private func makeStreet(_ spec: Venue, _ folder: URL) async throws -> Street {
        if #available(visionOS 27, *) {
            do {
                let base = folder.appendingPathComponent("TempleStreet.bundle")
                let market = try await MarketStage(base, stage: 9, shaders: base) { [log] stage, error in
                    let reason = error as NSError
                    log.event("market_pass_failed",["code":Double(reason.code)],
                              tags:["pass":stage,"domain":reason.domain,"type":String(describing:type(of:error))])
                }
                let street = try await Street(spec, folder, market: true)
                street.root.addChild(market.root)
                let initial = SIMD3<Float>(-1.89,1.59,0)
                let firstGPU = try await market.update(eye: initial, time: 0)
                log.event("market_loaded",["initial_wet_gpu_ms":firstGPU,"splat_count":Double(market.splatCount)])
                var last: Float = -1
                updateMarket = { [weak self, weak street] time in
                    guard let self, let street, time < last || time-last >= 1/30 else { return }
                    last = time
                    var eye = initial
                    if let tracker = self.marketTracker, tracker.state == .running,
                       let anchor = tracker.queryDeviceAnchor(atTimestamp: self.now) {
                        let p = anchor.originFromAnchorTransform.columns.3
                        eye = street.root.convert(position: [p.x,p.y,p.z], from: nil)
                    }
                    let started = self.now
                    let submitted = market.updateLive(eye:eye,time:time) { [log=self.log] gpu in
                        log.sample("wet_gpu_ms",gpu)
                    }
                    if submitted {
                        self.log.sample("wet_submit_ms",(self.now-started)*1000)
                    } else if market.wet != nil {
                        self.log.sample("wet_busy_skip",1)
                    }
                }
                return street
            } catch {
                log.event("market_fallback",["code":Double((error as NSError).code)],tags:["domain":(error as NSError).domain])
                print("Market unavailable, using baked street",error)
            }
        }
        return try await Street(spec, folder)
    }
    #endif

    func installPanel(_ entity: Entity) {
        panel = entity
        movePanel()
    }

    func installCue(_ entity: Entity) {
        prompt = entity
        entity.isEnabled = awaitingSwing
        movePanel()
    }

    private func movePanel() {
        prompt?.position = placement.feet + placement.facing.act([0,anchorHeadHeight-0.05,-1.65])
        prompt?.orientation = placement.facing
        guard let panel else { return }
        // Keep the control surface beyond the net silhouette in the left margin.
        panel.position = placement.feet + placement.facing.act([-0.94,anchorHeadHeight-0.04,-1.24])
        panel.orientation = placement.facing * simd_quatf(angle:0.63,axis:[0,1,0])
        panel.scale = .init(repeating:0.82)
    }

    func fit() {
        if let rest = timeline.restingBlade(now:now), mode != .friend {
            _ = placement.fitReach(blade:rest)
        }
        placement.percent = 65
        placement.offset = 0
        needCenter = true
        centerIfNeeded()
        place()
    }

    private func centerIfNeeded() {
        #if HK_MARKET && !targetEnvironment(simulator)
        let time = now
        guard needCenter || (time >= nextHeadCheck && !trial && mode != .friend && playing),
              let tracker=marketTracker, tracker.state == .running,
              let head=tracker.queryDeviceAnchor(atTimestamp:now),head.isTracked else { return }
        let transform=head.originFromAnchorTransform
        let p=transform.columns.3, z=transform.columns.2
        let forward=SIMD3<Float>(-z.x,0,-z.z)
        nextHeadCheck = time + 0.1
        let displacement = SIMD2<Float>(p.x-placement.feet.x,p.z-placement.feet.z)
        let separation = length(displacement)
        if !needCenter {
            log.sample("stance_shift_m",Double(separation))
            if pauseForPosition != (separation > 0.48) {
                pauseForPosition = separation > 0.48
                log.event(pauseForPosition ? "stance_away" : "stance_back")
                resetSwing()
                previous = nil
            }
            guard recovery.update(time:time,displacement:displacement) else { return }
        }
        guard length_squared(forward)>0.04 else { return }
        placement.align(head:[p.x,p.y,p.z],forward:forward)
        anchorHeadHeight=min(2.05,max(0.95,p.y))
        let recovering = !needCenter
        needCenter = false
        pauseForPosition = false
        recovery = CourtRecovery()
        // Leave the surrounding street world-fixed during automatic recovery.
        let streetTransform = venue?.root.transform
        place()
        if recovering, let streetTransform { venue?.root.transform = streetTransform }
        log.event(recovering ? "stance_recentered" : "court_centered")
        #endif
    }

    func place() {
        capture = .init()
        replayBegan = nil
        scene?.rootEntity.transform = Transform(scale:.init(repeating:placement.scale),
            rotation:placement.rotation,translation:placement.center)
        venue?.root.orientation = placement.rotation
        venue?.root.position = [placement.center.x,0,placement.center.z]
        movePanel()
        resetSwing()
        previous = nil
        handPose = nil
        lastTrackingTime = nil
        renderedIdle = false
        log.event("court_placement",["percent":Double(placement.percent),"edge_m":Double(placement.nearEdge)])
    }

    func changeHand() {
        capture = .init()
        resetSwing()
        handPose = nil
        previous = nil
        lastTrackingTime = nil
        lastAnchorTime = nil
        renderedIdle = false
        handIsTracked = false
        gripStatus = hand ? "Raise your hand" : "Hand tracking unavailable"
        log.event("hand_selection",tags:["side":useLeft ? "left":"right"])
    }

    private var readyPose: TableTennisPose {
        TableTennisPose(position:AssistedStroke.ready,
                        orientation:simd_quatf(angle:-.pi/2,axis:[0,1,0]))
    }
    private func showIdlePaddle() {
        guard let scene, practice == nil, room?.snapshot == nil else { return }
        let fresh = now-lastHand < 0.12 ? handPose : nil
        if fresh == nil && renderedIdle { return }
        scene.apply(.init(time:now,leftPaddle:fresh ?? readyPose,ballVisible:false,
                          leftPaddleVisible:fresh != nil || !hand || trial,rightPaddleVisible:false))
        renderedIdle = fresh == nil
    }

    func select(_ newMode: Mode) {
        stop()
        mode = newMode
        if mode == .friend && placement.fittedDepth != 0.52 {
            placement.resetFit()
            place()
        }
        log.event("mode_changed",tags:["mode":mode.rawValue])
        board?.isEnabled = mode == .wall
        score = "0 : 0"
        status = "Check your space, then serve."
        renderedIdle=false
        showIdlePaddle()
    }

    func stop() {
        capture = .init()
        pendingVisual = nil
        lastMiss = nil
        replayBegan = nil
        if let startedAt {
            log.event("play_stop",["seconds":now-startedAt],tags:["mode":mode.rawValue])
        }
        startedAt = nil
        lastTap = nil
        room?.stop()
        room = nil
        practice = nil
        roomName = ""
        monitorPaddle = nil
        playing = false
        resetSwing()
        rematchAt = nil
        pauseForPosition = false
        awaitingSwing = false
        recovery = CourtRecovery()
        assistance = AssistedStroke()
        pending = 0
        previous = nil
    }

    func start() {
        select(mode)
        playing = true
        fitBeforeServe = mode != .friend && !trial
        startedAt = now
        nextStateAt = now
        log.event("play_start",["hand":hand ? 1:0,"size_pct":Double(placement.percent),
                                "offset_m":Double(placement.offset)],tags:["mode":mode.rawValue])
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
            if handIsTracked && t-lastHand>0.23 {
                gripStatus = useLeft ? "Raise your left hand" : "Raise your right hand"
                handIsTracked=false
                handPose=nil
                previous=nil
                resetSwing()
                log.event("hand_timeout")
            }
            log.sample("simulation_gap_ms",(t-last)*1000)
            if t-last>0.1 {
                resetSwing()
                capture = .init()
                log.event("simulation_clamp",["lost_ms":(t-last-0.1)*1000])
            }
            bank += min(t-last,0.1)
            last = t
            var steps = 0
            if replayBegan != nil {
                bank = 0
                continue
            }
            while bank >= 1.0/120 {
                steps += 1
                bank -= 1.0/120
                if let practice {
                    if pauseForPosition { continue }
                    if let restart = rematchAt, t >= restart {
                        practice.restart()
                        rematchAt = nil
                        status = "You : Bot"
                        previous = nil
                        pending = 0
                        lastTap = nil
                        resetSwing()
                        log.event("auto_rematch")
                    }
                    if fitBeforeServe && hand, let rest = timeline.restingBlade(now:t) {
                        fitBeforeServe = false
                        if placement.fitReach(blade:rest) {
                            // No ball is in play yet. Rebase the table once,
                            // without moving the street, the hand or the viewer.
                            scene?.rootEntity.position = placement.center
                            resetSwing()
                            handPose = nil
                            lastTrackingTime = nil
                            log.event("practice_fit",["edge_m":Double(placement.nearEdge)])
                            continue
                        }
                    }
                    let feed = hand && !trial ? timeline.feed(now:t,scale:placement.scale) : nil
                    // Wait only before the initial launch, never during a rally.
                    let preparing = !trial && practice.snapshot.tick == 0 && feed == nil
                        && pending <= t && t - (startedAt ?? t) < 1.2
                    if awaitingSwing != preparing { awaitingSwing = preparing }
                    if preparing { continue }
                    fitBeforeServe = false
                    let end = t - bank - TimedPaddle.delay
                    let before = practice.snapshot
                    var contact: TimedPaddle.Contact?
                    if hand && !trial && before.ready == .left && pending <= t {
                        capture.append(practice.currentBall,hand:timeline,ending:end,moving:swing.armed(at:t),
                                       assist:edgeAssist,boost:mode == .wall && weakStrokeAssist)
                        contact = timeline.contact(ball:practice.currentBall,ending:end,scale:placement.scale,
                                                   assist:edgeAssist,boost:mode == .wall && weakStrokeAssist)
                    }
                    let frame = practice.step(feed:feed,impact:contact?.impact)
                    if frame.events.contains("hit-left") || frame.events.contains("hit-right") {
                        let strike = contact.map { dot($0.stroke.velocity-$0.incoming,$0.stroke.normal) }
                        let position = contact.map { $0.position-$0.stroke.normal*LocalMatch.court.radius }
                        scene?.handle(.paddleHit(position:position ?? before.position,
                            intensity:(strike ?? length(frame.velocity))/5,time:end))
                    }
                    for impact in practice.impacts {
                        let p = impact.position, strength = impact.impactSpeed/5
                        switch impact.kind {
                        case .table,.edge: scene?.handle(.tableBounce(position:p,intensity:strength,time:end))
                        case .practiceWall: scene?.handle(.wallBounce(position:p,intensity:strength,time:end))
                        case .net: scene?.handle(.netContact(position:p,intensity:strength,time:end))
                        default: break
                        }
                    }
                    if frame.events.contains("hit-left") || frame.events.contains("settled") {
                        let missed = hand && !trial && pending <= t && !frame.events.contains("hit-left")
                        if let clip = capture.finish(missed:missed,scale:placement.scale,wall:mode == .wall,left:useLeft) {
                            lastMiss = clip
                            clip.record { log.event($0,$1,tags:$2) }
                        }
                    }
                    if let contact, frame.events.contains("hit-left") {
                        logContact(contact,tick:frame.tick,stepEnd:end)
                        swing.consume()
                    }
                    if let feed, frame.events.contains("serve-right") || frame.events.contains("hit-right") {
                        log.event("targeted_feed",["target_x":Double(feed.target.x),
                            "target_y":Double(feed.target.y),"target_z":Double(feed.target.z)],
                            tags:["mode":mode.rawValue])
                    }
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
            if practice != nil { log.sample("step_count",Double(steps)) }
            log.sample("simulation_work_ms",(now-t)*1000)
        }
    }

    func leave() {
        venue?.audio?.stop()
        venue = nil
        #if HK_MARKET
        updateMarket = nil
        marketTracker = nil
        #endif
        panel = nil
        prompt = nil
        qualityObserver?.cancel()
        qualityObserver = nil
        lastSceneUpdate = nil
        lastAnchorTime = nil
        lastTrackingTime = nil
        handIsTracked = false
        monitorUpdate?.cancel()
        monitorUpdate = nil
        stop()
        active = false
        log.event("court_exit")
        log.flush()
    }

    func requestReturn() {
        let t=now
        lastTap=t
        pending=t+1.25
        log.event("return_requested",tags:["input":trial ? "scripted":"button"])
    }

    private func logContact(_ hit: TimedPaddle.Contact, tick: Int, stepEnd: Double) {
        let face = hit.stroke.normal
        let assisted = hit.correction > 0
        let boost = mode == .wall && weakStrokeAssist
        let at = stepEnd - 1.0/120 + Double(hit.impact.elapsed)
        let metrics: [String:Double] = [
            "tick":Double(tick),"accepted":1,"sweep":1,"reach_guided":assisted ? 1:0,
            "impact_gap_m":Double(hit.correction),"contact_age_ms":(now-at)*1000,
            "gap_physical_m":Double(hit.gap),"ball_x":Double(hit.position.x),
            "ball_y":Double(hit.position.y),"ball_z":Double(hit.position.z),
            "step_contact_ms":Double(hit.impact.elapsed)*1000,"bracket_ms":hit.sampleSpan*1000,
            "speed_assist_enabled":boost ? 1:0,
            "speed_boost_mps":boost ? Double(hit.stroke.weakStrokeBoost):0,
            "face_yaw_deg":Double(atan2(face.z,face.x)*180 / .pi),
            "face_pitch_deg":Double(asin(min(1,max(-1,face.y)))*180 / .pi),
            "blade_speed_mps":Double(length(hit.stroke.velocity)),"angular_rad_s":Double(hit.angularSpeed),
            "ball_speed_mps":Double(length(hit.incoming)),"out_forward_mps":Double(hit.impact.velocity.x),
            "out_vertical_mps":Double(hit.impact.velocity.y),"out_lateral_mps":Double(hit.impact.velocity.z),
            "out_spin_rad_s":Double(length(hit.impact.spin))]
        log.event("contact",metrics,tags:["input":assisted ? "edge_assist":"hand","mode":mode.rawValue])
    }

    private func render(_ frame: LocalMatch.Snapshot) {
        let time = now
        let p = frame.position
        let tracked = time-lastHand < 0.09 ? handPose : nil
        if tracked != nil { log.sample("hand_age_ms",max(0,time-lastHand)*1000) }
        log.sample("hand_usable",tracked == nil ? 0:1)
        log.sample("ball_speed_mps",Double(length(frame.velocity)))
        if let tap=lastTap, time>pending {
            log.event("return_expired",["wait_ms":(time-tap)*1000])
            lastTap=nil
        }
        if time>=nextStateAt {
            nextStateAt=time+1
            log.event("rally_state",["tick":Double(frame.tick),"point":Double(frame.point),
                "left":Double(frame.score.leftPoints),"right":Double(frame.score.rightPoints)],
                tags:["phase":String(describing:frame.phase),"mode":mode.rawValue])
        }
        for e in frame.events {
            log.event("rally_event",["tick":Double(frame.tick),"point":Double(frame.point),
                "speed_mps":Double(length(frame.velocity)),"spin_rad_s":Double(length(frame.spin)),
                "ball_x":Double(p.x),"ball_y":Double(p.y),"ball_z":Double(p.z)],tags:["event":e])
        }
        let button = CourtPlacement.assisted(frame, pending: pending > time)
        let pose = tracked ?? readyPose
        var display = pose
        var assistedHit = false
        // Local hand hits are resolved on the physics clock before render().
        // Only button returns and the existing network path use planned shots.
        if frame.ready == .left {
            let gap = (p - pose.position) * placement.scale
            if tracked != nil {
                log.sample("paddle_ball_gap_m",Double(length(p-pose.position)))
                log.sample("gap_physical_m",Double(length(gap)))
                log.sample("gap_forward_m",Double(gap.x))
                log.sample("gap_vertical_m",Double(gap.y))
                log.sample("gap_lateral_m",Double(gap.z))
            }
            let old = previous ?? pose
            let networkHit = mode == .friend && tracked != nil && PaddleSweep.contact(
                ballStart:ball,ballEnd:p,start:old.position,end:pose.position,
                from:simd_quatf(vector:old.orientation),to:simd_quatf(vector:pose.orientation),
                half:TimedPaddle.half,radius:LocalMatch.court.radius,oval:true) != nil
            if button || networkHit {
                let z = button ? p.z : min(p.z+0.114,max(p.z-0.114,pose.position.z))
                let aim = max(-0.5,min(0.5,-z*0.6))
                let accepted = (practice?.strike(lateral:z,aim:aim,pace:1.05) ??
                                room?.strike(lateral:z,aim:aim,pace:1.05)) == true
                var metrics = ["tick":Double(frame.tick),"accepted":accepted ? 1.0:0,
                               "ball_speed_mps":Double(length(frame.velocity)),"sweep":networkHit ? 1:0]
                if button, let tap=lastTap { metrics["wait_ms"]=(time-tap)*1000 }
                if tracked != nil { metrics["gap_physical_m"] = Double(length(gap)) }
                log.event("contact",metrics,tags:["input":button ? (trial ? "scripted":"button") : "hand"])
                if accepted {
                    lastTap=nil
                    pending = 0
                    assistedHit = button
                }
            }
        }
        if tracked == nil && (!hand || trial || mode == .friend) {
            display.position = assistance.update(tick:frame.tick,ball:p,velocity:frame.velocity,didReturn:assistedHit)
        }
        let visible = tracked != nil || !hand || trial || button
        monitorPaddle = visible ? display.position:nil
        for event in frame.events where ["hit-left","hit-right","table","net","practiceWall","edge","floor"].contains(event) {
            RallyMonitor.shared.contact(event,speed:length(frame.velocity))
        }
        previous = tracked
        ball = p
        let value = "\(frame.score.leftPoints) : \(frame.score.rightPoints)"
        if score != value { score = value }
        if let winner = frame.winner, rematchAt == nil {
            status = winner == .left ? "You won" : "Opponent won"
            if !trial && mode == .bot {
                rematchAt = time+2.5
                status += " · New game in 2.5 s"
            }
        }
        pendingVisual = (frame,display,visible)
    }

    // Physics may catch up multiple times per display update. Publish only the
    // newest state and animate the environment once per RealityKit frame.
    private func presentScene(time: Double) {
        let atmosphere = Float(time.truncatingRemainder(dividingBy:600))
        venue?.apply(atmosphere)
        #if HK_MARKET
        updateMarket?(atmosphere)
        #endif
        if replayIfNeeded(time:time) { return }
        guard let (frame,display,visible) = pendingVisual else {
            if active && practice == nil && room?.snapshot == nil { showIdlePaddle() }
            return
        }
        pendingVisual = nil
        var renderedBall = TableTennisPose(position:frame.position)
        if mode == .wall, let practice { renderedBall.orientation = practice.wallOrientation.vector }
        // Keep the visible ball on the current clock while waiting for measured
        // hand samples. This copy cannot score points or advance the real ball.
        if hand && !trial, let practice, frame.phase == .playing, !pauseForPosition {
            var preview = practice.currentBall
            for _ in 0..<TimedPaddle.historySteps {
                let result = preview.step(dt:LocalMatch.dt)
                if result.didStop || (mode == .bot && preview.position.x > 0.82 && preview.velocity.x > 0) { break }
            }
            renderedBall.position = preview.position
            renderedBall.orientation = preview.orientation.vector
        }
        let fresh = hand && !trial && time-lastHand < 0.09 ? handPose : nil
        scene?.apply(.init(time:time,ball:renderedBall,leftPaddle:fresh ?? display,
                          leftPaddleVisible:fresh != nil || (visible && (!hand || trial)),rightPaddleVisible:false))
    }

    private func reliable(_ hand: HandAnchor) -> Bool {
        guard hand.isTracked, let skeleton = hand.handSkeleton else { return false }
        return skeleton.joint(.forearmWrist).isTracked && skeleton.joint(.indexFingerKnuckle).isTracked &&
            skeleton.joint(.middleFingerKnuckle).isTracked && skeleton.joint(.ringFingerKnuckle).isTracked
    }

    // One serial caller on the main actor. Sample one step into the future and
    // compare with later observations. Prediction has no gameplay side effects.
    private func measurePrediction(hands: HandTrackingProvider, model: TableTennisExperienceModel,
                                   anchor: HandAnchor, pose: TableTennisExperienceModel.MountedHandPose,
                                   captured: Double) {
        func sample(_ input: TableTennisExperienceModel.MountedHandPose) -> HandPredictionProbe.Pose {
            .init(blade:input.palmPosition + input.fingerAxis * (PracticeBlade.gripToCenter * placement.scale),
                  normal:input.faceNormal)
        }
        guard playing, !trial, !pauseForPosition, hands.state == .running,
              reliable(anchor) else {
            predictionProbe = .init()
            return
        }
        let measured = anchor.timestamp
        guard measured.isFinite, abs(captured - measured) <= 0.040 else {
            predictionProbe = .init()
            log.sample("prediction_stale_sample",1)
            return
        }
        if let check = predictionProbe.observe(time:measured,pose:sample(pose)) {
            log.sample("prediction_horizon_ms",check.horizon * 1000)
            log.sample("held_blade_error_mm",Double(check.measuredError) * 1000)
            log.sample("predicted_blade_error_mm",Double(check.predictedError) * 1000)
            log.sample("held_face_error_deg",Double(check.measuredAngle))
            log.sample("predicted_face_error_deg",Double(check.predictedAngle))
            log.sample("prediction_improved",check.predictedError < check.measuredError ? 1:0)
        }
        let query = CACurrentMediaTime()
        guard let target = predictionProbe.target(now:query) else { return }
        let pair = hands.handAnchors(at:target)
        log.sample("prediction_query_ms",(CACurrentMediaTime()-query)*1000)
        guard let predicted = useLeft ? pair.leftHand : pair.rightHand,
              predicted.chirality == anchor.chirality, reliable(predicted),
              let futurePose = model.mountedHandPose(from:predicted,sampleTime:target) else {
            log.sample("prediction_available",0)
            return
        }
        // Score the time ARKit actually supplied, including a clamped query.
        let returned = predicted.timestamp
        if returned.isFinite { log.sample("prediction_target_delta_ms",(returned-target)*1000) }
        let recorded = predictionProbe.record(target:returned,prediction:sample(futurePose))
        log.sample("prediction_available",recorded ? 1:0)
    }

    func track(_ model: TableTennisExperienceModel) async {
        let session = ARKitSession()
        let cycle = trackingCycle
        defer {
            session.stop()
            if cycle == trackingCycle {
                resetSwing()
                hand = false
                handPose = nil
                handIsTracked = false
                practice?.setHandAccess(false)
            }
        }
        let hands=HandTrackingProvider()
        var allowed=false
        if HandTrackingProvider.isSupported {
            allowed = await session.requestAuthorization(for:[.handTracking])[.handTracking] == .allowed
        }
        let monitor = Task { @MainActor [weak self,allowed] in
            for await event in session.events {
                guard !Task.isCancelled, let self, self.trackingCycle == cycle else { break }
                var restart = false
                switch event {
                case .authorizationChanged(let type,let status):
                    guard type == .handTracking, (status == .allowed) != allowed else { continue }
                    restart = true
                case .dataProviderStateChanged(let providers,let state,let error):
                    guard providers.contains(where:{ $0 is HandTrackingProvider }),
                          state == .paused || state == .stopped else { continue }
                    restart = state == .stopped && error != nil
                default: continue
                }
                self.handPose = nil
                self.previous = nil
                self.handIsTracked = false
                self.lastAnchorTime = nil
                self.lastTrackingTime = nil
                self.resetSwing()
                self.gripStatus = "Tracking paused. Use Return or raise your hand."
                self.log.event("tracking_interrupted",["restart":restart ? 1:0])
                if restart {
                    try? await Task.sleep(for:.milliseconds(750))
                    guard !Task.isCancelled, self.trackingCycle == cycle else { return }
                    self.trackingCycle += 1
                    return
                }
            }
        }
        defer { monitor.cancel() }
        if !allowed {
            hand = false
            practice?.setHandAccess(false)
            gripStatus="Allow hand tracking in Settings or use Return"
            log.event("hand_permission_unavailable")
        }
        #if HK_MARKET && !targetEnvironment(simulator)
        if WorldTrackingProvider.isSupported {
            let tracker=WorldTrackingProvider()
            do {
                if allowed { try await session.run([hands,tracker]) }
                else { try await session.run([tracker]) }
                marketTracker=tracker
                log.event("view_tracking_started")
                centerIfNeeded()
                if !allowed {
                    while !Task.isCancelled { try? await Task.sleep(for:.seconds(1)) }
                    return
                }
            } catch {
                log.event("view_tracking_unavailable")
                guard allowed else { return }
                do { try await session.run([hands]) }
                catch { gripStatus="Tracking unavailable"; log.event("hand_start_failed"); return }
            }
        } else {
            guard allowed else { return }
            do { try await session.run([hands]) }
            catch { gripStatus="Tracking unavailable"; log.event("hand_start_failed"); return }
        }
        #else
        guard allowed else { return }
        do { try await session.run([hands]) } catch { log.event("hand_start_failed"); return }
        #endif
        gripStatus = useLeft ? "Raise your left hand" : "Raise your right hand"
        hand = true
        log.event("hand_started")
        practice?.setHandAccess(true)
        for await event in hands.anchorUpdates {
            if Task.isCancelled || trackingCycle != cycle { break }
            let anchor = event.anchor
            let switching = anchor.chirality != (useLeft ? .left : .right)
            if switching {
                // Let the first intentional stroke select the paddle. Manual
                // selection and a rally already underway always keep their side.
                let tick = now
                guard automaticHand, mode != .friend, !pauseForPosition,
                      awaitingSwing || !handIsTracked || tick-lastHand > 0.20,
                      reliable(anchor), abs(tick-anchor.timestamp) < 0.09,
                      let other = model.mountedHandPose(from:anchor) else {
                    otherSwing.consume()
                    continue
                }
                otherSwing.observe(time:anchor.timestamp,
                    position:placement.local(other.palmPosition)*placement.scale)
                guard otherSwing.armed(at:tick) || !handIsTracked else { continue }
                let first = otherSwing
                useLeft.toggle()
                changeHand()
                swing = first
                log.event("swing_detected",["tick":Double(practice?.snapshot.tick ?? 0)],
                          tags:["selection":"auto"])
            }
            guard anchor.isTracked, let pose = model.mountedHandPose(from:anchor) else {
                if handIsTracked {
                    log.event("hand_lost")
                    gripStatus = useLeft ? "Raise your left hand" : "Raise your right hand"
                }
                handIsTracked = false
                lastTrackingTime = nil
                handPose = nil
                previous = nil
                resetSwing()
                continue
            }
            let received = now
            let captured = mode == .friend ? event.timestamp : anchor.timestamp
            if let previousTime = lastAnchorTime, captured > previousTime {
                log.sample("hand_gap_ms",(captured-previousTime)*1000)
            }
            let age = received-captured
            if age >= 0, age < 10 { log.sample("anchor_delivery_ms",age*1000) }
            let center = placement.paddle(grip:pose.palmPosition,direction:pose.fingerAxis)
            let orientation = placement.rotation.inverse * pose.orientation
            if mode != .friend {
                guard age >= -0.005, age <= 0.065, reliable(anchor), !pauseForPosition else {
                    resetSwing()
                    handPose = nil
                    previous = nil
                    lastTrackingTime = nil
                    if handIsTracked && !pauseForPosition {
                        gripStatus = "Keep your paddle hand visible"
                        handIsTracked = false
                    }
                    log.sample("hand_rejected",1)
                    continue
                }
                if let lastAnchorTime, captured <= lastAnchorTime { continue }
                timeline.observe(time:captured,position:center,orientation:orientation,scale:placement.scale,received:received)
                if mode == .wall {
                    measurePrediction(hands:hands,model:model,anchor:anchor,pose:pose,captured:event.timestamp)
                }
            }
            if !handIsTracked {
                log.event("hand_acquired")
                gripStatus=useLeft ? "Left paddle attached" : "Right paddle attached"
            }
            handIsTracked = true
            if let previousTime=lastTrackingTime, let handPose, captured>previousTime {
                let distance=length(center-handPose.position)*placement.scale
                log.sample("paddle_speed_mps",Double(distance)/(captured-previousTime))
            }
            if !trial && mode != .friend && playing && rematchAt == nil && !pauseForPosition && replayBegan == nil {
                let wasArmed = swing.armed(at:received)
                let palm = placement.local(pose.palmPosition) * placement.scale
                if abs(age) < 0.09 {
                    if !switching { swing.observe(time:captured,position:palm) }
                    if !wasArmed && swing.armed(at:received) {
                        log.event("swing_detected",["tick":Double(practice?.snapshot.tick ?? 0),
                                 "gap_physical_m":Double(length(ball-center)*placement.scale)])
                    }
                } else { resetSwing() }
            }
            lastAnchorTime = captured
            lastTrackingTime=captured
            handPose = .init(position:center,orientation:orientation)
            lastHand = received
        }
    }
}

struct RallySpace: View {
    let court: RallyCourt
    let model: TableTennisExperienceModel
    #if HK_MARKET && !targetEnvironment(simulator)
    @Environment(\.dismissWindow) private var closeWindow
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        #if HK_MARKET && !targetEnvironment(simulator)
        RealityView { content, attachments in
            await court.install(content)
            if let controls=attachments.entity(for:"court-controls") {
                content.add(controls)
                court.installPanel(controls)
            }
            if let cue = attachments.entity(for:"swing-cue") {
                content.add(cue)
                court.installCue(cue)
            }
            closeWindow(id:"market-entry")
        } attachments: {
            Attachment(id:"court-controls") { RallyControls(court:court) }
            Attachment(id:"swing-cue") {
                Text(court.swingCue).font(.title3.weight(.medium))
                    .padding(.horizontal,22).padding(.vertical,14).glassBackgroundEffect()
            }
        }
        .task { await court.simulate() }
        .task(id:court.trackingCycle) { await court.track(model) }
        .onDisappear {
            court.leave()
            openWindow(id:"market-entry")
        }
        #else
        RealityView { content in await court.install(content) }
            .task { await court.simulate() }
            .task(id:court.trackingCycle) { await court.track(model) }
            .onDisappear { court.leave() }
        #endif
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
            HStack {
                Button { court.placement.percent=max(40,court.placement.percent-5) } label: {
                    Image(systemName:"minus.magnifyingglass")
                }.accessibilityLabel("Zoom out")
                Text("\(court.placement.percent)%").monospacedDigit()
                Button { court.placement.percent=min(110,court.placement.percent+5) } label: {
                    Image(systemName:"plus.magnifyingglass")
                }.accessibilityLabel("Zoom in")
                Button("Fit & center") { court.fit() }
            }
            .onChange(of:court.placement.percent) { court.place() }
            HStack {
                Text("Near")
                Slider(value:$court.placement.offset,in:-0.10...1.3).frame(width:230)
                Text("Far")
            }
            .onChange(of:court.placement.offset) { court.place() }
            HStack {
                Picker("Paddle",selection:Binding(get:{ court.automaticHand ? 0 : court.useLeft ? 1:2 },
                    set:{ side in
                        court.automaticHand = side == 0
                        if side != 0 { court.useLeft = side == 1 }
                        court.changeHand()
                    })) {
                    Text("Auto").tag(0)
                    Text("Left").tag(1)
                    Text("Right").tag(2)
                }.pickerStyle(.segmented).frame(width:236)
                Text(court.gripStatus).font(.callout)
            }
            if court.mode != .friend {
                HStack {
                    Toggle("Edge assist",isOn:$court.edgeAssist)
                    if court.mode == .wall { Toggle("Weak stroke boost",isOn:$court.weakStrokeAssist) }
                    if court.lastMiss != nil {
                        Button(court.replayBegan == nil ? "Replay miss" : "Resume") { court.toggleMissReplay() }
                    }
                }.toggleStyle(.button)
            }
            HStack {
                Button(court.playing ? "Restart" : court.mode == .friend ? "Host" : "Serve") { court.start() }
                Button("Return") { court.requestReturn() }.disabled(!court.playing || court.replayBegan != nil).buttonStyle(.borderedProminent)
            }
        }.padding(20).glassBackgroundEffect()
    }
}
#endif
