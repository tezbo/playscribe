import SwiftUI

/// s-tour-b-01-pick-games (intro tour 0.8, direction B, Iris's spec-01-04.md): the tour's first screen after the welcome. "Which PS5
/// games do you play?", a search field, a grid of tiles (several can be picked), "Add N games" and "Skip for now". It covers the whole
/// app while it shows, so every pose lays it out itself: nothing tappable above the fold in Tabletop (G-4), nothing in the hinge band
/// in Book, the same order everywhere (B-12): title and line, search, grid, buttons.
enum TourPickCopy {
    static let title = "Which PS5 games do you play?"
    static let line = "Playscribe watches these for updates. You can add more any time."
    static let searchPrompt = "Search for a game"
    static let skip = "Skip for now"
    static let hint = "Adds it to your Library"
    static let offline = "Popular games show once Playscribe is online."
    static func noMatch(_ query: String) -> String { "No PS5 game matches ‘\(query)’" }
}

/// The layout numbers, pure so a test can hold them (Iris's table).
enum TourPickLayout {
    static let gap: CGFloat = 10
    static let margin: CGFloat = 16
    static let fade: CGFloat = 26
    /// Open (inner display held wide) keeps one centred column this wide.
    static let readingWidth: CGFloat = 600
    /// The leading side of Closed landscape: title, line and search.
    static let landscapeLeadingShare: CGFloat = 0.4

    /// Tiles per row. Closed portrait 3, Closed landscape 4, Book's right page 3, Open 4, Open portrait 4, Tabletop 4; at the
    /// largest text Closed portrait, Book and Open portrait drop to 2.
    static func columns(pose: Pose, landscape: Bool, size: DynamicTypeSize) -> Int {
        let largest = size >= .accessibility5
        switch pose {
        case .closed: return landscape ? 4 : (largest ? 2 : 3)
        case .book: return largest ? 2 : 3
        case .tabletop: return 4
        case .flat: return landscape ? 4 : (largest ? 2 : 4)
        }
    }

    /// A tile's name is drawn under it at the player's size, whole words, two lines, whenever the tile is 80 pt wide or more. Never hidden
    /// for text size: the largest text needs written names most, so AX5 drops a column instead (Iris, 25 Dec). Under 80 pt (Closed
    /// landscape, 58 pt) two lines showed "Superm / arket…", so the art carries the name there and VoiceOver keeps it.
    static func showsNames(tileWidth: CGFloat) -> Bool { tileWidth >= 80 }

    /// A tile's width for `n` columns in `width`.
    static func tileWidth(columns n: Int, width: CGFloat) -> CGFloat {
        max(44, ((width - gap * CGFloat(max(n - 1, 0))) / CGFloat(max(n, 1))).rounded(.down))
    }
}

