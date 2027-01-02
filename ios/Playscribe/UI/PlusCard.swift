import SwiftUI

/// PS Plus monthly games (0.5.0, r050-plus-card): this month's lineup in the Library as up to three
/// cover tiles styled like the library's (3:4, 10 pt corners, name in the art, no text under), with
/// "Last chance" in its last three days. Carries the PlayStation Plus badge; the trademark notice sits
/// under the version in Settings. Every title opens its game page (updates and patches), tracked or not; one the catalogue lacks stays a plain plate. Hidden when no month holds today.
struct PlusCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.duo) private var duo

    static let maxCovers = 3
    /// Book's compact row at standard sizes (Terry, Iris). At accessibility sizes every pose uses one form instead (r060, Iris on
    /// #646): the compact heading, then one row of three covers that share the card width, capped at a Library tile. The old
    /// two-to-a-row grid left a lone cover under two and the right of a Closed landscape card empty (#635 stills, AX3 and AX5).
    static func usesCompactRow(pose: Pose, accessibility: Bool) -> Bool { pose == .book && !accessibility }
    /// No wider than a Library tile, whatever the pose (Iris, #242).
    static let maxCoverWidth: CGFloat = 140

    /// "Plus A", "Plus A and B", "Plus A, B and C"; nil for none.
    static func plusLine(_ names: [String]) -> String? {
        switch names.count {
        case 0: return nil
        case 1: return "Plus \(names[0])"
        default: return "Plus " + names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }

    private static let romans: [String: String] = ["ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9", "x": "10"]

    /// Title key for matching: folded, roman numerals as digits ("Alan Wake II" and "Alan Wake 2" agree), no leading "the".
    static func matchKey(_ name: String) -> String {
        var words = PS5Index.fold(name).split(separator: " ").map(String.init)
        if words.first == "the", words.count > 1 { words.removeFirst() }
        return words.map { romans[$0] ?? $0 }.joined(separator: " ")
    }

    /// The same title with its last digit word as a roman numeral, so the index's own spelling is searched too.
    private static func romanVariant(_ name: String) -> String {
        let flip = Dictionary(uniqueKeysWithValues: romans.map { ($0.value, $0.key) })
        return name.split(separator: " ").map { flip[String($0)]?.uppercased() ?? String($0) }.joined(separator: " ")
    }

    /// The catalogue game behind a lineup name: the tracked game when `gameId` is set, else an exact
    /// title match (see `matchKey`) in the bundled PS5 index. nil draws the name plate, never a near miss.
    /// The bundled index's exact match for a lineup name, looked up once per name: the index is fixed for a launch, and the
    /// search scans all of it, which ran for every cover on every Library redraw (2.5 s of main thread while typing a search,
    /// r054 Time Profiler at 13ada7a8).
    private static var indexHits: [String: CatalogGame?] = [:]
    private static func indexHit(_ name: String, want: String) -> CatalogGame? {
        if let cached = indexHits[name] { return cached }
        var found: CatalogGame?
        for query in [name, romanVariant(name)] {
            if let hit = PS5Index.shared.search(query, limit: 10).first(where: { matchKey($0.name) == want }) { found = hit; break }
        }
        indexHits[name] = .some(found)
        return found
    }

    static func resolve(_ g: PlusMonth.Game, tracked: (String) -> CatalogGame?) -> CatalogGame? {
        if let id = g.gameId, let t = tracked(id) { return t }
        let want = matchKey(g.name)
        if let hit = indexHit(g.name, want: want) { return hit }
        // Not in the bundled index: a feed-supplied IGDB cover makes a cover-only game (never a wrong one).
        if let cover = g.coverId, !cover.isEmpty {
            return CatalogGame(id: "plus-\(want)", name: g.name, platforms: [.ps5], coverImageID: cover, coverage: .none)
        }
        return nil
    }

    /// The game a lineup title opens: its catalogue game, or for a title with no match and no feed cover (Tomb Raider 4-6
    /// Remastered: #285, exact product only) a browsed game of that name, so every title can be opened, never a bare label
    /// (bug-psplus-card-missing-cover-empty-grid).
    static func pageGame(_ g: PlusMonth.Game, tracked: (String) -> CatalogGame?) -> CatalogGame {
        resolve(g, tracked: tracked) ?? CatalogGame(id: "plus-\(matchKey(g.name))", name: g.name, platforms: [.ps5], coverage: .none)
    }

    var body: some View {
        if let (month, lastChance) = PlusLogic.visibleMonth(PlusStore.shared.months, cardOff: model.plusCardForced ? nil : model.data.plusCardOff) {
            let claimBy = PlusLogic.claimByText(month)
            let limit = Self.maxCovers
            let shown = Array(month.games.prefix(limit))
            if Self.usesCompactRow(pose: duo.pose, accessibility: typeSize.isAccessibilitySize) {
                compact(month.games, lastChance: lastChance, claimBy: claimBy)
            } else {
            VStack(alignment: .leading, spacing: 10) {
                if typeSize.isAccessibilitySize {
                    // One form at accessibility sizes (Iris, #646): heading, then the three covers sharing the card width.
                    VStack(alignment: .leading, spacing: 4) {
                        PlusBadge(height: 20).accessibilityHidden(true)
                        compactHeading(lastChance: lastChance, claimBy: claimBy)
                    }
                    coverRow(shown, fixedWidth: nil)
                } else {
                // Wide cards put the heading beside the covers; narrow ones stack it above (Iris, #242).
                // Tries covers at 140, 120 then 100 pt beside the heading, so Open portrait, Tabletop and Closed
                // landscape get a short card.
                ViewThatFits(in: .horizontal) {
                    sideBySide(shown, lastChance: lastChance, claimBy: claimBy, width: Self.maxCoverWidth)
                    sideBySide(shown, lastChance: lastChance, claimBy: claimBy, width: 120)
                    sideBySide(shown, lastChance: lastChance, claimBy: claimBy, width: 100)
                    stacked(shown, lastChance: lastChance, claimBy: claimBy)
                }
                }
                // Games past the covers (rule): the ones you track get their own tappable row; the rest are one
                // "Plus A, B and C" line. Never a bare "and X" (Quinn).
                let extra = Array(month.games.dropFirst(limit))
                ForEach(Array(extra.filter { opensPage($0) }.enumerated()), id: \.offset) { _, g in nameRow(g) }
                if let line = Self.plusLine(extra.filter { !opensPage($0) }.map(\.name)) {
                    Text(line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plusCard")
            }
        }
    }

    /// Book (Terry, 6139fbb too crowded; Iris spec): one short card, at most 140 pt tall, so no module takes a quarter of a
    /// page. Badge and "title, claim by date" share a row; up to three 72 pt covers follow, then a "+N" chip for the rest.
    private func compact(_ games: [PlusMonth.Game], lastChance: Bool, claimBy: String) -> some View {
        // Standard sizes only (accessibility sizes use the shared-width row): up to three covers, then "+N".
        let limit = Self.maxCovers
        return VStack(alignment: .leading, spacing: 4) {
            PlusBadge(height: 20).accessibilityHidden(true)
            compactHeading(lastChance: lastChance, claimBy: claimBy)
            Spacer().frame(height: 2)
            compactRow(Array(games.prefix(limit)), rest: Array(games.dropFirst(limit)))
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plusCard")
    }

    private func compactHeading(lastChance: Bool, claimBy: String) -> some View {
        // The same tokens as the standard card (Iris, #683): ink heading, secondary date. The ember heading measured 1.65:1 on the
        // light card at AX5.
        let lead = lastChance ? "Last chance" : "This month"
        return DateText("\(lead), claim by \(claimBy)") { line in
            Text(lead).foregroundStyle(PlayscribeRole.textPrimary) + Text(line.dropFirst(lead.count)).foregroundStyle(PlayscribeRole.textSecondary)
        }
            .font(PlayscribeFont.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(lastChance ? "PS Plus, last chance, claim by \(claimBy)" : "PS Plus, this month, claim by \(claimBy)")
            .accessibilityAddTraits(.isHeader)
    }

    private func compactRow(_ shown: [PlusMonth.Game], rest: [PlusMonth.Game]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, g in
                // A title with no cover draws a wider plate (96 × 72) so its words wrap whole; art stays 3:4 (54 × 72).
                let plate = Self.resolve(g) { model.game($0) } == nil
                cover(g, plate: plate).frame(width: plate ? 96 : 54, height: 72)
            }
            if !rest.isEmpty {
                Text("+\(rest.count)")
                    .font(PlayscribeFont.subheadline.weight(.semibold))
                    .foregroundStyle(PlayscribeRole.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(PlayscribeRole.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityElement()
                    .accessibilityLabel("And \(rest.count) more: " + rest.map(\.name).joined(separator: ", "))
            }
        }
    }

    private func stacked(_ shown: [PlusMonth.Game], lastChance: Bool, claimBy: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(lastChance: lastChance, claimBy: claimBy)
            coverRow(shown, fixedWidth: nil)
        }
    }

    private func sideBySide(_ shown: [PlusMonth.Game], lastChance: Bool, claimBy: String, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 16) {
            coverRow(shown, fixedWidth: width)
            header(lastChance: lastChance, claimBy: claimBy).frame(minWidth: 160, alignment: .leading)
                .accessibilitySortPriority(1)
            Spacer(minLength: 0)
        }
    }

    private func header(lastChance: Bool, claimBy: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PlusBadge(height: 20).accessibilityHidden(true)
            Text(lastChance ? "Last chance" : "This month").font(PlayscribeFont.title3)
                .accessibilityLabel(lastChance ? "PS Plus, last chance" : "PS Plus, this month")
                .accessibilityAddTraits(.isHeader)
            DateText("Claim by \(claimBy)").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
        }
    }

    /// Covers at an explicit size, never larger than `maxCoverWidth` wide (a Library tile), so no pose can stretch them
    /// (Quinn: Closed landscape drew 410 × 550 pt covers). `fixedWidth` is the side-by-side layout; nil: the row
    /// measures its own width and shrinks the covers to fit.
    @ViewBuilder private func coverRow(_ shown: [PlusMonth.Game], fixedWidth: CGFloat?) -> some View {
        PlusCoverRow(games: shown, fixedWidth: fixedWidth) { g, w in
            cover(g).frame(width: w, height: (w * 4 / 3).rounded())
        }
    }

    /// Every lineup title that resolves to a catalogue game opens that game's page, tracked or not (an untracked one opens
    /// as a browsed game, never added to the library); a title the catalogue lacks stays plain text.
    private func opensPage(_ g: PlusMonth.Game) -> Bool { Self.resolve(g) { model.game($0) } != nil }

    @ViewBuilder private func nameRow(_ g: PlusMonth.Game, lead: String = "") -> some View {
        if let game = Self.resolve(g, tracked: { model.game($0) }) {
            Button { model.browseGame(game) } label: {
                HStack(spacing: 8) {
                    Text(lead + g.name.gluingTrailingNumeral).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").foregroundStyle(PlayscribeRole.textSecondary).accessibilityHidden(true)
                }
                .font(PlayscribeFont.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tappableFrame()
            .accessibilityHint("Opens the game")
        } else {
            Text(lead + g.name.gluingTrailingNumeral).font(PlayscribeFont.subheadline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        }
    }

    /// Every cover is a Button: with art, or the name plate when the title has none (never a bare label).
    private func cover(_ g: PlusMonth.Game, plate: Bool = false) -> some View {
        let tracked: (String) -> CatalogGame? = { model.game($0) }
        return Button { model.browseGame(Self.pageGame(g, tracked: tracked)) } label: {
            PlusCover(name: g.name, game: Self.resolve(g, tracked: tracked), wide: plate)
        }
        .buttonStyle(.plain)
        .tappableFrame()
        .accessibilityLabel(g.name)
        .accessibilityHint("Opens the game")
    }
}

/// One lineup cover: the library's TileCover, or the ink plate with the name when the index has no match.
struct PlusCover: View {
    var name: String
    var game: CatalogGame?
    /// The compact Book plate: its frame is set by the caller, so it does not hold the 3:4 shape.
    var wide = false
    var body: some View {
        if wide { art } else { art.aspectRatio(3 / 4, contentMode: .fit) }
    }

    @ViewBuilder private var art: some View {
        Group {
            if let game { TileCover(game: game) }
            else {
                // The standard no-art tile: the cover plate's tinted gradient (CoverView), so it reads as a cover on the card in
                // light and dark, never as loose text (the surface fill all but vanished on the light card, plusend stills).
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: ["#1b1d24", "#0b0d12"].map(Color.init(hex:)), startPoint: .topLeading, endPoint: .bottomTrailing))
                    // Never cut mid-title (Iris, AX3): a fixed 13 pt, wrapped in full, so it also stays above 12 pt.
                    // A word wider than the plate scales down (never below 11 pt) before it would break; the plate is
                    // a fixed 72 pt tall in the compact row, so the text is also capped at four lines.
                    .overlay(Text(name).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                        .lineLimit(wide ? 4 : nil).minimumScaleFactor(wide ? 0.85 : 1)
                        .fixedSize(horizontal: false, vertical: !wide).padding(wide ? 5 : 8).foregroundStyle(.white.opacity(0.92)))   // fixed-ground: the dark no-art plate
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
            }
        }
    }
}

/// The PlayStation Plus glyph, bundled (never hotlinked), beside the label in the app's own type. No plate: the glyph
/// keeps its own colours on the ink card (Terry, Iris). One row, 24 pt tall at most; at accessibility sizes the label
/// wraps under the glyph and is never truncated.
struct PlusBadge: View {
    var height: CGFloat = 20
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { glyph; label }
            VStack(alignment: .leading, spacing: 4) { glyph; label }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PlayStation Plus")
        .accessibilityAddTraits(.isImage)
    }
    private var glyph: some View {
        Image("ps-plus-glyph").resizable().scaledToFit().frame(height: height)
    }
    private var label: some View {
        Text("PlayStation Plus").font(.system(size: 13, weight: .semibold))
            .foregroundStyle(PlayscribeRole.textPrimary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Lays covers out at an explicit width: `PlusCard.maxCoverWidth`, or less when the row is narrower.
struct PlusCoverRow<Content: View>: View {
    var games: [PlusMonth.Game]
    var fixedWidth: CGFloat?
    @ViewBuilder var content: (PlusMonth.Game, CGFloat) -> Content
    @State private var rowWidth: CGFloat = 0
    private let spacing: CGFloat = 10

    private var coverWidth: CGFloat {
        let cap = PlusCard.maxCoverWidth
        if let fixedWidth { return fixedWidth }
        guard rowWidth > 0, !games.isEmpty else { return cap }
        return min(cap, ((rowWidth - spacing * CGFloat(games.count - 1)) / CGFloat(games.count)).rounded(.down))
    }

    var body: some View {
        if fixedWidth != nil {
            covers
        } else {
            // The row's width comes from a flexible spacer, never from its covers, so three 140 pt covers cannot
            // widen the card past its column (Iris: the card ran across Book's hinge) and the measure cannot feed on itself.
            Color.clear.frame(maxWidth: .infinity)
                .frame(height: (coverWidth * 4 / 3).rounded())
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
                .overlay(alignment: .leading) { covers }
        }
    }

    private var covers: some View {
        HStack(spacing: spacing) {
            ForEach(Array(games.enumerated()), id: \.offset) { _, g in content(g, coverWidth) }
        }
    }
}
