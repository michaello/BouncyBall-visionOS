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
    var feet = SIMD3<Float>.zero
    var yaw: Float = 0
    var facing: simd_quatf { simd_quatf(angle:yaw,axis:[0,1,0]) }
    var rotation: simd_quatf { simd_quatf(angle:yaw + .pi/2,axis:[0,1,0]) }
    private(set) var fittedDepth: Float = 0.52
    var nearEdge: Float { max(0.42, fittedDepth + offset) }

    // Fit once before a local drill. Bring the edge within a short drive of
    // the resting blade without changing the player's grip or court scale.
    mutating func fitReach(blade: SIMD3<Float>) -> Bool {
        guard length_squared(blade).isFinite, (0.05...0.75).contains(blade.y*scale),
              abs(blade.z*scale) <= 0.55 else { return false }
        let depth = nearEdge - offset + (blade.x+1.37)*scale
        guard (0.12...0.9).contains(depth) else { return false }
        let old = nearEdge
        fittedDepth = min(0.52,max(0.34,depth + 0.04))
        return abs(old-nearEdge) > 0.0001
    }

    mutating func resetFit() { fittedDepth = 0.52 }

    mutating func align(head: SIMD3<Float>, forward: SIMD3<Float>) {
        guard head.x.isFinite, head.z.isFinite, forward.x.isFinite, forward.z.isFinite,
              length_squared(SIMD2(forward.x,forward.z)) > 0.04 else { return }
        feet = [head.x,0,head.z]
        yaw = atan2(-forward.x,-forward.z)
    }
    // Translate the strike plane with the table so backing it up never
    // requires walking forward or stretching beyond a comfortable swing.
    func paddle(grip: SIMD3<Float>, direction: SIMD3<Float>) -> SIMD3<Float> {
        let blade = grip + direction * (0.115 * scale)
        let reach = facing.act(SIMD3<Float>(0,0,-offset))
        return local(blade + reach)
    }
    // Preserve a reachable top even when the court is reduced.
    var center: SIMD3<Float> { feet + facing.act([0,0.76,-1.37*scale-nearEdge]) }
    func local(_ world: SIMD3<Float>) -> SIMD3<Float> {
        rotation.inverse.act(world-center)/scale
    }
}

/// Ignore sways, leaning in and looking around. Recover only after standing still.
struct CourtRecovery {
    private var parked: (time: Double, position: SIMD2<Float>)?
    mutating func update(time: Double, displacement: SIMD2<Float>) -> Bool {
        guard length(displacement) > 0.48 else {
            parked = nil
            return false
        }
        guard let parked, time >= parked.time, distance(parked.position,displacement) < 0.075 else {
            parked = (time,displacement)
            return false
        }
        guard time - parked.time >= 1.0 else { return false }
        self.parked = nil
        return true
    }
}
