import SwiftUI

/// Library "Upcoming" (0.5.0 item 14, PR 1): games not out yet. Watching a game files it as
/// Wishlist (a game added as Watching shows here too), so the existing status, menu and game page all apply; it moves to Playing on release day.
enum LibraryTab: String, CaseIterable, Identifiable {
    case playing, upcoming
    var id: String { rawValue }
    var label: String { self == .playing ? "Playing" : "Upcoming" }
}

extension CatalogGame {
    /// Where a vague date ranks on a day it shares with others: a year or quarter is stored as the period's last day, so "Q4 2026" and
    /// "2026" are both 31 Dec. The narrower promise comes first (day, month, quarter, year, early access, no date).
    private var datePrecisionRank: Int {
        if releaseDate == nil { return 5 }   // undated: after every dated precision, whatever its precision field says
        return switch releasePrecision ?? .day { case .day: 0; case .month: 1; case .quarter: 2; case .year: 3; case .tbd: 5 }
    }

    /// Upcoming order: soonest first, then the narrower date ("Q4 2026" before "2026", bug-259), then by name, then by id, so games that share a date keep one order from launch to
    /// launch whatever order the library, the index or the feed shards hand them over in (bug-upcoming-same-date-order).
    static func upcomingOrder(_ a: CatalogGame, _ b: CatalogGame) -> Bool {
        // Early access reads "Early access" in place of a date, so it ranks with the undated ones, last (bug-259).
        let da = a.earlyAccess == true ? Date.distantFuture : (a.releaseDate?.isoDay ?? Date.distantFuture)
        let db = b.earlyAccess == true ? Date.distantFuture : (b.releaseDate?.isoDay ?? Date.distantFuture)
        if da != db { return da < db }
        let (ra, rb) = (a.earlyAccess == true ? 4 : a.datePrecisionRank, b.earlyAccess == true ? 4 : b.datePrecisionRank)   // early access (4), then undated (5)
        if ra != rb { return ra < rb }
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id < b.id
        }
    }
}

extension AppModel {
    /// Watched games first (soonest first), then the catalogue's unreleased PS5 games.
    var upcomingWatched: [CatalogGame] {
        data.collection.compactMap { c -> CatalogGame? in
            guard c.status == .wishlist || c.status == .watching, let g = game(c.gameID), g.isOnUpcomingList || g.releasePrecision == .tbd || g.releaseState() == .periodPassed else { return nil }
            return g
        }.sorted {
            // bug-308: a game whose period only ended comes after the ones still ahead, so it never fronts them on the stage.
            let (a, b) = ($0.releaseState() == .periodPassed, $1.releaseState() == .periodPassed)
            return a != b ? b : CatalogGame.upcomingOrder($0, $1)
        }
    }

    var upcomingMore: [CatalogGame] {
        let inLibrary = Set(data.collection.compactMap { game($0.gameID)?.igdbID })
        let source = UpcomingStore.shared.games.isEmpty ? Self.catalogueUpcoming : UpcomingStore.shared.games
        // A stored game that has since come out (a list fetched yesterday) leaves the Upcoming tab; one out today still shows, as "Out today".
        return source.filter { g in (g.igdbID.map { !inLibrary.contains($0) } ?? true) && g.releaseState() != .out && g.releaseState() != .periodPassed }
    }

    @MainActor private static let catalogueUpcoming: [CatalogGame] = {
        let index = PS5Index.shared
        return index.entries.map { index.game($0) }.filter(\.isOnUpcomingList)
            .sorted { CatalogGame.upcomingOrder($0, $1) }
            .prefix(60).map { $0 }
    }()
}

