import BouncyBallCore
import simd

struct CourtPlacement {
    static let sizes = [100,85,65,42]
    static func assisted(_ frame: LocalMatch.Snapshot, pending: Bool) -> Bool {
        pending && frame.ready == .left && frame.position.x < -0.78 && frame.velocity.x < 0
    }
    var percent = 100
    var offset: Float = 0
    var scale: Float { Float(percent)/100 }
    var rotation: simd_quatf { simd_quatf(angle:.pi/2,axis:[0,1,0]) }
    // Preserve a reachable top even when the court is reduced.
    var center: SIMD3<Float> { [0,0.76,-1.37*scale-0.52-offset] }
    func local(_ world: SIMD3<Float>) -> SIMD3<Float> {
        rotation.inverse.act(world-center)/scale
    }
}
