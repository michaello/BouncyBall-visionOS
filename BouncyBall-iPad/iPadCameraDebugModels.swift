#if !os(visionOS)
import Foundation
import SwiftUI
import simd

struct iPadCameraFilterResult: Equatable, Sendable {
    var rawPoint: SIMD3<Float>
    var limitedPoint: SIMD3<Float>
    var filteredPoint: SIMD3<Float>
    var velocity: SIMD2<Float>
    var jump: Float
    var alpha: Float
}

struct iPadCameraDebugFrame: Equatable, Sendable {
    var scenario: String
    var source: String
    var segment: String?
    var sequence: UInt64
    var rawPoint: SIMD3<Float>
    var limitedPoint: SIMD3<Float>
    var filteredPoint: SIMD3<Float>
    var neutralPoint: SIMD3<Float>
    var velocity: SIMD2<Float>
    var targetPaddle: SIMD3<Float>
    var renderedPaddle: SIMD3<Float>
    var renderedStep: Float
    var ball: SIMD3<Float>
    var yaw: Float
    var pitch: Float
    var depthDelta: Float
    var hitState: String
    var confidence: Float
    var alpha: Float
    var jump: Float
    var points: [iPadHandDebugPoint]
}

struct iPadCameraPaddleFilter {
    private var filteredPoint: SIMD3<Float>?
    private var lastFilteredPoint: SIMD3<Float>?
    private var smoothedVelocity = SIMD2<Float>(0, 0)
    private var lastTime: TimeInterval?

    mutating func reset() {
        filteredPoint = nil
        lastFilteredPoint = nil
        smoothedVelocity = .zero
        lastTime = nil
    }

    mutating func update(rawPoint: SIMD3<Float>, confidence: Float, now: TimeInterval) -> iPadCameraFilterResult {
        let dt = max(Float(now - (lastTime ?? now)), 1.0 / 120.0)
        let previous = filteredPoint ?? rawPoint
        let delta = rawPoint - previous
        let distance = length(delta)
        let lowConfidenceJump = distance > 0.36 && confidence < 0.30
        let jumpLimit: Float = lowConfidenceJump ? 4.4 : 12.0
        let maxStep = max(0.075, min(0.32, dt * jumpLimit))
        let limited: SIMD3<Float>
        if distance > maxStep, distance > 0.0001 {
            limited = previous + simd_normalize(delta) * maxStep
        } else {
            limited = rawPoint
        }

        let limitedDistance = length(limited - previous)
        let speed = limitedDistance / dt
        let confidenceFactor = clampFloat((confidence - 0.14) / 0.56, 0, 1)
        let jitterDeadband: Float = confidence < 0.36 ? 0.010 : 0.005
        let suspiciousJump = lowConfidenceJump
        let alpha: Float
        if suspiciousJump {
            alpha = 0.20 + confidenceFactor * 0.18
        } else if limitedDistance < jitterDeadband {
            alpha = 0.16 + confidenceFactor * 0.12
        } else {
            alpha = clampFloat(0.34 + speed * 0.055 + confidenceFactor * 0.18, 0.36, 0.86)
        }
        let next = previous + (limited - previous) * alpha
        let previousForVelocity = lastFilteredPoint ?? previous
        let instantVelocity = SIMD2<Float>(
            (next.x - previousForVelocity.x) / dt,
            (next.y - previousForVelocity.y) / dt
        )
        let velocityAlpha = confidence < 0.36 ? Float(0.22) : Float(0.36)
        let velocity = smoothedVelocity + (instantVelocity - smoothedVelocity) * velocityAlpha

        lastFilteredPoint = next
        filteredPoint = next
        smoothedVelocity = velocity
        lastTime = now

        return iPadCameraFilterResult(
            rawPoint: rawPoint,
            limitedPoint: limited,
            filteredPoint: next,
            velocity: velocity,
            jump: distance,
            alpha: alpha
        )
    }
}

func clampFloat(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
    max(lower, min(value, upper))
}
#endif
