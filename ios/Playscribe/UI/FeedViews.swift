import SwiftUI

/// U-1 to U-3: On PS5, Announced and Reported releases for library games, newest first.
struct UpdatesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.railWidth) private var railWidth
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let openPortrait = duo.pose == .flat && !duo.isLandscape
        let ids = model.data.collection.map(\.gameID)
        let items = UpdateRun.runs(ids.flatMap { model.ps5Releases($0) }.filter { !$0.isPressOnlyPS5 }.sorted { $0.ps5Date > $1.ps5Date })
        let badgeExtra = duo.occlusions.filter { $0.minY < 190 && $0.maxY > 40 }
            .map { max(0, duo.size.width - $0.minX) }.max() ?? 0
        // The tour's step 2 lights the first row: the list comes up at its top, with room under it for a name scrolled up to the top.
        let tour = model.tourStep == .updates
        ScrollViewReader { proxy in Group {
            if ids.isEmpty {
                ContentUnavailableView {
                    Label("Updates for your games show here", systemImage: "book.closed")
                } actions: {
                    Button("Add a game") { model.nav.tab = .library }.buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction)
                }
            } else if duo.pose == .book, let fold = duo.division {
                // TT-0: in the book pose the rows are cards on either page, never across the fold.
                ScrollView {
                    LazyVGrid(columns: [GridItem(.fixed(max(0, fold.minX - 32)), spacing: 0, alignment: .top),
                                        GridItem(.fixed(fold.width + 32), spacing: 0),
                                        GridItem(.flexible(), spacing: 0, alignment: .top)],
                              alignment: .leading, spacing: 12) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, run in
                            FeedRow(release: run.lead, earlier: run.earlier, tourFirst: tour && i == 0)
                                .padding(12)
                                .background(PlayscribeRole.chipFill.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .tourSpot(.feedRow, when: tour && i == 0)
                            if i.isMultiple(of: 2) { Color.clear.frame(height: 1).accessibilityHidden(true) }
                        }
                    }
                    .padding(.horizontal, 16)

                }
                .clearsMessages()
                .frame(width: duo.size.width)
            } else {
                List {
                    ForEach(items) { run in
                        FeedRow(release: run.lead, earlier: run.earlier, tourFirst: tour && run.id == items.first?.id)
                            .tourSpot(.feedRow, when: tour && run.id == items.first?.id)
                    }
                    // Open portrait: the end of the list comes clear of the bottom fade (bug-open-library-top-edge-slice).
                    if openPortrait { EdgeFadeClearance().listRowBackground(Color.clear).listRowSeparator(.hidden) }
                }
                // Open portrait: a top edge once scrolled and a bottom fade above the tab bar, so no row is cut at full brightness
                // (R-7, bug-open-library-top-edge-slice). Overlays, not masks.
                .modifier(ScrolledTopEdge(active: openPortrait, ink: PlayscribeRole.bg, fixedFade: 26))
                .fadesAtBottomEdge(active: openPortrait)
                // The inset is on the list itself: row backgrounds, separators and tap frames all stop at the
                // rail and the time/Wi-Fi badge; scroll-content margins left them running underneath.
                // The list's own ground is the page's bg (Iris on #563: the system grouped grey met the cream stage at the fold).
                .scrollContentBackground(.hidden)
                .padding(.trailing, railWidth + (duo.pose == .tabletop ? 0 : badgeExtra))
                .clearsMessages()
            }
        }
        .contentMargins(.bottom, tour && TourLayout.isLarge(typeSize) ? duo.size.height : nil, for: .scrollContent)
        // A list left scrolled far down has not built its first row: bring it back, then the row puts the list at its top. (A new identity
        // for the list instead left Open upright without its title, run 53244870760.)
        .task(id: tour) {
            guard tour, let id = items.first?.id else { return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, TourSpots.shared.rect(.feedRow) == nil else { return }
            proxy.scrollTo(id, anchor: .top)
        }
        }
        // G-4, TT-0: in Tabletop the list lives on the flat half; the standing half only titles it.
        .frame(maxHeight: duo.pose == .tabletop ? max(0, duo.size.height - (duo.division?.maxY ?? 0)) : .infinity)
        .frame(maxHeight: .infinity, alignment: .bottom)
        // The standing half is the stage: on the bg token like every other page, never the window's black (cream in light).
        .background(PlayscribeRole.bg.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            if duo.pose == .tabletop {
                Text("Updates").font(PlayscribeFont.largeTitle).padding(24).allowsHitTesting(false)
            }
        }
        .navigationTitle("Updates")
        .tabTitleDisplay(duo)
    }
}

