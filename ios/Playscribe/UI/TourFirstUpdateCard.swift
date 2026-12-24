import SwiftUI

/// s-tour-b-02: the intro tour's one tip on the update page "Add N games" opens. An inline card, never a popover: it sits under
/// the status block and above "What changed", on the update the tour opened only. It ends on Got it, on a scroll of 44 pt, after
/// 12 s, or when the person leaves the page; the update is already read (R-6a).
enum TourFirstUpdateCopy {
    static let title = "This is the newest PS5 update."
    static let line = "What changed is below."
    /// Tabletop keeps the update's text on the stage, so the tip points up to it (spec 02, Tabletop).
    static let tabletopLine = "The newest PS5 update is above. What changed is on the stage."
    static let gotIt = "Got it"
    static let announcement = "Tour. This is the newest PS5 update. What changed is below."
    static let seconds: Double = 12
}

struct TourFirstUpdateCard: View {
    let releaseID: String
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo

    var body: some View {
        if model.tourTipRelease == releaseID {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            if duo.pose == .tabletop {
                Text(TourFirstUpdateCopy.tabletopLine)
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(TourFirstUpdateCopy.title)
                    .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(TourFirstUpdateCopy.line)
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(TourFirstUpdateCopy.gotIt) { model.endTourTip() }
                .font(PlayscribeFont.subheadline.weight(.semibold))
                .foregroundStyle(PlayscribeRole.action)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .accessibilityIdentifier("tourTipGotIt")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PlayscribeColor.vellum300.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourFirstUpdateTip")
        .onAppear { AccessibilityNotification.Announcement(TourFirstUpdateCopy.announcement).post() }
        .task(id: releaseID) {
            try? await Task.sleep(for: .seconds(TourFirstUpdateCopy.seconds))
            if model.tourTipRelease == releaseID { model.endTourTip() }
        }
    }
}
