import SwiftUI

/// s-tour-b-02: the intro tour's one tip on the update page "Add N games" opens. An inline card, never a popover: it sits under
/// the status block and above "What changed", on the update the tour opened only. It ends on Next, on Skip tour or on leaving the page (a scroll never ends it,
/// and it never closes by itself); the update is already read (R-6a).
enum TourFirstUpdateCopy {
    /// bug-240 (Marcus): the tip says "PS5" only of an update that is live and official on PS5. A likely or reported one is "the newest update", so
    /// the tip never says more than the status block above it ("Likely on PS5. Not confirmed by the publisher.").
    /// The tip says "PS5" only where the status block under it says "Out on PS5": the one rule the cover, page and rows read
    /// (`PS5StatusLines.liveWords`). A live row the publisher has not confirmed ("Likely on PS5"), or a stale one, gets the plain words.
    /// bug-240, second fix: the first version tested `ps5State == .onPS5` alone, which holds for likely rows too.
    static func sayPS5(_ r: Release?, now: Date = .now) -> Bool {
        guard let r, r.ps5State == .onPS5 else { return false }
        return PS5StatusLines.liveWords(r, now: now) == PS5StatusLines.outWords
    }
    static func title(onPS5: Bool) -> String { onPS5 ? "This is the newest PS5 update." : "This is the newest update." }
    static func tabletopLine(onPS5: Bool) -> String { onPS5 ? tabletopLine : "The newest update is above. What changed is below." }
    static func announcement(onPS5: Bool) -> String { onPS5 ? announcement : "Tour. This is the newest update. What changed is below." }
    static let line = "What changed is below."
    /// Tabletop keeps the update's text on the stage, so the tip points up to it (spec 02, Tabletop).
    static let tabletopLine = "The newest PS5 update is above. What changed is below."
    /// bug-339: the tip is the tour's first step and its button goes on to the second, as on the step cards.
    static let next = "Next"
    static let counter = "1 of 2"
    /// "Tour, step 1 of 2. This is the newest PS5 update. What changed is below."
    static func spoken(onPS5: Bool) -> String { announcement(onPS5: onPS5).replacingOccurrences(of: "Tour. ", with: "Tour, step \(counter). ") }
    static let announcement = "Tour. This is the newest PS5 update. What changed is below."
}