struct FeedRow: View {
    @Environment(AppModel.self) private var model
    /// Half the title's cap height: lifts the dot's centre to the middle of the first line at every text size.
    @ScaledMetric(relativeTo: .subheadline) private var dotLift: CGFloat = 5
    @Environment(\.dynamicTypeSize) private var typeSize
    var release: Release
    /// bug-202: this game's older updates that sit right under this one in the list, folded into the row (Iris).
    var earlier: [Release] = []
    /// The row the intro tour's step 2 lights.
    var tourFirst = false

    var body: some View {
        let unread = model.isUnread(release) || earlier.contains { model.isUnread($0) }
        Button {
            model.openFromUpdates(release)
            // The row stands for the whole run: opening it reads them all.
            for r in earlier where model.isUnread(r) { model.markRead(r.id) }
        } label: {
            // At accessibility sizes the thumbnail sits above the text so the column gets the row's full width: a game
            // name never breaks inside a word and a date stays whole (Iris, AX5).
            let rowLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 28))
            rowLayout {
                if let g = model.game(release.gameID) { CoverView(game: g, cornerRadius: 4).frame(width: 40) }
                VStack(alignment: .leading, spacing: 3) {
                    // At accessibility sizes the row stacks: the title takes the full width in whole words,
                    // the tags and date each get their own line, the summary goes under.
                    // The dot hangs in the gutter left of the text (12 pt clear of the first letter, centred on the title's first
                    // line), so read and unread rows share one title edge (Iris, Quinn).
                    TitleWithTags(release: release) {
                        Text(versionsTogether: release.displayName).font(PlayscribeFont.subheadline.weight(unread ? .bold : .semibold))
                            .tourSpot(.feedName, when: tourFirst)
                            .background { if tourFirst { TourNameToTop(large: TourLayout.isLarge(typeSize)).accessibilityHidden(true) } }
                    }
                    .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                        if unread {
                            UnreadDot()
                                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + dotLift }
                                // A plain offset, not a leading guide (Mac, fd23684: the guide left the dot on the first letter's stem):
                                // the dot's right edge sits 12 pt left of the title's left edge, its left edge 8 pt right of the cover.
                                .offset(x: -(8 + 12))
                        }
                    }
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 2) {
                            // A name word wider than the Closed column steps the size down instead of breaking by letter (bug-112).
                            WordFitText(text: (model.game(release.gameID)?.name ?? "").gluingTrailingNumeral, font: PlayscribeFont.caption)
                            Text(release.ps5Date.shortDay).foregroundStyle(PlayscribeRole.textSecondary).fixedSize()
                        }
                        .font(PlayscribeFont.caption)
                    } else {
                        HStack(spacing: 8) {
                            Text(model.game(release.gameID)?.name ?? "").fixedSize(horizontal: false, vertical: true)
                            Text(release.ps5Date.shortDay).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                        .font(PlayscribeFont.caption)
                    }
                    if let h = release.headline {
                        // Whole words only: a capped summary ends "…" at a word boundary (Iris, AX3).
                        // At every size: a plain two-line Text cut "Overencumberme…" inside a word at std (bug-110).
                        WholeWordText(text: h, font: PlayscribeFont.footnote, lines: typeSize.isAccessibilitySize ? 4 : 2, color: PlayscribeRole.textPrimary)
                    }
                    if let line = UpdateRun(lead: release, earlier: earlier).line {
                        WholeWordText(text: line, font: PlayscribeFont.footnote, lines: typeSize.isAccessibilitySize ? 3 : 2, color: PlayscribeRole.textSecondary)
                            .accessibilityLabel(UpdateRun(lead: release, earlier: earlier).spokenLine ?? line)
                            .accessibilityIdentifier("earlierUpdatesLine")
                    }
                }
                Spacer(minLength: 0)
            }
            // One rule for every pose: at accessibility sizes there is no cover beside the text for the hung unread dot to sit
            // against, so the row keeps its own 12 pt margin + 8 pt dot + 12 pt clearance (32 pt) before the text. The dot is then
            // 12 pt inside the card's edge in Closed, Open and Book alike (Mac, 99a1f3b: flush with the edge in Closed and Open).
            .padding(.leading, typeSize.isAccessibilitySize ? 32 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("feedRow")
        .tappableFrame()
        .readToggleActions(release, swipe: true, group: earlier)
    }
}

