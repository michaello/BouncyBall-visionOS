#if !os(visionOS)
import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision
import os
import simd

extension iPadCameraFrameDelegate {
    func makeMotionSample(from sampleBuffer: CMSampleBuffer, timestamp: TimeInterval) -> iPadCameraHandSample? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width > 0, height > 0 else { return nil }

        let step = max(6, min(width, height) / 72)
        let gridWidth = max(1, width / step)
        let gridHeight = max(1, height / step)
        let sameGrid = previousMotionGridSize.x == gridWidth && previousMotionGridSize.y == gridHeight
        let previousGrid = sameGrid ? previousMotionGrid : nil

        var grid: [UInt8] = []
        grid.reserveCapacity(gridWidth * gridHeight)
        var weightedX: Float = 0
        var weightedY: Float = 0
        var totalWeight: Float = 0
        var changedCount = 0
        var index = 0

        for gy in 0..<gridHeight {
            let y = min(gy * step, height - 1)
            let row = baseAddress.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for gx in 0..<gridWidth {
                let x = min(gx * step, width - 1)
                let offset = x * 4
                let blue = UInt16(row[offset])
                let green = UInt16(row[offset + 1])
                let red = UInt16(row[offset + 2])
                let luminance = UInt8((77 * red + 150 * green + 29 * blue) >> 8)
                grid.append(luminance)

                if let previousGrid, index < previousGrid.count {
                    let diff = abs(Int(luminance) - Int(previousGrid[index]))
                    if diff > 26 {
                        let weight = Float(diff - 26)
                        totalWeight += weight
                        weightedX += Float(x) * weight
                        weightedY += Float(y) * weight
                        changedCount += 1
                    }
                }
                index += 1
            }
        }

        previousMotionGrid = grid
        previousMotionGridSize = SIMD2<Int>(gridWidth, gridHeight)
        lastMotionChangedCount = changedCount
        lastMotionTotalWeight = totalWeight

        guard changedCount >= 16, totalWeight > 420 else { return nil }

        let normalizedX = max(0, min(weightedX / max(totalWeight * Float(width - 1), 0.001), 1))
        let normalizedY = max(0, min(1 - weightedY / max(totalWeight * Float(height - 1), 0.001), 1))
        let currentPoint = SIMD2<Float>(normalizedX, normalizedY)
        let dt = max(Float(timestamp - (lastTimestamp ?? timestamp)), 0.001)
        let previousPoint = lastPoint ?? currentPoint
        let velocity = (currentPoint - previousPoint) / dt
        lastPoint = currentPoint
        lastTimestamp = timestamp
        sequence += 1

        let depth = depthMeters(at: currentPoint)
        let confidence = max(0.12, min(0.62, Float(changedCount) / 180.0))
        let debugPoints = [
            iPadHandDebugPoint(id: "motion", x: currentPoint.x, y: currentPoint.y, confidence: confidence)
        ]
        return iPadCameraHandSample(
            sequence: sequence,
            timestamp: Date().timeIntervalSinceReferenceDate,
            centerX: currentPoint.x,
            centerY: currentPoint.y,
            wristX: currentPoint.x,
            wristY: currentPoint.y,
            indexKnuckleX: currentPoint.x,
            indexKnuckleY: currentPoint.y,
            middleKnuckleX: currentPoint.x,
            middleKnuckleY: currentPoint.y,
            velocityX: velocity.x,
            velocityY: velocity.y,
            confidence: confidence,
            depthMeters: depth,
            depthAvailable: depth != nil,
            source: "Motion",
            debugPoints: debugPoints
        )
    }

    static func jointLabel(_ joint: VNHumanHandPoseObservation.JointName) -> String {
        switch joint {
        case .wrist: return "wrist"
        case .thumbCMC: return "thumbCMC"
        case .thumbMP: return "thumbMP"
        case .thumbIP: return "thumbIP"
        case .thumbTip: return "thumbTip"
        case .indexMCP: return "indexMCP"
        case .indexPIP: return "indexPIP"
        case .indexDIP: return "indexDIP"
        case .indexTip: return "indexTip"
        case .middleMCP: return "middleMCP"
        case .middlePIP: return "middlePIP"
        case .middleDIP: return "middleDIP"
        case .middleTip: return "middleTip"
        case .ringMCP: return "ringMCP"
        case .ringPIP: return "ringPIP"
        case .ringDIP: return "ringDIP"
        case .ringTip: return "ringTip"
        case .littleMCP: return "littleMCP"
        case .littlePIP: return "littlePIP"
        case .littleDIP: return "littleDIP"
        case .littleTip: return "littleTip"
        default: return "joint"
        }
    }
}
#endif
