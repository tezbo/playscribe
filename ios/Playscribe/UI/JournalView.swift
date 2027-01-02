import SwiftUI

/// The Updates chapter: PS5 releases first, newest expanded; PC-only notes in a collapsed group.
struct JournalView: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        let listed = model.ps5Releases(gameID)
        let announced = listed.filter { $0.ps5State == .announced }
        let mine = listed.filter { $0.ps5State != .announced }
        let pc = model.pcOnlyReleases(gameID)
        let groupKey = "pconly:\(gameID)"
        let groupOpen = model.isExpanded(groupKey, default: pc.contains { $0.id == model.focusReleaseID })

        // A Group, not a stack: each release is a direct child of the reading panel's lazy stack,
        // so deep links can scroll it to the top (R-1, N-6).
        Group {
            FollowingList(gameID: gameID)
            if !announced.isEmpty {
                SectionHeader(title: "Coming to PS5")
                ForEach(announced) { ReleaseEntry(release: $0, defaultOpen: false).id("rel-\($0.id)") }
            }

            SectionHeader(title: "On PS5")
            if mine.isEmpty, let game = model.game(gameID) {
                // GR-1: never an empty game. When it's out, and that we're watching for notes.
                VStack(alignment: .leading, spacing: 6) {
                    DateText(game.ps5AvailabilityLine).font(PlayscribeFont.headline)
                    NoUpdatesLine(gameID: gameID)
                }
                .padding(.vertical, 8)
            }
            ForEach(Array(mine.enumerated()), id: \.element.id) { i, r in
                ReleaseEntry(release: r, defaultOpen: i == 0).id("rel-\(r.id)")
            }

            if !pc.isEmpty {
                Button { model.setExpanded(groupKey, !groupOpen) } label: {
                    HStack {
                        Text("Other updates").font(PlayscribeFont.headline)
                        Text("\(pc.count) update\(pc.count == 1 ? "" : "s")").foregroundStyle(PlayscribeRole.textSecondary)
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(groupOpen ? 180 : 0))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tappableFrame()
                .id("pconly")
                if groupOpen {
                    ForEach(pc) { ReleaseEntry(release: $0, defaultOpen: false).id("rel-\($0.id)") }
                }
            }
        }
    }
}

struct SectionHeader: View {
    var title: String
    var body: some View {
        Text(title).font(PlayscribeFont.title3.weight(.semibold)).padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ReleaseEntry: View {
    @Environment(AppModel.self) private var model
    var release: Release
    var defaultOpen: Bool
    @State private var readTask: Task<Void, Never>?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let r = release
        let key = "rel:\(r.id)"
        let open = model.isExpanded(key, default: defaultOpen)
        let unread = model.isUnread(r)

        VStack(alignment: .leading, spacing: 10) {
            Button { model.setExpanded(key, !open) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if unread { UnreadDot() }
                        TitleWithTags(release: r) { Text(versionsTogether: r.displayName).font(PlayscribeFont.headline) }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    // At accessibility sizes the facts stack, each on its own full-width line, so the date never wraps by letter.
                    let facts = Group {
                        Text(r.kind.label)
                        DateText(r.isPS5Listed ? r.ps5Date.shortDay : r.latestDate.shortDay)
                        // R-2 / V-2: the PS5 version exactly as the console shows it; never a PC number.
                        if let v = r.ps5Version { Text(v.keepingVersionsTogether).monospacedDigit() }
                    }
                    Group {
                        if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 2) { facts } }
                        else { HStack(spacing: 8) { facts } }
                    }
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    if !open, let h = r.isPS5Listed ? r.ps5Headline : r.headline {
                        // Whole words at every size, never a cut inside a word (bug-110).
                        WholeWordText(text: h, font: PlayscribeFont.subheadline, lines: typeSize.isAccessibilitySize ? 4 : 2, color: PlayscribeRole.textPrimary)
                    }
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .tappableFrame()
            .accessibilityHint(open ? "Collapses the update" : "Expands the update")

            if open {
                ReleaseBody(release: r)
                    .onScrollVisibilityChange(threshold: 0.5) { visible in
                        // R-6: read once the body has been at least half on screen for a second.
                        readTask?.cancel()
                        guard visible, model.isUnread(r) else { return }
                        readTask = Task {
                            try? await Task.sleep(for: .seconds(1))
                            if !Task.isCancelled { model.markRead(r.id) }
                        }
                    }
            }
        }
        .padding(14)
        .background(model.highlight == r.id ? PlayscribeRole.action.opacity(0.18) : PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: model.highlight) {
            guard model.highlight == r.id else { return }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation { model.highlight = nil }
        }
    }
}

