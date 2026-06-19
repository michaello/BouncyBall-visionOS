#if !os(visionOS)
import SwiftUI
import RealityKit

struct iPadMetric: View {
    let title: String
    let value: String
    let width: CGFloat

    init(_ title: String, _ value: String, width: CGFloat) {
        self.title = title
        self.value = value
        self.width = width
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .monospaced).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: width, alignment: .leading)
        }
        .frame(width: width, height: 36, alignment: .leading)
    }
}
#endif
