import SwiftUI

/// Where each Library toolbar item sits. One item per slot: the system collapsed a second item sharing a trailing
/// slot (TB-1, 551d8ce), and an offscreen window cannot show it, so `FoldHarnessTests` asserts the slots are distinct.
enum LibraryToolbar {
    enum Slot: String, CaseIterable {
        case leading, trailing, primary
        var placement: ToolbarItemPlacement {
            switch self {
            case .leading: .topBarLeading
            case .trailing: .topBarTrailing
            case .primary: .primaryAction
            }
        }
    }
    static let settings = Slot.leading
    static let add = Slot.trailing
    static let viewMenu = Slot.primary
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo

    /// Closed landscape: the Checked line is the bar's subtitle under the inline title (system place for status text, Iris on #803).
    /// A failed check keeps its line on the page, because it carries the Retry button.
    private var libraryStatusSubtitle: String {
        guard duo.pose == .closed && duo.isLandscape, model.libraryTab == .playing else { return "" }
        if case .failed = model.feedStatus { return "" }
        return model.feedStatusLine ?? ""
    }

    var body: some View {
        Group {
            if model.data.collection.isEmpty || model.firstRunHold {
                OnboardingView()
            } else if duo.pose == .tabletop {
                // D-5: the standing half shows the Continue art, display only; the grid is below.
                // The primary takes the standing (upper) half.
                ArrangementView {
                    LibraryStage()
                } secondary: {
                    LibraryShelf().earlyAlertsOffer()
                }
                .arrangementViewStyle(.split)
                // bug-257: the system's split reads its own container, which can keep a keyboard inset with no keyboard after Close;
                // it ignores the keyboard unless a field is in use (RootView keeps the rest of the shell keyboard-free the same way).
                .ignoresSafeArea(.keyboard, edges: AppModel.splitKeyboardEdges(fieldFocused: model.keyboardFieldFocused))
            } else {
                LibraryShelf().earlyAlertsOffer()
            }
        }
        .background(PlayscribeRole.bg)
        .task {
            // Quick actions tip, twice only; after the launch splash has gone.
            try? await Task.sleep(for: .seconds(1.5))
            model.showPressTipIfNeeded()
        }
        // bug-094 kept with the inline tip (bug-120): a pose change ends it, so an unfold never brings it onto the new layout.
        .onChange(of: duo.pose) { old, new in model.pressTipPoseChanged("pose \(old.rawValue) to \(new.rawValue)") }
        .overlay(alignment: .topLeading) {
            if AppModel.qaTipsOn {
                Text("t").font(.system(size: 1)).opacity(0.01).allowsHitTesting(false)
                    .accessibilityIdentifier("qaPressTip")
                    .accessibilityLabel("tip visible=\(model.pressTipVisible) pose=\(duo.pose.rawValue); " + model.qaPressTipTrail.suffix(6).reversed().joined(separator: "; "))
            }
        }
        // Everywhere but Tabletop (no bar) "Library" is the first row of the page, not a navigation-bar large title: the bar's
        // large-title state did not survive Back from a game and left it over the tiles (bug-library-back-scroll-jump, Iris fallback B).
        // Closed landscape (compact height, s-07 Iris call): the title goes inline in the bar beside the buttons, so the first row of
        // tiles shows without a scroll; a plain inline title carries no large-title state to leave behind.
        .navigationTitle(duo.pose == .tabletop || (duo.pose == .closed && duo.isLandscape) ? "Library" : "")
        .navigationSubtitle(libraryStatusSubtitle)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            // Add trails, Settings leads: the system collapsed a second trailing item away in Closed and
            // Open (0.5.0 Mac stills, TB-1), so the cog sits in its own region and is always drawn.
            ToolbarItem(placement: LibraryToolbar.add.placement) {
                Button { model.addSheetOpen = true } label: { Label("Add game", systemImage: "plus") }
                    .disabled(model.addSheetOpen)
            }
            ToolbarItem(placement: LibraryToolbar.settings.placement) {
                Button { model.settingsOpen = true } label: { Label("Settings", systemImage: "gearshape") }
                    .accessibilityIdentifier("settingsButton")
                    .disabled(model.settingsOpen)
            }
            // D-7: nothing to arrange in an empty library.
            if !model.data.collection.isEmpty {
                ToolbarItem(placement: LibraryToolbar.viewMenu.placement) {
                    LibraryViewMenu()
                }
            }
        }
    }
}

/// Tabletop's standing half: the Continue art and title, view only (G-4, D-5).
struct LibraryStage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    /// The stage's bottom edge in screen space; the caption lifts to end 24 pt above the division.
    @State private var stageBottom: CGFloat = 0

    var body: some View {
        let deck = model.latestDeck
        // Upcoming tab: the stage fronts the soonest unreleased game, never an update of a game you already play.
        if model.libraryTab == .upcoming, let g = model.upcomingWatched.first ?? model.upcomingMore.first {
            let stage = g.upcomingStage()
            DeckStage(card: DeckCard(game: g, release: nil, unread: false, date: g.releaseDate?.isoDay),
                      upcomingLine: stage.line, upcomingEyebrow: stage.eyebrow)
        } else if let card = deck.first(where: { $0.id == model.deckSelection }) ?? deck.first {
            DeckStage(card: card)
        } else {
            legacyStage
        }
    }

    @ViewBuilder private var legacyStage: some View {
        let game = model.featuredGame
        ZStack(alignment: .bottomLeading) {
            if let game { DeckArt(game: game, cardID: nil) } else { ArtView(asset: nil, game: nil) }
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                if let game {
                    Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.title2.bold()).lineLimit(3)
                    if let c = model.continueItem, c.game.id == game.id {
                        Text(versionsTogether: "\(c.release.isLikelyOnPS5 ? AppModel.likelyPillTitle : "New on PS5"): \(c.release.displayName)").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                }
                if !model.data.collection.isEmpty {
                    Text("Nothing new in 90 days").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                }
            }
            .padding(20)
            .padding(.bottom, duo.clearance(forBottom: stageBottom))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("stageCaption")
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { stageBottom = $0 }
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
    }
}

enum LibraryLayout: String, CaseIterable, Identifiable {
    case tiles, list
    var id: String { rawValue }
    var label: String { self == .tiles ? "Tiles" : "List" }
    var symbol: String { self == .tiles ? "square.grid.2x2" : "list.bullet" }
    static let key = "libraryLayout"
}

