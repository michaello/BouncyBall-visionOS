#if !os(visionOS)
import Foundation
import SwiftUI
import simd

struct iPadCameraDebugOverlay: View {
    let frame: iPadCameraDebugFrame?

    private let skeleton: [(String, String)] = [
        ("wrist", "thumbCMC"), ("thumbCMC", "thumbMP"), ("thumbMP", "thumbIP"), ("thumbIP", "thumbTip"),
        ("wrist", "indexMCP"), ("indexMCP", "indexPIP"), ("indexPIP", "indexDIP"), ("indexDIP", "indexTip"),
        ("wrist", "middleMCP"), ("middleMCP", "middlePIP"), ("middlePIP", "middleDIP"), ("middleDIP", "middleTip"),
        ("wrist", "ringMCP"), ("ringMCP", "ringPIP"), ("ringPIP", "ringDIP"), ("ringDIP", "ringTip"),
        ("wrist", "littleMCP"), ("littleMCP", "littlePIP"), ("littlePIP", "littleDIP"), ("littleDIP", "littleTip"),
        ("indexMCP", "middleMCP"), ("middleMCP", "ringMCP"), ("ringMCP", "littleMCP")
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.86)
                grid(size: size)
                    .stroke(.white.opacity(0.14), lineWidth: 1)
                skeletonPath(size: size)
                    .stroke(.cyan.opacity(0.80), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                ForEach((frame?.points ?? []).filter { !$0.id.hasPrefix("body") }) { point in
                    let screenPoint = screenPoint(for: SIMD2<Float>(point.x, point.y), size: size)
                    Circle()
                        .fill(point.id == "wrist" ? .yellow : .green)
                        .frame(width: point.id == "wrist" ? 12 : 8, height: point.id == "wrist" ? 12 : 8)
                        .position(screenPoint)
                    Text(shortLabel(point.id))
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .position(x: screenPoint.x + 15, y: screenPoint.y - 7)
                }

                if let frame {
                    marker("raw", point: frame.rawPoint, color: .orange, size: size, offset: -18)
                    marker("filt", point: frame.filteredPoint, color: .blue, size: size, offset: 18)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(frame?.scenario ?? "No replay")
                        .font(.caption.monospacedDigit().bold())
                    Text(frame?.source ?? "No source")
                        .font(.caption2.monospacedDigit())
                    Text(frame?.segment ?? "No segment")
                        .font(.caption2.monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func marker(_ label: String, point: SIMD3<Float>, color: Color, size: CGSize, offset: CGFloat) -> some View {
        let position = screenPoint(for: SIMD2<Float>(point.x, point.y), size: size)
        return ZStack {
            Circle()
                .stroke(color, lineWidth: 2)
                .frame(width: 18, height: 18)
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .offset(y: offset)
        }
        .position(position)
    }

    private func skeletonPath(size: CGSize) -> Path {
        var path = Path()
        let points = Dictionary(uniqueKeysWithValues: (frame?.points ?? [])
            .filter { !$0.id.hasPrefix("body") }
            .map { ($0.id, $0) })
        for edge in skeleton {
            guard let start = points[edge.0], let end = points[edge.1] else { continue }
            path.move(to: screenPoint(for: SIMD2<Float>(start.x, start.y), size: size))
            path.addLine(to: screenPoint(for: SIMD2<Float>(end.x, end.y), size: size))
        }
        return path
    }

    private func grid(size: CGSize) -> Path {
        var path = Path()
        for index in 1..<4 {
            let x = size.width * CGFloat(index) / 4
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
            let y = size.height * CGFloat(index) / 4
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
        }
        return path
    }

    private func screenPoint(for point: SIMD2<Float>, size: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(clampFloat(point.x, 0, 1)) * size.width,
            y: CGFloat(1 - clampFloat(point.y, 0, 1)) * size.height
        )
    }

    private func shortLabel(_ id: String) -> String {
        id.replacingOccurrences(of: "thumb", with: "t")
            .replacingOccurrences(of: "index", with: "i")
            .replacingOccurrences(of: "middle", with: "m")
            .replacingOccurrences(of: "ring", with: "r")
            .replacingOccurrences(of: "little", with: "l")
            .replacingOccurrences(of: "wrist", with: "wr")
    }
}
#endif
