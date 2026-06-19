#if !os(visionOS)
import SwiftUI

struct iOSBottomControlBar: View {
    let bounceCount: Int
    let canHit: Bool
    let onShowControls: () -> Void
    let onDrop: () -> Void
    let onHit: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            Button(action: onShowControls) {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.ultraThinMaterial))
            }

            Spacer()
            bounceCounter
            Spacer()

            Button(action: onDrop) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.blue))
            }

            Button(action: onHit) {
                Image(systemName: "hand.tap.fill")
                    .font(.title2)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.ultraThinMaterial))
            }
            .disabled(!canHit)
        }
    }

    private var bounceCounter: some View {
        VStack(spacing: 4) {
            Text("Bounces")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(bounceCount)")
                .font(.title2.bold())
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial))
    }
}
#endif