struct LibraryShelf: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.railWidth) private var railWidth
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(LibraryLayout.key) private var layout: LibraryLayout = .tiles
    /// Tabletop: first-letter filter instead of typing (the keyboard never opens there).
    @State private var letter: String?

    /// D-12: one square tile size per pose.
    private var tileSize: CGFloat {
        switch duo.pose {
        case .closed: 88
        case .flat: flatFit.size
        case .book: 100
        // Accessibility sizes: wider tiles, so fewer columns and the caption under the cover never truncates.
        case .tabletop: typeSize.isAccessibilitySize ? 124 : 84
        }
    }

    /// Open (flat), 0.2.0 gate: the column count comes from the container width (tiles 120 to 168 pt,
    /// 16 pt gaps) and the leftover is spread equally, so the grid fills the width between the 16 pt
    /// margins with no dead space on the trailing side.
    private var flatFit: (count: Int, size: CGFloat) {
        Self.pageFit(width: max(0, duo.size.width - railWidth - 32))
    }

    /// Book: an even column count across both pages (Apple: prefer an even number of columns).
    private var columns: [GridItem] {
        if duo.pose == .closed {
            return Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top),
                         count: Self.closedColumns(typeSize, landscape: duo.isLandscape))
        }
        if let book = bookLayout {
            // A spacer column before each page's tiles centres them on their page; the fold
            // falls in the middle spacer, never through a tile.
            let tiles = { (n: Int) in (0..<n).map { i in GridItem(.fixed(tileSize), spacing: i == n - 1 ? 0 : 10, alignment: .top) } }
            return [GridItem(.fixed(book.lead), spacing: 0)] + tiles(book.perPage) + [GridItem(.fixed(book.gap), spacing: 0)] + tiles(book.perPage)
        }
        if duo.pose == .flat {
            return Array(repeating: GridItem(.fixed(flatFit.size), spacing: Self.tileGap, alignment: .top), count: flatFit.count)
        }
        return [GridItem(.adaptive(minimum: tileSize, maximum: tileSize + 24), spacing: 10, alignment: .top)]
    }

    /// Closed shows three tiles to a row; upright from AX3, two: a third of that width left 106 pt for the words, and "Reported", "PS5
    /// updates" and "Was expected" each shrank or broke one word to a line there (bug-315, Jun's replay of 0.8.1).
    nonisolated static func closedColumns(_ size: DynamicTypeSize, landscape: Bool) -> Int { !landscape && size >= .accessibility3 ? 2 : 3 }

    /// The one tile metric for Library and Upcoming (Iris, #287): tiles 120 to 168 pt, 16 pt gaps, at least
    /// 3 columns (about 6 in Open landscape), the leftover shared equally, never stretched past 168.
    static let tileGap: CGFloat = 16
    static func pageFit(width: CGFloat) -> (count: Int, size: CGFloat) {
        let n = max(3, Int((width + tileGap) / (120 + tileGap)))
        // Rounded down to the hundredth so n tiles and n - 1 gaps never exceed the width.
        let size = (((width - CGFloat(n - 1) * tileGap) / CGFloat(n)) * 100).rounded(.down) / 100
        return (n, min(168, size))
    }

    /// One Book page's tiles, top to bottom, on that page's own columns.
    private func pageGrid(_ rows: [AppModel.LibraryRow], fit: (count: Int, size: CGFloat)) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(fit.size), spacing: Self.tileGap, alignment: .top), count: fit.count),
                  alignment: .leading, spacing: 10) {
            ForEach(rows) { row in GameTile(row: row, size: fit.size).readingMark("lib-\(row.id)") }
        }
        .padding(.top, 2)
    }

    /// Book (D-12): the same number of tiles on each page (Apple: prefer an even number of
    /// columns), each group centred on its page.
    private var bookLayout: (perPage: Int, lead: CGFloat, gap: CGFloat)? {
        guard duo.pose == .book, let fold = duo.division else { return nil }
        let x0: CGFloat = 16, edge = duo.size.width - railWidth - 16
        let leftPage = fold.minX - DuoContext.hingeGap - x0, rightStart = fold.maxX + DuoContext.hingeGap, rightPage = edge - rightStart
        var k = max(1, Int((min(leftPage, rightPage) + 10) / (tileSize + 10)))
        while k > 1 && CGFloat(k) * tileSize + CGFloat(k - 1) * 10 > min(leftPage, rightPage) { k -= 1 }
        let group = CGFloat(k) * tileSize + CGFloat(k - 1) * 10
        // Polish 2: the left page's tiles start at the same margin as search, hero and filters.
        let lead: CGFloat = 0
        let gap = max(0, rightStart + max(0, (rightPage - group) / 2) - (x0 + lead + group))
        return (k, lead, gap)
    }

    /// Changes with the pose and the fold, so layouts that cache by position are rebuilt.
    private var poseKey: String {
        "\(duo.pose.rawValue)-\(Int(duo.division?.minX ?? -1))-\(Int(duo.division?.minY ?? -1))-\(Int(duo.size.width))"
    }

    /// QA: what this view believes (pose, fold, layout), read by FoldAuditTests next to the root audit.
    private var probe: some View {
        let mode = bookLayout.map { "book k=\($0.perPage) lead=\(Int($0.lead)) gap=\(Int($0.gap))" } ?? "grid"
        let fold = duo.division.map { "fold \(Int($0.minX))-\(Int($0.maxX))" } ?? "no fold"
        let label = "library-duo pose: \(duo.pose.rawValue); \(fold); width \(Int(duo.size.width)); rail \(Int(railWidth)); tile \(Int(tileSize)); \(mode); route \(model.qaRoute ?? "none"); hero \(model.continueItem?.release.id ?? "none")"
        return Text(label).font(.system(size: 1)).opacity(0.01)
            .accessibilityIdentifier("libraryDuo").accessibilityLabel(label)
    }

    /// Grid cells: in the book pose, an empty cell in each spacer column.
    private func cells(_ rows: [AppModel.LibraryRow]) -> [(id: String, row: AppModel.LibraryRow?)] {
        guard let book = bookLayout else { return rows.map { ($0.id, $0) } }
        var out: [(id: String, row: AppModel.LibraryRow?)] = []
        for (i, row) in rows.enumerated() {
            let slot = i % (book.perPage * 2)
            if slot == 0 { out.append(("lead-\(i)", nil)) }
            if slot == book.perPage { out.append(("gap-\(i)", nil)) }
            out.append((row.id, row))
        }
        return out
    }

    /// s-07-cover-go-live (Iris layout A): in Closed, with updates in the deck, the cover is the Library's first page. It replaces the
    /// Latest updates deck there, because its pages are the deck's cards. No deck, no cover: the caught-up card stays.
    /// By size class, never by pose name or device (Iris, cover-wrap spec 1): compact width with regular height only, which is Closed
    /// portrait and a plain iPhone in portrait. Compact height keeps the deck as signed on #803.
    private var coverShown: Bool {
        hSize == .compact && vSize == .regular && duo.pose != .tabletop && !heroOnRightPage
            && model.libraryTab == .playing && !model.latestDeck.isEmpty
            && !(typeSize.isAccessibilitySize && model.showsEarlyAlertsOffer)
    }
    /// The window's top safe area (status bar and camera), which the cover runs under. `duo.safeArea` can read zero here (the Duo
    /// container sits inside it), which left a cream band above the art (cover stills, 5 Dec).
    static func windowTopInset(fallback: CGFloat) -> CGFloat {
        let live = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.safeAreaInsets.top ?? 0
        return max(live, fallback)
    }
    /// The cover's own safe area: the window's top inset (the scroll view runs under the status bar), the page's sides.
    private var coverSafeArea: EdgeInsets {
        var e = duo.safeArea
        e.top = Self.windowTopInset(fallback: duo.safeArea.top)
        return e
    }
    /// What stays under the cover's bottom edge: the Library peeking above the floating tab bar.
    static let coverPeek: CGFloat = 40
    /// The cover's height: the screen less the Library peek and the tab bar, and less the pinned alerts offer while it shows, so the
    /// peek (the way into the Library) stays above the offer instead of under it (Quinn, cover + offer still, 6 Dec).
    private var coverHeight: CGFloat {
        let room = duo.size.height - Self.coverPeek - Self.coverTabBarRoom - 14
        // At accessibility sizes the offer is tall (3 title lines, two stacked buttons): there the cover gives way to the deck while the
        // offer is pinned (coverShown, Iris on #817), so no cover is sliced. Without the offer the cover keeps all its room.
        if typeSize.isAccessibilitySize { return max(240, room) }
        return max(max(240, room * 0.6), room - (model.showsEarlyAlertsOffer ? model.earlyOfferHeight : 0))
    }
    static let coverTabBarRoom: CGFloat = 84

    /// Closed landscape (container wider than tall): the compact first screen.
    private var closedWide: Bool { duo.pose == .closed && duo.isLandscape }
    /// Flat landscape (Open, Pro Max) below accessibility sizes with room for the 520 pt switch and a search field beside it (Iris, 7 Dec,
    /// mirroring #803, by width): the switch and the search share one row, and Sort and Genre join the chips' row, so the first row of tiles
    /// shows with its art. Decided from the container's width, never the device; AX sizes keep the stacked rows.
    private var openWide: Bool {
        duo.pose == .flat && duo.isLandscape && !typeSize.isAccessibilitySize && duo.size.width - railWidth - 32 >= 800
    }
    /// Closed landscape and Open landscape below accessibility sizes: chips, Sort and Genre on one row (Iris on #803, by size class).
    private var filterRowMerged: Bool {
        (closedWide || openWide) && !typeSize.isAccessibilitySize && model.libraryTab == .playing
    }

    /// The one exception to one order in every pose (docs/ux-acceptance.md B-12, Nadia 24 Nov): at accessibility sizes in Closed
    /// (portrait and landscape), and in Tabletop at every size, the filter chips follow the tiles, so a game is on the first screen.
    /// Tabletop at standard size joined on bug-135 (Iris, 12 Dec): with the alerts offer pinned, the chips and Sort row above the
    /// tiles left 46 pt of each tile showing (Jun's beta 3 Marcus run, tiles 771 to 925 pt, offer from 817 pt).
    static func chipsFollowTiles(pose: Pose, accessibilitySize: Bool) -> Bool {
        pose == .tabletop || (accessibilitySize && pose == .closed)
    }
    /// bug-135 (Iris, 12 Dec): in Tabletop the Sort and Genre row goes after the tiles with the chips (D-12a's one exception), so the
    /// lower half leads with the Checked line, Previous and Next, the switch and then the games.
    static func listControlsFollowTiles(pose: Pose) -> Bool { pose == .tabletop }
    /// bug-135 (Iris, 12 Dec): in Tabletop at accessibility sizes the first alerts offer is not pinned. Pinned, it left about 140 pt
    /// between the fold and the card at AX5 and a tile is 262 pt, so no tile ever showed whole. It sits in the page's flow instead. Std
    /// stays pinned; Closed, Open and Book are unchanged. bug-341 (Quinn, 0.8.1): under the first row of tiles it was one or two swipes
    /// down with nothing to hint at it, so it leads the lower half until it is answered, where "You’re in Tabletop" sits (Iris, 2 Jan).
    static func earlyOfferInPage(pose: Pose, accessibilitySize: Bool) -> Bool { pose == .tabletop && accessibilitySize }
    private var offerInPage: Bool {
        Self.earlyOfferInPage(pose: duo.pose, accessibilitySize: typeSize.isAccessibilitySize) && model.showsEarlyAlertsOffer
    }
    private var chipsAfterTiles: Bool { Self.chipsFollowTiles(pose: duo.pose, accessibilitySize: typeSize.isAccessibilitySize) }
    /// bug-120 (Iris): where the chips follow the tiles (B-12), the hold tip goes between them, right under the tiles it is about.
    private func tipAboveChips(_ all: [AppModel.LibraryRow]) -> Bool { chipsAfterTiles && all.count >= 2 && layout == .tiles }

    private var twoPages: Bool { duo.pose == .book && duo.division != nil }

    /// Book with any recent update: the hero carousel takes the right page's top; the left page keeps the controls, chips and grid.
    private var heroOnRightPage: Bool {
        // No recent update: the caught-up card takes the hero's place, so the two pages flow the same way (Iris, 41f0310).
        duo.pose == .book && duo.division != nil && model.libraryTab != .upcoming
            && (!model.latestDeck.isEmpty || !model.data.collection.isEmpty)
    }

    /// Open portrait and Closed (either orientation; Closed landscape keeps search in its header row): the deck and its dots head the page, then the filter chips and the tiles; the PS Plus
    /// cards and search follow the tiles, so a first screen with 8 games shows games (Iris, v0.5.3).
    private var portraitTilesFirst: Bool {
        ((duo.pose == .flat && !duo.isLandscape) || duo.pose == .closed) && model.libraryTab != .upcoming
    }

    /// Closed and Open portrait at every text size: search sits right under the Playing/Upcoming switch, as in every other pose
    /// (bug-closed-portrait-search-last, Terry beta 7; bug-184 did Tabletop). (Nadia, 19 Dec: the AX exception is gone; Tabletop at AX keeps it after the tiles, B-12.)
    private var searchLeads: Bool { portraitTilesFirst }
    /// Tiles-first portrait with the field as the last block: the focus scrolling that pins it above the keyboard.
    private var searchLast: Bool { portraitTilesFirst && !searchLeads }

    /// Catch-up, PS Plus and notification cards, after the tiles in every pose. In Book they are one page wide and never cross the fold (G-4).
    @ViewBuilder
    private func topCards(_ all: [AppModel.LibraryRow], tip: Bool = true) -> some View {
        let pageWidth: CGFloat? = duo.pose == .book ? duo.division.map { max(0, $0.minX - DuoContext.hingeGap - 16) } : nil
        VStack(alignment: .leading, spacing: 14) {
            // bug-120 (Iris, option A): the quick-actions tip sits right under the tiles, first of the cards, in every pose.
            if tip && !tipAboveChips(all) && model.pressTipVisible && !all.isEmpty { PressTipLine().transition(.opacity) }
            if model.showsNotificationCard, !all.isEmpty, !model.earlyAlertsOfferDue, !model.poseTipInFlow {
                // Named only after a game the feed tracks: an alert is never promised for one it doesn't (Astro Bot, beta 3).
                NotificationInviteCard(gameName: all.first(where: { model.feedTracksGame($0.game.id) })?.game.name)
                    .readingMark("card-notify")   // inside the `if`: no gap when absent
            }
            // N-9: one ask per screen. Shows only once the alerts card has been answered, on a later Library appearance (Iris).
            // bug-155: after the games in every pose, as the other cards are. Above the tiles in Book and Tabletop it pushed them to
            // the bottom edge with their captions cut (Jun's beta 4 Takashi run, stills 30 and 56).
            if model.showsKeepCurrentCard { KeepCurrentCard(compactTabletop: duo.pose == .tabletop) }
            CatchUpCard()
            // A mark on a card that renders nothing still takes a stack gap (screen diffs: libraryCards 14 pt taller, no pixel change),
            // so the mark goes on only while the card shows; the plain id stays for the notification scroll.
            if PlusLogic.visibleMonth(PlusStore.shared.months, cardOff: model.plusCardForced ? nil : model.data.plusCardOff) != nil {
                PlusCard().readingMark("plusCard")
            } else {
                PlusCard().id("plusCard")
            }
        }
        // Never wider than the column it sits in (Iris: the card ran past the left page's search field in Book).
        .frame(maxWidth: pageWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .namedFrame("libraryCards")
    }

    @FocusState private var searchFocused: Bool
    @State private var searchWasFocused = false
    /// Whether a finger is on the page. A reference the view never observes: as plain @State, its two flips per swipe (down, up) re-ran this
    /// whole body twice a swipe, 40 runs in 20 swipes (Mac profile of #513, bug-056). Only the Task closures below read it.
    private final class ScrollFlags { var interacting = false }
    @State private var scrollFlags = ScrollFlags()
    /// bug-075 ac_scroll: the Library keeps its place through a pose change. The card or tile row at the top of the page and the
    /// distance into it are saved each time scrolling settles, and the page returns to that card or row after the pose rebuilds it
    /// (a rebuilt page lost its anchor and came up at the top: the PS Plus card a notification had just scrolled to went with it).
    /// Plain reference boxes, not observed state, as in ReadingPlace.
    @State private var marks = ReadingPlace.Marks()
    @State private var insetTop: CGFloat = 0
    @State private var coverUnderMessage = false
    private final class PlaceBox { var settling = false }
    @State private var placeBox = PlaceBox()
    // The place is kept in `model.libraryPlace`, not here: Tabletop and the other poses are different view trees, so local state would not cross.
    /// Where the page is scrolled to is `model.nav.anchors["library"]`, as on main: the scroll position is bound to the model so Back from a game
    /// lands where it was (a local holder drifted 8 to 118 pt on Back, Mac 45983f0). `setAnchor` is the code's own move.
    private func setAnchor(_ id: String?) { model.libraryAnchor = id }
    private var scrollID: String? { model.libraryAnchor }

    /// Closed portrait, field focused or holding text: the deck steps aside like News and the cards, so the matches get the room and
    /// the card is not squeezed by the keyboard's safe area (its title clipped under the badge, Mac 0027a78 Closed). Open portrait keeps
    /// its hero (Quinn and Iris). It returns when the field is empty and unfocused.
    private var closedSearchCollapse: Bool {
        duo.pose == .closed && (searchFocused || !model.libraryQuery.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// The library search field; one page wide in Book, and reported to the fold audit.
    private func searchField(binding: Binding<String>) -> some View {
                    // The same field as the notes search; the system rounded border read as a
                    // faded box behind the large title on the dark Library (QA, a258f0c).
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(PlayscribeRole.textSecondary)
                        TextField("Search your library", text: binding)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .accessibilityIdentifier("librarySearchField")
                            .focused($searchFocused)
                        // The standard clear control, shown only with text: the way back to News and the cards, which stay
                        // hidden while the field has text. A button of its own, so the row's tap target is untouched.
                        if !binding.wrappedValue.isEmpty {
                            Button {
                                binding.wrappedValue = ""
                                // Cleared with the keyboard away: the deck and News return above, so the page goes to the "Library" title row, once.
                                // Focused, the field stays pinned and nothing scrolls to the top.
                                if !searchFocused, searchLast {
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(60))
                                        if !searchFocused { setAnchor("library-title") }
                                    }
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(PlayscribeRole.textSecondary)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    .keepsKeyboardInFrame("library-search-clear")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                            .padding(.trailing, -12)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
                    .frame(minHeight: 44)
                    // A tap in the padding or on the magnifier focuses the field (as Add's row does): a gesture on a clear layer
                    // behind the field, never on the field itself, which would change how the caret is placed.
                    .background { Color.clear.contentShape(Rectangle()).onTapGesture { searchFocused = true }.accessibilityHidden(true) }
                    .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .controlBorder(.searchField, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    // Book: one page wide (like the chip row), and reported to the fold audit.
                    .frame(width: duo.pose == .book ? duo.division.map { max(0, $0.minX - DuoContext.hingeGap - 16) } : nil, alignment: .leading)
                    .frame(maxWidth: LibraryControl.maxWidth, alignment: .leading)
                    .tappableFrame()
                    .padding(.top, 4)
                    .readingMark("library-search")
                    // The keyboard covers a field that sits low on the page (Open portrait: below the cards, half hidden at the
                    // keyboard's top edge, Mac 018b515). Bring it into view once the keyboard is up: to the top where results follow it,
                    // to the bottom edge where it is the last block (tiles-first portrait).
                    // One task per (focus, text), and it runs only while the field is focused: a new key cancels the previous run. Once
                    // the layout for this text is in, the field is aligned to the bottom again (the result count moves it). nil first, so the
                    // same id scrolls again.
                    .task(id: "\(searchFocused)|\(binding.wrappedValue)") {
                        // Tiles-first portrait only: the other poses were signed with the single scroll on focus below.
                        guard searchFocused, searchLast, duo.pose != .tabletop else { return }
                        try? await Task.sleep(for: .milliseconds(60))
                        if Task.isCancelled { return }
                        setAnchor(nil)
                        try? await Task.sleep(for: .milliseconds(30))
                        // Never leave the position nil while the field is focused: a cancel after the nil write (the next key) still
                        // writes the id, and the next run starts again. Blur writes its own state, so it is not overridden here.
                        if searchFocused { setAnchor("library-search") }
                    }
                    // bug-257: a fold can tear this field down while it has focus, with no onChange; never leave the flag set.
                    .onDisappear { model.keyboardFieldFocused = false }
                    .onChange(of: searchFocused) { _, f in
                        model.keyboardFieldFocused = f
                        // On blur the position id is dropped, so the flip of the anchor back to .top cannot re-align the page
                        // to the field and jump it to the top as the keyboard goes.
                        if !f, scrollID == "library-search" { setAnchor(nil) }
                        if f { searchWasFocused = true }
                        // Blur with no text: the deck returns, so the page goes to its top, never left at the old bottom position.
                        // (With text the matches stay where they are.) Once per blur; a later focus makes it stale, so it checks.
                        if !f, searchWasFocused, searchLast, binding.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty {
                            searchWasFocused = false
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(60))
                                // A drag-down dismissal may still have the finger on the page: no scroll then.
                                if !searchFocused, !scrollFlags.interacting { setAnchor("library-title") }
                            }
                        }
                        guard f, duo.pose != .tabletop else { return }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            guard searchFocused else { return }
                            setAnchor("library-search")
                        }
                    }
    }

    var body: some View {
        // QA only (debug builds, launch with `-qaPrintChanges`): says which input made this body run, for the scroll-lag count (bug-056).
        #if DEBUG
        let _ = ProcessInfo.processInfo.arguments.contains("-qaPrintChanges") ? Self._printChanges() : ()
        #endif
        #if INTERNAL
        let _ = QABodyCount.library += 1
        // Only when a test asks (-qaBodyWhy): the walk describes the whole model, feed included, on every run. Left on for every QA
        // launch it was 61% of the main thread while typing in r054 (Time Profiler, 13ada7a8), the 1.2 to 2.6 s tile delay.
        let _ = QABodyCount.whyEnabled ? QABodyCount.attribute(model) : ()
        #endif
        @Bindable var model = model
        let rows = duo.pose == .tabletop && letter != nil
            ? model.shownRows().filter { LetterIndex.matches($0.game.name, letter ?? "") } : model.shownRows()
        let all = model.libraryRows
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if coverShown {
                    // Full bleed under the status bar and across both page margins; its bottom edge leaves the peek and the tab bar's room.
                    FrontCover(cards: model.latestDeck, railWidth: 56, safeAreaOverride: coverSafeArea)
                        .frame(height: coverHeight)
                        .namedFrame("frontCover")
                        .reportsRunningUnderMessage($coverUnderMessage)
                        .padding(.leading, -(16 + duo.safeArea.leading))
                        .padding(.trailing, -(16 + duo.safeArea.trailing))
                        .padding(.top, -12)   // the page's own 12 pt top padding
                        .statusBarArt("cover", shades: false)   // the art inside draws the clock's shade, full bleed
                        .id("library-cover")
                }
                // Honest-miss state 4: when it last checked, directly under the "Library" title in every pose (Iris, #718). Tabletop's
                // title is the navigation bar's, so there the line leads the lower half.
                if duo.pose == .tabletop && model.libraryTab == .playing { FeedStatusLine() }
                if duo.pose != .tabletop && !heroOnRightPage {
                    if closedWide {
                        // The title is the bar's (see navigationTitle); the Checked line leads the page.
                        Color.clear.frame(height: 0).id("library-title")
                        if model.libraryTab == .playing, case .failed = model.feedStatus { FeedStatusLine() }
                    } else {
                        Text("Library").font(PlayscribeFont.largeTitle).accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("library-title")
                            // The 40 pt peek under the cover: a tap scrolls to the Library (Iris, cover-wrap spec 4).
                            .onTapGesture { if coverShown { withAnimation(Motion.moving(.easeOut(duration: 0.25))) { proxy.scrollTo("library-title", anchor: .top) } } }
                            .accessibilityAddTraits(coverShown ? .isButton : [])
                        if model.libraryTab == .playing { FeedStatusLine().padding(.top, -8) }
                    }
                }
                // Book: the control stays on the left page; it never crosses the fold (Iris, hero-wide-layouts).
                if closedWide || openWide {
                    // Closed landscape: the control and the search field share one row, 44 pt each (Iris, cf6c889). Open landscape: the same row,
                    // the switch at its usual 520 pt and the search in what is left.
                    // At accessibility sizes the switch is two chips (LibraryTabPicker) and takes its own row, search under it.
                    if LibraryTabPicker.usesChips(typeSize) {
                        LibraryTabPicker().frame(maxWidth: .infinity, alignment: .leading)
                        if model.libraryTab == .playing && !all.isEmpty { searchField(binding: $model.libraryQuery) }
                    } else {
                        HStack(spacing: 12) {
                            LibraryTabPicker().frame(width: closedWide ? 220 : LibraryControl.maxWidth, height: 44)
                            if model.libraryTab == .playing && !all.isEmpty { searchField(binding: $model.libraryQuery) }
                        }
                    }
                } else if !heroOnRightPage {
                    // bug-341 (Iris, 2 Jan): the first alerts offer leads the lower half in Tabletop at accessibility sizes until it is answered.
                    if offerInPage { EarlyOfferCard(inPage: true) }
                    // Tabletop: Previous and Next for the stage's card lead the lower half (Iris on #616).
                    if duo.pose == .tabletop && model.libraryTab == .playing && model.latestDeck.count > 1 {
                        let deck = model.latestDeck
                        DeckStepRow(cards: deck, current: model.deckSelection ?? deck.first?.id) { model.deckSelection = $0 }
                    }
                    // s-tour-b-04 (Iris, 24 Dec): the Tabletop tip is in the page, 12 pt under Previous and Next, above Playing/Upcoming.
                    if duo.pose == .tabletop && model.libraryTab == .playing { InFlowPoseTip(tip: .tabletop).padding(.top, -2) }
                    LibraryTabPicker()
                        .frame(width: duo.pose == .book ? duo.division.map { max(0, $0.minX - DuoContext.hingeGap - 16) } : nil, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("library-top")
                    if searchLeads && model.libraryTab == .playing && !all.isEmpty { searchField(binding: $model.libraryQuery) }
                    // bug-184 (Terry, beta 5; Nadia and Iris): Tabletop's search button and A to Z strip sit right under the switch, tiles after,
                    // as the other poses have search at the top. Still the lower half, nothing tappable above the fold. At accessibility sizes the
                    // 44 pt-and-up search and letters filled the first screen (AX5 still, run 50409603116: no game showed), so there it stays after
                    // the tiles, B-12's first-screen rule.
                    if duo.pose == .tabletop && !typeSize.isAccessibilitySize && model.libraryTab == .playing && !all.isEmpty {
                        TabletopSearch(letter: $letter, prompt: "Search your library")
                    }
                }
                if model.libraryTab == .upcoming {
                    UpcomingSortLabel()
                    UpcomingView()
                } else {
                // Tabletop: the search button and A to Z strip come after the tiles (see below), so a first view shows games.
                if duo.pose != .tabletop, !portraitTilesFirst, !heroOnRightPage, !closedWide, !openWide, !all.isEmpty { searchField(binding: $model.libraryQuery) }
                // D-7: a narrowed list always says so and offers the way back.
                if model.nav.filter != .all && layout == .list {
                    HStack(spacing: 12) {
                        Label("Showing \(model.nav.filter.label)", systemImage: "line.3.horizontal.decrease")
                            .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        Button("Show all") { model.nav.filter = .all }
                            .font(PlayscribeFont.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .tappableFrame()
                    }
                }
                if rows.isEmpty {
                    VStack(spacing: 12) {
                        if let g = model.activeGenre {
                            // s-08: "No Racing games in Owned" and the way back, never a blank list.
                            Text("No \(g) games in \(model.nav.filter.label)").font(PlayscribeFont.headline).multilineTextAlignment(.center)
                            Button("Show all genres") { model.nav.genre = nil }.hitTarget()
                        } else {
                        Text("No \(model.nav.filter == .all ? "" : model.nav.filter.label.lowercased() + " ")games").font(PlayscribeFont.headline)
                        Button("Show all") { model.nav.filter = .all; model.libraryQuery = "" }.hitTarget()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
                // Book, any recent update (Iris, hero-wide-layouts): search, news and filters stay on
                // the left page and the carousel spans the top of the RIGHT page; the tiles start below both.
                if heroOnRightPage, let fold = duo.division {
                    let leftWidth = max(0, fold.minX - DuoContext.hingeGap - 16)
                    let rightStart = fold.maxX + DuoContext.hingeGap - 16
                    let rightWidth = max(0, duo.size.width - railWidth - 16 - (fold.maxX + DuoContext.hingeGap))
                    // Each page flows on its own (Iris, cf6c889): the left tiles start 16 pt under the filters, the
                    // right tiles under the deck; order is the left page top to bottom, then the right page. The
                    // tiles share each page's width equally (120 to 168 pt, 16 pt gaps).
                    let left = Self.pageFit(width: leftWidth), right = Self.pageFit(width: rightWidth)
                    let proportional = min(rows.count, Int((Double(rows.count) * Double(left.count) / Double(left.count + right.count)).rounded(.up)))
                    // No hero: the caught-up card is short, so split for equal rows on both pages and, on a tie, as evenly as
                    // possible (4 games: 2 and 2, not 3 and 1; Iris, dda3857). With a hero the proportional split stands.
                    let leftCount: Int = {
                        guard layout == .tiles else { return 0 }
                        guard model.latestDeck.isEmpty else { return proportional }
                        let n = rows.count
                        func rowsFor(_ k: Int) -> Int { max((k + left.count - 1) / left.count, (n - k + right.count - 1) / right.count) }
                        return (0...n).min { (rowsFor($0), abs(2 * $0 - n)) < (rowsFor($1), abs(2 * $1 - n)) } ?? proportional
                    }()
                    HStack(alignment: .top, spacing: 0) {
                        VStack(alignment: .leading, spacing: 14) {
                            // Book with a hero: the title heads the left page, one page wide, never across the fold.
                            Text("Library").font(PlayscribeFont.largeTitle).accessibilityAddTraits(.isHeader)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if model.libraryTab == .playing { FeedStatusLine().padding(.top, -8) }
                            // s-tour-b-04 (Iris, 24 Dec): the Book tip is on the left page, under the title and Checked line, above Playing/Upcoming.
                            if model.libraryTab == .playing { InFlowPoseTip(tip: .book, width: leftWidth) }
                            LibraryTabPicker()
                            if !all.isEmpty { searchField(binding: $model.libraryQuery) }
                            if all.count >= 2 && layout == .tiles {
                                FilterBar().frame(maxWidth: .infinity, alignment: .leading).clipped().contentShape(Rectangle())
                            }
                            if all.count >= 2 && model.libraryTab == .playing { LibraryListControls() }
                            if layout == .tiles { pageGrid(Array(rows.prefix(leftCount)), fit: left).namedFrame("libraryGames") }
                            // One order in every pose (Terry, 19 Nov: PS Plus moved above or below other sections between poses):
                            // the alerts, catch-up and PS Plus cards always follow the games. Here, under the left page's tiles.
                            topCards(all)
                        }
                        .frame(width: leftWidth, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: 14) {
                            // 16:9 art at the page's width plus the page edge, sized explicitly: left to the pager the
                            // card came out as tall as the screen and pushed the grid off (834a5eb).
                            if model.latestDeck.isEmpty {
                                CaughtUpCard().frame(width: rightWidth, alignment: .leading)
                            } else {
                                LatestUpdatesDeck(cards: model.latestDeck, compact: true, maxHeight: (rightWidth * 9 / 16).rounded() + 52)
                            }
                            if layout == .tiles { pageGrid(Array(rows.dropFirst(leftCount)), fit: right) }
                        }
                        .frame(width: rightWidth, alignment: .topLeading)
                        .padding(.leading, max(0, rightStart - leftWidth))
                    }
                    .id(poseKey)
                }
                // D-12: the Continue hero spans two tiles; Tabletop shows it on the standing half.
                // Tabletop: the Continue art is the standing half; the flat half is the grid.
                // Open landscape: Continue is a double-width tile leading the grid (D-12).
                // 0.5.0 item 1: the Latest updates deck replaces the single Continue hero. Tabletop
                // shows the first card in the standing half and the page edge on this lower half.
                if duo.pose == .flat && !duo.isLandscape && !model.latestDeck.isEmpty {
                    // Open portrait: the deck takes the full content width (Terry and Iris, 2026-11-06: the Also new
                    // panel only repeated the carousel and its rows moved with every swipe, so it is gone).
                    // The card carries headline, game, date and the summary line; taller at accessibility sizes.
                    // Art at 16:9 across the content width (Iris: never cropped tighter than 16:10), plus the dots row.
                    let contentWidth = max(0, duo.size.width - railWidth - 32)
                    LatestUpdatesDeck(cards: model.latestDeck, compact: true,
                                      maxHeight: min((contentWidth * 9 / 16).rounded() + 52,
                                                     (duo.size.height * (typeSize.isAccessibilitySize ? 0.46 : 0.42)).rounded()),
                                      moreCount: model.latestDeckOverflow)
                        .id(poseKey)
                } else if duo.pose != .tabletop && !heroOnRightPage && !closedWide && !coverShown {
                    // Closed, field focused or holding text: the deck stays MOUNTED but takes no room, no taps and no VoiceOver. Removing it
                    // changed the tree under the focused field and dropped the keyboard after the third key (Mac dd82a22, 3 of 3).
                    let deck = model.latestDeck
                    Group {
                        if !deck.isEmpty {
                            LatestUpdatesDeck(cards: deck)
                                .frame(maxWidth: duo.pose == .book ? max(0, (duo.division?.minX ?? 0) - DuoContext.hingeGap - 16) : .infinity, alignment: .leading)
                        } else if !model.data.collection.isEmpty {
                            CaughtUpCard()
                                .frame(maxWidth: duo.pose == .book ? max(0, (duo.division?.minX ?? 0) - DuoContext.hingeGap - 16) : .infinity, alignment: .leading)
                        }
                    }
                    .stepsAside(closedSearchCollapse)
                }
                if !heroOnRightPage && duo.pose != .tabletop && !chipsAfterTiles && all.count >= 2 && layout == .tiles {
                    // TT-0: in the book pose the chip row stays on the left page.
                    // TT-0: in the book pose the chip row is exactly the left page wide, clipped, so its
                    // accessibility frame never reaches the fold either.
                    Group {
                        if duo.pose == .book, let fold = duo.division {
                            FilterBar().frame(width: max(0, fold.minX - DuoContext.hingeGap - 16), alignment: .leading)
                                .clipped().contentShape(Rectangle())
                        } else if filterRowMerged {
                            // Closed landscape at standard size (Iris on #803): the chips and the Sort and Genre buttons share one
                            // row, so the first row of tiles shows.
                            // The chips scroll sideways when the width is short (Iris: never dropped); Sort and Genre keep their size.
                            // Only where the chips keep most of their row beside the two buttons (364 pt; they scroll sideways for the rest): a narrower page stacks
                            // the two rows as before. Decided from the container's width, never the device.
                            if duo.size.width - railWidth - 32 >= 640 {
                                HStack(spacing: 8) {
                                    FilterBar(trailingRoom: 0).frame(maxWidth: .infinity, alignment: .leading)
                                    LibraryListControls(spacing: 8, shortSort: true).fixedSize(horizontal: true, vertical: false)
                                }
                                .frame(minHeight: 44)
                            } else {
                                VStack(alignment: .leading, spacing: 14) {
                                    FilterBar().frame(maxWidth: .infinity, alignment: .leading)
                                    LibraryListControls()
                                }
                            }
                        } else {
                            FilterBar().frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .id(poseKey)
                }
                // Tabletop at every size (bug-135, Iris 12 Dec; at AX sizes since #409): the chips, then Sort and Genre, follow the
                // tiles (below), so the first row of tiles shows whole above the pinned alerts offer.
                // The tiles' own header, directly above them in every pose but Tabletop (also where the chips follow the tiles at AX sizes).
                if !heroOnRightPage && all.count >= 2 && model.libraryTab == .playing && !(filterRowMerged && layout == .tiles)
                    && !(Self.listControlsFollowTiles(pose: duo.pose) && layout == .tiles) { LibraryListControls() }
                if layout == .list {
                    ForEach(rows) { row in GameRow(row: row).readingMark("lib-\(row.id)") }
                } else if heroOnRightPage {
                    EmptyView()   // the two page grids above carry the tiles
                } else if duo.pose == .flat && duo.isLandscape {
                    FlowLayout(spacing: 10) {
                        ForEach(rows) { row in GameTile(row: row, size: tileSize).readingMark("lib-\(row.id)") }
                    }
                    .namedFrame("libraryGames")
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(cells(rows), id: \.id) { cell in
                            if let row = cell.row {
                                GameTile(row: row, size: duo.pose == .closed ? nil : tileSize).readingMark("lib-\(row.id)")
                            } else {
                                Color.clear.frame(height: 1).accessibilityHidden(true)
                            }
                        }
                    }
                    // A pose or fold change rebuilds the grid: lazily cached cells kept their old frames
                    // (0.2.0 gate: Book showed the open-pose grid across the fold).
                    // The search text is not part of the identity (r054, d194c511): rebuilding every tile on every key made a typed name
                    // take 3 to 6 s to show its tile. The blank grid that rebuild covered (Mac 677e7eb run 3) was the page anchored to a
                    // tile the search had just filtered out; the anchor is now dropped when that happens (see onChange of the query).
                    .id(poseKey)
                    .namedFrame("libraryGames")
                }
                // Closed at accessibility sizes takes the Tabletop rule (B-12): in Closed landscape the four pills above the tiles
                // filled the first screen and no game showed until a scroll (bug-closed-landscape-ax5-no-games, cloud run db9f478),
                // and in Closed portrait at AX5 the deck and the pills did the same (Quinn on #635). The tiles, then the chips; no
                // chip is dropped, and nothing else moves.
                if tipAboveChips(all) && model.pressTipVisible { PressTipLine().transition(.opacity) }
                if chipsAfterTiles && all.count >= 2 && layout == .tiles {
                    FilterBar().frame(maxWidth: .infinity, alignment: .leading).id(poseKey)
                }
                if Self.listControlsFollowTiles(pose: duo.pose) && layout == .tiles && all.count >= 2 && model.libraryTab == .playing { LibraryListControls() }
                // One order in every pose (Terry, 19 Nov): the alerts, catch-up and PS Plus cards always follow the tiles,
                // as Closed, Open portrait and Tabletop already had them (Iris, v0.5.3). Open landscape and Book (no hero) here.
                if !portraitTilesFirst && duo.pose != .tabletop && !heroOnRightPage { topCards(all) }
                // Open and Closed portrait (Iris, v0.5.3): the PS Plus cards and search come after the tiles.
                if portraitTilesFirst && closedWide {
                    // Closed landscape (Iris, v0.5.3): switch and search, chips, tiles, then the deck, the PS Plus card.
                    // bug-120: the hold tip goes right under the tiles, so here it comes before the deck.
                    if !tipAboveChips(all) && model.pressTipVisible && !all.isEmpty { PressTipLine().transition(.opacity) }
                    if !model.latestDeck.isEmpty {
                        LatestUpdatesDeck(cards: model.latestDeck).frame(maxWidth: .infinity, alignment: .leading)
                    } else if !model.data.collection.isEmpty {
                        CaughtUpCard().frame(maxWidth: .infinity, alignment: .leading)
                    }
                    topCards(all, tip: false)
                } else if portraitTilesFirst {
                    // While the field is focused or has text, News and the alerts / PS Plus cards step aside (not in the tree, so
                    // hidden from VoiceOver too, and no animation to reduce): deck, chips, tiles, then the field, so the matching
                    // tiles sit right above it and the keyboard. They return only when the field is empty AND unfocused, so
                    // dismissing the keyboard with text in it keeps the matches on screen (Quinn and Iris, 9d7cd15 stills).
                    // Mounted but taking no room (not removed): the tree under the focused field must not change while typing.
                    // News is its own tab now (#443), so only the cards step aside.
                    VStack(alignment: .leading, spacing: 14) {
                        topCards(all)
                    }
                    .stepsAside(searchFocused || !model.libraryQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    if !all.isEmpty && !searchLeads { searchField(binding: $model.libraryQuery) }
                }
                // Tabletop lower half (Iris, v0.5.3): switch, tiles, filter chips, Sort and Genre (bug-135), then the alerts card, PS Plus, search and
                // A to Z and the page edge. Order only; nothing else moves in any pose.
                if duo.pose == .tabletop {
                    if !heroOnRightPage { topCards(all) }
                    if typeSize.isAccessibilitySize && !all.isEmpty { TabletopSearch(letter: $letter, prompt: "Search your library").padding(.top, 4) }
                    let deck = model.latestDeck
                    if deck.count > 1 { PageEdge(cards: deck, current: model.deckSelection ?? deck.first?.id) { model.deckSelection = $0 } }
                }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
            .padding(.top, closedWide ? -14 : 12)   // closed landscape: a tighter gap under the bar (Iris on #803); more clips the fold harness's picker frame
            .padding(.bottom, 12)
            .padding(.trailing, railWidth)
            .coordinateSpace(name: LibraryScroll.contentSpace)
            if duo.pose != .tabletop { EdgeFadeClearance() }
        }
        // bug-079: a PS Plus notification tap brings the PS Plus card to the top of the page, cold or warm. A plain scroll: no
        // highlight (Iris). On a cold start the page is rebuilt as the pose settles (Tabletop came up at the top in run
        // 46125376411), so it scrolls again over the first few seconds; a rebuilt page's own task picks the request up.
        .task(id: model.plusCardFocus) {
            guard model.plusCardFocus else { return }
            for wait in [400, 800, 1300] {   // at 0.4, 1.2 and 2.5 s
                try? await Task.sleep(for: .milliseconds(wait))
                if Task.isCancelled { return }
                proxy.scrollTo("plusCard", anchor: .top)
            }
            model.plusCardFocus = false
        }
        // s-08: an inline Sort or Genre list opened (Tabletop, and Book at accessibility sizes): bring the buttons and their list to the top of the page, so the list is
        // on screen and the page's edge fade is not the only hint that it goes on (Quinn, AX5 Tabletop).
        .onChange(of: model.libraryListOpenTick) { _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                withAnimation(Motion.moving(.easeOut(duration: 0.25))) { proxy.scrollTo("libraryListControls", anchor: .top) }
            }
        }
        // bug-075 ac_scroll: a pose or fold change rebuilds the page; go back to the card or tile row that was at the top.
        .task(id: poseKey) {
            // Only when the page was read in another pose: the first appearance, Back from a game and the QA routes keep the exact
            // `scrollPosition` anchor the page already has.
            guard !model.plusCardFocus, let place = AppModel.placeToRestore(model.libraryPlace, poseKey: poseKey) else {
                if var saved = model.libraryPlace, saved.poseKey != poseKey { saved.poseKey = poseKey; model.libraryPlace = saved }
                return
            }
            placeBox.settling = true
            defer { placeBox.settling = false }
            for wait in [150, 350, 600] {   // the page settles over the first moments of the new pose
                try? await Task.sleep(for: .milliseconds(wait))
                if Task.isCancelled { return }
                // The top of that card or row: `place.within` (how far into it) is kept for a later exact restore, not used here.
                proxy.scrollTo(place.id, anchor: .top)
            }
            try? await Task.sleep(for: .milliseconds(300))
            model.libraryPlace = .init(place: place, poseKey: poseKey)
        }
        }
        // Terry, 8 Nov: no way to put the keyboard away. Scrolling dismisses it, and so does a tap outside the field.
        .dismissesKeyboardOnOutsideTap()
        .onScrollPhaseChange { old, phase in
            scrollFlags.interacting = (phase == .interacting)
            guard phase == .idle, !placeBox.settling else { return }
            // Back at the very top clears the place only when the reader scrolled there; a rebuilt page that came up at the top does not.
            let place = ReadingPlace.topmost(marks.tops, slack: insetTop + 1)
            if let place { model.libraryPlace = .init(place: place, poseKey: poseKey) }
            else if old == .interacting || old == .decelerating { model.libraryPlace = nil }
        }
        .environment(\.readingMarks, marks)
        // The cover runs under the status bar: the scroll view starts at the safe area, so its clip cut the art there (cream band, 5 Dec stills).
        .scrollClipDisabled(coverShown)
        // The scroll view itself runs under the status bar while the cover leads, so the art starts at the screen's top edge.
        .ignoresSafeArea(.container, edges: coverShown ? .top : [])
        // Iris, cover-wrap spec 4: a release inside the cover's range settles on the cover or on the Library; nothing pulls the reader back up.
        .scrollTargetBehavior(CoverSettle(coverEnd: coverShown ? coverHeight + 2 : 0))
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in insetTop = top }
        // Focused search: the field must always show above the keyboard. Where it is the last block (tiles-first portrait) it is
        // aligned to the bottom of the visible area, with as many tiles above it as fit; elsewhere it sits above the results, top.
        .scrollPosition(id: Binding(get: { model.libraryAnchor }, set: { model.libraryAnchor = $0 }),
                        anchor: searchFocused && searchLast ? .bottom : .top)
        // A page anchored to a tile the search just filtered out has no position to hold, and the lazy grid was left blank
        // (Mac 677e7eb run 3): drop that anchor, once, when it goes. A tile still shown keeps it.
        .onChange(of: model.libraryQuery) {
            guard let a = model.libraryAnchor, a.hasPrefix("lib-") else { return }
            if !model.shownRows().contains(where: { "lib-\($0.id)" == a }) { model.libraryAnchor = nil }
        }
        // Tabletop only (Quinn, a8859d3): scrolled, the lower half's top edge cut a headline through its glyphs. The same edge as
        // the "What is sent" sheet. Not in other poses: a soft-edge mask there hid the Open portrait title (see below).
        // Open portrait too (bug-open-library-top-edge-slice): the top edge under the floating toolbar cut chips and headlines at full
        // brightness. The overlay shows only once scrolled, so the large title is never touched (not a mask: 354d15c, 9914a80).
        .modifier(ScrolledTopEdge(active: duo.pose == .tabletop || (duo.pose == .flat && !duo.isLandscape), ink: PlayscribeRole.bg,
                                  fixedFade: duo.pose == .flat ? 26 : nil))
        // bug-library-tabbar-edge-fade (R-7): tiles fade out where the page ends above the floating tab bar, as on the game page.
        // Not in Tabletop: its lower half keeps its own edges.
        .fadesAtBottomEdge(active: duo.pose != .tabletop && !twoPages,
                         cap: typeSize.isAccessibilitySize && duo.pose == .closed && !duo.isLandscape ? EdgeFade.axLibraryClosedCap : EdgeFade.maxHeight)
        // The pill and toasts sit at the bottom edge; the page ends above them (0.5.1 spec 2, Iris). Shared by every page.
        // No soft-edge mask: it made the Open portrait large "Library" title vanish (354d15c, 9914a80), see MessageClearance.
        // Book: one scroll view under both pages, so the left page alone ends above the offer and the messages that sit on it (Iris, 2 Jan).
        .modifier(BookPagesBottom(active: twoPages))
        .clearsMessages(floats: coverUnderMessage || twoPages)
        .refreshable { await model.refreshFeed() }
        // bug-079: the switched-off PS Plus card shown for a notification tap goes when the visit ends.
        .onDisappear { model.plusCardForced = false }
        .overlay(alignment: .topLeading) {
            if FoldAuditSwitch.enabled {
                ZStack {
                    probe
                    if let r = model.qaRoute {
                        Text("qa-route-\(r)").font(.system(size: 1)).opacity(0.01).accessibilityIdentifier("qa-route-\(r)")
                    }
                    #if INTERNAL
                    if AppModel.isQALaunch {
                        // bug-library-redraw-on-feed-refresh: how many times this body has run, read by LibraryFeedRedrawTests.
                        Text("qa-library-body: \(QABodyCount.library)").font(.system(size: 1)).opacity(0.01)
                            .accessibilityIdentifier("qaLibraryBody")
                        Text("qa-library-why: \(QABodyCount.whyLine)").font(.system(size: 1)).opacity(0.01)
                            .accessibilityIdentifier("qaLibraryWhy")
                    }
                    #endif
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension AppModel {
    /// "Update 1.3, May 2025": the tile's date rule, so an older year is never left out (bug-307).
    static func updateLine(_ name: String, _ d: Date, now: Date = .now) -> String { "\(name), \(tileDay(d, now: now))" }

    /// GR-1: one line under a game in the Library, tile or row: the newest PS5 release, else
    /// what is known about the game on PS5.
    /// The tile's shorter caption (D-12): the chip carries Unconfirmed, and the availability line
    /// drops the day.
    func tileLine(_ row: LibraryRow) -> String {
        if let r = row.latest { return Self.updateLine(r.displayName, r.ps5Date) }
        if let r = ps5Releases(row.id).first { return "\(r.displayName), announced" }
        return "\(row.game.ps5ShortLine). No notes yet"
    }

    func shelfLine(_ row: LibraryRow) -> String {
        if let r = row.latest { return Self.updateLine(r.displayName, r.ps5Date) }
        if let r = ps5Releases(row.id).first { return "\(r.displayName), announced" }
        return "\(row.game.ps5AvailabilityLine). No notes yet"
    }
}

/// The alerts offer's words (N-1; copy-alerts-offer-and-about-wording, Iris 2a A): what the player gets, the two alerts we send
/// ("New PS5 update", "Notes added"), with no "first", which Sony's own alert beats, and no slang.
enum AlertsOfferCopy {
    static let headline = "Know when your games update on PS5"
    static let body = "One alert when a PS5 update is out, and another when its patch notes are added."
}

/// D-12: the View menu under Add: Tiles or List. Sort lives in the list-controls row above the tiles (s-07-library-sorts) and the
/// status filter in the chips, so each choice is in one place.
struct LibraryViewMenu: View {
    @AppStorage(LibraryLayout.key) private var layout: LibraryLayout = .tiles

    var body: some View {
        Menu {
            Picker("Show as", selection: $layout) {
                ForEach(LibraryLayout.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("View", systemImage: layout.symbol)
        }
        .accessibilityShowsLargeContentViewer()
    }
}

/// Upcoming has one order (J-11), so no menu: the same words as the Library's button, as plain text that cannot be tapped.
struct UpcomingSortLabel: View {
    static let words = "Sorted by: Release date, soonest first"
    var body: some View {
        Text(Self.words)
            .font(PlayscribeFont.subheadline)
            .foregroundStyle(PlayscribeRole.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityIdentifier("upcomingSortLabel")
    }
}

/// s-07-library-sorts: the tiles' own header. One pull-down button that always says the active sort in words, never only an icon.
/// Not a chip (a chip picks with one tap): the label in secondary ink, the value semibold in the action colour, the chevron in the
/// action colour (both in the chosen chip's text colour once a genre is chosen, bug-290), on the chip fill in a capsule, at least 44 pt tall. No menu title (HIG pull-down buttons: the button says it).
struct LibraryListControls: View {
    /// Gap between the Sort and Genre buttons when they share a line.
    var spacing: CGFloat = 12
    /// The merged Closed landscape row drops the "Sorted by: " lead so the four chips keep their whole row (Iris on #803); the VoiceOver label stays "Sorted by".
    var shortSort = false
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.duo) private var duo

    private enum Kind { case sort, genre }
    /// Where the choices open in the page: which list is open under the buttons (one at a time).
    @State private var openList: Kind?

    /// Tabletop, every size (Iris, genre pass): the lower half is about 537 pt and the sort items need more than that as a system menu at
    /// AX5 (Name started at y 944 of 951, bug-096), so one way to open in this pose: the choices as a list in the page, below the buttons.
    /// Book at accessibility sizes too (bug-277): the system menu ran off the screen's left edge and across the fold there.
    static func opensInline(pose: Pose, size: DynamicTypeSize) -> Bool { pose == .tabletop || (pose == .book && size.isAccessibilitySize) }
    private var inline: Bool { Self.opensInline(pose: duo.pose, size: typeSize) }

    /// The value and arrows of a Sort or Genre button.
    nonisolated static func valueSpec(selected: Bool) -> PlayscribeRole.Spec { selected ? PlayscribeRole.selectedChipTextSpec : PlayscribeRole.actionSpec }

    private func label(_ lead: String, _ value: String, selected: Bool = false, oneLine: Bool) -> some View {
        // On the selected fill the words and arrows are the chosen chip's text colour, as "All 4" beside it: the action brown is 3.9:1
        // there in light, and small text needs 4.5:1 (bug-290, Iris). The brown outline stays.
        let ink = Self.valueSpec(selected: selected)
        // The arrows have their own place beside the words: as the last character of the text they dropped to a line of their own at the
        // largest sizes (bug-283). 3 pt is the space they had in the text, so usual sizes measure the same as before.
        return HStack(spacing: typeSize.isAccessibilitySize ? 6 : 3) {
            // Whole words at every size: wraps, never truncates.
            Text("\(Text(lead).foregroundStyle(PlayscribeRole.textSecondary))\(Text(value).fontWeight(.semibold).foregroundStyle(PlayscribeRole.color(ink)))")
                .multilineTextAlignment(.leading)
                // `oneLine`: the side-by-side try, which asks for the whole line so ViewThatFits can tell when it does not fit.
                .fixedSize(horizontal: oneLine, vertical: true)
            // A button that fills the column has them at its trailing edge, so Sort's and Genre's line up (Iris).
            if typeSize.isAccessibilitySize && !oneLine { Spacer(minLength: 0) }
            Image(systemName: "chevron.up.chevron.down").fixedSize()
        }
        .font(PlayscribeFont.subheadline)
        .foregroundStyle(PlayscribeRole.color(ink))
        .padding(.horizontal, typeSize.isAccessibilitySize ? 18 : 14)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
        .frame(maxWidth: oneLine ? nil : .infinity, minHeight: 44, alignment: .leading)
        .modifier(SelectableChipGround(on: selected, wraps: typeSize.isAccessibilitySize))
    }

    private var genres: [(genre: String, count: Int)] { model.genreCountsInView() }
    /// The Genre button shows when there are genres to choose, or one is chosen (so a filtered Library always says so).
    private var showsGenre: Bool { model.activeGenre != nil || !genres.isEmpty }

    @ViewBuilder private func sortButton(oneLine: Bool) -> some View {
        @Bindable var model = model
        Group {
            if inline {
                Button { toggle(.sort) } label: { label(shortSort ? "" : "Sorted by: ", model.nav.sort.value, oneLine: oneLine) }
                    .buttonStyle(.plain)
                    .accessibilityHint(openList == .sort ? "Closes the list" : "Opens the list")
            } else {
                Menu {
                    Picker("", selection: $model.data.nav.sort) {
                        ForEach(LibrarySort.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: { label(shortSort ? "" : "Sorted by: ", model.nav.sort.value, oneLine: oneLine) }
            }
        }
        .accessibilityLabel("Sorted by")
        .accessibilityValue(model.nav.sort.label)
        .accessibilityIdentifier("librarySortMenu")
        .tappableFrame()
    }

    @ViewBuilder private func genreButton(oneLine: Bool) -> some View {
        let active = model.activeGenre
        Group {
            if inline {
                Button { toggle(.genre) } label: { label("Genre: ", active ?? "All", selected: active != nil, oneLine: oneLine) }
                    .buttonStyle(.plain)
                    .accessibilityHint(openList == .genre ? "Closes the list" : "Opens the list")
            } else {
                Menu {
                    // The system's own tick: a menu drops item icons at accessibility sizes, so a checkmark icon showed nothing (bug-282).
                    Toggle("All genres", isOn: Binding(get: { active == nil }, set: { _ in model.nav.genre = nil }))
                    ForEach(genres, id: \.genre) { g in
                        Toggle(isOn: Binding(get: { active == g.genre }, set: { _ in model.nav.genre = g.genre })) {
                            Text(g.genre)
                            Text(Self.gamesWord(g.count))
                        }
                    }
                } label: { label("Genre: ", active ?? "All", selected: active != nil, oneLine: oneLine) }
            }
        }
        .accessibilityLabel("Genre")
        .accessibilityValue(active ?? "All genres")
        .accessibilityIdentifier("libraryGenreMenu")
        .tappableFrame()
    }

    /// "3 games", "1 game": the menu's subtitle under each genre (never in brackets after the title).
    static func gamesWord(_ n: Int) -> String { n == 1 ? "1 game" : "\(n) games" }

    private func toggle(_ k: Kind) {
        let opening = openList != k
        withAnimation(Motion.moving(.easeOut(duration: 0.15))) { openList = opening ? k : nil }
        if opening { model.libraryListOpenTick += 1 }
    }

    private func choiceRow(_ title: String, subtitle: String? = nil, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            withAnimation(Motion.moving(.easeOut(duration: 0.15))) { openList = nil }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "checkmark").opacity(selected ? 1 : 0).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    if let subtitle { Text(subtitle).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary) }
                }
                Spacer(minLength: 0)
            }
            .font(PlayscribeFont.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? PlayscribeRole.action : PlayscribeRole.textPrimary)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
        .accessibilityIdentifier(id)
        .tappableFrame()
    }

    @ViewBuilder private var inlineList: some View {
        if inline, let open = openList {
            VStack(alignment: .leading, spacing: 0) {
                switch open {
                case .sort:
                    ForEach(LibrarySort.allCases) { sort in
                        choiceRow(sort.label, selected: model.nav.sort == sort, id: "librarySortItem-\(sort.rawValue)") { model.data.nav.sort = sort }
                    }
                case .genre:
                    choiceRow("All genres", selected: model.activeGenre == nil, id: "libraryGenreItem-all") { model.nav.genre = nil }
                    ForEach(genres, id: \.genre) { g in
                        choiceRow(g.genre, subtitle: Self.gamesWord(g.count), selected: model.activeGenre == g.genre, id: "libraryGenreItem-\(g.genre)") { model.nav.genre = g.genre }
                    }
                }
            }
            .padding(.horizontal, 14)
            .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // One line when both fit whole; stacked, each full width, Sort first, when they do not (AX sizes: never truncated,
            // never a sideways scroller).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: spacing) {
                    sortButton(oneLine: true)
                    if showsGenre { genreButton(oneLine: true) }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 8) {
                    sortButton(oneLine: false)
                    if showsGenre { genreButton(oneLine: false) }
                }
            }
            inlineList
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .namedFrame("libraryListControls")
        .id("libraryListControls")
        // The genres of every library game, so the menu has its list (and a saved genre nobody has any more resets).
        .task { await model.loadLibraryGenres() }
    }
}


/// Filter pills on one line; Sort lives in the View menu (D-12).
struct FilterBar: View {
    /// Room kept after the last chip in the scrolling row; the merged Closed landscape row asks for none.
    var trailingRoom: CGFloat = 24
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `oneLine`: the 2 by 2 grid's pill, kept on one unbroken line so the grid is offered only where every label fits whole.
    private func chip(_ f: LibraryFilter, rows: [AppModel.LibraryRow], oneLine: Bool = false) -> some View {
        let n = f.status.map { s in rows.filter { $0.status == s }.count } ?? rows.count
        let on = model.nav.filter == f
        let wraps = typeSize.isAccessibilitySize && !oneLine
        return Button { model.nav.filter = f } label: {
            Text("\(f.label) \(n)")
                .font(PlayscribeFont.subheadline.weight(on ? .semibold : .regular))
                // Never cut mid-glyph: one unbroken line in the scrolling row and the 2 by 2 grid, two in the one-column list.
                .lineLimit(wraps ? 2 : 1)
                .fixedSize(horizontal: !wraps, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                .modifier(SelectableChipGround(on: on))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .tappableFrame()
    }

    var body: some View {
        // Its frame is reported (audit builds only) so the harness can hold the Library's block order to B-12.
        bar.namedFrame("libraryChips")
    }

    @ViewBuilder private var bar: some View {
        let rows = model.libraryRows
        if typeSize.isAccessibilitySize {
            // Accessibility sizes (r060-filter-pills-grid-ax5, Iris): two pills a row, so all four show in half the height, each
            // label whole on one line. Where two would not fit side by side (a narrow column at AX5), one chip per row at the
            // full width, as before: "Watching 1" stays inside its pill and tap frame (Closed AX3, 382 pt) and a row grows if it
            // must wrap. Never a horizontal scroller here: it would hide a choice.
            let filters = LibraryFilter.allCases
            ViewThatFits(in: .horizontal) {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(Array(stride(from: 0, to: filters.count, by: 2)), id: \.self) { i in
                        GridRow {
                            chip(filters[i], rows: rows, oneLine: true)
                            if i + 1 < filters.count { chip(filters[i + 1], rows: rows, oneLine: true) }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible())], spacing: 8) {
                    ForEach(filters) { f in chip(f, rows: rows) }
                }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LibraryFilter.allCases) { f in chip(f, rows: rows) }
                }
                .padding(.trailing, trailingRoom)
            }
            .edgeFade(40)
        }
    }
}

extension View {
    /// R-7: a scrolling row fades only an edge that has more content beyond it (Terry, 26 Nov: the left edge of "You might
    /// also like" was dimmed at rest, which reads as a cut-off tile). At rest only the trailing edge fades; the leading edge
    /// fades once the row is scrolled; a row that fits fades nowhere. Apply to the horizontal ScrollView itself.
    func edgeFade(_ width: CGFloat = 24) -> some View { modifier(RailEdgeFade(width: width)) }
}

/// Which edges of a horizontal scroll view have more content beyond them.
struct RailEdges: Equatable {
    var leading = false
    var trailing = false

    static func of(offset: CGFloat, viewport: CGFloat, content: CGFloat, inset: CGFloat = 0) -> RailEdges {
        RailEdges(leading: offset > 1, trailing: offset + viewport < content - 1 + inset)
    }
}

private struct RailEdgeFade: ViewModifier {
    var width: CGFloat
    @State private var edges = RailEdges()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: RailEdges.self) { g in
                .of(offset: g.contentOffset.x + g.contentInsets.leading, viewport: g.containerSize.width,
                    content: g.contentSize.width, inset: g.contentInsets.leading)
            } action: { _, new in edges = new }
            // Both edges fade over the same width (bug-edge-fade-leading-at-rest: the leading one was 8 pt). An edge with
            // nothing beyond it keeps its band fully opaque, so a fade comes and goes in 0.15 s, at once with Reduce Motion.
            // .leading/.trailing mirror in right-to-left layouts.
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(edges.leading ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: width)
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(edges.trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: width)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: edges)
            }
    }
}

/// B-4 on the closed display: the Continue game's key art in Playscribe's own frame (brand
/// README, "Closed Library hero"): no badge on game art; the frame says "this is the app".
/// The whole card is one button. In tabletop the art is display-only in the upper half.
/// The Continue hero (B-4, D-12): the first and largest thing in the Library. When the release is
/// unread it reads as a new chapter (brand v2): label, version chip and an invite back in.
struct ContinueRow: View {
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    var release: Release

    var body: some View {
        let fresh = model.isUnread(release)
        Button { model.openGame(game.id, chapter: .updates, releaseID: release.id); model.openComebackIfDue(game.id) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HeroFrame(asset: game.keyArtAsset, game: game)
                ContinueText(game: game, release: release, fresh: fresh, freshText: model.freshLabel(release) ?? FreshCopy.newUpdate)
            }
            // Iris: the caption's last line sat 2 pt from the hero frame's bottom edge.
            .padding(.bottom, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .tappableFrame()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fresh ? "\(model.freshLabel(release) ?? FreshCopy.newUpdate), \(release.displayName), \(game.name)" : "Continue, \(release.displayName), \(game.name)")
        .accessibilityAddTraits(.isButton)
    }
}

struct ContinueText: View {
    var game: CatalogGame
    var release: Release
    var fresh: Bool
    /// "New update", or "Day-one patch" (r060-dayone-patch-alert-app).
    var freshText: String = FreshCopy.newUpdate
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(fresh ? freshText.uppercased() : "CONTINUE")
                    .font(PlayscribeFont.caption)
                    .tracking(12 * 0.08)
                    .foregroundStyle(PlayscribeRole.action)
                // The line below names the update ("Patch 1.2 is here."), so no chip repeats its number.
                if fresh, let v = release.versionChip(beside: release.displayName) {
                    Text(v.keepingVersionsTogether)
                        .font(PlayscribeFont.caption)
                        .monospacedDigit()
                        .foregroundStyle(PlayscribeRole.action)
                        .padding(.horizontal, 8)
                        .frame(height: 19)
                        .overlay(Capsule().strokeBorder(PlayscribeRole.action.opacity(0.7), lineWidth: 1))
                }
            }
            Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.title2).foregroundStyle(PlayscribeRole.textPrimary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(versionsTogether: fresh ? "\(release.displayName) is here. Catch up, then jump back in." : release.displayName)
                .font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textSecondary)
        }
        .padding(.horizontal, 4)
    }
}

extension Release {
    /// "Update 1.1" → "v1.1", for the hero's version chip.
    var versionChip: String? {
        guard let token = displayName.split(separator: " ").last, token.first?.isNumber == true else { return nil }
        return "v" + token
    }

    /// The version chip beside a title: none when the title already names that version, whatever its word ("Update 1.2",
    /// "Patch 1.0302256", "Hotfix 2.1"): the chip said it twice (Iris, taste notes on #610 and #622). A title that doesn't
    /// carry the number ("Respec with Draught of Mind Rebirth…") keeps the chip.
    func versionChip(beside title: String) -> String? {
        guard let v = versionChip else { return nil }
        let number = v.dropFirst()
        let words = title.replacingOccurrences(of: "\u{2060}", with: "").split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })
        // Outer punctuation only ("1.2." at a sentence end, "(1.2)"); the dots inside the number stay.
        return words.contains { $0.trimmingCharacters(in: .punctuationCharacters) == number } ? nil : v
    }

    /// The deck's chip, beside the card's own headline.
    var deckVersionChip: String? { versionChip(beside: ps5Headline ?? displayName) }
}

