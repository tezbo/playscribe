import SwiftUI
import UserNotifications

/// s-09-comeback-page (Iris, design/comeback/spec.md part 2): what changed in a game since the player's break, as one page. The same
/// content in the same order in every pose: the stage (view-only), What changed, Gallery, the world (Companion's first block), then
/// the actions. Words: "since your break", never "since you last played"; nothing says launch, start or play now (Nadia, 15 Dec:
/// no public PlayStation app link exists, so "Jump back in" only sets Playing and offers one reminder).
struct ComebackContent: Hashable {
    var summary: ComebackSummary
    var lead: ComebackLead
    /// "You took a break for a bug or crash." nil when the player gave no reason (the line is hidden).
    var reasonLine: String?
}

struct ComebackView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Tabletop: the trailing rail's column; the lower half's content and pinned bar end before it (TT-1).
    @Environment(\.railWidth) private var railWidth
    var gameID: String
    var content: ComebackContent
    /// Sets the game to Playing (play status, s-09-play-status).
    var onJumpBackIn: () -> Void
    /// Keeps the break and closes the page.
    var onStillOnBreak: () -> Void
    /// Opens the game's full update list.
    var onAllNotes: () -> Void
    @State private var backIn = false
    @State private var reminded = false

    /// At std "Jump back in" pins to the bottom edge; at AX3 and up it comes last in the scroll (spec "Poses").
    private var pins: Bool { !typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if duo.oneColumn {
                scroll { stage; changed; gallery; world; if pins { secondaryActions } else { actions } }
                    .safeAreaInset(edge: .bottom, spacing: 0) { if pins { pinnedActions } }
            } else if duo.pose == .book {
                SplitArrangement {
                    scroll { stage; changed }
                } secondary: {
                    scroll { gallery; world; if pins { secondaryActions } else { actions } }
                        .safeAreaInset(edge: .bottom, spacing: 0) { if pins { pinnedActions } }
                }
            } else {
                // Tabletop: the upper half is a view-only stage (G-4, TT-1); everything tappable is in the lower half.
                SplitArrangement {
                    tabletopStage
                        .allowsHitTesting(false)
                        .environment(\.viewOnlyStage, true)
                        .auditActive(false)
                } secondary: {
                    scroll { reasonOnly; changed; gallery; world; if pins { secondaryActions } else { actions } }
                        .safeAreaInset(edge: .bottom, spacing: 0) { if pins { pinnedActions } }
                        // The rail stands over the lower half's trailing edge (9ef6352 stills: lines and the bar ran under it).
                        .padding(.trailing, railWidth)
                }
            }
        }
        .background(PlayscribeRole.bg)
        .accessibilityIdentifier("comebackPage")
    }

    private func scroll<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { c() }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: GamePageColumn.readingWidth + 40, alignment: .leading)
                .frame(maxWidth: .infinity)
            EdgeFadeClearance()
        }
        .fadesAtBottomEdge()
        .scrollIndicators(.hidden)
    }

    // MARK: 1. Stage

    private var stage: some View {
        VStack(alignment: .leading, spacing: 6) {
            PageArtBand(gameID: gameID, extendsUnderRail: false)
                .padding(.horizontal, -20)
                .padding(.bottom, 10)
            stageText
            // Tabletop shows the reason under What changed instead: the stage is the art, name and count only.
            if duo.pose != .tabletop { reasonOnly }
        }
        .accessibilityElement(children: .contain)
    }

    private var stageText: some View {
            // Capped at AX3 (Iris): at AX5 the eyebrow, name and count filled the whole first screen.
            VStack(alignment: .leading, spacing: 6) {
                Text(content.summary.eyebrow)
                    .font(PlayscribeFont.subheadline.weight(.semibold))
                    .foregroundStyle(PlayscribeRole.textSecondary)
                WholeWordText(text: model.game(gameID)?.name ?? "", font: PlayscribeFont.title, lines: 3, color: PlayscribeRole.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("comebackName")
                Text(content.summary.stageLine)
                    .font(PlayscribeFont.headline)
                    .foregroundStyle(PlayscribeRole.textPrimary)
                    .accessibilityIdentifier("comebackCount")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// Tabletop's upper half: the art runs full bleed to the top edge, behind the status bar (Iris, as the game page's Tabletop stage),
    /// and ends above the eyebrow, name and count, which keep the game page's 20 pt inset.
    private var tabletopStage: some View {
        let game = model.game(gameID)
        return VStack(alignment: .leading, spacing: 0) {
            ArtView(asset: model.backdrop(gameID, chapter: model.section(gameID), tall: true), game: game)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The game page's own fade: dark only; light keeps the art at full strength with a clean edge (Iris on #617).
                .modifier(FadeMask())
                .clipped()
                .ignoresSafeArea(.container, edges: .top)
                .accessibilityHidden(true)
            stageText.padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    @ViewBuilder private var reasonOnly: some View {
        if let line = reasonText {
            Text(line).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A bug break whose updates list no fixes says so (Iris): New leads, and the reason line stays honest.
    private var reasonText: String? { content.summary.reasonLine(content.reasonLine, lead: content.lead) }

    // MARK: 2. What changed

    private var changed: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(content.summary.groups(lead: content.lead), id: \.heading) { g in
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: g.heading)
                    if !g.countLine.isEmpty {
                        Text(g.countLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    ForEach(g.lines, id: \.self) { l in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.text).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(l.caption).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let url = content.summary.updates.lazy.compactMap({ $0.links?.ps5Page }).first(where: { LinkHost.name($0) != "PlayStation" }) {
                Link(destination: url) { Label(LinkHost.label("PS5 update page", url), systemImage: "arrow.up.right.square").multilineTextAlignment(.leading) }
                    .font(PlayscribeFont.subheadline)
                    .foregroundStyle(PlayscribeRole.action)
                    .frame(minHeight: 44)
                    .tappableFrame()
                    .accessibilityHint("Opens in browser")
            }
            Button("All notes", action: onAllNotes)
                .font(PlayscribeFont.headline)
                .foregroundStyle(PlayscribeRole.action)
                .frame(minHeight: 44)
                .hitTarget()
                .tappableFrame()
                .accessibilityIdentifier("comebackAllNotes")
        }
    }

    // MARK: 3. Gallery (newest trailer first, then up to 6 pictures)

    @ViewBuilder private var gallery: some View {
        let items = model.gallery(gameID)
        let video = items.first { $0.kind == .video && $0.youtubeID != nil }
        let art = Array(items.filter { $0.kind == .artwork }.prefix(6))
        if video != nil || !art.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Gallery")
                if let v = video {
                    Button { model.playGalleryVideo(v) } label: { GalleryVideoRow(item: v, playable: true) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(v.title), video")
                        .accessibilityIdentifier("comebackVideo")
                        .tappableFrame()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(art) { item in
                        Image(item.asset).resizable().scaledToFill()
                            .frame(height: 96).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel(item.alt)
                    }
                }
            }
        }
    }

    // MARK: 4. The world: Companion's first block, with the sources of that block only (V-3)

    @ViewBuilder private var world: some View {
        let info = model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
        let full = CompanionModel.build(entries: model.companionEntries(gameID), links: nil, info: info)
        let firstEntry: BookEntry? = full.lazy.compactMap { if case .guide(let g) = $0 { g.entries.first } else { nil } }.first
        let hasGlance = full.contains { if case .glance = $0 { true } else { false } }
        // The world first (Iris: the world is the pull in the brief); At a glance only when the game has no story block.
        let world = model.companionEntries(gameID).first { $0.chapter == .world && CompanionModel.sourceLabel(verification: $0.verification) != nil } ?? firstEntry
        let shown = world != nil ? CompanionModel.build(entries: world.map { [$0] } ?? [], links: nil)
            : CompanionModel.build(entries: [], links: nil, info: info)
        if hasGlance || world != nil {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(shown, id: \.self) { slot in
                    switch slot {
                    case .glance(let facts): CompanionGlance(facts: facts)
                    case .guide(let g): ForEach(g.entries.prefix(1)) { EntryCard(entry: $0) }
                    case .sources(let names): CompanionSourcesFooter(names: names)
                    default: EmptyView()
                    }
                }
            }
            .task(id: gameID) { if let id = model.game(gameID)?.igdbID { await GameInfoStore.shared.load(igdbID: id) } }
        }
    }

    /// The "… on PlayStation" row: the newest update's PS5 page in range when the feed has one, else a PlayStation Store search for
    /// the game (a plain public link; iOS decides where it opens, Nadia 15 Dec).
    private var playStationLink: (String, URL)? {
        // Iris: the action row is about getting back to the game, so only a playstation.com page; a studio's PS5 page is about the
        // notes and sits beside All notes instead.
        if let url = content.summary.updates.lazy.compactMap({ $0.links?.ps5Page }).first(where: { LinkHost.name($0) == "PlayStation" }) {
            return (LinkHost.label("PS5 update page", url), url)
        }
        // The name up to a colon, without ™ or ®, so the search isn't empty (Iris).
        let raw = (model.game(gameID)?.name ?? "").split(separator: ":").first.map(String.init) ?? ""
        let plain = raw.replacingOccurrences(of: "™", with: "").replacingOccurrences(of: "®", with: "").trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty, let name = plain.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://store.playstation.com/search/\(name)") else { return nil }
        return (LinkHost.label("Find this game", url), url)
    }

    // MARK: 5. Actions

    /// Only "Jump back in" pins at std (Iris, #993): the link and "Still on a break" end the scroll, as at AX sizes.
    private var pinnedActions: some View {
        primaryAction
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: GamePageColumn.readingWidth + 40)
            .frame(maxWidth: .infinity)
            .background(PlayscribeRole.bg)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            primaryAction
            secondaryActions
        }
    }

    private var primaryAction: some View {
        VStack(alignment: .leading, spacing: 8) {
            if backIn {
                Text("Back in Playing now.").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("comebackBackIn")
                Button(reminded ? "Reminder set for tonight" : "Remind me tonight") {
                    guard !reminded, let name = model.game(gameID)?.name else { return }
                    reminded = true
                    ComebackReminder.schedule(gameName: name, gameID: gameID)
                }
                .disabled(reminded)
                .font(PlayscribeFont.headline)
                .foregroundStyle(PlayscribeRole.action)
                .frame(minHeight: 44)
                .hitTarget()
                .tappableFrame()
                .accessibilityIdentifier("comebackRemind")
            } else {
                // The one filled button on the page (Iris).
                Button {
                    onJumpBackIn()
                    backIn = true
                    AccessibilityNotification.Announcement("Back in Playing now.").post()
                } label: {
                    Text("Jump back in").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14))
                .foregroundStyle(PlayscribeRole.onAction)
                .hitTarget()
                .tappableFrame()
                .accessibilityIdentifier("comebackJumpBackIn")
            }
        }
    }

    private var secondaryActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let (title, url) = playStationLink {
                Link(destination: url) { Label(title, systemImage: "arrow.up.right.square").multilineTextAlignment(.leading) }
                    .font(PlayscribeFont.subheadline)
                    .foregroundStyle(PlayscribeRole.action)
                    .frame(minHeight: 44)
                    .tappableFrame()
                    .accessibilityHint("Opens in browser")
            }
            if !backIn {
                Button("Still on a break", action: onStillOnBreak)
                    .font(PlayscribeFont.subheadline)
                    .foregroundStyle(PlayscribeRole.textSecondary)
                    .frame(minHeight: 44)
                    .hitTarget()
                    .tappableFrame()
                    .accessibilityIdentifier("comebackStillOnBreak")
            }
        }
    }
}