extension View {
    /// R-6a: "Mark as unread" / "Mark as read" on a release row: a long-press menu everywhere, plus a deliberate
    /// (no full) swipe where the row is a List row. Only On PS5 releases can be unread.
    func readToggleActions(_ release: Release, swipe: Bool = false, group: [Release] = []) -> some View {
        modifier(ReadToggleActions(release: release, swipe: swipe, group: group))
    }
}

private struct ReadToggleActions: ViewModifier {
    @Environment(AppModel.self) private var model
    var release: Release
    var swipe: Bool
    /// The older updates a folded Updates row stands for: the toggle acts on all of them (bug-202).
    var group: [Release] = []

    func body(content: Content) -> some View {
        if release.ps5State == .onPS5 {
            let unread = model.isUnread(release) || group.contains { model.isUnread($0) }
            let toggle = {
                if unread { for r in [release] + group where model.isUnread(r) { model.markRead(r.id) } }
                // Unread brings back only the newest: one tap never puts a whole run back on the badge (Iris, #1069).
                else { model.markRead(release.id, false) }
            }
            let menuItem = Button(action: toggle) {
                Label(unread ? "Mark as read" : "Mark as unread", systemImage: unread ? "envelope.open" : "envelope.badge")
            }
            // The swipe says one word with its icon ("Unread" / "Read"), so it wraps whole at AX5.
            let swipeItem = Button(action: toggle) {
                Label(unread ? "Read" : "Unread", systemImage: unread ? "envelope.open" : "envelope.badge")
            }
            .tint(PlayscribeRole.action)
            let base = content
                .contextMenu { menuItem }
                .accessibilityAction(named: unread ? "Mark as read" : "Mark as unread", toggle)
            if swipe {
                base.swipeActions(edge: .leading, allowsFullSwipe: false) { swipeItem }
            } else {
                base
            }
        } else {
            content
        }
    }
}