/// The framed key art: continuous 14 pt top corners, a bottom edge that dips 16 pt to the centre
/// like an open book's pages meeting at the spine, and a vellum hairline. Decorative.
struct HeroFrame: View {
    var asset: String?
    var game: CatalogGame?
    @Environment(\.duo) private var duo
    var body: some View {
        ArtView(asset: asset, game: game)
            // Closed: 16:9 so the library rows stay on screen; larger displays keep the taller page.
            .aspectRatio(duo.pose == .closed || duo.pose == .book ? 16 / 9 : 365 / 300, contentMode: .fit)
            // Open portrait, 0.2.0 gate: the whole hero card (art plus caption) is at most 38% of the
            // container height, the art cropped to fill, so search, filters and tiles show on the first screen.
            .frame(maxHeight: duo.pose == .flat ? max(160, duo.size.height * 0.38 - 76) : .infinity)
            .clipped()
            .clipShape(BookEdgeShape())
            // Brand v2: an inset lit edge, 1.5 pt visible (3 pt stroke clipped to the shape).
            .overlay(BookEdgeShape().stroke(PlayscribeColor.vellum100.opacity(0.6), lineWidth: 3).clipShape(BookEdgeShape()))
            .accessibilityHidden(true)
    }
}

nonisolated struct BookEdgeShape: Shape {
    var radius: CGFloat = 14
    var dip: CGFloat = 16

    func path(in r: CGRect) -> Path {
        var p = Path()
        let bottom = r.maxY - dip
        p.move(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + radius, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + radius), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: bottom))
        // brand/library/closed-hero.svg: controls at 77% and 23% of the width, level with the sides.
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.minX + r.width * 0.769, y: bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: bottom), control: CGPoint(x: r.minX + r.width * 0.231, y: bottom))
        p.closeSubpath()
        return p
    }
}

