#if os(visionOS)
import RealityKit
import SwiftUI

struct TableTennisSceneView: View {
    let model: TableTennisExperienceModel

    var body: some View {
        RealityView { content, attachments in
            model.setupScene(in: content)
            attachSceneViews(attachments)
        } update: { _, attachments in
            attachSceneViews(attachments)
        } attachments: {
            Attachment(id: TableTennisAttachmentID.scoreboard.rawValue) {
                TableTennisScoreboardAttachmentView(model: model)
            }
            Attachment(id: TableTennisAttachmentID.pointAnnouncement.rawValue) {
                TableTennisPointAttachmentView(model: model)
            }
            Attachment(id: TableTennisAttachmentID.trainingCue.rawValue) {
                TableTennisTrainingCueAttachmentView(model: model)
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onEnded { value in
                    model.send(.dragHit(value.translation))
                }
        )
        .onDisappear {
            model.stopScene()
        }
    }

    private func attachSceneViews(_ attachments: RealityViewAttachments) {
        model.attachSceneAttachment(
            attachments.entity(for: TableTennisAttachmentID.scoreboard.rawValue),
            to: model.scoreboardAttachmentAnchorEntity,
            scale: 0.00145
        )
        model.attachSceneAttachment(
            attachments.entity(for: TableTennisAttachmentID.pointAnnouncement.rawValue),
            to: model.pointAnnouncementAttachmentAnchorEntity,
            scale: 0.00145
        )
        model.attachSceneAttachment(
            attachments.entity(for: TableTennisAttachmentID.trainingCue.rawValue),
            to: model.trainingCueAttachmentAnchorEntity,
            scale: 0.00135
        )
    }
}

private struct TableTennisScoreboardAttachmentView: View {
    let model: TableTennisExperienceModel

    var body: some View {
        HStack(spacing: 12) {
            ScorePill(label: "L", score: model.displayedLeftScore, tint: .red)
            Text(model.displayedRallyStatus)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .frame(minWidth: 120)
            ScorePill(label: "R", score: model.displayedRightScore, tint: .blue)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 330)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ScorePill: View {
    let label: String
    let score: Int
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text("\(score)")
                .font(.title3.monospacedDigit().weight(.semibold))
        }
        .frame(width: 68)
        .padding(.vertical, 6)
        .background(.thinMaterial, in: Capsule())
    }
}

private struct TableTennisPointAttachmentView: View {
    let model: TableTennisExperienceModel

    var body: some View {
        Group {
            if let announcement = model.pointAnnouncement {
                TableTennisPointAnnouncementView(announcement: announcement)
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
    }
}

private struct TableTennisTrainingCueAttachmentView: View {
    let model: TableTennisExperienceModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: model.paddleMode.systemImage)
                .font(.headline.weight(.semibold))
            Text(model.displayedLastContact)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            Text("\(model.displayedContactCount)")
                .font(.callout.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 250)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(model.selectedTab == .training || model.selectedTab == .diagnostics ? 1 : 0)
    }
}
#endif
