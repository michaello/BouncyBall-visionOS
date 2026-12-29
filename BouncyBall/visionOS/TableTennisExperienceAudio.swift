#if os(visionOS)
import RealityKit
import AVFAudio
import simd

extension TableTennisExperienceModel {
    func setupSpatialAudio() {
        if paddleHitAudioResource == nil {
            paddleHitAudioResource = PracticeAudio.makeImpactAudioResource(frequency: 1750, duration: 0.055, noiseMix: 0.30)
            tableBounceAudioResource = PracticeAudio.makeImpactAudioResource(frequency: 780, duration: 0.08, noiseMix: 0.18)
            netHitAudioResource = PracticeAudio.makeImpactAudioResource(frequency: 260, duration: 0.10, noiseMix: 0.72)
        }
        ballEntity?.components.set(SpatialAudioComponent(gain: 0))
        let loaded = paddleHitAudioResource != nil && tableBounceAudioResource != nil && netHitAudioResource != nil
        spatialAudioStatus = loaded ? "Spatial audio ready" : "Audio synthesis failed"
    }

    func playContactAudio(_ contacts: [TableTennisMatchSimulation.ContactEvent], now: TimeInterval) {
        for contact in contacts {
            guard contact.impactSpeed > 0.25 else { continue }
            let resource: AudioBufferResource?
            var extraGain: Double = 0
            switch contact.kind {
            case .table, .side:
                resource = tableBounceAudioResource
            case .floor:
                resource = tableBounceAudioResource
                extraGain = -9
            case .net:
                resource = netHitAudioResource
            case .wall:
                resource = tableBounceAudioResource
                extraGain = -2
            }
            playBallAudio(resource, impactSpeed: contact.impactSpeed, extraGain: extraGain, throttleKey: contact.kind.label, now: now)
        }
    }

    func playPaddleHitAudio(speed: Float, now: TimeInterval) {
        playBallAudio(paddleHitAudioResource, impactSpeed: speed, extraGain: 0, throttleKey: "Paddle", now: now)
    }

    private func playBallAudio(_ resource: AudioBufferResource?, impactSpeed: Float, extraGain: Double, throttleKey: String, now: TimeInterval) {
        guard let resource, let ballEntity else { return }
        if let lastTime = lastContactAudioTimes[throttleKey], now - lastTime < 0.07 {
            return
        }
        lastContactAudioTimes[throttleKey] = now
        let normalized = Double(max(0, min(1, impactSpeed / 5)))
        let controller = ballEntity.playAudio(resource)
        controller.gain = -22 + 22 * normalized + extraGain
    }

}
#endif
