import SwiftUI

/// Every word the app shows about "Help keep my games up to date" (0.5.4), in one place. Written by Ezra from the design
/// note's "What leaves the phone" list (project files, design/follow-list-copy-final-draft.md); each line maps to a line in
/// that list, so a change to what is sent changes this file and the list together. N-9 in docs/ux-acceptance.md.
enum KeepCurrentCopy {
    // The one-time card.
    // copy-alerts-promise-vs-14-hours-setting (Takashi 5, Aiko 14; Iris 16 Dec): the card says what the switch gains before it asks.
    // The Settings row and caption keep the approved privacy words.
    static let cardTitle = "Check your games every hour?"
    static let cardGain = "When this is off, a new update can take up to 14 hours to show up here."
    static let cardIntro = "\(Brand.name) can tell our server which games you follow, so it checks those games every hour. Without this, new updates for them can take up to about 14 hours to show up."
    static let sentHeading = "What is sent"
    static let sentItems = [
        "The games you follow.",
        "A random code that our server makes for your device. It is not linked to you, and it only lets you update or delete your own record.",
        "If alerts are off, a short check-in once a week, so we can remove records from devices that stopped using the app.",
    ]
    static let neverHeading = "What is never sent"
    static let neverBody = "This switch never sends your location, what you read, your play status or break reasons, your Owned or Wishlist marks, your notes, photos or contacts."
    // Ezra v2 (12 Nov, design/follow-list-copy-v2-before-after.md), from Quinn's capture: every request also carries these.
    static let connectionHeading = "What every connection carries"
    static let connectionBody = "Like any app that connects to a server, the request also carries your IP address, the app and iOS version, and your language setting. Our server’s request logs are turned off. We save an address only if we block it for abuse."
    static let keptHeading = "How long it is kept"
    // Ezra v2 (12 Nov): no "reset the app", which only internal builds have. v3 (12 Nov): no "still here" (Terry did not follow it).
    static let keptBody = "Until you turn this off. Deleting the app and installing it again also removes it. If alerts are off, it is also removed within 90 days if you stop using the app. If alerts are on, the games you follow stay on our server until you turn alerts off too."
    static let turnOn = "Turn on"
    static let notNow = "Not now"
    static let cardVoiceOver = "Check your games every hour? \(cardGain) \(Brand.name) can send the games you follow, and a random code, to our server. Details follow."
    static let turnOnVoiceOver = "Turn on, sends the games you follow"
    static let notNowVoiceOver = "Not now, keeps hourly checks off"

    // The Settings row.
    static let settingsTitle = "Help keep my games up to date"
    // Every line here must hold with alerts on or off, and with this switch on or off: alerts send and keep the games you follow
    // too, so never "only these are stored" or "nothing is sent" (bug-269). Keep it within 45 words, five lines at AX5 (Iris).
    static let settingsCaption = "Sends the games you follow, and a random code, to our server so it checks them every hour. Without this, updates can take up to 14 hours to show."
    static let settingsHint = "Turn off to stop hourly checks. Your record is deleted unless alerts are on"
    static let settingsOnVoiceOver = "Sends the games you follow to our server."
    static let whatIsSent = "What is sent"
    /// The store line and the Settings footer when on.
    static let shortLine = "The games you follow and a random code. Not linked to you. Removed when you turn this and alerts off. With alerts off, also removed within 90 days if you stop using the app."

    /// "Last sent: today" or "Last sent: 3 days ago"; nil before anything was sent (the record is made at the first follow).
    static func lastSent(_ date: Date?, now: Date = .now) -> String? {
        guard let date else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "Last sent: today"
        case 1: return "Last sent: yesterday"
        default: return "Last sent: \(days) days ago"
        }
    }
}

