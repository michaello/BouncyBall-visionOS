import RealityKit
import TableTennisPresentation

@main @MainActor enum FeedbackChecks {
    static func main() async throws {
        let audio = PracticeAudio()
        precondition(audio.ready)
        var config = TableTennisPresentationConfiguration.visionPro
        config.tableAsset = .folding
        let scene = TableTennisSceneRenderer(configuration:config)
        scene.showsTrainingEffects = false
        let player = scene.rootEntity.findEntity(named:"Left Paddle")!
        let fallback = player.findEntity(named:"Paddle Blade")!.visualBounds(relativeTo:player)
        precondition(distance(fallback.extents,PracticeBlade.half*2)<0.0001 && length(fallback.center)<0.0001)
        let blade = try await TableTennisSceneRenderer.installBlade(on:player)
        precondition(abs(blade.visualBounds(relativeTo:player).extents.x-fallback.extents.x) < 0.0001)
        let grip = blade.findEntity(named:"Front_ergonomic_handle_scale")!
        for scale:Float in [0.42,0.65,1,1.1] {
            let q = simd_quatf(angle:0.78,axis:normalize(SIMD3<Float>(0.2,0.7,0.1)))
            scene.rootEntity.scale = .init(repeating:scale)
            let palm = SIMD3<Float>(-0.9,0.24,0.2)
            let pivot = palm/scale + q.act([0,PracticeBlade.gripToCenter,0])
            for visible in [true,false,true] {
                scene.apply(.init(time:1,leftPaddle:.init(position:pivot,orientation:q),leftPaddleVisible:visible))
                precondition(player.isEnabled == visible)
                let midpoint = grip.visualBounds(relativeTo:player).center.y
                let center = player.convert(position:[0,midpoint,0],to:nil)
                precondition(distance(center,palm)<0.0001)
            }
        }
        // Validate routing with real resources and emitters, without playing sound.
        var materials = [PracticeAudio.Material]()
        var anchors = Set<ObjectIdentifier>()
        scene.spatialAudioHandler = { event, anchor in
            precondition(anchor.position == event.position && anchor.components.has(SpatialAudioComponent.self))
            anchors.insert(ObjectIdentifier(anchor))
            if let cue = audio.cue(event) { materials.append(cue.0) }
        }
        scene.handle(.paddleHit(position:[-1,0.32,0.15],intensity:0.5,time:1))
        scene.handle(.tableBounce(position:[-0.55,0,-0.12],intensity:0.5,time:1.2))
        scene.handle(.wallBounce(position:[0,0.28,0.2],intensity:0.6,time:1.4))
        scene.handle(.netContact(position:[0,0.12,-0.03],intensity:0.3,time:1.6))
        scene.handle(.netContact(position:.zero,intensity:0.2,time:1.61))
        scene.handle(.tableBounce(position:.zero,intensity:0.01,time:1.7))
        precondition(anchors.count == 4 && materials == [.rubber,.table,.board,.net])
        let low = audio.cue(.paddleHit(position:.zero,intensity:0.25,time:2))!
        let high = audio.cue(.paddleHit(position:.zero,intensity:0.85,time:2.1))!
        precondition(low.1 < high.1 && high.1 < 0)
        print("Loaded 4 impact buffers, verified positions, gain, chatter suppression, blade bounds and visibility")
    }
}