struct TourPickGames: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var duo: DuoContext
    @State private var picked: [CatalogGame] = []
    @State private var query = ""
    @State private var offered: [CatalogGame] = []
    @State private var seeded = false
    @AccessibilityFocusState private var titleFocused: Bool
    @FocusState private var searchFocused: Bool

    /// bug-239 (Jun, Leah, AX5 Closed; Marcus, usual size, Closed): with the keyboard up the title, the search box and every result left the
    /// screen, because the title and the button bar took all of the height the keyboard left (the box was cut off at the top from the second
    /// game, when "Add 1 game" joined the bar). While the search field has focus, at every size, the title block and the two "Skip" buttons
    /// step aside: the search box and the first results stay on screen, and "Add N games" stays when something is picked. They come back
    /// when the keyboard goes.
    private var typing: Bool { searchFocused }

    private var searching: Bool { query.trimmingCharacters(in: .whitespaces).count >= 2 }
    /// Search results replace the grid while typing; a tapped result is picked, not opened.
    private var shown: [CatalogGame] {
        searching ? PS5Index.shared.search(query, limit: AppModel.tourPickLimit) : offered
    }
    private var columns: Int { TourPickLayout.columns(pose: duo.pose, landscape: duo.isLandscape, size: typeSize) }
    private var safe: EdgeInsets { duo.safeArea }

    var body: some View {
        ZStack {
            PlayscribeRole.surface.ignoresSafeArea().contentShape(Rectangle())
            content
            #if INTERNAL
            // Diagnostic (blind-fix-limit, bug-239 second push): what the layout was given while the keyboard is up, in the outline.
            Color.clear.frame(width: 1, height: 1).accessibilityElement()
                .accessibilityLabel("pickstate typing=\(typing ? 1 : 0) size=\(Int(duo.size.width))x\(Int(duo.size.height)) safeT=\(Int(safe.top)) safeB=\(Int(safe.bottom)) sys=\(Int(KeyboardState.keyboardHeight)) picked=\(picked.count)")
                .accessibilityIdentifier("tourPickState").allowsHitTesting(false)
            #endif
        }
        .frame(width: duo.size.width, height: duo.size.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourPick")
        .task {
            guard !seeded else { return }
            seeded = true
            offered = model.tourPickGames()
            #if INTERNAL
            // QA (`tour/pick/selected`): two tiles start picked, for the "Add 2 games" stills.
            if model.qaTourPicked > 0 { picked = Array(offered.prefix(model.qaTourPicked)) }
            #endif
            AccessibilityNotification.Announcement("\(TourPickCopy.title) \(TourPickCopy.line)").post()
            titleFocused = true
        }
    }

    // MARK: Poses

    @ViewBuilder private var content: some View {
        if duo.pose == .book, let d = duo.division {
            bookLayout(division: d)
        } else if duo.pose == .tabletop, let d = duo.division {
            tabletopLayout(division: d)
        } else if duo.pose == .flat && duo.isLandscape {
            column(width: min(TourPickLayout.readingWidth, duo.size.width - 2 * TourPickLayout.margin))
                .frame(maxWidth: .infinity)
        } else if duo.pose == .closed && duo.isLandscape {
            landscapeLayout
        } else {
            column(width: duo.size.width - 2 * TourPickLayout.margin).frame(maxWidth: .infinity)
        }
    }

    /// Closed portrait, Open portrait and Open: one column, the button bar pinned under the grid.
    private func column(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // From AX3 the title scrolls with the tiles and the line follows them (Quinn, AX5: no tile on the first screen).
            if splitsLine {
                gridScroll(width: width, header: { VStack(alignment: .leading, spacing: 12) { if !typing { titleText }; searchField } }, footer: { if !typing { lineText } })
            } else {
                titleBlock
                searchField
                grid(width: width)
            }
            buttonBar
        }
        .frame(width: width)
        .padding(.top, safe.top + TourPickLayout.margin)
        .padding(.bottom, bottomInset)
    }

    /// bug-239 (Quinn, run 52085567007 stills): with the keyboard up the container is already the space above it, and its bottom safe-area
    /// inset is the keyboard's height as well. Padding by that inset took the keyboard off twice, so the grid's viewport shrank to the height
    /// of the search box (box clipped, no tile, Add squeezed up to y 53). While the field has focus the bottom padding is the margin alone.
    private var bottomInset: CGFloat { typing ? TourPickLayout.margin : max(safe.bottom, TourPickLayout.margin) }

    /// Closed landscape: title, line and search lead (40%), the grid trails with the button bar under it, clear of the rail side.
    private var landscapeLayout: some View {
        let m = TourPickLayout.margin
        // At least 196 pt: the search placeholder "Search for a game" read "Search for a g..." in a 171 pt column (Closed landscape still).
        // From AX3 the column is wider (half the width) and its words are capped at AX3, so the longest word, "Playscribe", never splits (Quinn, AX5).
        let share = splitsLine ? 0.5 : TourPickLayout.landscapeLeadingShare
        let leadW = max(196, ((duo.size.width - safe.leading - safe.trailing) * share - 2 * m).rounded(.down))
        let gridW = duo.size.width - safe.leading - safe.trailing - leadW - 3 * m
        return HStack(alignment: .top, spacing: m) {
            // From AX3 the leading column scrolls, so the title, line and search are reachable on a short landscape screen.
            // From AX3 the line moves under the tiles, as in Closed portrait (the title, a 4-line line and the box did not fit 432 pt: the
            // box showed as a 17 pt sliver, Quinn, AX5 Closed landscape), so the column reads title, box and the box is on screen unscrolled.
            ScrollView { VStack(alignment: .leading, spacing: 12) { if splitsLine { if !typing { titleText } } else { titleBlock }; searchField } }
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .scrollIndicators(.hidden).scrollDisabled(!splitsLine).frame(width: leadW)
            VStack(alignment: .leading, spacing: 12) {
                if splitsLine {
                    gridScroll(width: gridW, header: { EmptyView() }, footer: { if !typing { lineText.dynamicTypeSize(...DynamicTypeSize.accessibility3) } })
                } else {
                    grid(width: gridW)
                }
                buttonBar.dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }.frame(width: gridW)
        }
        .padding(.leading, safe.leading + m).padding(.trailing, safe.trailing + m)
        .padding(.top, max(safe.top, m)).padding(.bottom, typing ? m : max(safe.bottom, m))
    }

    /// Book: the left page holds title, line, search and the button bar; the right page holds the grid. Nothing in the hinge band.
    private func bookLayout(division d: CGRect) -> some View {
        let m = TourPickLayout.margin
        let leftW = max(0, d.minX - DuoContext.hingeGap)
        let hingeW = d.width + 2 * DuoContext.hingeGap
        let rightW = max(0, duo.size.width - leftW - hingeW)
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) { titleBlock; searchField; Spacer(minLength: 0); buttonBar }
                .padding([.leading, .vertical], m).frame(width: leftW)
            Color.clear.frame(width: hingeW)
            grid(width: rightW - m).padding([.trailing, .vertical], m).frame(width: rightW)
        }
        .padding(.top, safe.top).padding(.bottom, typing ? 0 : max(safe.bottom, 0))
    }

    /// Tabletop: the upper half is a view-only stage (title, line and three slots the first picks fill, s-tour-b-01b); search, grid and
    /// buttons are all in the lower half.
    private func tabletopLayout(division d: CGRect) -> some View {
        let m = TourPickLayout.margin
        return VStack(spacing: 0) {
            // s-tour-b-01b: three soft tile-outline slots under the title show where the games will appear, so the stage is never blank;
            // the first three picks fill them in order. Decorative and view only. The slots drop to a smaller size, then away, where the
            // words leave no room (accessibility sizes), so nothing spills past the stage.
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 12) { stageTitle; stageSlots(width: 72) }
                VStack(alignment: .leading, spacing: 12) { stageTitle; stageSlots(width: 48) }
                stageTitle
            }
            .padding(.horizontal, m).padding(.top, safe.top + m)
            .frame(width: duo.size.width, height: d.minY, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(false)
            Color.clear.frame(height: d.height)
            VStack(alignment: .leading, spacing: 12) {
                if splitsLine {
                    // From AX3 the search field scrolls with the tiles, so a row of tiles is in view above the buttons (Quinn, AX5).
                    gridScroll(width: duo.size.width - 2 * m, header: { searchField }, footer: { EmptyView() })
                } else {
                    searchField
                    grid(width: duo.size.width - 2 * m)
                }
                buttonBar.dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
            .padding(.horizontal, m).padding(.top, m).padding(.bottom, typing ? m : max(safe.bottom, m))
        }
    }

    private var stageTitle: some View { titleBlockAlways.dynamicTypeSize(...DynamicTypeSize.accessibility2) }

    /// Tabletop stage: three tile-shaped slots (3:4, as the tiles are), an outline when empty, the pick's cover once picked.
    private func stageSlots(width w: CGFloat) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { i in
                let h = (w * 4 / 3).rounded()
                ZStack {
                    if i < picked.count {
                        TileCover(game: picked[i]).frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(PlayscribeRole.textSecondary.opacity(0.35), lineWidth: 1.5)
                            .frame(width: w, height: h)
                    }
                }
                .frame(width: w, height: h)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Parts

    private var titleText: some View {
        Text(TourPickCopy.title).font(PlayscribeFont.title2).foregroundStyle(PlayscribeRole.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
    }

    private var lineText: some View {
        Text(TourPickCopy.line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleBlockAlways: some View {
        VStack(alignment: .leading, spacing: 6) { titleText; lineText }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var titleBlock: some View {
        if !typing { titleBlockAlways }
    }

    /// From AX3 the title and line cannot share a first screen with a tile (B-12: a game is on the first screen), so the line moves
    /// under the grid and the page reads title, search, tiles, line (Iris, 25 Dec).
    private var splitsLine: Bool { typeSize >= .accessibility3 }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PlayscribeRole.textSecondary).accessibilityHidden(true)
            TextField(TourPickCopy.searchPrompt, text: $query)
                .font(PlayscribeFont.body)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("tourPickSearch")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(PlayscribeRole.textSecondary).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel("Clear search").tappableFrame()
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 44)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .controlBorder(.searchField, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func grid(width: CGFloat) -> some View { gridScroll(width: width, header: { EmptyView() }, footer: { EmptyView() }) }

    private func gridScroll<H: View, F: View>(width: CGFloat, @ViewBuilder header: () -> H, @ViewBuilder footer: () -> F) -> some View {
        let n = columns
        let tile = TourPickLayout.tileWidth(columns: n, width: width)
        let items = Array(repeating: GridItem(.fixed(tile), spacing: TourPickLayout.gap, alignment: .top), count: n)
        let head = header(), foot = footer()
        return ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            head.id("pickTop")
            if shown.isEmpty {
                Text(searching ? TourPickCopy.noMatch(query) : TourPickCopy.offline)
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: items, alignment: .leading, spacing: TourPickLayout.gap) {
                    ForEach(shown) { g in
                        let on = picked.contains { $0.id == g.id }
                        PickTile(game: g, selected: on, width: tile, showsName: TourPickLayout.showsNames(tileWidth: tile)) { toggle(g) }
                    }
                }
            }
            foot
            Color.clear.frame(height: TourPickLayout.fade)
          }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .mask(
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: TourPickLayout.fade)
            }
        )
        // bug-239 (Quinn, run 52079844869): the system scrolled the content up 18 pt to "reveal" the focused field, which cut the top of the
        // box. While the field has focus the content is put back at the top once the keyboard has settled.
        .onChange(of: searchFocused) { _, f in model.keyboardFieldFocused = f }   // bug-257, as Library search
        .onDisappear { model.keyboardFieldFocused = false }
        .task(id: searchFocused) {
            guard searchFocused else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { proxy.scrollTo("pickTop", anchor: .top) }
        }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
    }

    /// "Add N games" (hidden with none picked) and "Skip for now", stacked, the primary first.
    private var buttonBar: some View {
        VStack(spacing: 8) {
            if let title = AppModel.tourPickButton(count: picked.count) {
                Button { model.finishTourPicking(adding: picked) } label: {
                    Text(title).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.onAction)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(PlayscribeRole.action, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tourPickAdd")
                .accessibilityShowsLargeContentViewer()
                .tappableFrame()
            }
            if !typing {
            Button { model.finishTourPicking(adding: []) } label: {
                Text(TourPickCopy.skip).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tourPickSkip")
            .accessibilityShowsLargeContentViewer()
            .tappableFrame()
            // s-tour-b-06: Skip tour is on every step. "Skip for now" leaves the picks to later and the tour goes on; this ends the tour.
            Button { model.endTour() } label: {
                Text(TourCopy.skipTour).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tourPickSkipTour")
            .tappableFrame()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func toggle(_ g: CatalogGame) {
        Haptics.selection()
        if let i = picked.firstIndex(where: { $0.id == g.id }) { picked.remove(at: i) } else { picked.append(g) }
    }
}

/// One tile: key art with a check badge and a 3 pt ring when picked, the name under it (hidden only under 80 pt wide).
private struct PickTile: View {
    var game: CatalogGame
    var selected: Bool
    var width: CGFloat
    var showsName: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            // The name sits under the cover on the page ground, in the Library tile's caption style (Iris hold on fce9fac2: white over
            // the cover clashed with the logo already on the art, 1.9 to 3.2:1). Whole words, two lines; none only under 80 pt
            // (the art carries it, VoiceOver keeps the name).
            VStack(alignment: .leading, spacing: 4) {
                TileCover(game: game)
                    .frame(width: width, height: (width * 4 / 3).rounded())
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PlayscribeRole.action, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(PlayscribeRole.onAction)
                                .frame(width: 24, height: 24).background(PlayscribeRole.action, in: Circle())
                                .padding(6).accessibilityHidden(true)
                        }
                    }
                if showsName {
                    WholeWordText(text: game.name.gluingTrailingNumeral, font: PlayscribeFont.caption, lines: 2, color: nil)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(PlayscribeRole.textPrimary)
                        .frame(width: width, alignment: .leading)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // "<name>, button", and "selected" from the trait once picked.
        .accessibilityLabel(game.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(TourPickCopy.hint)
        .accessibilityIdentifier("tourPick-\(game.id)")
        .tappableFrame()
    }
}
