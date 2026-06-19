import Foundation

enum PhysicsMode: String, Hashable {
    case hybridRealityKitTableTennis = "Hybrid RK"
    case nativeRealityKit = "RK corrected"
    case nativeNoCorrection = "RK pure"
    case customKinematic = "Custom"
}

struct SimulationConfig: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let worldScale: Float
    let dropHeight: Float
    let radius: Float
    let params: PhysicsManager.PhysicsParams
    var physicsMode: PhysicsMode = .nativeRealityKit
    var hasWalls: Bool = false
    var wallHalfExtent: Float = 0.45
    var wallHeight: Float = 0.04
    var autoHitAfterDrop: Bool = false
    var hitSpeed: Float = 2.6
}