struct ReleaseTag: View {
    var release: Release
    var body: some View {
        // Wraps onto a second row when the tags don't fit one: "PS4 update" and "Reported" ran under the rail at Closed AX5
        // (9d8c3e2, Witcher). Each tag stays one unbroken word group.
        FlowLayout(spacing: 6) {
            // Every PS4 patch says so, whatever its state; the patch name stays the title (R-2).
            if let l = release.ps4Label { Tag(text: l, role: PlayscribeRole.textSecondarySpec) }
            state
        }
    }

    @ViewBuilder private var state: some View {
        switch release.ps5State {
        case .onPS5: if release.simulated == true { Tag(text: "Simulated", role: PlayscribeRole.tagSimulatedSpec) }
        case .announced: Tag(text: "Announced", role: PlayscribeRole.tagTextSpec)
        case .reported: EmptyView()   // a PS4 patch's PS5 line says "PS4 update, plays on PS5" (the PS4 tag stays with the title)
        case .notPlanned: Tag(text: "Not planned for PS5", role: PlayscribeRole.textSecondarySpec)
        case .pending: EmptyView()
        }
    }
}

/// An update's title with its tags: beside it at standard sizes, stacked under it at accessibility sizes, so
/// neither the title truncates nor a tag breaks mid-word.
struct TitleWithTags<Title: View>: View {
    var release: Release
    @ViewBuilder var title: Title
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // The title takes all the lines it needs: in a List row a VStack can be offered less height than the
            // title wants and cut it to one line inside a version number ("Hotfix 1.…", bug-113).
            VStack(alignment: .leading, spacing: 4) { title.fixedSize(horizontal: false, vertical: true); ReleaseTag(release: release) }
        } else {
            // The title never truncates: when the tags don't fit beside it they drop under it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { title.lineLimit(1).fixedSize(horizontal: true, vertical: false); ReleaseTag(release: release) }
                VStack(alignment: .leading, spacing: 4) { title; ReleaseTag(release: release) }
            }
        }
    }
}

/// Short facts that sit side by side at standard sizes (an update's name, its game, its date) and stack at accessibility
/// sizes, so none is squeezed until it is cut inside a word or a version number (bug-113).
struct SideBySideUntilAX<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: spacing))
        // Stacked, every line takes the height it needs: offered less, a VStack cut the name to "Hotfix 3 (Q…" on the
        // catch-up card (harness still, Closed AX5).
        layout { content }.fixedSize(horizontal: false, vertical: ax)
    }
}

/// The release whose facts the Spread shows in its Margin column (O-4), if any.
private struct MarginReleaseKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var marginReleaseID: String? {
        get { self[MarginReleaseKey.self] }
        set { self[MarginReleaseKey.self] = newValue }
    }
}

/// GR-3: story first. Headline, a short summary, the key changes, one line of facts that
/// expands in place, then the full notes. Tags are the only provenance signal.
struct ReleaseBody: View {
    @Environment(AppModel.self) private var model
    @Environment(\.marginReleaseID) private var marginReleaseID
    @Environment(\.dynamicTypeSize) private var typeSize
    var release: Release
    /// The update page draws the headline and read time itself, in Card A's order.
    var headerInPage = false
    /// D-13: facts expanded or collapsed persists.
    @AppStorage("factsOpen") private var factsOpen = false
    @State private var summaryOpen = false
    /// r060-dayone-patch-alert-app: "Install this before you first play." while the day-one patch is unread. Taken when the
    /// page appears, so reading it (R-6 marks it read after a second on screen) clears it on the next visit, not under the reader's eyes.
    @State private var dayOneNote: String?

