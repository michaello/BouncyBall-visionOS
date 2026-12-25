import AVFAudio
import Darwin
import Dispatch
import Foundation
import RealityKit

private struct Stamp: Sendable {
    let origin = DispatchTime.now().uptimeNanoseconds
    func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - origin) * 1e-9 }
}

private struct Pose: Sendable {
    let id: Int
    let sample: Double
    let value: SIMD3<Float>
}

private struct Frame: Encodable {
    let index, sampleID: Int
    let sample, arrival, frame, simulation, simulationEnd: Double
    let collision, audioScheduled, audioRendered: Double?
    let audioPeak: Float?
    let renderSubmit, gpuComplete, estimatedDisplay, callbackMS: Double
    let rssBytes: UInt64
    let thermal: Int
    let contacts: [String]
    let pose, ball: SIMD3<Float>
}

private struct Trace: Encodable {
    let clock = "DispatchTime uptime seconds since origin"
    let targetHz = 90
    let inputHz = 120
    let limits = "Synthetic pose stream. Collision observed on step return. GPU completion observed on callback resumption. Display estimated by next ideal 90 Hz boundary. Manual audio rendering has no device output."
    let frames: [Frame]
}

private enum TimingError: Error {
    case memory, noInput, noImpact, audio
}

private func residentBytes() throws -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    guard status == KERN_SUCCESS else { throw TimingError.memory }
    return info.resident_size
}

private final class ImpactEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let impulse: AVAudioPCMBuffer
    private let output: AVAudioPCMBuffer

    init() throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1),
              let impulse = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512) else { throw TimingError.audio }
        self.impulse = impulse
        self.output = output
        impulse.frameLength = 512
        for i in 0..<512 {
            impulse.floatChannelData![0][i] = exp(-Float(i) / 85) * sin(Float(i) * 0.23) * 0.25
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        guard engine.isInManualRenderingMode else { throw TimingError.audio }
        try engine.start()
        player.play()
    }

    func impact(_ clock: Stamp) throws -> (Double, Double, Float) {
        player.scheduleBuffer(impulse, at: nil, options: [], completionHandler: nil)
        let scheduled = clock.now()
        guard try engine.renderOffline(512, to: output) == .success else { throw TimingError.audio }
        let rendered = clock.now()
        let samples = UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))
        let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
        guard peak > 0 else { throw TimingError.audio }
        return (scheduled,rendered,peak)
    }

    deinit {
        player.stop()
        engine.stop()
    }
}

@main @MainActor
struct Timing {
    static func main() async throws {
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let destination = URL(fileURLWithPath: CommandLine.arguments[2])
        let capture = try Capture()
        let table = try await Entity(contentsOf: input.appendingPathComponent("Mapped.usdc"))
        let paddle = try await Entity(contentsOf: input.appendingPathComponent("AuthoredPaddle.usdc"))
        paddle.scale = .init(repeating: 0.48)
        paddle.orientation = simd_quatf(angle: -.pi/2,axis:[0,1,0])
        let sphere = ModelEntity(mesh:.generateSphere(radius:0.02),materials:[SimpleMaterial(color:.white,roughness:0.32,isMetallic:false)])
        let light = DirectionalLight()
        light.light.intensity = 1600
        light.look(at:[0,0.65,0],from:[1.2,3.7,2],relativeTo:nil)
        light.shadow = DirectionalLightComponent.Shadow()
        capture.renderer.lighting.resource = try await StudioLight.environment()
        capture.renderer.lighting.intensityExponent = 1
        for entity in [table,paddle,sphere,light] { capture.renderer.entities.append(entity) }
        capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/42)
        capture.camera.look(at:[0,0.88,0], from:[-2.45,2.41,2.75], relativeTo:nil)
        let audio = try ImpactEngine()
        let config = TableTennisPhysicsController.Configuration.tableTennis(radius:0.02,hasWalls:false,
            wallHalfExtent:2,hasNet:true,netBaseY:0.76,netHalfWidth:0.915,
            tableHalfLength:1.37,tableHalfWidth:0.7625,tableSurfaceY:0.76,floorY:0)
        func feed(_ direction: Float) -> TableTennisPhysicsController {
            TableTennisPhysicsController(configuration:config,position:[-direction,1.03,0.12],
                                         velocity:[direction*3.2,1.2,-0.3],angularVelocity:[0,12,-20*direction])
        }
        var sim = feed(1)
        for _ in 0..<5 { _ = try await capture.render() }

        var frames = [Frame]()
        frames.reserveCapacity(360)
        let clock = Stamp()
        let (stream,source) = AsyncStream<Pose>.makeStream(bufferingPolicy:.bufferingNewest(1))
        let producer = Task.detached(priority:.userInitiated) {
            var n = 0
            while !Task.isCancelled {
                let time = clock.now()
                let t = Float(n)/120
                source.yield(Pose(id:n,sample:time,value:[-1 + 0.08*sin(8*t),1.1,0.22*sin(3*t)]))
                n += 1
                let delay = Double(n)/120 - clock.now()
                if delay > 0 { try await Task.sleep(nanoseconds:UInt64(delay*1e9)) }
            }
        }
        defer { producer.cancel(); source.finish() }
        var iterator = stream.makeAsyncIterator()
        var previous = -1.0
        for i in 0..<360 {
            let delay = previous + 1.0/90 - clock.now()
            if delay > 0 { try await Task.sleep(nanoseconds:UInt64(delay*1e9)) }
            guard let pose = await iterator.next() else { throw TimingError.noInput }
            let arrival = clock.now()
            let frame = clock.now()
            previous = frame
            paddle.position = pose.value
            if i > 0 && i % 90 == 0 { sim = feed(i % 180 == 0 ? 1 : -1) }
            let simulation = clock.now()
            var contacts = [String]()
            var collision: Double?
            // Keep production physics at 120 Hz against the 90 Hz render target.
            for _ in (i*4/3)..<((i+1)*4/3) {
                let events = sim.step(dt:1/120)
                if !events.contacts.isEmpty {
                    if collision == nil { collision = clock.now() }
                    contacts += events.contacts.map { $0.kind.rawValue }
                }
            }
            let end = clock.now()
            var scheduled, rendered: Double?
            var peak: Float?
            if collision != nil { (scheduled,rendered,peak) = try audio.impact(clock) }
            sphere.position = sim.position
            let submit = clock.now()
            let callbackMS = try await capture.render()
            let complete = clock.now()
            frames.append(Frame(index:i,sampleID:pose.id,sample:pose.sample,arrival:arrival,frame:frame,
                simulation:simulation,simulationEnd:end,collision:collision,audioScheduled:scheduled,
                audioRendered:rendered,audioPeak:peak,renderSubmit:submit,gpuComplete:complete,
                estimatedDisplay:ceil(complete*90)/90,callbackMS:callbackMS,rssBytes:try residentBytes(),
                thermal:ProcessInfo.processInfo.thermalState.rawValue,contacts:contacts,pose:pose.value,ball:sim.position))
        }
        try JSONEncoder().encode(Trace(frames:frames)).write(to:destination)
        let hits = frames.filter { $0.collision != nil }
        guard !hits.isEmpty else { throw TimingError.noImpact }
        print("Offscreen frames",frames.count,"impact frames",hits.count,"elapsed seconds",clock.now())
    }
}