/// Closed display row (B-1): 44 pt cover, name up to two lines, status, latest On PS5 release, unread count.
struct GameRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var row: AppModel.LibraryRow

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: 0) {
            Button { Haptics.tileTap(); model.openGame(row.id); model.openComebackIfDue(row.id) } label: {
                let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    CoverView(game: row.game, cornerRadius: 6).frame(width: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.game.name.gluingTrailingNumeral).font(PlayscribeFont.headline).lineLimit(stacked ? nil : 2).multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            StatusPill(status: row.status)
                            Text(model.shelfLine(row)).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                    }
                    if !stacked { Spacer(minLength: 0) }
                    if row.unread > 0 { UnreadBadge(count: row.unread) }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tappableFrame()
            .tourAnchor(opening: row.game)
            .gameQuickActions(row.game)
            .background((model.highlight == row.id || model.highlightSet.contains(row.id)) ? PlayscribeRole.action.opacity(0.15) : .clear)
            .squeezePop(id: row.id, isNew: model.highlightSet.contains(row.id))
            GameMenuButton(gameID: row.id)
        }
        .accessibilityElement(children: .contain)
        .task(id: model.highlight) { await clearHighlight() }
    }

    private func clearHighlight() async {
        guard model.highlight == row.id || model.highlightSet.contains(row.id), !model.qaHoldHighlight else { return }
        try? await Task.sleep(for: .seconds(1))
        model.highlight = nil
        model.highlightSet = []
    }
}