    var body: some View {
        let r = release
        let ps5Page = r.isPS5Listed
        VStack(alignment: .leading, spacing: 14) {
            if !headerInPage, let h = ps5Page ? r.ps5Headline : r.headline {
                // At accessibility sizes: the standing 4 whole-word line cap, "…" only when it still overflows.
                if typeSize.isAccessibilitySize { WholeWordText(text: h, font: PlayscribeFont.title3, lines: 4) }
                else { Text(h).font(PlayscribeFont.title3) }
            }   // No headline in the feed: no subtitle, never a filler (bug-078)
            if let note = dayOneNote {
                Text(note).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.newText)
                    .tourSpot(.pageBlock, update: r.id)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dayOneNote")
            }
            if let summary = ps5Page ? r.ps5Summary : r.summary {
                VStack(alignment: .leading, spacing: 4) {
                    if summaryOpen {
                        LinkedTextView(text: summary)
                    } else {
                        // Collapsed: three lines ending on a whole word, never a cut one ("co…"); More shows it all, with links.
                        WholeWordText(text: LinkedText.clean(summary), font: PlayscribeFont.body, lines: 3)
                    }
                    // GR-3: a truncated summary always says how to read the rest.
                    if summary.count > 120 {
                        Button(summaryOpen ? "Less" : "More") { withAnimation(Motion.moving(.snappy)) { summaryOpen.toggle() } }
                            .font(PlayscribeFont.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .accessibilityHint(summaryOpen ? "Shows less of the summary" : "Shows the full summary")
                            .tappableFrame()
                    }
                }
                .tourSpot(.pageBlock, update: r.id)
            }
            if !headerInPage, let read = r.readTimeLabel(ps5Page: ps5Page) {
                Text(read.text).font(PlayscribeFont.footnote.weight(.semibold)).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityLabel(read.spoken)
            }
            // A patch with no PS5 row says "Not confirmed on PS5" above; the band would claim more (bug-320).
            if !ps5Page, !r.isPCPatch {
                Text(HonestMiss.pcOnlyBand(for: r)).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("pcOnlyBand")
            }
            let keys = r.whatsNew(ps5Page: ps5Page)
            if !keys.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What’s new").font(PlayscribeFont.headline).accessibilityAddTraits(.isHeader)
                        .tourSpot(.pageBlock, update: r.id)
                    ForEach(keys, id: \.self) { k in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(PlayscribeRole.action).frame(width: 6, height: 6)
                            Text(k).font(PlayscribeFont.subheadline)
                        }
                        .tourSpot(.pageBlock, update: r.id)
                    }
                }
            }
            // Honest-miss state 1: no Details group on a no-notes page (spec; Iris, #718).
            if marginReleaseID != r.id && !HonestMiss.hasNoNotes(r) {
                Button { withAnimation(Motion.moving(.snappy)) { factsOpen.toggle() } } label: {
                    let chevron = Image(systemName: "chevron.down").rotationEffect(.degrees(factsOpen ? 180 : 0)).foregroundStyle(PlayscribeRole.textSecondary)
                    // Card A (Iris, #529): the collapsed row says only "Details" and the chevron. The date and status are in the
                    // header above; a bare version beside "Released" read as a PC version.
                    HStack {
                        Text("Details").font(PlayscribeFont.subheadline)
                        Spacer()
                        chevron
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(factsOpen ? "Hides the PS5 facts" : "Shows the PS5 facts")
                .tappableFrame()
                .tourSpot(.pageBlock, update: r.id)
                if factsOpen { FactsCard(release: r) }
            }
            if HonestMiss.hasNoNotes(r) {
                // Honest-miss state 1: said plainly, with the Checked time (state 4), as one element for VoiceOver.
                // bug-169 (Ezra): a game whose notes no allowed source carries says two plain lines, never "found yet".
                let unreadable = model.notesUnreadable(r.gameID)
                let line = unreadable ? HonestMiss.pageUnreadable : HonestMiss.pageLine(r)
                // bug-344: the update page draws its links right after this body; the list entry (no header of its own page) has none.
                let detail = unreadable ? HonestMiss.pageUnreadableDetail : headerInPage && HonestMiss.notHeld(r) ? HonestMiss.notHeldLink : nil
                VStack(alignment: .leading, spacing: 2) {
                    Text(line)
                    if let detail { Text(detail) }
                    DateText(model.timeLine(r.gameID))
                }
                .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([line, detail, model.timeLineSpoken(r.gameID)].compactMap { $0 }.joined(separator: " "))
                .accessibilityIdentifier("noPatchNotes")
                NotesLinkRow(gameID: r.gameID)
            }
            // A-reader: changes grouped New, Fixed, Balance; the heading has no count, the sub-sections keep theirs (Terry, 0.5.4).
            let groups = ChangeKind.grouped(r.notes, ps5Only: ps5Page)
            // R-5a (Terry, build 33, Stardew Valley): a group's open state and spoiler reveals are keyed by its title, so keys come from one place and
            // a title that appears twice (the feed's "Quality of life changes" under both New and Fixed) gets its own key each time.
            let sectionKeys = NoteSectionView.keys(releaseID: r.id, titles: groups.map { $0.sections.map(\.title) })
            ForEach(Array(groups.enumerated()), id: \.element.kind) { gi, g in
                // Reading marks (0.5.6): a pose change returns to the heading or section being read.
                Text(g.kind.rawValue).font(PlayscribeFont.title3).padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                    .readingMark("mark-\(r.id)-\(g.kind.rawValue)")
                    .tourSpot(.pageBlock, update: r.id)
                ForEach(Array(g.sections.enumerated()), id: \.offset) { i, section in
                    NoteSectionView(release: r, section: section, key: sectionKeys[gi][i], kindName: g.kind.rawValue).readingMark("mark-\(r.id)-\(g.kind.rawValue)-\(i)")
                        .tourSpot(.pageBlock, update: r.id)
                }
            }
            // Accessibility sizes: the Bookmark and Mark as read buttons stack, each the full width, so a label wraps on
            // whole words ("Bookmar / k" at AX5, c240de9).
            let actions = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            actions {
                if GameSections.myBookEnabled {
                    let marked = model.isBookmarked(kind: .release, id: r.id)
                    Button { model.toggleBookmark(kind: .release, id: r.id, gameID: r.gameID) } label: {
                        Label(marked ? "Bookmarked" : "Bookmark", systemImage: marked ? "bookmark.fill" : "bookmark")
                    }
                    .buttonStyle(.bordered)
                    .controlBorder(.outlinedButton, in: Capsule())
                    .hitTarget()
                    .tappableFrame()
                }
                if r.ps5State == .onPS5 {
                    let unread = model.isUnread(r)
                    Button { model.markRead(r.id, unread) } label: {
                        Label(unread ? "Mark as read" : "Mark as unread", systemImage: unread ? "envelope.open" : "envelope.badge")
                    }
                    .buttonStyle(.bordered)
                    .controlBorder(.outlinedButton, in: Capsule())
                    .hitTarget()
                    .tappableFrame()
                }
            }
        }
        .onAppear { dayOneNote = model.dayOneNote(r) }
    }
}

