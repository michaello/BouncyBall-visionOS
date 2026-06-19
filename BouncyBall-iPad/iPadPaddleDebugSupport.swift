#if !os(visionOS)
import Foundation
import SwiftUI
import simd

enum iPadCameraDebugScenario: String, CaseIterable, Identifiable {
    case vertical = "Vertical"
    case horizontal = "Horizontal"
    case twist = "Twist"
    case smash = "Smash"
    case jitter = "Jitter"
    case capturedLog = "Captured"

    var id: String { rawValue }

    var duration: TimeInterval {
        switch self {
        case .smash:
            return 1.4
        case .capturedLog:
            return iPadCapturedLogReplay.shared.duration
        default:
            return 2.4
        }
    }

    func sample(at elapsed: TimeInterval, sequence: UInt64) -> iPadCameraHandSample {
        let period = max(duration, 0.001)
        let phase = Float((elapsed.truncatingRemainder(dividingBy: period)) / period)
        let anglePhase = phase * Float.pi * 2
        let smooth = (sin(anglePhase - Float.pi * 0.5) + 1) * 0.5
        let source = "ReplaySynthetic"
        let timestamp = Date().timeIntervalSinceReferenceDate

        var wrist = SIMD2<Float>(0.48, 0.52)
        var velocity = SIMD2<Float>(0, 0)
        var twist: Float = 0
        var confidence: Float = 0.98

        switch self {
        case .vertical:
            wrist.y = 0.16 + smooth * 0.70
            velocity.y = cos(anglePhase - Float.pi * 0.5) * 0.70 * Float.pi * 2 / Float(period)
        case .horizontal:
            wrist.x = 0.18 + smooth * 0.64
            velocity.x = cos(anglePhase - Float.pi * 0.5) * 0.64 * Float.pi * 2 / Float(period)
        case .twist:
            twist = (smooth - 0.5) * 1.9
            velocity = .zero
        case .smash:
            let local = phase
            if local < 0.30 {
                wrist = SIMD2<Float>(0.48, 0.76)
                velocity = .zero
            } else if local < 0.55 {
                let u = (local - 0.30) / 0.25
                wrist = SIMD2<Float>(0.48 + u * 0.06, 0.76 - u * 0.58)
                velocity = SIMD2<Float>(0.06 / 0.35, -0.58 / 0.35)
                twist = -0.35
            } else if local < 0.78 {
                let u = (local - 0.55) / 0.23
                wrist = SIMD2<Float>(0.54 - u * 0.05, 0.18 + u * 0.38)
                velocity = SIMD2<Float>(-0.05 / 0.32, 0.38 / 0.32)
                twist = -0.15
            } else {
                wrist = SIMD2<Float>(0.49, 0.56)
                velocity = .zero
            }
        case .jitter:
            wrist = SIMD2<Float>(
                0.48 + sin(anglePhase * 4.0) * 0.055 + sin(anglePhase * 11.0) * 0.015,
                0.52 + cos(anglePhase * 3.0) * 0.055 + sin(anglePhase * 9.0) * 0.014
            )
            velocity = SIMD2<Float>(
                cos(anglePhase * 4.0) * 0.055 * 4.0 + cos(anglePhase * 11.0) * 0.015 * 11.0,
                -sin(anglePhase * 3.0) * 0.055 * 3.0 + cos(anglePhase * 9.0) * 0.014 * 9.0
            ) * Float.pi * 2 / Float(period)
            confidence = 0.92
        case .capturedLog:
            if let sample = iPadCapturedLogReplay.shared.sample(at: elapsed, sequence: sequence) {
                return sample
            }
            wrist = SIMD2<Float>(0.37, 0.53)
            velocity = .zero
            confidence = 0.62
        }

        wrist = SIMD2<Float>(clampFloat(wrist.x, 0.04, 0.96), clampFloat(wrist.y, 0.04, 0.96))
        let points = Self.handPoints(wrist: wrist, twist: twist, confidence: confidence)
        let pointMap = Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0) })
        let index = pointMap["indexMCP"] ?? iPadHandDebugPoint(id: "indexMCP", x: wrist.x + 0.03, y: wrist.y + 0.17, confidence: confidence)
        let middle = pointMap["middleMCP"] ?? iPadHandDebugPoint(id: "middleMCP", x: wrist.x, y: wrist.y + 0.18, confidence: confidence)
        let center = points.reduce(SIMD2<Float>(0, 0)) { partial, point in
            partial + SIMD2<Float>(point.x, point.y)
        } / max(Float(points.count), 1)

        return iPadCameraHandSample(
            sequence: sequence,
            timestamp: timestamp,
            centerX: center.x,
            centerY: center.y,
            wristX: wrist.x,
            wristY: wrist.y,
            indexKnuckleX: index.x,
            indexKnuckleY: index.y,
            middleKnuckleX: middle.x,
            middleKnuckleY: middle.y,
            velocityX: velocity.x,
            velocityY: velocity.y,
            confidence: confidence,
            depthMeters: nil,
            depthAvailable: false,
            source: source,
            debugPoints: points,
            debugSegment: rawValue
        )
    }

    static func handPoints(wrist: SIMD2<Float>, twist: Float, confidence: Float) -> [iPadHandDebugPoint] {
        let local: [(String, SIMD2<Float>)] = [
            ("wrist", SIMD2<Float>(0.00, 0.00)),
            ("thumbCMC", SIMD2<Float>(-0.075, 0.070)),
            ("thumbMP", SIMD2<Float>(-0.125, 0.115)),
            ("thumbIP", SIMD2<Float>(-0.155, 0.155)),
            ("thumbTip", SIMD2<Float>(-0.180, 0.200)),
            ("indexMCP", SIMD2<Float>(-0.045, 0.160)),
            ("indexPIP", SIMD2<Float>(-0.060, 0.235)),
            ("indexDIP", SIMD2<Float>(-0.070, 0.295)),
            ("indexTip", SIMD2<Float>(-0.080, 0.350)),
            ("middleMCP", SIMD2<Float>(0.000, 0.175)),
            ("middlePIP", SIMD2<Float>(0.000, 0.260)),
            ("middleDIP", SIMD2<Float>(0.000, 0.325)),
            ("middleTip", SIMD2<Float>(0.000, 0.385)),
            ("ringMCP", SIMD2<Float>(0.045, 0.155)),
            ("ringPIP", SIMD2<Float>(0.060, 0.230)),
            ("ringDIP", SIMD2<Float>(0.070, 0.285)),
            ("ringTip", SIMD2<Float>(0.080, 0.335)),
            ("littleMCP", SIMD2<Float>(0.085, 0.125)),
            ("littlePIP", SIMD2<Float>(0.110, 0.185)),
            ("littleDIP", SIMD2<Float>(0.125, 0.230)),
            ("littleTip", SIMD2<Float>(0.140, 0.270))
        ]

        let cosine = cos(twist)
        let sine = sin(twist)
        return local.map { id, offset in
            let rotated = SIMD2<Float>(
                offset.x * cosine - offset.y * sine,
                offset.x * sine + offset.y * cosine
            )
            return iPadHandDebugPoint(
                id: id,
                x: clampFloat(wrist.x + rotated.x, 0.02, 0.98),
                y: clampFloat(wrist.y + rotated.y, 0.02, 0.98),
                confidence: confidence
            )
        }
    }
}
#endif
