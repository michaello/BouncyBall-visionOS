#if os(visionOS) || os(macOS)
import RealityKit
import AVFAudio
import TableTennisPresentation

/// Emitters are pooled by TableTennisSceneRenderer in court coordinates.
/// Suppress chatter per surface so a board strike never swallows a bounce.
@MainActor
final class PracticeAudio {
    enum Material: CaseIterable { case rubber, table, board, net }
    private var last = [Material:Double]()
    private var resources = [Material:AudioBufferResource]()

    init() {
        resources[.rubber] = Self.makeImpactAudioResource(frequency:1750,duration:0.055,noiseMix:0.30)
        resources[.table] = Self.makeImpactAudioResource(frequency:780,duration:0.08,noiseMix:0.18)
        resources[.board] = Self.makeImpactAudioResource(frequency:475,duration:0.095,noiseMix:0.24)
        resources[.net] = Self.makeImpactAudioResource(frequency:260,duration:0.10,noiseMix:0.72)
    }

    var ready: Bool { resources.count == Material.allCases.count }

    func cue(_ event: TableTennisPresentationEvent) -> (Material,Double)? {
        let material: Material
        let intensity: Float
        switch event {
        case .paddleHit(_,let value,_): material = .rubber; intensity = value
        case .wallBounce(_,let value,_): material = .board; intensity = value
        case .tableBounce(_,let value,_): material = .table; intensity = value
        case .netContact(_,let value,_): material = .net; intensity = value
        default: return nil
        }
        guard intensity.isFinite, intensity > 0.04,
              event.time - (last[material] ?? -.infinity) >= 0.045 else { return nil }
        last[material] = event.time
        return (material,-28 + 24 * sqrt(Double(min(1,intensity))))
    }

    func play(_ event: TableTennisPresentationEvent, on anchor: Entity) {
        guard let (material,gain) = cue(event), let resource = resources[material] else { return }
        let controller = anchor.prepareAudio(resource)
        controller.gain = gain
        controller.play()
    }

    // Short decaying tone plus a touch of noise, so no sound assets need bundling.
    static func makeImpactAudioResource(frequency: Double, duration: Double, noiseMix: Double) -> AudioBufferResource? {
        let sampleRate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frameCount

        var noiseState: UInt32 = 0x2F6E2B1
        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            let envelope = exp(-time * (5.5 / duration))
            let attack = min(1, time / 0.002)
            noiseState = noiseState &* 1_664_525 &+ 1_013_904_223
            let noise = (Double(noiseState) / Double(UInt32.max)) * 2 - 1
            let tone = sin(2 * .pi * frequency * time) * (1 - noiseMix) + noise * noiseMix
            samples[frame] = Float(tone * envelope * attack * 0.85)
        }

        return try? AudioBufferResource(buffer: buffer)
    }
}
#endif