/// N-9: the one-time ask, in context, once a game is in the Library. Turn on sends the list from the next save; Not now or a
/// swipe sends nothing, ever, until the switch is turned on in Settings. Same frame and stacking rules as the alerts card (N-1).
///
/// Compact in every pose (Iris, #455 at f55062a): the four lists inline took about 60% of a Closed screen (BOOK BALANCE: no
/// module over 25% of a page) and cut off the buttons in Book and Tabletop. Title, the short line, "What is sent", then the two
/// buttons. "What is sent" opens the full wording (the same lists, unchanged) in a sheet before the person decides, so the
/// explicit disclosure is one tap from the choice, in the app.
struct KeepCurrentCard: View {
    /// Tabletop at accessibility sizes (Iris and Quinn, #455): the text scrolls inside this height with faded edges, and
    /// Turn on and Not now pin below it, so both stay in the lower half. Nil everywhere else (Closed AX5 sits in the page
    /// scroll, which is fine).
    /// Tabletop at AX5 (Iris, #455 at 0877dfc and a8859d3; AX3 keeps the full card): compact, with no inner scroll. Only the headline (whole words, up to
    /// four lines), "What is sent" and the two buttons, full width; the short line lives in the sheet.
    var compactTabletop = false
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func answer(_ on: Bool) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth) { if on { model.setKeepCurrent(true) } else { model.dismissKeepCurrentCard() } }
    }

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 8) {
            if compactTabletop && typeSize >= .accessibility5 {
                // The short line isn't drawn here, so VoiceOver still reads it, after the card's own label (Quinn, a8859d3).
                WholeWordText(text: KeepCurrentCopy.cardTitle, font: PlayscribeFont.headline, lines: 4, color: nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(KeepCurrentCopy.cardVoiceOver) \(KeepCurrentCopy.shortLine)")
                    .accessibilityAddTraits(.isHeader)
                // The trade before the buttons (Iris): the gain line stays even here; only the privacy line moves to the sheet.
                Text(KeepCurrentCopy.cardGain).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                whatIsSent
                VStack(alignment: .leading, spacing: 12) { buttons }.padding(.top, 2)
            } else {
                textBlock(ax: ax)
                if ax {
                    // Accessibility sizes stack everything full width (N-1 rule): the link first, then the two buttons.
                    VStack(alignment: .leading, spacing: 12) { buttons }.padding(.top, 2)
                } else {
                    // One row where it fits (Tabletop, Open, Book's page), so the card stays about 150 pt tall.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { buttons; Spacer(minLength: 8); whatIsSent }
                        VStack(alignment: .leading, spacing: 6) { whatIsSent; HStack(spacing: 12) { buttons } }
                        VStack(alignment: .leading, spacing: 8) { whatIsSent; buttons }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        // As bug-264: offered less height than it needs, the card let both buttons shrink to `hitTarget()`'s 44 pt while their labels drew
        // at full size, "Not now" over "Turn on" (Book, largest text). It always takes the height its words need.
        .fixedSize(horizontal: false, vertical: true)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        // A sideways swipe dismisses it; a vertical drag that starts on the card scrolls the page (SideSwipe, #635).
        .gesture(SideSwipe { answer(false) })
        .accessibilityAction(named: KeepCurrentCopy.notNow) { answer(false) }
        .accessibilityAction(named: KeepCurrentCopy.whatIsSent) { model.keepCurrentDetailsOpen = true }
        .accessibilityIdentifier("keepCurrentCard")
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .leading)))
    }

    /// The title, the short line and, at accessibility sizes, the "What is sent" link (above the buttons there).
    private func textBlock(ax: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Accessibility sizes drop the icon, so the text and buttons use the card's full width (Iris: no icon gutter).
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !ax {
                    Image(systemName: "arrow.triangle.2.circlepath").font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
                        .accessibilityHidden(true)
                }
                Text(KeepCurrentCopy.cardTitle).font(PlayscribeFont.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(KeepCurrentCopy.cardVoiceOver)
                    .accessibilityAddTraits(.isHeader)
            }
            // What the switch gains, then what it sends (Iris): the trade is clear before the buttons. VoiceOver reads the gain
            // in the title's label, so it is hidden here.
            Text(KeepCurrentCopy.cardGain)
                .font(PlayscribeFont.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Text(KeepCurrentCopy.shortLine)
                .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if ax { whatIsSent }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var whatIsSent: some View {
        Button { model.keepCurrentDetailsOpen = true } label: {
            HStack(spacing: 4) {
                Text(KeepCurrentCopy.whatIsSent)
                Image(systemName: "chevron.right").font(PlayscribeFont.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .font(PlayscribeFont.subheadline.weight(.semibold))
            .foregroundStyle(PlayscribeRole.action)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows what is sent, what is never sent and how long it is kept")
        .accessibilityIdentifier("keepCurrentWhatIsSentCard")
        .tappableFrame()
    }

    @ViewBuilder private var buttons: some View {
        Button { answer(true) } label: {
            Text(KeepCurrentCopy.turnOn).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
        .foregroundStyle(PlayscribeRole.onAction)
        .accessibilityLabel(KeepCurrentCopy.turnOnVoiceOver)
        .accessibilityIdentifier("keepCurrentTurnOn")
        .hitTarget()
        .tappableFrame()
        Button { answer(false) } label: {
            Text(KeepCurrentCopy.notNow).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.bordered).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
        .controlBorder(.outlinedButton, in: RoundedRectangle(cornerRadius: typeSize.isAccessibilitySize ? 14 : 999, style: .continuous))
        .accessibilityLabel(KeepCurrentCopy.notNowVoiceOver)
        .accessibilityIdentifier("keepCurrentNotNow")
        .hitTarget()
        .tappableFrame()
    }
}

/// The card's "What is sent": the full wording in a sheet (a system sheet, or Tabletop's lower-half panel), with Done.
struct KeepCurrentDetailsSheet: View {
    @Environment(\.panelClose) private var panelClose
    @Environment(\.dismiss) private var systemDismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Iris (Closed AX5 at cb12f54): an opaque header, so scrolled text never shows under the two-line title, and at
            // AX3 and above Done sits level with the title's first line, not halfway down it.
            HStack(alignment: typeSize >= .accessibility3 ? .top : .center) {
                Text(KeepCurrentCopy.whatIsSent).font(PlayscribeFont.title3).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { if let panelClose { panelClose() } else { systemDismiss() } } label: {
                    Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityHint("Closes this and goes back to the choice").accessibilityIdentifier("close").tappableFrame()
            }
            .frame(minHeight: 52)
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
            .background(PlayscribeRole.bg)
            .zIndex(1)
            // Tabletop shows this sheet in the lower-half panel, the only place that sets panelClose.
            KeepCurrentDetailsContent(edgeCapFraction: panelClose == nil ? nil : 0.15)
                .clipped()
        }
        .padding(.top, 8)
        .background(PlayscribeRole.bg)
        .accessibilityIdentifier("keepCurrentDetails")
    }
}

/// The "What is sent", "What is never sent" and "How long it is kept" sections, in full in the card's sheet and Settings.
struct KeepCurrentList: View {
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            section(KeepCurrentCopy.sentHeading) {
                ForEach(KeepCurrentCopy.sentItems, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\u{2022}").accessibilityHidden(true)
                        Text(item).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            section(KeepCurrentCopy.neverHeading) { Text(KeepCurrentCopy.neverBody).fixedSize(horizontal: false, vertical: true) }
            section(KeepCurrentCopy.connectionHeading) { Text(KeepCurrentCopy.connectionBody).fixedSize(horizontal: false, vertical: true) }
            section(KeepCurrentCopy.keptHeading) { Text(KeepCurrentCopy.keptBody).fixedSize(horizontal: false, vertical: true) }
        }
        .font(compact ? PlayscribeFont.footnote : PlayscribeFont.body)
        .foregroundStyle(compact ? PlayscribeRole.textSecondary : PlayscribeRole.textPrimary)
    }

    @ViewBuilder private func section<Body: View>(_ heading: String, @ViewBuilder body: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading).font(compact ? PlayscribeFont.footnote.weight(.semibold) : PlayscribeFont.headline)
                .foregroundStyle(PlayscribeRole.textPrimary)
                .accessibilityAddTraits(.isHeader)
            body()
        }
    }
}

/// "What is sent" from Settings: the same wording as the card's sheet.
struct KeepCurrentDetailsView: View {
    var body: some View {
        KeepCurrentDetailsContent()
            .background(PlayscribeRole.bg)
            .navigationTitle(KeepCurrentCopy.whatIsSent)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// The full wording: what it does, what is sent, what is never sent, how long it is kept, and the short line.
struct KeepCurrentDetailsContent: View {
    /// Tabletop's lower-half panel (Iris, 9852d0a): each edge treatment is capped at 15% of the visible height, so at least
    /// four lines read clear at AX5. Nil elsewhere.
    var edgeCapFraction: CGFloat? = nil

    var body: some View {
        FadedEdgeScroll(edgeCapFraction: edgeCapFraction) {
            VStack(alignment: .leading, spacing: 16) {
                Text(KeepCurrentCopy.cardIntro).font(PlayscribeFont.body).fixedSize(horizontal: false, vertical: true)
                KeepCurrentList()
                Text(KeepCurrentCopy.shortLine).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A vertical scroll whose edges never show a cut line (N-9 sheet and Tabletop card; Mac at d956c87, 2f230a2, 5aa8de9,
/// 9852d0a; Iris). Top, once scrolled: a hairline drawn on solid ink, an opaque band one full text line tall, so a line the
/// edge cuts is wholly covered, then a fade from opaque to clear over one line. Bottom, while more is below: only the fade
/// over one line, and the content ends with bottom padding of the same height, so at the end of the scroll the last line
/// rests fully clear of it. All scale with the body text. `edgeCapFraction` caps each edge at that share of the visible
/// height (Tabletop: 15%, so at least four lines read clear at AX5).
struct FadedEdgeScroll<Content: View>: View {
    var edgeCapFraction: CGFloat? = nil
    /// An absolute cap in points (the Tabletop card: 15% of the lower-half panel, not of the card's own scroll).
    var edgeCapHeight: CGFloat? = nil
    /// Also cap each edge at one text line (Iris, Tabletop AX5 card at e9bd204: three full lines must read clear mid-scroll).
    var capAtOneLine = false
    /// The colour behind the scroll, which the edges fade into (the card sits on ink2, the sheet on ink0).
    var edgeColor: Color = PlayscribeRole.bg
    @ViewBuilder var content: Content

    @ScaledMetric(relativeTo: .body) private var edgeBand: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var edgeFade: CGFloat = 24
    @State private var scrolled = false
    @State private var moreBelow = false
    @State private var visibleHeight: CGFloat = 0

    /// The band and fade heights after the cap, kept in proportion.
    private var cap: CGFloat? {
        var c: CGFloat? = edgeCapHeight
        if c == nil, let f = edgeCapFraction, visibleHeight > 0 { c = visibleHeight * f }
        if capAtOneLine { c = min(c ?? edgeBand, edgeBand) }
        return c
    }
    private var topHeights: (band: CGFloat, fade: CGFloat) {
        guard let cap else { return (edgeBand, edgeFade) }
        let k = min(1, cap / (edgeBand + edgeFade))
        return (edgeBand * k, edgeFade * k)
    }
    private var bottomFade: CGFloat { cap.map { min(edgeFade, $0) } ?? edgeFade }

    var body: some View {
        ScrollView {
            content.padding(.bottom, bottomFade)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, now in scrolled = now }
        // Judged on the visible rect, so a bottom safe-area inset can't keep it on at the end; 2 pt of slack for rounding.
        .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY < $0.contentSize.height - 2 } action: { _, now in moreBelow = now }
        .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.height } action: { _, h in visibleHeight = h }
        .overlay(alignment: .bottom) {
            if moreBelow {
                LinearGradient(colors: [edgeColor.opacity(0), edgeColor], startPoint: .top, endPoint: .bottom)
                    .frame(height: bottomFade)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .top) {
            if scrolled {
                VStack(spacing: 0) {
                    Rectangle().fill(PlayscribeRole.textSecondary.opacity(0.25)).frame(height: 0.5).background(edgeColor)
                    edgeColor.frame(height: topHeights.band)
                    LinearGradient(stops: [.init(color: edgeColor, location: 0), .init(color: edgeColor.opacity(0.85), location: 0.35),
                                           .init(color: edgeColor.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: topHeights.fade)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
