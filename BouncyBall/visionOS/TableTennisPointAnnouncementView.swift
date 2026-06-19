#if os(visionOS)
import SwiftUI

struct TableTennisPointAnnouncementView: View {
    let announcement: TableTennisExperienceModel.PointAnnouncement

    private var tint: Color {
        announcement.winnerIsLeft ? .red : .blue
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: announcement.winnerIsLeft ? "1.circle.fill" : "2.circle.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 46, height: 46)
                .background(.thinMaterial, in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text("\(announcement.winnerLabel) point")
                    .font(.headline.weight(.semibold))
                Text(announcement.reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 18)

            Text(announcement.score)
                .font(.title3.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.thinMaterial, in: Capsule())
                .accessibilityLabel("Score \(announcement.score)")
        }
        .frame(width: 430)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
#endif