/// The facts card (the Margin's inline form, O-4).
struct FactsCard: View {
    var release: Release
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { Facts(release: release) }
            .padding(12)
            .background(PlayscribeRole.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// R-3 facts.
struct Facts: View {
    static let statusAsOfLabel = "Status as of"
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var release: Release
    /// The Margin column stacks each label over its value; the inline card uses two columns.
    var stacked = false
    /// bug-152 (AX5 still): at accessibility sizes the inline card stacks too. Two columns left the value about 177 pt wide, and the
    /// Status sentence broke mid-word ("publishe" / "r’s").
    private var isStacked: Bool { stacked || typeSize.isAccessibilitySize }

    var body: some View {
        if isStacked {
            VStack(alignment: .leading, spacing: 14) { rows }
        } else {
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) { rows }
        }
    }

    @ViewBuilder private var rows: some View {
        let r = release
        let p = r.ps5
        Group {
            row("Status", Text(status))
            // bug-154 (Iris): when this update's PS5 status was last read, only once that is over a day old. "Status as of", never
            // "Checked": the page's own "Checked 31 min ago." is the feed's check of the game, and two "Checked" values read as a
            // contradiction (Jun's Takashi run). "As of" is true for every state, "Likely on PS5" included.
            if let checked = p?.liveAt?.checkedAt, Date.now.timeIntervalSince(checked) > 86_400 {
                row(Self.statusAsOfLabel, Text(checked.localShortDay).foregroundStyle(PlayscribeRole.textSecondary))
            }
            if r.isPS5Listed, let v = p?.version?.value {
                row("PS5 version", Text(v))
            }
            if let size = p?.sizeBytes {
                row("Download", HStack(spacing: 6) {
                    Text(ByteCountFormatter.string(fromByteCount: size.value, countStyle: .decimal))
                    if size.verification == .reported { VerificationTag(kind: .reported) }
                })
            } else if !r.isPS5Listed, let size = r.platforms.first(where: { $0.platform == .pc })?.sizeBytes {
                row("Download", Text("\(ByteCountFormatter.string(fromByteCount: size.value, countStyle: .decimal)) on PC"))
            }
            if let bundles = p?.bundles, !bundles.isEmpty {
                row("Includes", VStack(alignment: .leading) {
                    ForEach(bundles, id: \.self) { id in
                        Button(model.release(r.gameID, id)?.displayName ?? id) {
                            model.setExpanded("pconly:\(r.gameID)", true)
                            model.openGame(r.gameID, chapter: .updates, releaseID: id)
                        }
                    }
                })
            }
            row("Video", VideoFact(release: r))
        }
        .font(PlayscribeFont.subheadline)
    }

    private var status: String {
        // bug-152: a live update says how we know ("Status Released" told Jun nothing).
        if let words = PS5StatusLines.detailsStatus(release) { return words }
        return switch release.ps5State {
        case .onPS5: "Released"
        case .announced: "Announced for PS5"
        case .reported: release.isPS4PlayingOnPS5 ? Release.ps4PlaysOnPS5 : "Reported on PS5"
        case .notPlanned: "Not planned for PS5"
        case .pending: "Released"
        }
    }

    @ViewBuilder private func row(_ label: String, _ value: some View) -> some View {
        if isStacked {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textTertiary)
                value
            }
        } else {
            GridRow {
                Text(label).foregroundStyle(PlayscribeRole.textSecondary).gridColumnAlignment(.leading)
                value
            }
        }
    }
}