struct UnreadBadge: View {
    var count: Int
    var body: some View {
        Text("\(count)")
            .font(PlayscribeFont.caption2.bold())
            .monospacedDigit()
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(PlayscribeRole.action, in: Capsule())
            .foregroundStyle(PlayscribeRole.onAction)
            .accessibilityLabel("\(count) unread")
    }
}

struct GameMenuButton: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    var body: some View {
        Menu { LiveMenuContent(sections: { model.statusMenu(gameID) }) } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(model.game(gameID)?.name ?? "game")")
        .tappableFrame()
    }
}

/// Inner display tile: a fixed-size cover, name, a status dot and the unread count.
/// Library tile (brand library-tiles, approved by Terry 26 Oct): a 3:4 cover with no text under
/// it. Under the cover: the status mark above the date or status, nothing on the art (Iris, #436: art lettering can be anywhere).
/// Long-press opens the game's actions.
struct GameTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var row: AppModel.LibraryRow
    /// nil: fill the column (Closed, 3 across).
    var size: CGFloat?
    /// Closed fills its column, so the cover's width is only known once laid out.
    @State private var measuredWidth: CGFloat = 0
    /// QA probe only (fold audit on): the tile's outer width, to compare with the published id.
    @State private var outerWidth: CGFloat = 0

    /// Reports the cover itself to the fold audit and publishes its width. The measure sits on the
    /// 3:4 cover, inside the column-filling wrapper: measuring the wrapper gave the column's width
    /// (181 pt), not the cover's (J-5 then read 241 pt tall tiles on a 236 pt pitch).
    private func measured(_ cover: some View) -> some View {
        cover.tappableFrame().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measuredWidth = $0 }
    }

    @ViewBuilder private func tileFrame(_ cover: some View) -> some View {
        if let size { measured(cover.frame(width: size, height: (size * 4 / 3).rounded())) }
        else { measured(cover.aspectRatio(3 / 4, contentMode: .fit)).frame(maxWidth: .infinity) }
    }

    var body: some View {
        tile.tourAnchor(opening: row.game)
    }

    private var tile: some View {
        Button { Haptics.tileTap(); model.openGame(row.id); model.openComebackIfDue(row.id) } label: {
            // Height from the width (3:4), so the grid's row height is the tile's (J-5). A tile
            // sized only by its overlays measured ~50 pt in a flow layout and rows overlapped.
            VStack(alignment: .leading, spacing: 4) {
                tileFrame(TileCover(game: row.game))
                    .background((model.highlight == row.id || model.highlightSet.contains(row.id)) ? PlayscribeRole.action.opacity(0.3) : .clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                // Nothing sits on the art: art lettering can be anywhere (a pill hid the MINECRAFT logo, Quinn 38a4d59). The status
                // mark sits above the date or status phrase, in a slot of one fixed height so the dates in a row share a baseline
                // whatever the glyph (check, bookmark, eye). Amber only for an unread update, else the grey of the other dates;
                // the spark and the dot are the non-colour cues. Wraps, never truncates; 11 pt or larger (Iris, #436).
                TileCaption(row: row, width: size)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // capped outside, so the scaled metrics inside are capped too
                    .accessibilityHidden(true)   // the tile's own label already says the date and the status
            }
        }
        .buttonStyle(.plain)
        .squeezePop(id: row.id, isNew: model.highlightSet.contains(row.id))
        .accessibilityElement(children: .ignore)
        // One id per game, so a UI test can address one tile. The cover's own width, which the frame tests measure (the
        // accessibility frame runs 8 pt wider, fold audit J-5), is in the probe value while the fold audit is on.
        .accessibilityIdentifier("tile-\(row.id)")
        .accessibilityLabel(model.tileAccessibilityLabel(row))
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(FoldAuditSwitch.enabled ? "probe id=\(Int((size ?? measuredWidth).rounded())) cover=\(Int(measuredWidth.rounded())) outer=\(Int(outerWidth.rounded()))" : "")
        .onGeometryChange(for: CGFloat.self) { FoldAuditSwitch.enabled ? $0.size.width : 0 } action: { outerWidth = $0 }
        .gameQuickActions(row.game)
    }
}