struct LibraryTabPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Accessibility sizes swap the segmented control for two single-select chips: the system control keeps near-standard
    /// text at AX5 while everything round it is huge (bug-playing-upcoming-switch-ax5-small, Nadia).
    static func usesChips(_ size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    var body: some View {
        @Bindable var model = model
        Group {
            if Self.usesChips(typeSize) {
                chips
            } else {
                Picker("Library", selection: $model.libraryTab) {
                    ForEach(LibraryTab.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("libraryTabPicker")
            }
        }
        // Book: exactly the left page wide, so the control never crosses the fold (AX3, 7fe84f4).
        .frame(width: duo.pose == .book ? duo.division.map { max(0, $0.minX - 24 - 16) } : nil, alignment: .leading)
        // Never wider than LibraryControl.maxWidth, leading: in Open landscape it stretched to about 1750 px (Iris).
        .frame(maxWidth: LibraryControl.maxWidth, alignment: .leading)
        .tappableFrame()
    }

    /// Side by side, each half the width, when both labels fit whole on one line; else stacked full width. Never cut.
    private var chips: some View {
        // The id and the container sit on each branch, inside ViewThatFits: on the ViewThatFits itself they never reached the
        // tree (cloud run 45548323603: "the switch keeps its id" failed; the tree showed a bare Group "Library").
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { ForEach(LibraryTab.allCases) { chip($0, oneLine: true) } }
                .modifier(SwitchContainer())
            VStack(spacing: 8) { ForEach(LibraryTab.allCases) { chip($0, oneLine: false) } }
                .modifier(SwitchContainer())
        }
    }

    private struct SwitchContainer: ViewModifier {
        func body(content: Content) -> some View {
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Library")
                .accessibilityIdentifier("libraryTabPicker")
        }
    }

    /// The filter-chip look (FilterBar): selection is the fill, the weight and the selected trait, never colour alone.
    private func chip(_ tab: LibraryTab, oneLine: Bool) -> some View {
        let on = model.libraryTab == tab
        return Button { model.libraryTab = tab } label: {
            Text(tab.label)
                .font(PlayscribeFont.subheadline.weight(on ? .semibold : .regular))
                .lineLimit(oneLine ? 1 : 2)
                .fixedSize(horizontal: oneLine, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .modifier(SelectableChipGround(on: on))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("libraryTab-\(tab.rawValue)")
    }
}

/// The Library's Playing/Upcoming control and search field stop at this width, leading-aligned, on wide screens (Iris:
/// both stretched to about 1750 px in Open landscape). Closed portrait (466 pt) and a Book page are narrower already.
enum LibraryControl {
    static let maxWidth: CGFloat = 520
}

struct UpcomingView: View {
    @Environment(AppModel.self) private var model
    /// The grid area's width, from the container the way the Library's own grid takes it (flatFit): never measured off this view's
    /// own content, which latched at a wider transient and pushed the page past the left edge at std in Open (bug-095).
    private var width: CGFloat { max(0, duo.size.width - railWidth - 32) }
    @Environment(\.duo) private var duo
    @Environment(\.railWidth) private var railWidth
    @Environment(\.dynamicTypeSize) private var typeSize

    /// AX3 and larger: one-column list rows instead of the #287 columns (Iris's option b). Fixed by size category, never measured per tile.
    static func usesRows(_ size: DynamicTypeSize) -> Bool { size >= .accessibility3 }

    /// Book: how many of `n` tiles go on the left page, in proportion to each page's column count
    /// (the same split the Library uses), so the rest flow onto the right page and none crosses the fold.
    static func leftCount(of n: Int, leftColumns: Int, rightColumns: Int) -> Int {
        min(n, Int((Double(n) * Double(leftColumns) / Double(leftColumns + rightColumns)).rounded(.up)))
    }

    /// The Library's tile metric (Iris, #287): 120-168 pt tiles, 16 pt gaps, at least 3 columns; a short row sits left-aligned.
    static let gap = LibraryShelf.tileGap
    static func fit(width: CGFloat) -> (count: Int, size: CGFloat) { LibraryShelf.pageFit(width: width) }

    /// Book: both pages keep their own column count, but share one tile size, the smaller of the two, so a
    /// tile never changes size across the fold (Iris, #287). The narrower page's fit is the one that always fits both.
    static func bookFits(leftWidth: CGFloat, rightWidth: CGFloat) -> (left: (count: Int, size: CGFloat), right: (count: Int, size: CGFloat)) {
        var l = fit(width: leftWidth), r = fit(width: rightWidth)
        let size = min(l.size, r.size)
        l.size = size; r.size = size
        return (l, r)
    }

    /// One section: its header (24 pt above, 12 pt below) and tiles. In Book each page gets its own
    /// columns, so the fold falls in the gap between two grids and never through a tile or a header (G-4);
    /// a section that spills onto the right page continues under "<title>, continued" (Iris). Closed stays 3 across.
    private func header(_ title: String, spoken: String?) -> some View {
        Text(title).font(PlayscribeFont.headline).accessibilityAddTraits(.isHeader)
            .accessibilityLabel(spoken ?? title)
            .padding(.top, 10)   // 24 pt above with the stack's 14 pt spacing
    }

    private func page(_ list: [CatalogGame], _ fit: (count: Int, size: CGFloat), watching: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(fit.size), spacing: Self.gap, alignment: .top), count: fit.count),
                  alignment: .leading, spacing: 14) { ForEach(list) { tile($0, watching: watching) } }
    }

    /// Open and Tabletop: a short section is only as wide as its tiles, so the next section can sit beside it
    /// instead of leaving the rest of the row empty (Terry, 6 Nov). Longer sections still fill the row.
    static func blockColumns(games: Int, available: Int) -> Int { max(1, min(games, available)) }

    @ViewBuilder private func section(_ title: String, count: Int? = nil, games: [CatalogGame], watching: Bool, packed: Bool = false) -> some View {
        let spoken = count.map { "\(title), \($0) game\($0 == 1 ? "" : "s")" } ?? title
        if Self.usesRows(typeSize) {
            if duo.pose == .book, let fold = duo.division {
                let leftWidth = max(0, fold.minX - 24 - 16)
                let rightStart = fold.maxX + 24 - 16
                let rightWidth = max(0, duo.size.width - railWidth - 16 - (fold.maxX + 24))
                let k = (games.count + 1) / 2
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        header(title, spoken: spoken)
                        rows(Array(games.prefix(k)), watching: watching)
                    }.frame(width: leftWidth, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 12) {
                        if games.count > k { header(title + ", continued", spoken: nil).accessibilityHidden(true); rows(Array(games.dropFirst(k)), watching: watching) }
                    }.frame(width: rightWidth, alignment: .topLeading)
                        .padding(.leading, max(0, rightStart - leftWidth))
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    header(title, spoken: spoken)
                    rows(games, watching: watching)
                }
            }
        } else if duo.pose == .book, let fold = duo.division {
            // Same page geometry as the Library's Book layout (the grids share its scroll origin).
            let leftWidth = max(0, fold.minX - 24 - 16)
            let rightStart = fold.maxX + 24 - 16
            let rightWidth = max(0, duo.size.width - railWidth - 16 - (fold.maxX + 24))
            let (left, right) = Self.bookFits(leftWidth: leftWidth, rightWidth: rightWidth)
            let k = Self.leftCount(of: games.count, leftColumns: left.count, rightColumns: right.count)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    header(title, spoken: spoken)
                    page(Array(games.prefix(k)), left, watching: watching)
                }.frame(width: leftWidth, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 12) {
                    if games.count > k { header(title + ", continued", spoken: nil).accessibilityHidden(true); page(Array(games.dropFirst(k)), right, watching: watching) }
                }.frame(width: rightWidth, alignment: .topLeading)
                    .padding(.leading, max(0, rightStart - leftWidth))
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                header(title, spoken: spoken)
                if duo.pose == .closed {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .top), count: 3),
                              alignment: .leading, spacing: 14) { ForEach(games) { tile($0, watching: watching) } }
                } else if width > 0 {
                    let f = Self.fit(width: width)
                    if packed {
                        let k = Self.blockColumns(games: games.count, available: f.count)
                        page(games, (k, f.size), watching: watching)
                            .frame(width: CGFloat(k) * f.size + CGFloat(k - 1) * Self.gap, alignment: .topLeading)
                    } else {
                        page(games, f, watching: watching)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 168), spacing: Self.gap, alignment: .top)],
                              alignment: .leading, spacing: 14) { ForEach(games) { tile($0, watching: watching) } }
                }
            }
        }
    }

    private func rows(_ list: [CatalogGame], watching: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 20) { ForEach(list) { row($0, watching: watching) } }
    }

    /// AX row: cover 84 pt (72 in Closed, where the page is narrowest) (3:4) beside the text; name on whole words up to 4 lines, date on its own line, status on its own row.
    private func row(_ g: CatalogGame, watching: Bool) -> some View {
        let date = dateLine(g), move = moveLine(g)
        return Button {
            model.browseGame(g)
        } label: {
            // Closed is the narrowest page: the cover sits above the text there so the name and date get the whole column.
            let layout = duo.pose == .closed ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            layout {
                TileCover(game: g).aspectRatio(3 / 4, contentMode: .fit).frame(width: duo.pose == .closed ? 72 : 84)
                VStack(alignment: .leading, spacing: 6) {
                    WholeWordText(text: g.name.gluingTrailingNumeral, font: PlayscribeFont.subheadline.weight(.semibold), lines: 4)
                    DateText(date).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary).fixedSize(horizontal: false, vertical: true)
                    if let move {
                        // Status on its own row, 24 pt clear of the rail; the name and date keep the full column.
                        DateText(move).font(PlayscribeFont.caption.weight(.semibold)).foregroundStyle(PlayscribeRole.action).fixedSize(horizontal: false, vertical: true)
                            .padding(.trailing, 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .contentShape(Rectangle()).contentShape(.accessibility, Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(g.name), \(date)\(move.map { ", " + $0 } ?? "")\(watching ? ", on your watchlist" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("upcoming-\(g.id)")
        .tappableFrame()
        .gameQuickActions(g)
    }

    private func dateLine(_ g: CatalogGame) -> String { g.upcomingTileLine() }

    private func moveLine(_ g: CatalogGame) -> String? {
        g.igdbID.flatMap { UpcomingStore.shared.extras[$0]?.move?.line }
    }

    private func tile(_ g: CatalogGame, watching: Bool) -> some View {
        let date = dateLine(g), move = moveLine(g)
        return Button {
            // Opening a game never changes its status; watching is the game page's own control.
            model.browseGame(g)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                TileCover(game: g).aspectRatio(3 / 4, contentMode: .fit)
                WholeWordText(text: g.name.gluingTrailingNumeral, font: PlayscribeFont.subheadline.weight(.semibold), lines: 4)
                Text(date).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let move {
                    Text(move).font(PlayscribeFont.caption.weight(.semibold)).foregroundStyle(PlayscribeRole.action).lineLimit(2)
                }
            }
            // The tile as drawn takes the touch and is the frame VoiceOver lists (bug-321: one drawn 208 pt tall was listed as 495).
            .contentShape(Rectangle()).contentShape(.accessibility, Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(g.name), \(date)\(move.map { ", " + $0 } ?? "")\(watching ? ", on your watchlist" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("upcoming-\(g.id)")
        .tappableFrame()
        .gameQuickActions(g)
    }

    var body: some View {
        let watched = model.upcomingWatched
        let more = model.upcomingMore
        VStack(alignment: .leading, spacing: 14) {
            if UpcomingStore.shared.failed && more.isEmpty {
                RetryLine(text: "Couldn’t load upcoming games. Check your connection and try again.") { Task { await UpcomingStore.shared.load() } }
            }
            if watched.isEmpty {
                VStack(spacing: 8) {
                    Text("Nothing on your watchlist yet").font(PlayscribeFont.headline)
                    Text("Watch a game that isn’t out yet and Playscribe will tell you when its first update lands.")  // copy-lint: ok, conditional on the person watching a game, which is true
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary).multilineTextAlignment(.center)
                }
                // Book: the empty state stays on the left page, centred there, never across the spine (Quinn, #348).
                .frame(width: duo.pose == .book ? duo.division.map { max(0, $0.minX - 24 - 16) } : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 20)
                .accessibilityElement(children: .combine)
            } else {
                let soon = watched.filter { g in
                    guard (g.releasePrecision ?? .day) == .day, let d = g.releaseDate?.isoDay else { return false }
                    return d.isInUTCWeek()
                }
                let later = watched.filter { g in !soon.contains { $0.id == g.id } }
                let laterTitle = soon.isEmpty || later.contains { $0.releaseState() == .periodPassed } ? "On your watchlist" : "Coming later"
                if (duo.pose == .flat || duo.pose == .tabletop) && !Self.usesRows(typeSize) {
                    // At AX3+ the sections are one-column rows, stacked, never packed side by side.
                    // Blocks wrap: two short sections share a row, a long one takes its own (top-aligned).
                    FlowLayout(spacing: Self.gap) {
                        if !soon.isEmpty { section("Out this week", count: soon.count, games: soon, watching: true, packed: true) }
                        if !later.isEmpty { section(laterTitle, count: later.count, games: later, watching: true, packed: true) }
                    }
                } else {
                    if !soon.isEmpty { section("Out this week", count: soon.count, games: soon, watching: true) }
                    if !later.isEmpty { section(laterTitle, count: later.count, games: later, watching: true) }
                }
            }
            if more.isEmpty && watched.isEmpty && UpcomingStore.shared.loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading upcoming games").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                }
                .accessibilityElement(children: .combine)
            } else if more.isEmpty && watched.isEmpty && !UpcomingStore.shared.failed {
                Text("Nothing upcoming. Announced updates show here.").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            } else if !more.isEmpty {
                section("Coming to PS5", games: more, watching: false)
            }
        }
        .task { await UpcomingStore.shared.load() }
    }
}