/// Search: games, patch notes (spoilers left out) and game book entries.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.railWidth) private var railWidth
    @Environment(\.duo) private var duo
    @State private var query = ""
    /// Tabletop: first-letter filter instead of typing (the keyboard never opens there; Iris, 0.2.0).
    @State private var letter: String?

    private func noteLines(term: String, library: Set<String>, tabletop: Bool) -> [(Release, String)] {
        if tabletop {
            guard let l = letter else { return [] }
            return model.noteHits(letter: l, scope: .allGames, gameID: nil).prefix(12).map { ($0.release, $0.line) }
        }
        guard !term.isEmpty else { return [] }
        var out: [(Release, String)] = []
        for g in library {
            for r in model.releases(g) {
                var hits: [(Release, String)] = []
                if DisplayText.searchKey([r.displayName, r.headline ?? "", r.summary ?? ""].joined(separator: " ")).contains(term) { hits.append((r, r.headline ?? r.displayName)) }
                for s in r.notes { for i in s.items where i.spoiler != true && DisplayText.searchKey(i.text).contains(term) { hits.append((r, i.text)) } }
                out += hits.prefix(3)
            }
        }
        return out
    }

    var body: some View {
        let tabletop = duo.pose == .tabletop
        // Every pose but Tabletop has its own field in the list: the system drawer field ran flush to
        // the time and Wi-Fi badge (Mac, ea3af92) and could not be inset. The field and the hint card
        // share the same insets, and the list keeps clear of any occlusion at the top (Iris, #185).
        let ownField = !tabletop
        let badgeExtra = duo.occlusions.filter { $0.minY < 190 && $0.maxY > 40 }
            .map { max(0, duo.size.width - $0.minX) }.max() ?? 0
        let term = tabletop ? "" : DisplayText.searchKey(query.trimmingCharacters(in: .whitespaces))
        let active = tabletop ? letter != nil : !term.isEmpty
        let library = Set(model.data.collection.map(\.gameID))
        let gameHits: [CatalogGame] = tabletop
            ? (letter.map { l in model.games.values.filter { LetterIndex.matches($0.name, l) }.sorted { $0.name < $1.name } } ?? [])
            : term.isEmpty ? [] : model.games.values.filter { DisplayText.searchKey($0.name).contains(term) }.sorted { $0.name < $1.name }
        let noteHits = noteLines(term: term, library: library, tabletop: tabletop)
        let entryHits: [BookEntry] = tabletop
            ? (letter.map { l in model.bookEntries(in: library).filter { LetterIndex.matches($0.title, l) } } ?? [])
            : term.isEmpty ? [] : model.bookEntries(in: library).filter { DisplayText.searchKey($0.title + " " + $0.body).contains(term) }

        List {
            if tabletop {
                TabletopSearch(letter: $letter, prompt: "Search games, patch notes, characters")
                    .listRowBackground(Color.clear)
                    // Iris: the result cards are as wide as the list's sections, so the field row uses the
                    // section's full width too (no extra content inset), matching their edges.
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }
            if ownField {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(PlayscribeRole.textSecondary).accessibilityHidden(true)
                    TextField("Games, patch notes, characters…", text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit { model.rememberSearch(query) }
                        .accessibilityIdentifier("searchField")
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(PlayscribeRole.textSecondary)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Clear search").tappableFrame()
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(PlayscribeRole.chipFill, in: Capsule())
                .controlBorder(.searchField, in: Capsule())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                // Search is universal: every game and every patch note in the library. The scope picker that
                // silently limited it to the last game opened is gone (Terry, 0.2.0 build 5); a game's own
                // search lives in that game's Contents.
                if query.isEmpty, !model.recentSearches.isEmpty {
                    Section("Recent") {
                        ForEach(model.recentSearches, id: \.self) { r in
                            Button { query = r } label: { Label(r, systemImage: "clock.arrow.circlepath") }
                                .buttonStyle(.plain).frame(minHeight: 44).tappableFrame()
                        }
                    }
                }
            }
            if !active {
                Text(tabletop ? "Typing needs the flat screen. Pick a letter above, or open your Duo flat to type."
                              : "Try “subtitles”, “Shadowstep” or “Coen”. Spoiler-tagged notes are left out of results.")
                    .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    // Iris: the hint card is exactly as wide as the field, ending at its trailing edge
                    // (a list row's own background ran to the screen edge in every pose).
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: tabletop ? 0 : 16, bottom: 8, trailing: tabletop ? 0 : 16))
            } else if gameHits.isEmpty && noteHits.isEmpty && entryHits.isEmpty {
                // Iris: the No Results card has the field's leading and trailing edges, like the hint card.
                ContentUnavailableView.search(text: tabletop ? (letter ?? "") : query)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: tabletop ? 0 : 16, bottom: 8, trailing: tabletop ? 0 : 16))
            }
            if !gameHits.isEmpty {
                Section("Games") {
                    ForEach(gameHits) { g in
                        Button { library.contains(g.id) ? model.openGame(g.id) : (model.addSheetOpen = true) } label: {
                            HStack(spacing: 12) {
                                CoverView(game: g, cornerRadius: 4).frame(width: 36)
                                VStack(alignment: .leading) {
                                    WordFitText(text: g.name.gluingTrailingNumeral, font: PlayscribeFont.subheadline.weight(.semibold))
                                    Text(library.contains(g.id) ? (model.entry(g.id)?.status.label ?? "") : "Not in your library").font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .gameQuickActions(g)
                        // Iris: a deliberate swipe only (no full swipe), and only for games in the library.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if library.contains(g.id) {
                                Button("Remove", role: .destructive) { model.removeGame(g.id) }
                            }
                        }
                    }
                }
            }
            if !noteHits.isEmpty {
                Section("In patch notes") {
                    ForEach(Array(noteHits.prefix(12).enumerated()), id: \.offset) { _, hit in
                        Button { model.openGame(hit.0.gameID, chapter: .updates, releaseID: hit.0.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                SideBySideUntilAX(spacing: 6) {
                                    Text(versionsTogether: hit.0.displayName).font(PlayscribeFont.subheadline.weight(.semibold))
                                    Text(model.game(hit.0.gameID)?.name ?? "").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                                }
                                Text(hit.1).font(PlayscribeFont.footnote).lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !entryHits.isEmpty {
                Section("In game books") {
                    ForEach(entryHits) { e in
                        Button {
                            model.openEntry(e)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title).font(PlayscribeFont.subheadline.weight(.semibold))
                                HStack(spacing: 8) {
                                    Text(model.game(e.gameID)?.name ?? "")
                                    Text(e.section).foregroundStyle(PlayscribeRole.textSecondary)
                                    if e.spoiler { Tag(text: "Spoiler") }
                                }
                                .font(PlayscribeFont.caption)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        // The list's own ground is the page's bg (Iris on #563: the system grouped grey met the cream stage at the fold).
        .scrollContentBackground(.hidden)
        .contentMargins(.trailing, railWidth + (tabletop ? 0 : badgeExtra), for: .scrollContent)
        .clearsMessages()
        // Book: Search lives on the right page, never across the fold (0.2.0 gate: field and hint ran full width).
        .padding(.leading, duo.pose == .book ? (duo.division.map { $0.maxX + 8 } ?? 0) : 0)
        // G-4, TT-0: in Tabletop the list lives on the flat half; the standing half only titles it.
        .frame(maxHeight: tabletop ? max(0, duo.size.height - (duo.division?.maxY ?? 0)) : .infinity)
        .frame(maxHeight: .infinity, alignment: .bottom)
        // The standing half is the stage: on the bg token like every other page, never the window's black (cream in light).
        .background(PlayscribeRole.bg.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            if tabletop {
                Text("Search").font(PlayscribeFont.largeTitle).padding(24).allowsHitTesting(false)
            }
        }
        .navigationTitle("Search")
        .tabTitleDisplay(duo, otherwise: .large)
        // Back to where Search was opened from: a visible button (the rail has its own in Tabletop) and the edge swipe.
        .toolbar {
            if !tabletop {
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.leaveSearch() } label: { Label("Back", systemImage: "chevron.backward") }
                        .accessibilityIdentifier("searchBack")
                }
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            if v.startLocation.x < 28 && v.translation.width > 80 && abs(v.translation.height) < 60 { model.leaveSearch() }
        })
    }
}


/// bug-202 (Iris, Jun's beta 6 session): a game's updates that sit next to each other in the Updates list fold into one row. The
/// newest leads as a normal row; a secondary line says how many came before it and since when. The game page still lists them all.
struct UpdateRun: Identifiable {
    var lead: Release
    var earlier: [Release]
    var id: String { lead.id }

    /// "3 earlier updates since 12 Dec" (the date's spaces are non-breaking, so it never splits), or nil for a lone update.
    var line: String? {
        guard let oldest = earlier.last else { return nil }
        let n = earlier.count
        return "\(n) earlier update\(n == 1 ? "" : "s") since \(oldest.ps5Date.dayMonthOrYear.replacingOccurrences(of: " ", with: "\u{00A0}"))"
    }
    /// What VoiceOver adds after the update's own words: "and 3 earlier updates since 12 December 2026".
    var spokenLine: String? {
        guard let oldest = earlier.last else { return nil }
        let n = earlier.count
        return "and \(n) earlier update\(n == 1 ? "" : "s") since \(oldest.ps5Date.spokenDay)"
    }

    /// Runs of one game's updates with no other game between them, in the order given (newest first).
    static func runs(_ sorted: [Release]) -> [UpdateRun] {
        var out: [UpdateRun] = []
        for r in sorted {
            if var last = out.last, last.lead.gameID == r.gameID {
                last.earlier.append(r)
                out[out.count - 1] = last
            } else {
                out.append(UpdateRun(lead: r, earlier: []))
            }
        }
        return out
    }
}
