import OSLog
import SwiftUI

/// R-7 (0.5.6 redesign, Card C; spec.md "Game page", s3.png, poses-g1.png): the game page in the one-column poses (Closed, and
/// Open portrait; Open held upright reads as Book since bug-125). Top to bottom: the art band and the title (with Add to library for a browsed game),
/// which scroll away, then the section bar, pinned, then the current section. What's new is the list of updates: search first,
/// Mark n read, every update, then About. An update opens as a pushed page (D-1, J-1); Back returns here at the same scroll.
/// On the open display the column keeps a 600 pt reading width; the art stays full width.
struct GamePageColumn: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @State private var position = ScrollPosition(idType: String.self)
    @State private var liveOffset: CGFloat = 0
    /// polish-pose-change-scroll-anchor: where each update row's top sits, so the place is saved as a row and the distance into it.
    @State private var marks = ReadingPlace.Marks()
    @State private var insetTop: CGFloat = 0
    #if INTERNAL
    /// QA (#596, Terry's blank "View game" page): the scroll view's content and visible heights, for the page marker.
    @State private var qaGeometry: [CGFloat] = [0, 0]
    #endif
    /// True once the bar has reached the top and is pinned.
    @State private var barPinned = false
    /// Where the zero-height anchor above the Section sits in the list's content space; the header compares itself with it.
    @State private var anchorY: CGFloat = 0
    var gameID: String
    /// bug-076: the title starts 20 pt under the art in Closed, scaled with text size (it was a fixed 4 pt, tight to the art).
    @ScaledMetric(relativeTo: .body) private var titleGap: CGFloat = 20

    /// Spec: "reading width capped at 600 pt" on the open display; Closed is narrower than that anyway.
    static let readingWidth: CGFloat = 600
    nonisolated static let log = Logger(subsystem: "co.codeconnectors.playscribe", category: "gamepage")

    var body: some View {
        let section = model.section(gameID)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                PageArtBand(gameID: gameID, extendsUnderRail: false)
                VStack(alignment: .leading, spacing: 16) {
                    StaleHint()
                    titleBlock
                }
                .padding(.horizontal, 20)
                .padding(.top, duo.pose == .closed ? titleGap : 0)
                .padding(.bottom, 8)
                .frame(maxWidth: Self.readingWidth + 40, alignment: .leading)
                .frame(maxWidth: .infinity)
                Color.clear.frame(height: 0).id("sectionTop")
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PinnedSectionHeader.contentSpace)).minY } action: { anchorY = $0 }
                Section {
                    content(section)
                        .padding(.top, 16)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: Self.readingWidth + 40, alignment: .leading)
                        .frame(maxWidth: .infinity)
                } header: {
                    PinnedSectionHeader(gameID: gameID, ink: PlayscribeRole.bg, maxWidth: Self.readingWidth, anchorY: anchorY, pinned: $barPinned,
                                        space: .named(PinnedSectionHeader.contentSpace))
                }
            }
            // The bar and its anchor are measured here, where the anchor's place survives the list dropping it (bug-125).
            .coordinateSpace(.named(PinnedSectionHeader.contentSpace))
            EdgeFadeClearance()
        }
        .environment(\.readingMarks, marks)
        // The list fades out at the page's bottom edge instead of cutting a row at full brightness where the scroll view ends above
        // the floating tab bar (Quinn, #526 at feaff25, Open portrait); the page ends one fade lower, so its last row rests clear.
        .fadesAtBottomEdge()
        .clearsMessages()
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .accessibilityIdentifier("pageScroll")
        // J-1: Back from a pushed update lands on its row, after the stack has settled.
        .onChange(of: model.nav.detailReleaseID) { old, new in
            if new == nil, let old {
                Task { try? await Task.sleep(for: .milliseconds(250)); position.scrollTo(id: "row-\(old)", anchor: .center) }
            }
        }
        // D-2, T-5: the reading position is model state, one per section; rotating, unfolding or switching back comes back to it.
        // Persisted only when scrolling settles: writing every frame re-rendered the page (Terry, 0.2.0).
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in liveOffset = y }
        #if INTERNAL
        .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentSize.height, $0.visibleRect.height] } action: { _, g in
            if AppModel.isQALaunch { qaGeometry = g }
        }
        .overlay(alignment: .topLeading) {
            // #596: which game this page shows and where it is scrolled, read by SimilarViewGameTests. A page scrolled past its
            // content's end draws blank.
            if AppModel.isQALaunch {
                Text("qa-page: \(gameID) offset \(Int(liveOffset)) content \(Int(qaGeometry[0])) visible \(Int(qaGeometry[1]))")
                    .font(.system(size: 1)).opacity(0.01).allowsHitTesting(false)
                    .accessibilityIdentifier("qaPageScroll")
            }
        }
        #endif
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in insetTop = top }
        .onScrollPhaseChange { old, phase in
            // The list's place is saved only when the reader scrolled: a restore's own scroll may settle before its row is built.
            if phase == .idle { saveListPlace(section, readerScrolled: old == .interacting || old == .decelerating) }
        }
        .onAppear { restore(section) }
        .onChange(of: duo.pose) { restore(model.section(gameID)) }
        // Card C: switching a section keeps the bar where it is. A section seen before comes back at its own scroll; a new one
        // starts at its top, under the pinned bar, or where it is if the bar has not reached the top.
        .onChange(of: section) { old, new in
            saveListPlace(old, readerScrolled: true)
            let restored = restore(new)
            // bug-195 follow-up (SectionBarTests on #1066): News, now always shown, swapped a long update list for a short page while
            // scrolled 3,252 pt down; the scroll to the lazily built "sectionTop" id left the old offset, past the new content, and the
            // bar and page drew blank (the bug-193 shape). Go back to the section's top by offset, as Book's Contents does.
            if !restored, liveOffset > anchorY { position.scrollTo(y: max(0, anchorY)) }
            Self.log.notice("section \(old.rawValue, privacy: .public) -> \(new.rawValue, privacy: .public): offset \(Int(liveOffset)) anchor \(Int(anchorY)) pinned \(barPinned) restored \(restored)")
        }
        .background(PlayscribeRole.bg)
        .foldAudited()
    }

    @ViewBuilder private var titleBlock: some View {
        if !model.gameDisplayName(gameID).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                GameTitleWithStatus(gameID: gameID, name: model.gameDisplayName(gameID))
                // A browsed game (Upcoming, PS Plus) gets its add control with the title.
                if let g = model.game(gameID), model.entry(gameID) == nil {
                    Button("Add to library") { model.addGame(g, status: .watching) }
                        .buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction).hitTarget()
                        .accessibilityIdentifier("addToLibrary")
                        .padding(.top, 5).padding(.bottom, -5)
                }
            }
        }
    }

    @ViewBuilder private func content(_ section: Chapter) -> some View {
        switch section {
        case .updates: WhatsNewList(gameID: gameID)
        case .news: NewsChapter(gameID: gameID)
        case .world, .companion: EntriesChapter(gameID: gameID)
        case .gallery: GalleryChapter(gameID: gameID)
        case .mybook: MyBookChapter(gameID: gameID)
        }
    }

    private func anchorKey(_ s: Chapter) -> String { "column-\(gameID)-\(s.rawValue)" }

    /// The reading place of a section: the update list keeps a row and the distance into it, shared with Book and Tabletop (the Contents
    /// list); every other section keeps its pixel offset.
    private func saveListPlace(_ s: Chapter, readerScrolled: Bool) {
        model.nav.anchors[anchorKey(s)] = String(Int(liveOffset))
        guard s == .updates, readerScrolled else { return }
        model.nav.anchors[ReadingPlace.listKey(gameID)] = ReadingPlace.rowPlace(marks.tops, slack: insetTop + 1)
    }

    /// Scrolls to the saved place for a section, after layout. False when there is none.
    @discardableResult private func restore(_ s: Chapter) -> Bool {
        if s == .updates, let place = ReadingPlace.parseRowPlace(model.nav.anchors[ReadingPlace.listKey(gameID)]) {
            Task { @MainActor in
                // The row first (it may not be built yet in a lazy list), then the distance into it once it is at the top.
                position.scrollTo(id: place.id, anchor: .top)
                try? await Task.sleep(for: .milliseconds(250))
                // Corrected by where the row actually sits now (a pinned bar or inset moves "top"), not by an assumed zero.
                let now = marks.tops[place.id] ?? 0
                position.scrollTo(y: liveOffset + now - (insetTop + 1) + CGFloat(place.within))
            }
            return true
        }
        guard let y = model.nav.anchors[anchorKey(s)].flatMap(Double.init), y > 0 else { return false }
        Task { @MainActor in position.scrollTo(y: y) }
        return true
    }
}