/// s-09 (spec part 2): on a game on a break (or finished) with updates since, the game page leads with one row that reopens the
/// comeback page: "Since your break: 3 PS5 updates". It goes once the status changes.
struct ComebackRow: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    var body: some View {
        if let c = model.comebackContent(gameID) {
            let n = c.summary.updates.count
            let what = c.summary.likely == 0 ? "PS5 update" : "update"
            Button { model.openComeback(gameID) } label: {
                HStack {
                    Text("\(c.summary.eyebrow): \(n) \(what)\(n == 1 ? "" : "s")").font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward").foregroundStyle(PlayscribeRole.textSecondary).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tappableFrame()
            .accessibilityIdentifier("comebackRow")
        }
    }
}

/// "Remind me tonight": one local notification at 7 pm local time, or in 1 hour when it's already past 6 pm (spec part 2).
enum ComebackReminder {
    static func fireDate(now: Date = .now, calendar: Calendar = .current) -> Date {
        let sixPM = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        if now >= sixPM { return now.addingTimeInterval(3600) }
        return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(3600)
    }

    static let body = "You marked it as playing again."

    static func schedule(gameName: String, gameID: String, now: Date = .now) {
        let c = UNMutableNotificationContent()
        c.title = gameName
        c.body = body
        c.sound = .default
        let at = fireDate(now: now)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, at.timeIntervalSince(now)), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "comeback-\(gameID)", content: c, trigger: trigger))
    }
}