/// Under a Library tile's cover: the status word (Wishlist, Watching) and the date in plain words (bug-134, Iris). No glyphs: the
/// words carry the meaning, and the circles on the art stay as a second cue. Never breaks inside a word or a date.
struct TileCaption: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var row: AppModel.LibraryRow
    /// The tile's width when it has a fixed one (nil: fills its column).
    var width: CGFloat?

    private var font: Font { (typeSize.isAccessibilitySize ? PlayscribeFont.caption : PlayscribeFont.caption2).weight(.semibold) }

    var body: some View {
        let parts = model.tileCaption(row)
        VStack(alignment: .leading, spacing: 1) {
            // Source on add, AX3 and up: the tile is too narrow for the words, so a still magnifying glass stands in the date's
            // slot (VoiceOver still reads "looking for PS5 updates"). Words at standard sizes through AX2 (Iris, #732).
            if parts.searching, typeSize >= .accessibility3 {
                Image(systemName: "magnifyingglass").padding(.top, 4)
            } else if typeSize.isAccessibilitySize {
                phraseLines(parts)
            } else {
                // A status word that does not fit its column whole is not cut ("Watc…" at AX5): its symbol stands in, in the same grey,
                // hidden from VoiceOver (the tile's label says it). There is no circle on tiles, so dropping it would leave no cue (Iris).
                if let status = parts.status {
                    ViewThatFits(in: .horizontal) {
                        Text(status).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(1).fixedSize(horizontal: true, vertical: true)
                        if let symbol = parts.statusSymbol {
                            Image(systemName: symbol).foregroundStyle(PlayscribeRole.textSecondary).accessibilityHidden(true)
                        }
                    }
                }
                if parts.newUpdate && !parts.newUpdateInline { Self.word(parts.newUpdateText, action: true) }
                dateLine(parts)
            }
        }
        .font(font)
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }

    /// Accessibility sizes (bug-315): the whole caption in one size, the largest at which the mark and every phrase fit on a line. Short
    /// phrases share a line where they fit; a phrase never breaks. Never below xxxLarge (Iris): a tile too narrow for a phrase even there wraps
    /// between whole words, and nothing is cut.
    private func phraseLines(_ p: AppModel.TileCaptionParts) -> some View {
        let lines = p.phraseLines
        return ViewThatFits(in: .horizontal) {
            ForEach(Self.captionSizes(typeSize) + [.xxxLarge], id: \.self) { size in
                VStack(alignment: .leading, spacing: 1) {
                    statusMark(p)
                    ForEach(Array(lines.enumerated()), id: \.offset) {
                        Self.phraseSafe($0.element.phrases)
                            .foregroundStyle($0.element.action ? PlayscribeRole.action : PlayscribeRole.textSecondary)
                    }
                }
                .dynamicTypeSize(size)
            }
            VStack(alignment: .leading, spacing: 1) {
                statusMark(p)
                ForEach(Array(lines.enumerated()), id: \.offset) {
                    Self.phrasesWrapped($0.element.phrases)
                        .foregroundStyle($0.element.action ? PlayscribeRole.action : PlayscribeRole.textSecondary)
                }
            }
            .dynamicTypeSize(.xxxLarge)
        }
    }

    /// Wishlist or Watching: the word, or its symbol where the word does not fit whole.
    @ViewBuilder private func statusMark(_ p: AppModel.TileCaptionParts) -> some View {
        if let status = p.status {
            ViewThatFits(in: .horizontal) {
                Text(status).lineLimit(1).fixedSize(horizontal: true, vertical: true)
                if let symbol = p.statusSymbol { Image(systemName: symbol).accessibilityHidden(true) }
            }
            .foregroundStyle(PlayscribeRole.textSecondary)
            .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Wraps between phrases only, and asks, as its ideal width, for its longest phrase, so ViewThatFits takes it only where each one fits.
    private static func phraseSafe(_ phrases: [String]) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(phrases.enumerated()), id: \.offset) { Text($0.element).lineLimit(1).fixedSize() }
            }
            .frame(height: 0, alignment: .top).clipped().hidden().accessibilityHidden(true)
            Text(phrases.joined(separator: " ")).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The last resort in a tile too narrow for a phrase at xxxLarge: each phrase starts its own line and wraps between its own words, so
    /// two phrases never mix on a line ("Was / expected / Q4 2026", not "Was / expected Q4 / 2026").
    private static func phrasesWrapped(_ phrases: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(phrases.enumerated()), id: \.offset) {
                Text($0.element.replacingOccurrences(of: "\u{00A0}", with: " ")).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func word(_ text: String, action: Bool) -> some View {
        wholeWords(text).foregroundStyle(action ? PlayscribeRole.action : PlayscribeRole.textSecondary)
    }

    /// One line if it fits; else wrapped by whole words onto up to four lines ("Seen on / PC only", "Likely / on PS5", never a word a line
    /// while two words fit one); else the words scaled down a little on one line each; only then a plain wrap. A word is never cut inside
    /// ("updat / e" under a narrow Book tile at AX5, bug-191). mf-08: the old second candidate set every word on its own line.
    private static func wholeWords(_ text: String) -> some View {
        let words = text.split(separator: " ").map(String.init)
        return ViewThatFits(in: .horizontal) {
            Text(text).lineLimit(1).fixedSize(horizontal: true, vertical: true)
            wrapSafe(text, lines: 4)
            VStack(alignment: .leading, spacing: 0) {
                // ViewThatFits judges a candidate by its ideal width, and a scaled Text's ideal width is its unscaled one, so without
                // idealWidth 0 this candidate never "fit" and the plain wrap below split "Updated" as "Update / d" (Quinn, #1145, AX5).
                ForEach(Array(words.enumerated()), id: \.offset) {
                    Text($0.element).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Wraps by words and asks, as its ideal width, only for its longest word, so ViewThatFits takes it only where no word would break by
    /// character. The colour is the caller's.
    private static func wrapSafe(_ text: String, lines: Int) -> some View {
        let words = text.split(separator: " ").map(String.init)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(words.enumerated()), id: \.offset) { Text($0.element).lineLimit(1).fixedSize() }
            }
            .frame(height: 0, alignment: .top).clipped().hidden().accessibilityHidden(true)
            Text(text).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "lead date" on one line; else the lead on its own line above the date; else (a lead that is only context) the date alone.
    /// "New update" is never dropped. A word never breaks: each candidate is one line per piece.
    @ViewBuilder private func dateLine(_ p: AppModel.TileCaptionParts) -> some View {
        let lead = p.newUpdate && p.newUpdateInline ? p.newUpdateText : p.lead
        let action = p.newUpdate && p.newUpdateInline
        let date = p.date
        if p.statusLead, let lead, !date.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Self.word(lead, action: false)
                Text(date).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        } else if let lead, !date.isEmpty {
            ViewThatFits(in: .horizontal) {
                Text("\(Text(lead).foregroundStyle(action ? PlayscribeRole.action : PlayscribeRole.textSecondary)) \(Text(date).foregroundStyle(PlayscribeRole.textSecondary))")
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(lead).foregroundStyle(action ? PlayscribeRole.action : PlayscribeRole.textSecondary).lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    Text(date).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(1).fixedSize(horizontal: true, vertical: true)
                }
                // mf-08: the lead is never dropped ("Released" lost, a bare "14 Dec" left, Jun as Aiko, AX5): its words wrap whole or scale a
                // little, then the date. "New update" must show the same way.
                VStack(alignment: .leading, spacing: 0) {
                    Self.wholeWords(lead).foregroundStyle(action ? PlayscribeRole.action : PlayscribeRole.textSecondary)
                    Self.wholeWords(date).foregroundStyle(PlayscribeRole.textSecondary)
                }
            }
        } else if let lead {
            Self.word(lead, action: action)
        } else {
            // A caption alone ("Can’t get PS5 updates", "Release date TBA") wraps by whole words. At AX5 "updates" was wider than the tile
            // and broke as "update / s" (honestsrc-4 still at 24f241f), so the caption takes the largest size, down to AX1, whose longest
            // word fits the tile on one line.
            ViewThatFits(in: .horizontal) {
                ForEach(Self.captionSizes(typeSize), id: \.self) { size in
                    Self.wordSafe(date, lines: typeSize.isAccessibilitySize ? 4 : 2).dynamicTypeSize(size)
                }
            }
        }
    }

    /// The text sizes a lone caption may take, largest first: the reader's own, then each accessibility size below it down to AX1.
    nonisolated static func captionSizes(_ size: DynamicTypeSize) -> [DynamicTypeSize] {
        let ax: [DynamicTypeSize] = [.accessibility5, .accessibility4, .accessibility3, .accessibility2, .accessibility1]
        guard let i = ax.firstIndex(of: size) else { return [size] }
        return Array(ax[i...])
    }

    /// Text that wraps by words and asks, as its ideal width, only for its longest word: ViewThatFits then takes it only where no word
    /// would break by character.
    private static func wordSafe(_ text: String, lines: Int) -> some View {
        let words = text.split(separator: " ").map(String.init)
        return ZStack(alignment: .topLeading) {
            // Every word on its own line, hidden: as wide as the widest word, never on screen.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(words.enumerated()), id: \.offset) { Text($0.element).lineLimit(1).fixedSize() }
            }
            .frame(height: 0, alignment: .top).clipped().hidden().accessibilityHidden(true)
            Text(text).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The cover: portrait art; else landscape art cropped with the name set in Literata at the top;
/// else the ink plate with the name. 10 pt corners and a faint inner edge.
struct TileCover: View {
    var game: CatalogGame
    var body: some View {
        PlayscribeRole.surface
            .overlay {
                if game.coverAsset != nil || game.coverURL != nil {
                    CoverView(game: game, cornerRadius: 0, maxPixel: 480)
                } else if let art = game.keyArtAsset {
                    Image(art).resizable().scaledToFill()
                        .overlay(alignment: .top) {
                            Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.title3)
                                .multilineTextAlignment(.center).lineLimit(3).padding(8)
                                .frame(maxWidth: .infinity)
                                .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                        }
                } else {
                    CoverView(game: game, cornerRadius: 0, maxPixel: 480)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
            // Art is decorative to VoiceOver: any title drawn in it is also the card's own label (never information only in the art).
            .accessibilityHidden(true)
    }
}

struct StatusCircle: View {
    var status: OwnershipStatus
    var body: some View {
        // Wishlist alone is a solid yellow disc with an ink glyph (Iris, 0.5.1): the one state that needs
        // attention, distinct by glyph, fill and colour. Tick and eye stay translucent with a white glyph.
        if status == .wishlist {
            Image(systemName: Self.symbol(status))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PlayscribeColor.ink950)   // fixed-ground: the yellow disc behind it
                .offset(y: 0.5)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.wishlist))
        } else {
            Image(systemName: Self.symbol(status))
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)   // fixed-ground: the ink label behind it
                .frame(width: 20, height: 20)
                // A label on art, not a control: ink, never glass (Iris, over-art-materials).
                .artLabel(in: Circle())
        }
            // 20 pt so titles on art stay readable; the whole tile remains the 44 pt+ tap target.
    }
    static func symbol(_ s: OwnershipStatus) -> String {
        switch s { case .owned: "checkmark"; case .wishlist: "bookmark.fill"; case .watching: "eye.fill" }
    }
}

extension AppModel {
    enum TileDateKind { case unread, recent, older, none, playsOnPS5, notOnPS5
        /// Marcus, c689dd1a: the tile says what the page says. A likely update is "Likely on PS5 8 Dec", never "Updated 8 Dec"; a newer
        /// press-reported one is "Reported on PS5 19 Aug", never the game's release date.
        case likely, reported
        /// bug-217: no confirmed PS5 update, but the app holds a newer PC-only one: "Out on PC 5 Jun", never just "Released".
        case pcOnly }

    func tileDate(_ row: LibraryRow) -> (kind: TileDateKind, text: String) {
        // Source on add: one secondary line under the title while the feed is being read (found, nothing found and failed show the date).
        if sourceSearches[row.id]?.isSearching == true { return (.none, SourceCopy.searching) }
        // The date follows the sort, so the order explains itself (library-sorts spec): the day added or the release day, with the year.
        if let line = sortDateLine(row) {
            return (row.latest.map { isUnread($0) ? .unread : .none } ?? .none, line)
        }
        if let rep = row.reported { return (.reported, Self.tileDay(rep.ps5Date)) }
        if let r = row.latest {
            let d = r.ps5Date
            if isUnread(r) { return (.unread, Self.tileDay(d)) }
            // bug-217 (Priya's data answers: Stardew Valley read "Updated Feb 2021" over assumed 2024 rows, 82 games like it): the tile
            // never gives an old confirmed date alone while the app holds a newer PC-only or assumed update. It says what the page says.
            if let s = newestPCStory(row.id), s.day > d { return (.pcOnly, (tilePCStory(row.id) ?? s).day.shortDay.replacingOccurrences(of: " ", with: "\u{00A0}")) }
            if r.isLikelyOnPS5 { return (.likely, Self.tileDay(d)) }
            return (d > .now.addingTimeInterval(-7 * 86400) ? .recent : .older, Self.tileDay(d))
        }
        if let s = newestPCStory(row.id), row.game.releaseDate?.isoDay.map({ s.day > $0 }) ?? true { return (.pcOnly, (tilePCStory(row.id) ?? s).day.shortDay.replacingOccurrences(of: " ", with: "\u{00A0}")) }
        if let d = row.game.releaseDate?.isoDay { return (.none, row.game.vagueRelease ?? Self.tileDay(d)) }
        if row.game.notOnPS5Line != nil { return (.notOnPS5, "Not on PS5") }
        if row.game.playsOnPS5AsPS4 { return (.playsOnPS5, "Plays on PS5") }
        return (.none, "TBA")
    }

