import SwiftUI
import UserNotifications

/// s-09-comeback-page (Iris, design/comeback/spec.md part 2): what changed in a game since the player's break, as one page. The same
/// content in the same order in every pose: the stage (view-only), What changed, Gallery, the world (Companion's first block), then
/// the actions. Words: "since your break", never "since you last played"; nothing says launch, start or play now (Nadia, 15 Dec:
/// no public PlayStation app link exists). bug-173 (Jun, Leah, beta 5; Iris): the page leads with what each update brings, its gallery
/// is the game page's media, and the primary action opens the newest update; "I’m playing again" is its own choice, with Undo, so
/// a tap never silently changes the player's status.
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
    /// Sets the game to Playing (play status, s-09-play-status). The page offers Undo.
    var onJumpBackIn: () -> Void
    /// Opens the newest update in range (bug-173: "See what’s new").
    var onSeeWhatsNew: () -> Void = {}
    /// Keeps the break and closes the page.
    var onStillOnBreak: () -> Void
    /// Opens the game's full update list.
    var onAllNotes: () -> Void
    @State private var backIn = false
    /// The play status before "I’m playing again", for Undo.
    @State private var before: PlayStatus?
    /// The confirmation shown once a reminder is set, in the words of the chip that was tapped.
    @State private var reminded: String?

    /// At std "Jump back in" pins to the bottom edge; at AX3 and up it comes last in the scroll (spec "Poses").
    private var pins: Bool { !typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if duo.oneColumn {
                scroll { stage; launchSection; leadGroup; brings; changed; gallery; world; if pins { secondaryActions } else { actions } }
                    .safeAreaInset(edge: .bottom, spacing: 0) { if pins { pinnedActions } }
            } else if duo.pose == .book {
                // bug-173 (Iris): the left page carries the case to return (stage, what it brings, what changed), so it is never half
                // empty; the right page the gallery, the world and the actions, its primary action pinned in view at std.
                SplitArrangement {
                    scroll(hinge: .trailing) { stage; launchSection; leadGroup; brings; changed }
                } secondary: {
                    scroll(hinge: .leading) { gallery; world; if pins { secondaryActions } else { actions } }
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
                    scroll { countAndReason; launchSection; leadGroup; brings; changed; gallery; world; if pins { secondaryActions } else { actions } }
                        .safeAreaInset(edge: .bottom, spacing: 0) { if pins { pinnedActions } }
                        // The rail stands over the lower half's trailing edge (9ef6352 stills: lines and the bar ran under it).
                        .padding(.trailing, railWidth)
                }
            }
        }
        .background(PlayscribeRole.bg)
        // A container, so the page's id does not replace its controls' own (Closed's pinned "See what’s new" read comebackPage, b4d36ad).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comebackPage")
        #if INTERNAL
        // QA: what the route measured, so a Duo run's screen text proves the count (bug-214 parity).
        .overlay(alignment: .bottom) {
            if !model.qaComebackNote.isEmpty {
                Text(model.qaComebackNote).font(.system(size: 1)).opacity(0.01).frame(width: 1, height: 1)
                    .accessibilityIdentifier("comebackQA")
            }
        }
        #endif
        // The game's details (trailers for the Gallery, facts for the world) load with the page, so a section that needs them can show.
        .task(id: gameID) { if let id = model.game(gameID)?.igdbID { await GameInfoStore.shared.load(igdbID: id) } }
        // bug-173 (Jun: the Back control had no label; Iris): VoiceOver names where Back goes, as the game page's Back does.
        .navigationBarBackButtonHidden(true)
        .keepsSwipeBack()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { model.closeComeback() } label: {
                    Label(backLabel, systemImage: "chevron.backward")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(PlayscribeRole.textPrimary)
                }
                .accessibilityLabel(backLabel)
                .accessibilityIdentifier("comebackBack")
            }
        }
    }

    /// The page sits on the game's own page, so Back returns there.
    private var backLabel: String { "Back to \(model.game(gameID)?.name ?? "game")" }

    /// `hinge`: the edge that faces the fold in Book, which keeps the page gap instead of the 20 pt margin.
    private func scroll<C: View>(hinge: HorizontalEdge? = nil, @ViewBuilder _ c: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { c() }
                .padding(.leading, duo.hingeInset(20, facingHinge: hinge == .leading))
                .padding(.trailing, duo.hingeInset(20, facingHinge: hinge == .trailing))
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
                // Full bleed, except toward the fold in Book: there it ends on the same line as the text under it (Iris, hinge-gap spec 3).
                .padding(.leading, -20)
                .padding(.trailing, duo.pose == .book && duo.division != nil ? 0 : -20)
                .padding(.bottom, 10)
            stageText
        }
        .accessibilityElement(children: .contain)
    }

    private var stageText: some View { stageText(withCount: true) }

    private func stageText(withCount: Bool) -> some View {
            // Capped at AX3 (Iris): at AX5 the eyebrow, name and count filled the whole first screen.
            VStack(alignment: .leading, spacing: 6) {
                Text(content.summary.eyebrow)
                    .font(PlayscribeFont.subheadline.weight(.semibold))
                    .foregroundStyle(PlayscribeRole.textSecondary)
                WholeWordText(text: model.game(gameID)?.name ?? "", font: PlayscribeFont.title, lines: 3, color: PlayscribeRole.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("comebackName")
                // bug-214 (Iris): what we heard sits directly under the count line, above everything else, in every pose.
                if withCount { countAndReason }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// The count line and the reason line under it. Tabletop's stage cannot scroll, so there they are the first rows of the lower
    /// half, wrapping whole (Iris, R-7, G-4).
    private var countAndReason: some View {
        VStack(alignment: .leading, spacing: 6) {
            DateText(content.summary.countLine(lead: content.lead))
                .font(PlayscribeFont.headline)
                .foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("comebackCount")
            if let mode = content.summary.modeLine(lead: content.lead) {
                Text(mode).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("comebackMode")
            }
            reasonOnly
            // Iris: the last line of the header block, after the reason and any unsorted-notes caveat, before the first group.
            if let left = content.summary.leftOutLine {
                DateText(left).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("comebackLeftOut")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// Tabletop's upper half: the art runs full bleed to the top edge, behind the status bar (Iris, as the game page's Tabletop stage),
    /// and ends above the eyebrow, name and count, which keep the game page's 20 pt inset.
    private var tabletopStage: some View {
        let game = model.game(gameID)
        return VStack(alignment: .leading, spacing: 0) {
            stageArt(game)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea(.container, edges: .top)
                .accessibilityHidden(true)
            stageText(withCount: false).padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    /// s-11b: the world reel when the game has 5 or more stills, else the one backdrop as before.
    @ViewBuilder private func stageArt(_ game: CatalogGame?) -> some View {
        let stills = WorldReel.stills(model.gallery(gameID), feed: game?.igdbID.flatMap { GameInfoStore.shared.basics[$0]?.stills })
        if stills.count >= WorldReel.minimum {
            WorldReelStage(gameID: gameID, stills: stills)
        } else {
            ArtView(asset: model.backdrop(gameID, chapter: model.section(gameID), tall: true), game: game)
                // The game page's own fade: dark only; light keeps the art at full strength with a clean edge (Iris on #617).
                .modifier(FadeMask())
        }
    }

    @ViewBuilder private var reasonOnly: some View {
        if let line = reasonText {
            DateText(line).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What we heard, and what the notes can support: never "no fixes" or "no balance changes" (bug-296).
    private var reasonText: String? { content.summary.reasonLine(content.reasonLine, lead: content.lead) }

    // MARK: 1a. New content (mf-01)

    /// A content launch the feed names (an expansion, DLC or free update) leads the page for a break of any reason. Only what the feed
    /// holds shows; a game with none shows nothing here.
    @ViewBuilder private var launchSection: some View {
        let rows = content.summary.launchRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "New content since your break")
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name.gluingTrailingNumeral).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        DateText(r.line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(r.spoken)
                }
            }
            .accessibilityIdentifier("comebackLaunches")
        }
    }

    // MARK: 1b. What it brings (bug-173)

    /// Each update in range, newest first, up to three: its headline and up to three key changes, whatever the break reason. The
    /// reason line ("This update lists 9 changes.") follows, so it never stands alone.
    @ViewBuilder private var brings: some View {
        let items = content.summary.brings(lead: content.lead)
        if !items.isEmpty {
            // One size for the changes of every update here (bug-289).
            let fit = LineFit(items.flatMap { $0.changes.map(Self.sentence) }, face: .body, bullet: true, from: typeSize)
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: Self.bringsHeading(items.count))
                ForEach(items, id: \.releaseID) { b in
                    VStack(alignment: .leading, spacing: 6) {
                        DateText(b.caption).font(PlayscribeFont.caption.weight(.semibold)).foregroundStyle(PlayscribeRole.textSecondary).lineFitLabel()
                        if let n = b.note { Text(n).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary).lineFitLabel() }
                        if let h = b.headline {
                            WordFitText(text: h, font: PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                        }
                        ForEach(b.changes, id: \.self) { c in
                            HStack(alignment: .firstTextBaseline, spacing: LineFit.bulletGap) {
                                Text("•").accessibilityHidden(true)
                                Text(Self.sentence(c)).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                            .lineFitRow()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .lineFitList(fit)
            .accessibilityIdentifier("comebackBrings")
        }
    }

    static func bringsHeading(_ n: Int) -> String { n == 1 ? "What this update brings" : "What these updates bring" }

    /// A key change starts with a capital on the page ("a new performance mode option" reads "A new performance mode option").
    static func sentence(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    // MARK: 2. What changed

    /// bug-233: for a bug or stuck break the counted lines (the fixes, the balance changes) sit directly under the count, ahead of what
    /// each update brings, so the lines under the count are the lines counted. Other reasons keep the page's order.
    private var leadGroupFirst: Bool {
        guard content.lead == .fixes || content.lead == .balance, let g = content.summary.groups(lead: content.lead).first else { return false }
        return !g.lines.isEmpty && (g.heading.hasPrefix("Fixes") || g.heading.hasPrefix("Balance"))
    }

    @ViewBuilder private var leadGroup: some View {
        if leadGroupFirst, let g = content.summary.groups(lead: content.lead).first { groupView(g) }
    }

    private func groupView(_ g: ComebackGroup) -> some View {
        let fit = LineFit(g.lines.map(\.text), face: .body, from: typeSize)
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: g.heading)
            if !g.countLine.isEmpty {
                Text(g.countLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            }
            ForEach(g.lines, id: \.self) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.text).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    DateText(l.caption).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                }
                .lineFitRow()
                .accessibilityElement(children: .combine)
            }
            if g.more > 0 {
                Text("and \(g.more) more").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("comebackMore")
            }
        }
        .lineFitList(fit)
    }

    private var changed: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(content.summary.groups(lead: content.lead).dropFirst(leadGroupFirst ? 1 : 0)), id: \.heading) { g in
                groupView(g)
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

    // MARK: 3. Gallery: the game page's media, in its rows (bug-173, Iris: the same rows and player, not a second pattern)

    /// The game's trailers as About lists them (IGDB, up to three), then its official videos and pictures from the Gallery section.
    /// Index games have only the trailers; the section hides only when there is nothing at all.
    @ViewBuilder private var gallery: some View {
        let items = model.gallery(gameID)
        let trailers = model.game(gameID).map(GameBasicsView.trailers) ?? []
        let trailerIDs = Set(trailers.map(\.youtubeId))
        // The same video can come twice, once bundled and once from the index, with different ids: the title says it is one
        // (Book still at b4d36ad showed "Launch Trailer" twice).
        let trailerNames = Set(trailers.map { $0.name.lowercased() })
        let videos = items.filter { $0.kind == .video && $0.youtubeID != nil && !trailerIDs.contains($0.youtubeID ?? "")
            && !trailerNames.contains($0.title.lowercased()) }
        let art = Array(items.filter { $0.kind == .artwork }.prefix(6))
        if !trailers.isEmpty || !videos.isEmpty || !art.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Gallery")
                ForEach(trailers, id: \.youtubeId) { v in TrailerRow(video: v, gameID: gameID, idPrefix: "comebackTrailer-") }
                ForEach(videos) { v in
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

    /// Only the primary action pins at std (Iris, #993; bug-173: and on Book's right page it shows without scrolling): the rest ends
    /// the scroll, as at AX sizes.
    private var pinnedActions: some View {
        decisionButtons
            // Book: this bar is on the right page, so its leading edge faces the fold.
            .padding(.leading, duo.hingeInset(20, facingHinge: true)).padding(.trailing, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: GamePageColumn.readingWidth + 40)
            .frame(maxWidth: .infinity)
            .background(PlayscribeRole.bg)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            decisionButtons
            secondaryActions
        }
    }

    /// bug-214 (Iris): the two choices that matter side by side, "See what’s new" filled, first and on the leading side, "I’m playing
    /// again" bordered at the same 44 pt and never filled. Both are always visible; at AX3 and above, or when they do not fit on one
    /// line, they stack with "See what’s new" on top. VoiceOver reads them in that order.
    @ViewBuilder private var decisionButtons: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) { primaryAction; playingAgainControl }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { primaryAction; playingAgainControl }
                VStack(spacing: 8) { primaryAction; playingAgainControl }
            }
        }
    }

    /// "I’m playing again", bordered; once tapped, the confirmation with its Undo in the same place (a tap is not a return, Jun).
    @ViewBuilder private var playingAgainControl: some View {
        if backIn {
            HStack(spacing: 12) {
                Text(Self.markedPlaying).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("comebackBackIn")
                Button(Self.undo) {
                    if let before { model.setPlayStatus(gameID, before) }
                    backIn = false
                    AccessibilityNotification.Announcement("Not marked as playing").post()
                }
                .font(PlayscribeFont.subheadline.weight(.semibold))
                .foregroundStyle(PlayscribeRole.action)
                .frame(minHeight: 44)
                .hitTarget()
                .tappableFrame()
                .accessibilityIdentifier("comebackUndo")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        } else {
            Button {
                before = model.playStatus(gameID)
                onJumpBackIn()
                backIn = true
                AccessibilityNotification.Announcement(Self.markedPlaying).post()
            } label: {
                Text(Self.playingAgain).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
            .controlBorder(.outlinedButton, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(PlayscribeRole.action)
            .hitTarget()
            .tappableFrame()
            .accessibilityIdentifier("comebackPlayingAgain")
        }
    }

    /// bug-173 (Iris, Ezra's words): the one filled button opens the newest update in range. It never changes the player's status.
    private var primaryAction: some View {
        Button(action: onSeeWhatsNew) {
            Text(Self.seeWhatsNew).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14))
        .foregroundStyle(PlayscribeRole.onAction)
        .hitTarget()
        .tappableFrame()
        .accessibilityIdentifier("comebackSeeWhatsNew")
    }

    static let seeWhatsNew = "See what’s new"
    static let playingAgain = "I’m playing again"
    static let markedPlaying = "Marked as playing now"
    static let undo = "Undo"
    static let remindMe = "Remind me"

    private var secondaryActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reminded {
                Text(reminded).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("comebackReminded")
            } else {
                // Two choices, not a fixed "tonight": a weekend player plays at weekends (Jun, Leah; Iris: Sunday too).
                Menu {
                    ForEach(ComebackReminder.When.allCases, id: \.self) { w in
                        Button(w.label()) {
                            guard let name = model.game(gameID)?.name else { return }
                            reminded = w.confirmation()
                            ComebackReminder.schedule(gameName: name, gameID: gameID, when: w)
                        }
                    }
                } label: {
                    Label(Self.remindMe, systemImage: "bell").frame(minHeight: 44)
                }
                .font(PlayscribeFont.subheadline)
                .foregroundStyle(PlayscribeRole.action)
                .tappableFrame()
                .accessibilityIdentifier("comebackRemind")
            }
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
            Button { model.openComeback(gameID) } label: {
                HStack {
                    Text(c.summary.rowLine).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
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

/// "Remind me" (bug-173, Iris): one local notification, tonight (7 pm local, or in 1 hour when it's already past 6 pm, spec part 2) or
/// this weekend (10 am on the next Saturday or Sunday at least an hour away).
enum ComebackReminder {
    /// The two chips. Their words follow the clock (Ezra on bug-173): after 10 pm "Tonight" would fire tomorrow, so it says
    /// "Tomorrow evening"; on a Saturday or Sunday "This weekend" would point at a time already gone, so it says "Tomorrow morning".
    enum When: String, CaseIterable, Hashable {
        case tonight, weekend
        func label(now: Date = .now, calendar: Calendar = .current) -> String {
            switch self {
            case .tonight: ComebackReminder.lateNight(now, calendar) ? "Tomorrow evening" : "Tonight"
            case .weekend: ComebackReminder.onWeekend(now, calendar) ? "Tomorrow morning" : "This weekend"
            }
        }
        func confirmation(now: Date = .now, calendar: Calendar = .current) -> String {
            "Reminder set for " + label(now: now, calendar: calendar).lowercased()
        }
    }

    static func lateNight(_ now: Date, _ calendar: Calendar) -> Bool { calendar.component(.hour, from: now) >= 22 }
    static func onWeekend(_ now: Date, _ calendar: Calendar) -> Bool { [1, 7].contains(calendar.component(.weekday, from: now)) }

    private static func at(_ hour: Int, daysAhead: Int, from now: Date, _ calendar: Calendar) -> Date {
        let day = calendar.date(byAdding: .day, value: daysAhead, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? now.addingTimeInterval(3600)
    }

    static func fireDate(_ when: When, now: Date = .now, calendar: Calendar = .current) -> Date {
        guard when == .weekend else { return fireDate(now: now, calendar: calendar) }
        // On a Saturday or Sunday: 10 am tomorrow. Otherwise the coming Saturday at 10 am.
        if onWeekend(now, calendar) { return at(10, daysAhead: 1, from: now, calendar) }
        let toSaturday = (7 - calendar.component(.weekday, from: now) + 7) % 7
        return at(10, daysAhead: toSaturday, from: now, calendar)
    }

    /// Tonight: 7 pm, or an hour from now after 6 pm; after 10 pm, 7 pm tomorrow.
    static func fireDate(now: Date = .now, calendar: Calendar = .current) -> Date {
        if lateNight(now, calendar) { return at(19, daysAhead: 1, from: now, calendar) }
        let sixPM = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        if now >= sixPM { return now.addingTimeInterval(3600) }
        return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(3600)
    }

    /// Ezra (bug-173): a plain fact under the game's name; no instruction to do something in the app.
    static let body = "You asked for a reminder."

    static func schedule(gameName: String, gameID: String, when: When = .tonight, now: Date = .now) {
        let c = UNMutableNotificationContent()
        c.title = gameName
        c.body = body
        c.sound = .default
        let at = fireDate(when, now: now)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, at.timeIntervalSince(now)), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "comeback-\(gameID)", content: c, trigger: trigger))
    }
}
