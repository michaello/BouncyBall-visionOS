import Foundation

struct Fixture: Codable {
    let id: String
    let p, v, w: SIMD3<Float>
    let obstacle: String
    let paddleSpeed: Float
    let duration: Double
}

struct Sample: Codable {
    let t: Double
    let p, v, w: SIMD3<Float>
}

struct Trace: Codable {
    let id: String
    let hz, cpuSeconds: Double
    let samples: [Sample]
}