    /// bug-134: what a tile caption says, in plain words. `status` is Wishlist or Watching (Owned has no mark: it is the default).
    /// `newUpdate` is the unread cue, inline with the date under Recently updated and Name ("New update 10 Dec"), on its own line
    /// above the date under Date added and Release date. `lead` is the date's word (Updated, Released, Expected, Added).
    struct TileCaptionParts: Equatable {
        var status: String?
        /// The symbol that stands in for `status` when the word does not fit whole (large text).
        var statusSymbol: String?
        var newUpdate = false
        var newUpdateInline = false
        var lead: String?
        /// The lead is a PS5 status ("Likely on PS5"), not a verb: it wraps on whole words above its date and is never dropped.
        var statusLead = false
        var date: String
        /// Source on add: the words say Playscribe is looking; from AX3 a magnifying glass stands in for them.
        var searching = false
        var newUpdateText: String { "New\u{00A0}update" }
        /// What the caption says under the status mark at accessibility sizes, in phrases that never break: the "New update" cue, then the
        /// words and their date. The cue is a line of its own, because it alone is amber (bug-315).
        var phraseLines: [(phrases: [String], action: Bool)] {
            var lines: [(phrases: [String], action: Bool)] = newUpdate ? [([newUpdateText], true)] : []
            let lead = newUpdate && newUpdateInline ? nil : lead
            let rest = (lead.map(AppModel.tilePhrases) ?? []) + AppModel.tilePhrases(date)
            if !rest.isEmpty { lines.append((rest, false)) }
            return lines
        }
        /// The words as shown, for tests: "Wishlist / New update 10 Dec".
        var plain: String {
            var lines: [String] = []
            if let status { lines.append(status) }
            if newUpdate && !newUpdateInline { lines.append("New update") }
            let lead = newUpdate && newUpdateInline ? "New update" : lead
            lines.append([lead, date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
            return lines.joined(separator: " / ").replacingOccurrences(of: "\u{00A0}", with: " ")
        }
    }

    /// bug-315: where a tile's words may break at accessibility sizes, every caption with more than one word listed, so none puts a lone
    /// short word on a line ("Reported / on / PS5"). Words inside a phrase are joined by a no-break space. Dates and anything not listed
    /// stay whole.
    static let tilePhraseTable: [String: [String]] = [
        PS5StatusLines.likelyWords: ["Likely", "on PS5"],
        "Reported on PS5": ["Reported", "on PS5"],
        pcOnlyTileLine: ["Seen on", "PC only"],
        announcedTileLine: ["Announced", "only"],
        cantGetCaption: ["Can’t get", "PS5 updates"],
        "Release date TBA": ["Release", "date TBA"],
        "Plays on PS5": ["Plays", "on PS5"],
        SourceCopy.searching: ["Looking for", "PS5 updates…"],
    ]
    static func tilePhrases(_ text: String) -> [String] {
        let plain = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        guard !plain.isEmpty else { return [] }
        return (tilePhraseTable[plain] ?? [plain]).map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
    }

    #if INTERNAL
    /// Every line a Library tile can show, for the `tile-lines` route and the tests: each state, each date form, and the marks above them.
    static var everyTileLine: [TileCaptionParts] {
        func p(_ lead: String?, _ date: String, new: Bool = false, inline: Bool = false, status: OwnershipStatus? = nil) -> TileCaptionParts {
            var c = TileCaptionParts(status: status?.label, statusSymbol: status.map { StatusCircle.symbol($0) }, lead: lead,
                                     date: date.replacingOccurrences(of: " ", with: "\u{00A0}"))
            c.newUpdate = new; c.newUpdateInline = inline
            return c
        }
        let released = CatalogGame.ReleaseWord.released, expected = CatalogGame.ReleaseWord.expected, was = CatalogGame.ReleaseWord.wasExpected
        return [
            p("Reported on PS5", "19 Aug"), p("Reported on PS5", "May 2026"), p(PS5StatusLines.likelyWords, "23 Dec"),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            p(was, "Q4 2026"), p(was, "Nov 2026"), p(was, "2026"),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            p("Updated", "5 Nov"), p("Updated", "May 2026"), p(nil, "16 Dec", new: true, inline: true),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            p(released, "14 Dec"), p(released, "14 Jan 2027"), p(expected, "28 Feb"), p(expected, "Q4 2027"),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            p("Added", "30 Nov 2026"), p(released, "14 Jan 2027", new: true), p(nil, "Release date TBA"),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            p(nil, CatalogGame.addedByYou), p(nil, cantGetCaption), p(pcOnlyTileLine, ""), p(announcedTileLine, ""),
            p(nil, "Plays on PS5"), p(nil, "Not on PS5"), p(pcOnlyTileLine, "", status: .watching), p(was, "Q4 2026", status: .wishlist),   // copy-lint: ok, invented dates on an internal QA route, in the tile's own forms
            TileCaptionParts(date: SourceCopy.searching, searching: true),
        ]
    }
    #endif

    /// bug-234: the visible tile words, 16 characters or fewer so they wrap whole in the narrowest tile at AX5.
    static let pcOnlyTileLine = "Seen on PC only"
    static let announcedTileLine = "Announced only"

    func tileCaption(_ row: LibraryRow) -> TileCaptionParts {
        #if INTERNAL
        if let p = qaTileCaptions[row.id] { return p }
        #endif
        let state = tileDate(row)
        var p = TileCaptionParts(date: state.text)
        if row.status != .owned { p.status = row.status.label; p.statusSymbol = StatusCircle.symbol(row.status) }
        if sourceSearches[row.id]?.isSearching == true { p.status = nil; p.statusSymbol = nil; p.searching = true; return p }
        // bug-165 (Iris): a game Playscribe can't get PS5 updates for says so in place of its date, under every sort.
        if state.kind == .none, cantGetUpdates(row.game) { p.date = Self.cantGetCaption; return p }
        if let line = sortDateLine(row) {
            (p.lead, p.date) = Self.leadAndDate(line)
            p.newUpdate = state.kind == .unread
            return p
        }
        switch state.kind {
        case .unread: p.newUpdate = true; p.newUpdateInline = true
        case .recent, .older: p.lead = "Updated"
        case .likely: p.lead = PS5StatusLines.likelyWords; p.statusLead = true
        case .reported: p.lead = "Reported on PS5"; p.statusLead = true
        case .none:
            if state.text == "TBA" { p.date = row.game.isAddedByYou ? CatalogGame.addedByYou : "Release date TBA" }
            else { p.lead = CatalogGame.ReleaseWord.of(row.game.releaseState()) }
        case .pcOnly:
            // bug-234 (Iris, 26 Dec, on the Book AX5 still): the tile line is short, whole words, no date: "Seen on PC only"
            // ("Announced only" when no platform is named). The full "PC update, 28 July 2026, not confirmed on PS5" is its VoiceOver label.
            if let l = tilePCStory(row.id)?.lead { p.lead = l == "PC update" ? Self.pcOnlyTileLine : Self.announcedTileLine; p.date = "" }
        case .playsOnPS5, .notOnPS5: break
        }
        return p
    }

    /// "Added 3 Nov 2026" or "Released 14 Jan 2027" under the Date added and Release date sorts; nil for the other two (the update date
    /// shows as always) and for a release date that is not known. No-break spaces keep a date whole across a wrap.
    /// A game not out yet reads "Expected 1 Feb 2027", and one with only a year or a quarter says just that, never a day (bug-307).
    static func sortDateLine(_ sort: LibrarySort, addedAt: Date, releaseDate: Date?, precision: DatePrecision? = nil, seenOnPS5: Bool = false,
                             now: Date = .now) -> String? {
        func full(_ d: Date) -> String { d.shortDay.replacingOccurrences(of: " ", with: "\u{00A0}") }
        switch sort {
        case .added: return "Added " + full(addedAt)
        case .released:
            return releaseDate.map {
                CatalogGame.ReleaseWord.of(CatalogGame.releaseState(day: $0, precision: precision, seenOnPS5: seenOnPS5, now: now)) + " "
                    + (CatalogGame.vague($0, precision) ?? full($0))
            }
        case .updated, .name: return nil
        }
    }

    private func sortDateLine(_ row: LibraryRow) -> String? {
        Self.sortDateLine(nav.sort, addedAt: row.addedAt, releaseDate: row.game.releaseDate?.isoDay, precision: row.game.releasePrecision,
                          seenOnPS5: row.game.seenOnPS5 == true)
    }

    /// The line's word and its date: "Was expected" and "Q4 2026", never "Was" and the rest (Iris). A date holds only no-break spaces, so
    /// the last plain space is the one between them.
    static func leadAndDate(_ line: String) -> (lead: String?, date: String) {
        guard let space = line.lastIndex(of: " ") else { return (line, "") }
        return (String(line[..<space]), String(line[line.index(after: space)...]))
    }

    /// Accessibility sizes: the tile shows the date alone ("1 May 2027") under the Date added and Release date sorts. A tile column
    /// is too narrow for the word "Released" at these sizes (Quinn, #793: it broke as "Releas" and "ed"), and the sort button above
    /// already says which date this is; VoiceOver still reads the whole line. The day and month stay together, the year may drop to
    /// the next line, nothing is cut.
    static func sortLineForWrapping(_ text: String) -> String {
        guard text.hasPrefix("Added") || text.hasPrefix("Released") else { return text }
        let words = text.replacingOccurrences(of: "\u{00A0}", with: " ").split(separator: " ").map(String.init)
        guard words.count == 4 else { return text }
        return "\(words[1])\u{00A0}\(words[2]) \(words[3])"
    }

    /// "12 Oct" for the last 180 days, "Jul 2025" before (bug-305: by calendar year, every December update lost its day on 1 January).
    /// A date still to come has its day only within this calendar year, as before. Counted in UTC days, as patch dates are. Joined by
    /// a no-break space so a caption never splits a date across lines at large sizes ("29 / Oct", "Mar / 2027": r060-tile-dates-ax5). It wraps whole, before any word around it.
    static func tileDay(_ d: Date) -> String { tileDay(d, now: .now) }
    /// The same, with today given (tests pin it).
    static func tileDay(_ d: Date, now: Date) -> String {
        let cal = Date.utcCalendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        let day = (days > 0 ? Date.sameUTCYear(d, now) : days >= -180)
            ? d.dayMonth
            : d.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: .gmt).month(.abbreviated).year())
        return day.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// The caption in words, so colour is never the only cue (Iris, #597; bug-134): an unread update is "new update", a read one is "updated".
    static func tileUpdateWords(_ kind: TileDateKind, _ day: String) -> String {
        switch kind {
        case .unread: "new update \(day)"
        default: "updated \(day)"
        }
    }

    /// "Elden Ring, updated Jul 2025, owned".
    /// bug-165 (Iris): the tile caption, and the Add sheet's search row line, for a game Playscribe can't get PS5 updates for.
    static let cantGetCaption = "Can’t get PS5 updates"
    static let cantGetSearchLine = "Can’t get PS5 updates for this game"

    func tileAccessibilityLabel(_ row: LibraryRow) -> String {
        let state = tileDate(row)
        if sourceSearches[row.id]?.isSearching == true { return "\(row.game.name), looking for PS5 updates, \(row.status.label.lowercased())" }
        if state.kind == .none, cantGetUpdates(row.game) { return "\(row.game.name), can’t get PS5 updates, \(row.status.label.lowercased())" }
        // Under Date added and Release date the caption is that date, so VoiceOver says it (and the new-update cue the spark carries).
        if let line = sortDateLine(row) {
            let words = line.prefix(1).lowercased() + line.dropFirst()
            return "\(row.game.name), \(words), \(row.status.label.lowercased())" + (state.kind == .unread ? ", new update" : "")
        }
        let when: String
        switch state.kind {
        case .unread, .recent, .older:
            when = Self.tileUpdateWords(state.kind, state.text)
                // bug-169 (Iris): no new visible text on the tile; VoiceOver hears it after the New update chip.
                + (state.kind == .unread && notesUnreadable(row.id) ? ", \(HonestMiss.spokenUnreadable)" : "")
        case .likely, .reported:
            when = (state.kind == .likely ? "likely on PS5 " : "reported on PS5 ") + state.text
        case .pcOnly:
            // Ezra: VoiceOver gets the month in full, as the update row's spoken date does ("5 June 2026"), never "Jun".
            let story = tilePCStory(row.id)
            let lead = story?.lead ?? "PC update"
            let said = story?.day.spokenDay ?? state.text
            return "\(row.game.name), \(lead), \(said), not confirmed on PS5, \(row.status.label.lowercased())"
        case .notOnPS5: return "\(row.game.name), not on PS5, \(row.status.label.lowercased())"
        case .playsOnPS5: return "\(row.game.name), plays on PS5 as the PS4 version, \(row.status.label.lowercased())"
        case .none:
            // The pill is the short form; VoiceOver gets the full words (Iris, 6589abf).
            if state.text == "TBA" { when = row.game.isAddedByYou ? "added by you" : "release date to be announced" }
            else { when = "\(CatalogGame.ReleaseWord.of(row.game.releaseState()).lowercased()) \(state.text)" }
        }
        return "\(row.game.name), \(when), \(row.status.label.lowercased())"
    }
}

/// B-4: the game with the most recent unread On PS5 release, first in the grid, with key art.
/// D-12: PS5-style square tile. Until square art exists, the portrait cover fits over a blurred
/// fill of itself.
struct SquareCover: View {
    var game: CatalogGame
    var size: CGFloat
    @State private var art: TileArtLoader.Loaded?

    var body: some View {
        let tileArt = game.tileArt
        ZStack {
            if let art {
                // Key art: a square crop centred on the salient region; a square cover as is.
                let scale = size / min(art.image.size.width, art.image.size.height)
                let width = art.image.size.width * scale
                let offset = min(0, max(size - width, size / 2 - art.centreX * width))
                Image(uiImage: art.image).resizable().interpolation(.high)
                    .frame(width: width, height: art.image.size.height * scale)
                    .offset(x: offset + (width - size) / 2)
            } else {
                CoverView(game: game, cornerRadius: 0)
                    .frame(width: size)
                    .blur(radius: 18)
                    .overlay(Color.black.opacity(0.35))
                    .accessibilityHidden(true)
                CoverView(game: game, cornerRadius: 4)
                    .frame(height: size - 12)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .accessibilityElement()
        .accessibilityLabel("\(game.name) cover")
        .accessibilityAddTraits(.isImage)
        .task(id: tileArt) {
            switch tileArt {
            case .square(let url)?: art = await TileArtLoader.shared.load(url, salient: false)
            case .keyArt(let url)?: art = await TileArtLoader.shared.load(url, salient: true)
            case nil: art = nil
            }
        }
    }
}



/// The open-flat banner: the featured game's art with the wordmark, so it reads as the app.

/// N-1: asked in context once a game is in the library. "Turn on" opens the system prompt (or iOS Settings if
/// notifications were denied); "Not now" or a swipe rests the card for a week.
struct NotificationInviteCard: View {
    @Environment(AppModel.self) private var model
    var gameName: String?
    /// The early offer's bottom inset: title and both buttons, no body line (Iris, alerts-offer spec).
    var compact = false
    /// Tabletop at accessibility sizes: the card that leads the lower half (bug-341). Type stops at AX2 and the buttons share a row if they fit.
    var leads = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var stretches: Bool { typeSize.isAccessibilitySize && !leads }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func snooze() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth) { model.snoozeNotificationCard() }
    }

    private var denied: Bool { NotificationService.shared.authorization == .denied }

    /// The card's body line, shown under the heading and read by VoiceOver as part of it.
    private var bodyText: String {
        denied
            ? "Turn on alerts in Settings and \(Brand.name) will tell you when " + (gameName.map { "\($0) and your other games" } ?? "your games") + " update on PS5."  // copy-lint: ok, conditional on the person turning notifications on, which is true
            : AlertsOfferCopy.body
    }

    var body: some View {
        if compact && !typeSize.isAccessibilitySize { compactBody } else { fullBody }
    }

    /// The early offer at standard text: the title on one line, both buttons in a row beside it where they fit, else under it.
    private var compactBody: some View {
        let headline = denied ? "Alerts are off" : AlertsOfferCopy.headline
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(headline).font(PlayscribeFont.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 8) {
                // Two lines, whole words: in Tabletop the rail narrows the card and one line cut it to "…patch d…" (#816).
                Text(headline).font(PlayscribeFont.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true) // wholeword-ok: our own two short lines, no feed text
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 12) { buttons }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gesture(SideSwipe { snooze() })
        .accessibilityAction(named: "Not now") { snooze() }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
    }

    private var fullBody: some View {
        HStack(alignment: .top, spacing: 12) {
            // bug-276 (Iris): at accessibility sizes the bell goes, as on the hourly-checks card, so the words get the whole width.
            if !compact && !typeSize.isAccessibilitySize { Image(systemName: "bell.badge").font(PlayscribeFont.title2).foregroundStyle(PlayscribeRole.action) }
            VStack(alignment: .leading, spacing: 8) {
                // The in-list card scrolls, so its heading takes every line it needs (bug-276; r060's cap of 4 cut it to "…your games…").
                // The pinned offer keeps 3 lines, which hold the whole heading at its AX3 limit.
                Group {
                    let headline = denied ? "Alerts are off" : AlertsOfferCopy.headline
                    if typeSize.isAccessibilitySize { WholeWordText(text: headline, font: PlayscribeFont.headline, lines: compact ? 3 : 12, color: nil) }
                    else { Text(headline).font(PlayscribeFont.headline).fixedSize(horizontal: false, vertical: true) }
                }
                    // The body is dropped from view at AX sizes, never from VoiceOver (Iris): the heading reads it, and the body
                    // text below is hidden from VoiceOver so it is not read twice. On its own, under the card's swipe and "Not now"
                    // action, the system audit took the 18 pt line for a control too small to hit (#588, Mac 75e96041 Tabletop).
                    .accessibilityLabel((denied ? "Alerts are off. " : AlertsOfferCopy.headline + ". ") + bodyText)
                    .accessibilityAddTraits(.isHeader)
                // At the largest sizes the ask card keeps its title and buttons only; denied keeps one short line.
                if !typeSize.isAccessibilitySize && !compact {
                    Text(bodyText)
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                } else if denied {
                    Text("Turn on alerts in Settings.")
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
                // Accessibility sizes stack the buttons outright: ViewThatFits let a label squeeze to "Turn on al…" (AX3, Closed).
                if stretches {
                    VStack(alignment: .leading, spacing: 12) { buttons }.padding(.top, 6)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { buttons }
                        VStack(alignment: .leading, spacing: 8) { buttons }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        // bug-264: the card always takes the height its words need. Offered less, `hitTarget()` (a 44 pt minimum) let both buttons shrink to
        // 44 pt while their labels drew at full size, over the heading and each other (Book, largest text; measured in TappableOverlapTests).
        .fixedSize(horizontal: false, vertical: true)
        // The early offer is a pinned inset, so it keeps to AX3 text: at AX5 the title and two stacked buttons were taller than
        // Tabletop's lower half and ran off the bottom (#816). The in-list card scrolls and keeps AX5.
        .dynamicTypeSize(...(leads ? DynamicTypeSize.accessibility2 : compact ? DynamicTypeSize.accessibility3 : DynamicTypeSize.accessibility5))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        // A sideways swipe dismisses it; a vertical drag that starts on the card scrolls the page (SideSwipe, #635).
        .gesture(SideSwipe { snooze() })
        .accessibilityAction(named: "Not now") { snooze() }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .leading)))
    }

    @ViewBuilder private var buttons: some View {
        Button {
            if denied {
                snooze()
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } else {
                model.alertsAnsweredThisSession = true
                model.alertsPromptUp = true
                Task {
                    if !(await NotificationService.shared.requestAuthorization()) { snooze() }
                    model.alertsPromptUp = false
                }
            }
        } label: {
            Text(denied ? "Open Settings" : "Turn on alerts").multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: stretches ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
        .foregroundStyle(PlayscribeRole.onAction)
        .hitTarget()
        .tappableFrame()
        Button { snooze() } label: {
            Text("Not now").multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: stretches ? .infinity : nil)
        }
            .buttonStyle(.bordered).buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 14) : .capsule)
            .controlBorder(.outlinedButton, in: RoundedRectangle(cornerRadius: typeSize.isAccessibilitySize ? 14 : 999, style: .continuous))
            .hitTarget()
            .tappableFrame()
    }
}