struct TourFirstUpdateCard: View {
    let releaseID: String
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.viewOnlyStage) private var viewOnly
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            // Tabletop: the stage is view only and has the fold, so the tip is drawn in the lower half (TabletopUpdateState) instead.
            if model.tourTipRelease == releaseID, !viewOnly, model.tourTipStillNewest(releaseID) { card }
        }
    }

    /// Live and official on PS5, as the status block says it (bug-240).
    private var onPS5: Bool {
        TourFirstUpdateCopy.sayPS5(model.nav.gameID.flatMap { model.release($0, releaseID) })
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(TourFirstUpdateCopy.counter).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                .accessibilityLabel("Tour, step \(TourFirstUpdateCopy.counter)")
            if duo.pose == .tabletop {
                Text(TourFirstUpdateCopy.tabletopLine(onPS5: onPS5))
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(TourFirstUpdateCopy.title(onPS5: onPS5))
                    .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                // From AX3 the second line goes, so the tip and the alerts card come within about 1.3 screens (Iris, mf-05).
                if typeSize < .accessibility3 {
                    Text(TourFirstUpdateCopy.line)
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // A bordered capsule with its 44 pt hit area inside the label, as the pose tips' Got it (a frame outside the Button left only the words tappable).
            Button { model.tourTipNext() } label: {
                Text(TourFirstUpdateCopy.next).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                    .padding(.horizontal, 16)
                    .frame(minWidth: 44, minHeight: 44)
                    .controlBorder(.outlinedButton, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tourTipGotIt")
            TourSkipButton()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PlayscribeColor.vellum300.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourFirstUpdateTip")
        .onAppear { AccessibilityNotification.Announcement(TourFirstUpdateCopy.spoken(onPS5: onPS5)).post() }
        // mf-05 (Jun as Leah): the tip used to close by itself after 12 s, before a player at the largest text had read down to it. It now stays
        // until the player acts: Got it, Skip tour, or leaving the page. A scroll never ends it (Nadia): a player scrolling down to read it keeps it.
    }
}

/// s-tour-b-04: the Closed pose prompt follows the tip on the tour's first update. It waits until the tip is gone (Got it), any toast has
/// gone and the alerts offer is answered, then 1 s, so a slow reader or VoiceOver user is never met by it while something else is open
/// (bug-240). Leaving the page drops it. It hangs on the page, not on the tip's card: Got it removes the card, which cancelled the
/// card's own `.task` before the prompt's turn came, so it never showed (bug-272).
struct TourBookPromptWait: ViewModifier {
    let releaseID: String
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    /// The tip has been up on this page and the prompt has not had its turn yet.
    @State private var owed = false

    func body(content: Content) -> some View {
        let tipUp = model.tourResumeUpdates && model.tourTipShowing(for: releaseID)
        let ready = owed && model.tourResumeUpdates && !tipUp && model.toast == nil && model.tourAlertsRelease != releaseID
        content
            .onChange(of: tipUp, initial: true) { _, up in if up { owed = true } }
            .task(id: ready) {
                guard ready else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                owed = false
                model.offerBookPrompt(pose: duo.pose)
            }
    }
}

/// s-tour-b-03: the intro tour asks about alerts once, in context, under the tip and above "What changed" (N-1 look). Only while the
/// system has not been asked; "Not now" ends it for the whole tour.
enum TourAlertsCopy {
    static let headline = "Get alerts for new updates?"
    static func line(_ game: String) -> String { "Playscribe can alert you when \(game) updates on PS5, and again when its patch notes are added." }
    static let turnOn = "Turn on alerts"
    static let turnOnHint = "Asks for permission to send alerts"
    static let notNow = "Not now"
    static let on = "Alerts are on for your games."
    static let denied = "Alerts are off for Playscribe. You can turn them on in Settings."
    static let openSettings = "Open Settings"
}

struct TourAlertsCard: View {
    let releaseID: String
    let gameName: String
    /// mf-05: outside Tabletop the card is pinned to the bottom of the page (`tourAlertsPinned`), in view at any scroll position and any text
    /// size, as the Library's first alerts offer is. In Tabletop it stays in the lower half's flow under the tip (the half can't spare a
    /// third of its height), and an in-flow instance elsewhere draws nothing, so the card never shows twice.
    var pinned = false
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.viewOnlyStage) private var viewOnly

    /// Iris (#1144): the card is pinned from std to AX2 outside Tabletop. From AX3 it is not pinned (it would cover the update's name at
    /// full text size): it takes the tip's place in the page flow, at full size, and Tabletop always draws it in the lower half's flow.
    static func pins(pose: Pose, typeSize: DynamicTypeSize) -> Bool { pose != .tabletop && typeSize < .accessibility3 }

    private var denied: Bool { NotificationService.shared.authorization == .denied }
    /// The pinned card takes at most about a third of the reading height (Iris): no body line at accessibility sizes or on a short screen.
    /// From AX3 it sits in the page flow at full size, so it drops the body line there too (Iris, #1144): the heading and both buttons are whole on
    /// the first screen without a scroll, as the Library's N-1 offer is at those sizes.
    private var dropsBody: Bool { typeSize.isAccessibilitySize || (pinned && duo.size.height < 560) }

    var body: some View {
        // Tabletop: buttons never sit on the view-only stage; the lower half draws the card (TabletopUpdateState).
        if model.tourAlertsOfferVisible(for: releaseID), !viewOnly, pinned == Self.pins(pose: duo.pose, typeSize: typeSize) { card }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.tourAlertsOn {
                Text(TourAlertsCopy.on)
                    .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(TourAlertsCopy.headline).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if !dropsBody || denied {
                    Text(denied ? TourAlertsCopy.denied : TourAlertsCopy.line(gameName.gluingTrailingNumeral))
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if typeSize.isAccessibilitySize && !pinned {
                    VStack(alignment: .leading, spacing: 12) { buttons }.padding(.top, 6)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { buttons }
                        VStack(alignment: .leading, spacing: 8) { buttons }
                    }
                }
                if model.tourTipRelease != releaseID { TourSkipButton() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourAlertsCard")
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
    }

    @ViewBuilder private var buttons: some View {
        Button {
            if denied {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                model.endTourAlerts()
            } else {
                Task { await model.turnOnTourAlerts() }
            }
        } label: {
            Text(denied ? TourAlertsCopy.openSettings : TourAlertsCopy.turnOn).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
        .foregroundStyle(PlayscribeRole.onAction)
        .accessibilityHint(TourAlertsCopy.turnOnHint)
        .accessibilityIdentifier("tourAlertsTurnOn")
        .hitTarget()
        .tappableFrame()
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth) { model.endTourAlerts() }
        } label: {
            Text(TourAlertsCopy.notNow).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.bordered).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
        .controlBorder(.outlinedButton, in: RoundedRectangle(cornerRadius: typeSize.isAccessibilitySize ? 14 : 999, style: .continuous))
        .accessibilityIdentifier("tourAlertsNotNow")
        .hitTarget()
        .tappableFrame()
    }
}

/// s-tour-b-06: "Skip tour" on the update step. It ends the tour where the person is: the tip and the alerts card go, the page stays.
struct TourSkipButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { model.endTour() } label: {
            Text(TourCopy.skipTour).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tourSkipTour")
    }
}


// MARK: - mf-05: the pinned alerts offer

extension View {
    /// The intro tour's alerts offer as a bottom inset of the page that shows `releaseID` (mf-05, Jun as Leah: at the largest text it sat more than
    /// two screens down). `hingeFacing`: Book's page side that faces the hinge, so the card keeps 24 pt clear of it like the page's text.
    func tourAlertsPinned(gameID: String, releaseID: String?, leadingFacesHinge: Bool = false, trailingFacesHinge: Bool = false) -> some View {
        modifier(TourAlertsPinned(gameID: gameID, releaseID: releaseID, leadingFacesHinge: leadingFacesHinge, trailingFacesHinge: trailingFacesHinge))
    }
}

private struct TourAlertsPinned: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.viewOnlyStage) private var viewOnly
    var gameID: String
    var releaseID: String?
    var leadingFacesHinge: Bool
    var trailingFacesHinge: Bool

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let id = releaseID, TourAlertsCard.pins(pose: duo.pose, typeSize: typeSize), !viewOnly, model.tourAlertsOfferVisible(for: id) {
                TourAlertsCard(releaseID: id, gameName: model.game(gameID)?.name ?? "this game", pinned: true)
                    .padding(.leading, duo.hingeInset(16, facingHinge: leadingFacesHinge))
                    .padding(.trailing, duo.hingeInset(16, facingHinge: trailingFacesHinge))
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PlayscribeRole.bg.ignoresSafeArea(edges: .bottom))
                    // A line the card cuts off above it fades out instead of being sliced.
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [PlayscribeRole.bg.opacity(0), PlayscribeRole.bg], startPoint: .top, endPoint: .bottom)
                            .frame(height: 20).offset(y: -20).allowsHitTesting(false)
                    }
            }
        }
    }
}