struct VideoFact: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    var release: Release

    var body: some View {
        if let v = release.video {
            Button { model.player = (release.gameID, release.id) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if let poster = v.posterAsset { Image(poster).resizable().scaledToFill() } else { PlayscribeRole.chipFill }
                        Image(systemName: "play.fill").font(PlayscribeFont.caption).padding(8).floatingControl(in: Circle())
                    }
                    .frame(width: 88, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.label).font(PlayscribeFont.subheadline.weight(.semibold))
                        DateText([v.duration, v.posted.isoDay.map { "Posted \($0.shortDay)" }].compactMap { $0 }.joined(separator: ", "))
                            .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(v.label)")
            .tappableFrame()
        } else {
            Text(release.videoNote ?? "No official video for this update").foregroundStyle(PlayscribeRole.textSecondary)
        }
    }
}

struct NoteSectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var release: Release
    var section: NoteSection
    /// The key for this group's open state and spoiler reveals; unique on the page (see `keys`).
    var key: String
    /// The group's kind (New, Fixed, Balance, Other changes): VoiceOver says it after the name, so two groups called the same read apart.
    var kindName: String
    @State private var showPC = false

    /// One key per group, in page order, for every group of every kind. The first group with a title keeps the key it always had
    /// ("cat:<release>:<title>", so a spoiler already revealed stays revealed); a later group with the same title gets "#2", "#3"...
    nonisolated static func keys(releaseID: String, titles: [[String]]) -> [[String]] {
        var seen: [String: Int] = [:]
        return titles.map { row in
            row.map { title in
                let n = (seen[title] ?? 0) + 1
                seen[title] = n
                return "cat:\(releaseID):\(title)" + (n > 1 ? "#\(n)" : "")
            }
        }
    }

    /// The count beside a group name. When the name itself already reads "Hidden for spoilers", the count is just the number,
    /// so the row never says it twice ("Hidden for spoilers / 2, 2 hidden for spoilers", bug-114, R-5).
    static func countLine(total: Int, hidden: Int, spoilersShown: Bool, titleHidden: Bool) -> String {
        guard hidden > 0, !spoilersShown, !titleHidden else { return "\(total)" }
        return "\(total), \(hidden) hidden for spoilers"
    }

    /// bug-156 theme 3 (Jun, item 4): a folded group read "Multiplayer Improvements and Fixes   2", a bare number. A plain count now says
    /// what it counts ("2 changes", "1 change"); a line that already says more ("5, 2 hidden for spoilers") stays as it is.
    nonisolated static func countWords(_ line: String) -> String {
        guard let n = Int(line) else { return line }
        return n == 1 ? "1 change" : "\(n) changes"
    }

    var body: some View {
        let open = model.isExpanded(key)
        // Kept in the model, not @State, so a re-created page never snaps it shut (TestFlight #302).
        let allShown = model.isExpanded("\(key):more")
        // Only items with something to show count, so the number matches the bullets (TestFlight #301).
        let shown = section.items.filter { !ChangeKind.isPreamble($0.text) && !LinkedText.clean($0.text).isEmpty }
        let ps5Items = release.isPS5Listed ? shown.filter { !$0.isPCOnly } : shown
        let pcOnly = release.isPS5Listed ? shown.filter(\.isPCOnly) : []
        let hidden = ps5Items.filter { $0.spoiler == true }.count
        // A group whose every line is a spoiler hides its name too: a sub-heading can name a character or a reveal (R-5).
        let titleHidden = !ps5Items.isEmpty && hidden == ps5Items.count && !model.isRevealed(key, gameID: release.gameID)
        let title = titleHidden ? "Hidden for spoilers" : LinkedText.clean(section.title)
        // One size for every line of the open group, shown yet or not, so "Show more" does not resize the lines above it (bug-289).
        let fit = LineFit(open ? shown.map { LinkedText.clean($0.text) } : [], face: .subheadline, bullet: true, from: typeSize)
        let count = Self.countWords(Self.countLine(total: ps5Items.count, hidden: hidden, spoilersShown: model.spoilersShown(release.gameID), titleHidden: titleHidden))
        VStack(alignment: .leading, spacing: 8) {
            Button { model.setExpanded(key, !open) } label: {
                let chevron = Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(PlayscribeRole.textSecondary)
                if typeSize.isAccessibilitySize {
                    // Stacked (Iris, r054 Closed AX5): the name on its own full-width lines in whole words, the count and the
                    // chevron under it. Side by side the name got a few letters of width and broke as "Gene/ral", "Quest/s".
                    VStack(alignment: .leading, spacing: 4) {
                        WholeWordText(text: title, font: PlayscribeFont.subheadline.weight(.semibold), lines: 3, color: nil)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(count).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                            Spacer(minLength: 0)
                            chevron
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    .contentShape(Rectangle())
                } else {
                    HStack {
                        Text(title).font(PlayscribeFont.subheadline.weight(.semibold))
                        Text(count).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                        Spacer()
                        chevron
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            // Name, kind, count: the displayed name (a spoiler group's name stays hidden) so two groups called the same read apart.
            .accessibilityLabel("\(title), \(kindName), \(count)")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .tappableFrame()
            if open {
                let visible = allShown ? ps5Items.count : min(5, ps5Items.count)
                ForEach(Array(ps5Items.prefix(visible).enumerated()), id: \.offset) { i, item in
                    NoteItemView(item: item, gameID: release.gameID, key: "\(key):\(i)")
                }
                if ps5Items.count > 5 {
                    Button(allShown ? "Show fewer" : "Show \(ps5Items.count - 5) more") { model.setExpanded("\(key):more", !allShown) }
                        .font(PlayscribeFont.footnote).hitTarget()
                }
                if !pcOnly.isEmpty {
                    Button(showPC ? "Hide PC only" : "Show PC only (\(pcOnly.count))") { showPC.toggle() }
                        .font(PlayscribeFont.footnote).hitTarget()
                    if showPC {
                        ForEach(Array(pcOnly.enumerated()), id: \.offset) { i, item in
                            NoteItemView(item: item, gameID: release.gameID, key: "\(key):pc:\(i)")
                        }
                    }
                }
            }
        }
        .lineFitList(fit)
        .padding(.horizontal, 10)
        .background(PlayscribeRole.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct NoteItemView: View {
    @Environment(AppModel.self) private var model
    var item: NoteItem
    var gameID: String
    var key: String
    /// The player's own size: the Follow button keeps it where the line steps down.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let issue = model.knownIssue(for: item, in: gameID)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: LineFit.bulletGap) {
                Text("•").foregroundStyle(PlayscribeRole.textSecondary)
                VStack(alignment: .leading, spacing: 4) {
                    if item.spoiler == true { SpoilerText(text: item.text, gameID: gameID, key: key) } else { LinkedTextView(text: item.text) }
                    if item.ps5ProOnly { Tag(text: "PS5 Pro") }
                    // Accessibility sizes: under its line, from the text's edge, so every line of the group has the whole width (Iris, #1204).
                    if let issue, typeSize.isAccessibilitySize { FollowIssueButton(issue: issue).dynamicTypeSize(typeSize) }
                }
            }
            .lineFitRow()
            if let issue, !typeSize.isAccessibilitySize {
                // The line fills the column, so the button sits at its trailing edge with the 16 pt gap it always had.
                FollowIssueButton(issue: issue).padding(.leading, 8)
            }
        }
        .font(PlayscribeFont.subheadline)
        .padding(.bottom, 4)
    }
}

/// R-5: blurred until tapped, or until the game's spoiler switch is on.
struct SpoilerText: View {
    @Environment(AppModel.self) private var model
    var text: String
    var gameID: String
    var key: String

    var body: some View {
        if model.isRevealed(key, gameID: gameID) {
            LinkedTextView(text: text)
        } else {
            Button { model.reveal(key) } label: {
                ZStack(alignment: .leading) {
                    Text(LinkedText.clean(text)).blur(radius: 6).accessibilityHidden(true)
                    Label("Spoiler. Tap to show.", systemImage: "eye.slash")
                        .font(PlayscribeFont.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Spoiler")
            .accessibilityHint("Tap to show")
            .tappableFrame()
        }
    }
}

/// Links back to where the notes came from: the studio's PS5 page first, then the Steam post.
struct SourceLinks: View {
    var release: Release
    var body: some View {
        // Side by side only when both fit on one line. A plain HStack grew wider than the column at accessibility sizes
        // when a release carries both links ("PS5 update page on PlayStation" + "Read full notes on Steam"), and the parent
        // centred the overflow: the whole page shifted left, clipping its titles and putting the share button behind the
        // rail (Witcher 5.01, Closed AX5, 870f75d; the same on main). Otherwise they stack, each on the column's width.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { links }
            VStack(alignment: .leading, spacing: 0) { links }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(PlayscribeFont.subheadline)
        .foregroundStyle(PlayscribeRole.action)
    }

    @ViewBuilder private var links: some View {
        if let url = release.links?.ps5Page {
            Link(destination: url) { Label(LinkHost.label("PS5 update page", url), systemImage: "arrow.up.right.square").multilineTextAlignment(.leading) }
                .frame(minHeight: 44).tappableFrame()
                .accessibilityHint("Opens in browser")
        }
        if let url = release.links?.steamNotes {
            Link(destination: url) { Label(LinkHost.label("Read full notes", url), systemImage: "arrow.up.right.square").multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle()) }
                .padding(.trailing, 8)
                .tappableFrame()
                .accessibilityHint("Opens in browser")
        }
    }
}

/// New, Fixed and Balance: the reader's change groups, chosen from the section title.
enum ChangeKind: String, CaseIterable {
    case new = "New", fixed = "Fixed", balance = "Balance", other = "Other changes"

    /// Keywords in the section title; a title the guess cannot place goes under Other changes,
    /// never into a wrong group (Iris). Replace with the feed's category field when it lands.
    static func of(_ title: String) -> ChangeKind {
        let t = title.lowercased()
        if t.contains("fix") || t.contains("bug") || t.contains("crash") || t.contains("stabil") { return .fixed }
        if t.contains("balanc") || t.contains("tuning") || t.contains("adjust") || t.contains("tweak") { return .balance }
        if t.contains("new") || t.contains("add") || t.contains("feature") || t.contains("introduc") { return .new }
        return .other
    }

    /// The feed's category when present, else the keyword guess on the section title.
    static func of(_ item: NoteItem, in title: String) -> ChangeKind {
        switch item.category {
        case "new": .new
        case "fixed": .fixed
        case "balance": .balance
        case "other": .other
        default: of(title)
        }
    }

    /// A greeting or the spoiler warning itself is not a change: never a bullet or part of a count.
    /// The warning's job is done by the spoiler switch it turns on for the lines after it.
    static func isPreamble(_ text: String) -> Bool { NoteItem.isGreeting(text) || NoteItem.isSpoilerWarning(text) }

    /// Non-empty groups in New, Fixed, Balance, Other order; the count leaves out PC-only lines on a PS5 page.
    static func grouped(_ notes: [NoteSection], ps5Only: Bool) -> [(kind: ChangeKind, sections: [NoteSection], count: Int)] {
        allCases.compactMap { kind in
            let sections = notes.compactMap { sec -> NoteSection? in
                let items = sec.items.filter { of($0, in: sec.title) == kind && !isPreamble($0.text) }
                // On a PS5 page a section with nothing for PS5 (only PC-only or blank lines) is left out, never "0".
                let shows = items.contains { !(ps5Only && $0.isPCOnly) && !LinkedText.clean($0.text).isEmpty }
                return items.isEmpty || !shows ? nil : NoteSection(title: sec.title, items: items)
            }
            guard !sections.isEmpty else { return nil }
            let count = sections.reduce(0) { total, sec in total + sec.items.filter { item in !(ps5Only && item.isPCOnly) && !LinkedText.clean(item.text).isEmpty }.count }
            return (kind, sections, count)
        }
    }
}

/// Where an external link goes, as a brand name, so a tap never surprises: "Read full notes on Steam",
/// "All patch notes on Remedy". A host we don't know is "on the developer's site", never an address or a
/// raw domain word (V-3).
enum LinkHost {
    private static let brands = [
        "steampowered": "Steam", "steamcommunity": "Steam", "playstation": "PlayStation",
        "ea": "EA", "xbox": "Xbox", "nintendo": "Nintendo", "gog": "GOG", "epicgames": "Epic Games",
        "ubisoft": "Ubisoft", "remedygames": "Remedy", "deepsilver": "Deep Silver", "gamesci": "Game Science",
        "dawnwalkergame": "Rebel Wolves", "bandainamcoent": "Bandai Namco", "bandainamco": "Bandai Namco",
        "capcom": "Capcom", "square-enix": "Square Enix", "square-enix-games": "Square Enix", "sega": "Sega",
        "bethesda": "Bethesda", "cdprojektred": "CD PROJEKT RED", "rockstargames": "Rockstar Games",
        "activision": "Activision", "2k": "2K", "warhorsestudios": "Warhorse Studios", "konami": "Konami",
        "pushsquare": "Push Square", "playstationlifestyle": "PlayStation LifeStyle",
        // Companion Trophies and Maps link rows (companion-scaffold): only hand-checked pages from the registry.
        "playstationtrophies": "PlayStation Trophies", "exophase": "Exophase", "psnprofiles": "PSNProfiles",
        "truetrophies": "TrueTrophies", "mapgenie": "MapGenie", "fextralife": "Fextralife"
    ]
    static let unknown = "the developer’s site"

    /// The brand for a known host; nil for one we don't know or a URL with no host.
    static func name(_ url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        var parts = host.split(separator: ".").map(String.init)
        // The label before the public suffix: "co.uk" and "com.au" take two parts.
        if parts.count >= 3, ["co", "com", "org", "net", "gov"].contains(parts[parts.count - 2]) { parts.removeLast(2) }
        else if parts.count >= 2 { parts.removeLast() }
        guard let label = parts.last else { return nil }
        return brands[label]
    }

    static func label(_ base: String, _ url: URL) -> String {
        guard url.host()?.isEmpty == false else { return base }
        return "\(base) on \(name(url) ?? unknown)"
    }

    /// The game page's patch-notes link row (bug-126, Iris and Ezra 9 Dec). Steam's news is the PS5 notes only when one of the game's
    /// PS5 updates links a Steam post; otherwise it is the PC port's news, and the row says so: "PC patch notes on Steam", never
    /// "All patch notes on Steam" on a game whose PS5 notes come from elsewhere (God of War Ragnarök, Jun beta 2).
    static func patchNotesLabel(_ url: URL, steamHasPS5Notes: Bool) -> String {
        name(url) == "Steam" && !steamHasPS5Notes ? "PC patch notes on Steam" : label("All patch notes", url)
    }
}

/// s-notes-link-row-in-app (Terry 18 Dec: where we may not read the notes, link them): under the no-notes lines, the game's own
/// news page from the feed. It opens in the in-app browser where that is used (the app's openURL). No row when there is no link.
struct NotesLinkRow: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if let url = model.notesLink(gameID) {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(HonestMiss.notesLinkLabel, systemImage: "arrow.up.right.square")
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.action)
                    Text(HonestMiss.notesLinkCaption)
                        .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .tappableFrame()
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens in browser")
            .accessibilityIdentifier("notesLinkRow")
        }
    }
}