/// Open landscape sidebar (G-1).

/// D-12, side by side: the Continue tile, two tiles wide, with key art and the new chapter.
struct ContinueTile: View {
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    var release: Release
    var size: CGFloat

    var body: some View {
        let fresh = model.isUnread(release)
        Button { model.openGame(game.id, chapter: .updates, releaseID: release.id); model.openComebackIfDue(game.id) } label: {
            // A fixed-size clear base with the art as an overlay: the art is proposed exactly the
            // card's size and cannot widen the label (it once reported x -97.7, width 461).
            Color.clear
                .frame(width: size * 2 + 10, height: (size * 4 / 3).rounded())
                .overlay { ArtView(asset: game.keyArtAsset, game: game) }
                .clipped()
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fresh ? (model.freshLabel(release) ?? FreshCopy.newUpdate).uppercased() : "CONTINUE").font(PlayscribeFont.caption2).tracking(1).foregroundStyle(PlayscribeRole.action)
                        Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.subheadline.weight(.semibold)).lineLimit(2)
                        Text(versionsTogether: release.displayName).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    .padding(10)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The accessibility element is the card-sized container, not the button's label content.
        .frame(width: size * 2 + 10, height: (size * 4 / 3).rounded())
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("continueHero")
        .accessibilityLabel(fresh ? "\(model.freshLabel(release) ?? FreshCopy.newUpdate), \(release.displayName), \(game.name)" : "Continue, \(release.displayName), \(game.name)")
        .accessibilityAddTraits(.isButton)
        .tappableFrame()
    }
}

/// Lays children left to right, wrapping, each at its own size.
struct FlowLayout: Layout {
    var spacing: CGFloat = 14
    /// Points of slack when deciding whether an item still fits the row (see `place`).
    static let slack: CGFloat = 1
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in place(bounds.width, subviews).points.enumerated() {
            let size = subviews[i].sizeThatFits(Self.fit(bounds.width))
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(size))
        }
    }
    /// An item is never offered more than the row: a long label wraps inside it rather than widening the whole
    /// layout past the screen (which clipped the page at the left edge at AX3).
    private static func fit(_ width: CGFloat) -> ProposedViewSize { ProposedViewSize(width: width.isFinite ? width : nil, height: nil) }

    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        Self.arrange(subviews.map { $0.sizeThatFits(Self.fit(width)) }, in: width, spacing: spacing)
    }

    /// The flow itself, on plain sizes, so it can be tested without a view (FlowLayoutSlackTests).
    static func arrange(_ sizes: [CGSize], in width: CGFloat, spacing: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in sizes {
            // bug-260 (Terry, build 33: trailer rows drawn over a third genre row): the width this layout reports is its widest row, and a
            // parent hands that same width back at placement, rounded to a pixel. A row that filled it exactly then wrapped at placement
            // (e.g. 227.0 pt against 226.7 pt), adding a row the height never counted. A point of slack makes both passes agree.
            if x > 0 && x + s.width > width + slack { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); maxX = max(maxX, x - spacing)
        }
        return (points, CGSize(width: maxX, height: y + row))
    }
}

/// A newly added game squeeze-pops into the library (handoff/0.5.0-scan-haptics.md, Add pop):
/// 0.6 scale and clear, spring to size, opacity easeOut 0.15 s, 70 ms stagger capped at 8 tiles,
/// a 3 pt ember ring that fades in 0.3 s, one light impact. Reduce Motion: a 0.2 s fade only.
private struct SqueezePop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    var id: String
    @State private var settled: Bool
    @State private var ring: Bool

    init(id: String, isNew: Bool) { self.id = id; _settled = State(initialValue: !isNew); _ring = State(initialValue: false) }

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PlayscribeRole.action, lineWidth: 3)
                        .opacity(ring ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .scaleEffect(reduceMotion || settled ? 1 : 0.6)
            .opacity(settled ? 1 : 0)
            .onAppear {
                guard !settled else { return }
                let i = min(model.addedOrder.firstIndex(of: id) ?? 0, 7)
                let delay = Double(i) * 0.07
                if reduceMotion {
                    withAnimation(.easeInOut(duration: 0.2).delay(delay)) { settled = true }
                    return
                }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.58).delay(delay)) { settled = true }
                ring = true
                withAnimation(.easeOut(duration: 0.3).delay(delay + 0.05)) { ring = false }
                if i < 4 {
                    Task {
                        try? await Task.sleep(for: .seconds(delay + 0.12))
                        Haptics.pop(first: i == 0)
                    }
                }
            }
    }
}

extension View {
    func squeezePop(id: String, isNew: Bool) -> some View { modifier(SqueezePop(id: id, isNew: isNew)) }
}


extension View {
    /// Out of the layout but still in the tree: zero height, no taps, hidden from VoiceOver, and the stack spacing it would add is
    /// taken back. Used where removing a view would change the tree under the focused search field and drop the keyboard.
    func stepsAside(_ aside: Bool) -> some View {
        // Aside, the children are dropped from the accessibility tree outright and the wrapper is hidden too: hiding alone left two deck
        // cards in the tree (Mac 7561ac3, SearchAsideTests). Shown, .contain only groups the children and exposes nothing new.
        self.accessibilityElement(children: aside ? .ignore : .contain)
            .frame(height: aside ? 0 : nil, alignment: .top)
            .clipped()
            .opacity(aside ? 0 : 1)
            .allowsHitTesting(!aside)
            .accessibilityHidden(aside)
            .padding(.bottom, aside ? -14 : 0)
    }
}

/// A scroll view's top edge once it is scrolled: a hairline, an opaque band one text line tall, then a fade over one line, so a
/// line the edge cuts is wholly covered and the next reads through the fade. Each part capped at 15% of the visible height, so
/// at least four lines read clear at AX5. Same treatment as the "What is sent" sheet (N-9).
struct ScrolledTopEdge: ViewModifier {
    var active: Bool
    var ink: Color
    /// A fixed fade at every text size and no opaque band (R-7's 26 pt): the Open portrait edge (bug-open-library-top-edge-slice, Iris:
    /// the scaled band hid 90 to 100 pt of the page at AX5). Nil keeps the scaled band and fade of Tabletop and the sheets.
    var fixedFade: CGFloat? = nil
    @ScaledMetric(relativeTo: .body) private var edgeBand: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var edgeFade: CGFloat = 24
    @State private var scrolled = false
    @State private var visibleHeight: CGFloat = 0

    private var heights: (band: CGFloat, fade: CGFloat) {
        if let fixedFade { return (0, fixedFade) }
        guard visibleHeight > 0 else { return (edgeBand, edgeFade) }
        let k = min(1, visibleHeight * 0.15 / (edgeBand + edgeFade))
        return (edgeBand * k, edgeFade * k)
    }

    func body(content: Content) -> some View {
        if active {
            content
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, now in scrolled = now }
                .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.height } action: { _, h in visibleHeight = h }
                .overlay(alignment: .top) {
                    if scrolled {
                        VStack(spacing: 0) {
                            Rectangle().fill(PlayscribeRole.textSecondary.opacity(0.25)).frame(height: 0.5).background(ink)
                            if heights.band > 0 { ink.frame(height: heights.band) }
                            LinearGradient(stops: [.init(color: ink, location: 0), .init(color: ink.opacity(0.85), location: 0.35),
                                                   .init(color: ink.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                                .frame(height: heights.fade)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }
}

/// The Library's quiet status line (E-1, E-2), in a view of its own so only it reads `feedStatus`: every refresh moves that
/// through Refreshing and back, which re-ran the whole shelf (bug-library-redraw-on-feed-refresh: 8 runs in 20 swipes).
private struct FeedStatusLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let line = model.feedStatusLine {
            HStack {
                Text(line).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityLabel(model.feedStatusLineSpoken ?? line)
                if case .failed = model.feedStatus {
                    Button { Task { await model.retryCheck() } } label: { Text("Retry").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.font(PlayscribeFont.footnote)
                }
            }
        }
    }
}

#if INTERNAL
/// QA only: body runs of the Library shelf since launch (bug-library-redraw-on-feed-refresh). Never observed, so counting
/// never causes a run.
@MainActor enum QABodyCount {
    static var library = 0
    /// The second redraw attempt measures first (Mac at 0105a92a: 55 runs with refreshes, 13 from scrolling alone in Closed):
    /// which AppModel fields changed between one body run and the next, counted by name. Read through Mirror, which bypasses
    /// Observation, so measuring adds no dependency. "(no model change)" is a run the model did not cause (environment, state).
    static var why: [String: Int] = [:]
    static let whyEnabled = AppModel.isQALaunch && UserDefaults.standard.bool(forKey: "qaBodyWhy")
    private static var last: [String: Int] = [:]
    static func attribute(_ model: AppModel) {
        var now: [String: Int] = [:]
        func walk(_ value: Any, _ prefix: String, depth: Int) {
            for c in Mirror(reflecting: value).children {
                guard let raw = c.label, !raw.contains("observationRegistrar") else { continue }
                let name = prefix + raw.trimmingCharacters(in: CharacterSet(charactersIn: "_$"))
                if depth > 0, name.hasSuffix("data") || name.hasSuffix("nav") { walk(c.value, name + ".", depth: depth - 1) }
                now[name] = String(describing: c.value).hashValue
            }
        }
        walk(model, "", depth: 2)
        if !last.isEmpty {
            var changed = now.filter { last[$0.key] != nil && last[$0.key] != $0.value }.map(\.key)
            if changed.isEmpty { changed = ["(no model change)"] }
            for k in changed { why[k, default: 0] += 1 }
        }
        last = now
    }
    static var whyLine: String { why.sorted { $0.value > $1.value }.map { "\($0.key)=\($0.value)" }.joined(separator: " ") }
}
#endif

/// The ground of a single-select chip, shared by the Library's filter chips and its Playing/Upcoming chips: the fill, plus a
/// 1.5 pt action-colour outline on the selected one, so selection never rests on a 1.14:1 fill difference (Iris, #645).
struct SelectableChipGround: ViewModifier {
    var on: Bool
    /// The words can take several lines: the ends stay as round as one line's, so they never crowd the first and last words (bug-283).
    var wraps = false
    /// About half the height of one line at the largest size; a shorter button is a capsule as before.
    static let wrappedRadius: CGFloat = 38

    @ViewBuilder func body(content: Content) -> some View {
        if wraps { ground(content, RoundedRectangle(cornerRadius: Self.wrappedRadius, style: .continuous)) } else { ground(content, Capsule()) }
    }

    private func ground(_ content: Content, _ shape: some InsettableShape) -> some View {
        content
            .background(on ? PlayscribeRole.selectedChipFill : PlayscribeRole.chipFill, in: shape)
            .overlay { if on { shape.strokeBorder(PlayscribeRole.action, lineWidth: 1.5) } }
    }
}

/// Names the Library's scroll content so a view in it can read where it sits from the content's top, which a scroll does not change.
enum LibraryScroll {
    static let contentSpace = "libraryContent"
}


/// The first alerts offer (s-notes-offer-alerts-early, Iris): the N-1 card as a bottom inset of the Library, in view at any scroll
/// position and in every pose. Closed and Open: full width above the bar. Book: under the Library page only, clear of the hinge band by `DuoContext.hingeGap`.
/// Tabletop: it rides the lower half's bottom, below the fold (G-4).
private struct EarlyAlertsOffer: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.railWidth) private var railWidth

    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if model.showsEarlyAlertsOffer
                && !LibraryShelf.earlyOfferInPage(pose: duo.pose, accessibilitySize: typeSize.isAccessibilitySize) {
                EarlyOfferCard(inPage: false)
            }
        }
    }
}

/// The first alerts offer's card: pinned as the Library's bottom inset, or (Tabletop at accessibility sizes, bug-135, bug-341) first in the lower half.
struct EarlyOfferCard: View {
    @Environment(AppModel.self) private var model
    @State private var pinID = UUID()
    @Environment(\.duo) private var duo
    @Environment(\.railWidth) private var railWidth
    var inPage: Bool

    var body: some View {
        let pageWidth: CGFloat? = duo.pose == .book ? duo.division.map { max(0, $0.minX - DuoContext.hingeGap) } : nil
        if inPage {
            NotificationInviteCard(gameName: nil, compact: true, leads: true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Alerts offer")
                .accessibilityIdentifier("alertsOffer")
        } else {
            NotificationInviteCard(gameName: nil, compact: true)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 16).padding(.trailing, pageWidth == nil ? 16 + railWidth : 0).padding(.top, 8).padding(.bottom, 8)
                .frame(maxWidth: pageWidth ?? .infinity, alignment: .leading)
                .background(PlayscribeRole.bg.ignoresSafeArea(edges: .bottom))
                // A line the card cuts off above it fades out instead of being sliced (Iris, Closed AX5).
                .overlay(alignment: .top) {
                    LinearGradient(colors: [PlayscribeRole.bg.opacity(0), PlayscribeRole.bg], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20).offset(y: -20).allowsHitTesting(false)
                }
                // bug-158 (Iris, A): the pill lifts to sit above this card while it shows, so its buttons never sit under the pill.
                // Tagged with this card's id: on a pose change the old card's onDisappear can run after the new card has
                // reported, so it clears the frame only if it is still its own (Tabletop still, 5c7041c).
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.pinnedCard = (pinID, $0) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Alerts offer")
                .accessibilityIdentifier("alertsOffer")
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.earlyOfferHeight = $0 }
                // The height too: cleared by a card already replaced, it read 0 in Book after an unfold and the right page was cut (bug-341).
                .onDisappear { if model.pinnedCard?.id == pinID { model.pinnedCard = nil; model.earlyOfferHeight = 0 } }
        }
    }
}

/// Book's Library is one scroll view under two pages, and the alerts offer, the pill and the toasts sit on the left page only. Their cream and
/// fade ran across both, so the right page lost the foot of its card and the tops of its tiles (Iris, Book at the largest text). Here each
/// page has a bottom edge of its own: the left one above whatever sits on it, the right one at the bottom of the screen. The scroll view
/// keeps its size, and the room the messages take is added to the end of its scroll.
struct BookPagesBottom: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var active: Bool
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        let pad = active ? MessageClearance.pad(page: frame, message: model.messageFrame) : 0
        content
            .safeAreaPadding(.bottom, pad)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .overlay {
                if active, let fold = duo.division {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: max(0, fold.midX - frame.minX)).fadesAtBottomEdge().offset(y: -pad)
                        // This frame ends above the pinned offer; the right page runs on to the bottom of the screen.
                        Color.clear.fadesAtBottomEdge().offset(y: model.earlyOfferHeight)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .transaction(value: pad) { $0.animation = nil }
    }
}

extension View {
    func earlyAlertsOffer() -> some View { modifier(EarlyAlertsOffer()) }
}

/// Where a scroll that ends inside the cover's range comes to rest: the cover (0) or the Library (`coverEnd`), whichever is nearer.
/// A target past the cover is left alone, and a target that was never inside it never moves. `coverEnd` 0 turns it off.
struct CoverSettle: ScrollTargetBehavior {
    var coverEnd: CGFloat
    /// The offset a scroll aimed at `y` comes to rest at.
    static func rest(_ y: CGFloat, coverEnd: CGFloat) -> CGFloat {
        guard coverEnd > 0, y > 0, y < coverEnd else { return y }
        return y < coverEnd / 2 ? 0 : coverEnd
    }
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = Self.rest(target.rect.minY, coverEnd: coverEnd)
    }
}

/// bug-120 (Iris, option A): the quick-actions tip as one line of secondary text under the Library tiles. No card, no fill,
/// nothing tappable (G-4 holds if the tiles ever sit on a Tabletop stage). Wraps on whole words and never truncates. VoiceOver
/// reads it as plain text in reading order, with no traits or hint.
struct PressTipLine: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "hand.tap").accessibilityHidden(true)
            Text(AppModel.pressTipText).fixedSize(horizontal: false, vertical: true)
        }
        .font(PlayscribeFont.subheadline)
        .foregroundStyle(PlayscribeRole.textSecondary)
        // 12 pt above and below: the stack around it already spaces 14 pt.
        .padding(.vertical, -2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .namedFrame("pressTip")
    }
}
