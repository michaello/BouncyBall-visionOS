#if os(visionOS)
import Foundation
import simd

extension TableTennisExperienceModel {
    func logHandHitReject(
        reason: String,
        distance: Float,
        speed: Float,
        angularSpeed: Float,
        energy: Float,
        paddleStep: Float,
        now: TimeInterval,
        faceDot: Float? = nil,
        approachDot: Float? = nil
    ) {
        guard distance < 0.55 else { return }
        guard now - lastHandHitRejectLogTime > 0.35 else { return }
        lastHandHitRejectLogTime = now
        appendHandTraceEvent(
            kind: "handHitReject",
            status: reason,
            note: String(
                format: "distance %.3f speed %.3f angular %.3f energy %.3f step %.4f faceDot %.3f approachDot %.3f ball %.3f %.3f %.3f paddle %.3f %.3f %.3f",
                distance,
                speed,
                angularSpeed,
                energy,
                paddleStep,
                faceDot ?? -999,
                approachDot ?? -999,
                simulation.position.x,
                simulation.position.y,
                simulation.position.z,
                mountedHandPaddlePosition?.x ?? 0,
                mountedHandPaddlePosition?.y ?? 0,
                mountedHandPaddlePosition?.z ?? 0
            ),
            sequence: handTraceSequence,
            paddlePosition: mountedHandPaddlePosition,
            paddleVelocity: mountedHandPaddleVelocity,
            paddleAngularSpeed: angularSpeed,
            ballPosition: simulation.position,
            ballVelocity: simulation.velocity,
            ballAngularVelocity: simulation.angularVelocity,
            hitDistance: distance,
            swingEnergy: energy,
            paddleStep: paddleStep,
            hitRejectReason: reason,
            isArmed: mountedHandPoseCountSinceNeutral >= 12 && now >= mountedHandHitArmedAt
        )
    }
}
#endif
