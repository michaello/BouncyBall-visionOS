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
    private var pointFilter = iPadOneEuroPointFilter(minimumCutoff: 5.0, beta: 0.5)

    mutating func reset() {
        filteredPoint = nil
        lastFilteredPoint = nil
        smoothedVelocity = .zero
        lastTime = nil
        pointFilter.reset()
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

        let filteredXY = pointFilter.update(SIMD2<Float>(limited.x, limited.y), timestamp: now)
        let alpha = pointFilter.lastAlpha
        let next = SIMD3<Float>(filteredXY.x, filteredXY.y, limited.z)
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

private struct iPadOneEuroPointFilter {
    var minimumCutoff: Float
    var beta: Float
    var derivativeCutoff: Float = 1.0
    private var previousValue: SIMD2<Float>?
    private var previousDerivative = SIMD2<Float>(0, 0)
    private var lastTime: TimeInterval?
    private(set) var lastAlpha: Float = 1

    init(minimumCutoff: Float, beta: Float, derivativeCutoff: Float = 1.0) {
        self.minimumCutoff = minimumCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
    }

    mutating func reset() {
        previousValue = nil
        previousDerivative = SIMD2<Float>(0, 0)
        lastTime = nil
        lastAlpha = 1
    }

    mutating func update(_ value: SIMD2<Float>, timestamp: TimeInterval) -> SIMD2<Float> {
        let dt = max(Float(timestamp - (lastTime ?? timestamp)), 1.0 / 120.0)
        guard let previousValue else {
            self.previousValue = value
            lastTime = timestamp
            lastAlpha = 1
            return value
        }

        let derivative = (value - previousValue) / dt
        let derivativeAlpha = Self.alpha(cutoff: derivativeCutoff, dt: dt)
        let derivativeHat = previousDerivative + (derivative - previousDerivative) * derivativeAlpha
        let cutoff = minimumCutoff + beta * length(derivativeHat)
        let alpha = Self.alpha(cutoff: cutoff, dt: dt)
        let filtered = previousValue + (value - previousValue) * alpha
        self.previousValue = filtered
        previousDerivative = derivativeHat
        lastTime = timestamp
        lastAlpha = alpha
        return filtered
    }

    private static func alpha(cutoff: Float, dt: Float) -> Float {
        let tau = 1.0 / (2.0 * Float.pi * max(cutoff, 0.0001))
        return 1.0 / (1.0 + tau / max(dt, 0.0001))
    }
}

func clampFloat(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
    max(lower, min(value, upper))
}
#endif