/// What's new in one column: search first (spec: "Search is the first row of What's new"), then Mark n read and every update
/// (each row pushes its page), then the game's basics. A game with no notes leads with its release instead (GR-1).
struct WhatsNewList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String

    @ViewBuilder private var markRead: some View {
        let unread = model.releases(gameID).filter(model.isUnread).count
        if unread > 0 {
            Button { model.markAllRead(gameID) } label: {
                Label("Mark \(unread) read", systemImage: "envelope.open")
                    .font(PlayscribeFont.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .tappableFrame()
        }
    }

    var body: some View {
        let hasNotes = !model.ps5Releases(gameID).isEmpty || !model.pcOnlyReleases(gameID).isEmpty
        VStack(alignment: .leading, spacing: 16) {
            if !hasNotes, let g = model.game(gameID) {
                NoNotesPage(game: g)
            } else if !hasNotes {
                // A game nothing is known about is never a blank page (s-056).
                Text(GameBasicsView.noDetailsLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("noDetailsLine")
            } else {
                ComebackRow(gameID: gameID)
                // bug-156 item 22 (Iris, G-1): at AX3 and up the newest update leads, so its name, headline, date and PS5 status reach
                // Closed's first screen; search and Mark n read follow it. A search in progress keeps the field first, with its results.
                let searchable = model.hasNotesToSearch(gameID) || !model.noteQuery.isEmpty
                let updateLeads = typeSize >= .accessibility3 && model.noteQuery.count < 2
                if !updateLeads, searchable { NotesSearchField(gameID: gameID) }
                if model.noteQuery.count >= 2 {
                    InlineNoteResults(gameID: gameID)
                } else {
                    if !updateLeads { markRead }
                    // bug-106b (Iris, R-1): opening a game lands on its newest update's notes, shown in place under the section bar;
                    // All updates follows with the older rows (one column only: Book's right page and Tabletop's stage already show it).
                    if let r = model.selectedRelease(gameID), r.isPS5Listed {
                        ReleasePage(release: r, inPlace: true)
                            .accessibilityIdentifier("newestInPlace")
                        if updateLeads { if searchable { NotesSearchField(gameID: gameID) }; markRead }
                        ReleaseTimeline(gameID: gameID, skipping: r.id)
                    } else {
                        if updateLeads { if searchable { NotesSearchField(gameID: gameID) }; markRead }
                        ReleaseTimeline(gameID: gameID)
                    }
                }
                if let g = model.game(gameID) {
                    Divider().overlay(PlayscribeRole.hairline)
                    GameBasicsView(game: g)
                }
            }
        }
    }
}
