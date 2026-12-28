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

    // Additional speed in physical metres per second, along the blade normal.
    // Fade in above tracking noise and taper to zero for full strokes.
    var weakStrokeBoost: Float {
        guard velocity.x > 0.10, dot(velocity,normal) > 0 else { return 0 }
        let engagement = min(1,(velocity.x - 0.10) / 0.30)
        let taper = min(1,max(0,(1.30 - length(velocity)) / 0.90))
        return 0.80 * engagement * taper
    }

    // Contact location and visual reach offsets never enter the impulse.
    func rebound(incoming: V, spin: V, radius: Float,
                 speedAssist: Bool) -> (velocity: V, angularVelocity: V)? {
        let face = normal
        guard length_squared(orientation.vector) > 0.0001, length_squared(face).isFinite,
              length_squared(velocity).isFinite, length_squared(incoming).isFinite,
              length_squared(spin).isFinite, radius.isFinite, radius > 0,
              dot(incoming - velocity,face) < -0.001 else { return nil }
        let bat = speedAssist ? velocity + face * weakStrokeBoost : velocity
        return PaddleSweep.rebound(ballVelocity:incoming, ballSpin:spin,
                                    paddleVelocity:bat, faceNormal:face, radius:radius)
    }
}

extension PracticeSession {
    @discardableResult
    func strikeWall(lateral: Float, stroke: WallStroke, speedAssist: Bool) -> Bool {
        guard mode == .wall else { return false }
        let frame = snapshot
        guard let shot = stroke.rebound(incoming:frame.velocity,
                                        spin:frame.spin, radius:LocalMatch.court.radius,
                                        speedAssist:speedAssist) else { return false }
        return applyWallHit(lateral:lateral,velocity:shot.velocity,spin:shot.angularVelocity)
    }
}
