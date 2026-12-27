import Foundation
import simd

/// Court coordinates: +X toward the board, +Y up, +Z to the player's right.
struct WallStroke {
    typealias V = SIMD3<Float>
    let orientation: simd_quatf
    let velocity: V

    var normal: V {
        let face = simd_normalize(orientation).act(V(0,0,-1))
        // Either rubber face may be leading, including on a backhand.
        return face.x < 0 ? -face : face
    }

    /// Use captured anchor times. The projected reach and the moving assist
    /// target are display offsets and must never become racket speed.
    struct Motion {
        private var last: (time: Double, position: V)?
        private(set) var velocity = V.zero

        mutating func sample(time: Double, blade: V) {
            guard time.isFinite, length_squared(blade).isFinite else { self = .init(); return }
            defer { last = (time,blade) }
            guard let last else { return }
            let dt = Float(time - last.time)
            guard dt >= 0.002, dt <= 0.09 else { velocity = .zero; return }
            let instant = (blade - last.position) / dt
            guard length(instant) < 10 else { velocity = .zero; return }
            velocity += (instant - velocity) * (1 - exp(-dt/0.025))
        }
    }

    func rebound(position: V, incoming: V, spin: V, radius: Float,
                 assisted: Bool) -> (velocity: V, angularVelocity: V)? {
        guard length_squared(orientation.vector) > 0.0001, length_squared(velocity).isFinite,
              length_squared(normal).isFinite else { return nil }
        var face = normal
        var bat = velocity
        if assisted {
            // Compress extreme wrist angles without pointing the bat at a target.
            // Sideways brushing and tilt remain signed throughout the stroke.
            let yaw = 0.50 * tanh(atan2(face.z,face.x) / 0.62)
            let pitch = 0.33 * tanh(asin(min(1,max(-1,face.y))) / 0.42)
            face = normalize(V(1,tan(pitch),tan(yaw)))
            bat.x = 0.85 + max(0,velocity.x)*0.66
        }
        guard dot(incoming - bat,face) < -0.001 else { return nil }
        var shot = PaddleSweep.rebound(ballVelocity:incoming, ballSpin:spin,
                                       paddleVelocity:bat, faceNormal:face, radius:radius)
        if assisted {
            // Supply some lift for short guided swings. Leave lateral motion
            // and the rubber's tangential spin response entirely to the impulse.
            shot.velocity.x = max(1.75,shot.velocity.x)
            let flight = min(0.52,max(0.16,-position.x / shot.velocity.x))
            let lift = (0.30-position.y)/flight + 4.9*flight
            shot.velocity.y += 0.68*lift
        }
        return shot
    }
}

extension PracticeSession {
    @discardableResult
    func strikeWall(lateral: Float, stroke: WallStroke, assisted: Bool) -> Bool {
        guard mode == .wall else { return false }
        let frame = snapshot
        guard let shot = stroke.rebound(position:frame.position, incoming:frame.velocity,
                                        spin:frame.spin, radius:LocalMatch.court.radius,
                                        assisted:assisted) else { return false }
        return applyWallHit(lateral:lateral,velocity:shot.velocity,spin:shot.angularVelocity)
    }
}
