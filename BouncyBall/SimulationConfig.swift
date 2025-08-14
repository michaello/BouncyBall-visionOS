import Foundation

struct SimulationConfig: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let worldScale: Float
    let dropHeight: Float
    let radius: Float
    let params: PhysicsManager.PhysicsParams
}