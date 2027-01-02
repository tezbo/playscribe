import SwiftUI

/// 6b, r060-intro-tour (handoff/0.6.0-intro-tour.md, copy in handoff/0.6.0/intro-tour-copy.md): a welcome, then two short
/// steps, skippable at every point. It never replays by itself; Settings has "Replay tour".
enum TourStep: Int, CaseIterable, Codable {
    case openGame, updates

    var number: Int { rawValue + 1 }
    var counter: String { "\(number) of \(Self.allCases.count)" }
    var isLast: Bool { self == Self.allCases.last }
    var next: TourStep? { TourStep(rawValue: rawValue + 1) }
    var primary: String { isLast ? "Done" : "Next" }

    var title: String {
        switch self {
        case .openGame: "Open a game"
        case .updates: "Everything new"
        }
    }

    /// The spec's copy; an empty Library gets the longer step 1 and 2 bodies. `hasGame`: a game with notes is there to open (Iris, 2 Jan).
    /// `pointed`: the ring is drawn on one. Without it (AX3 and up, or the tile is off the screen) no game is "this game" (Quinn, 2 Jan).
    func body(emptyLibrary: Bool, hasGame: Bool = true, pointed: Bool = true) -> String {
        switch self {
        case .openGame:
            !hasGame ? "Each game has its own page of updates."
                : "Tap \(pointed ? "this" : "a") game to read its newest update.\(emptyLibrary ? " Opening it does not add it to your Library." : "")"
        case .updates:
            emptyLibrary ? "Updates gathers every patch for your games, newest first. Add games and they appear here."
                : "Updates lists every patch for your games, newest first."
        }
    }

    /// Step 2 also says where its tab lives, since the system tab bar cannot be ringed (Iris, #583): "Updates is in the bottom
    /// bar." only where the tabs are drawn along the bottom (Open portrait), "Updates is in the sidebar." everywhere else (Closed
    /// portrait and landscape, Book, Open landscape, Tabletop), where they run down the side (bug-081: Closed portrait said bottom
    /// bar over a side bar). Other steps point at what they ring.
    func place(bottomBar: Bool) -> String? {
        guard self == .updates else { return nil }
        return bottomBar ? "Updates is in the bottom bar." : "Updates is in the sidebar."
    }

    /// VoiceOver on each new step: "Tour, step 1 of 2. Open a game. Tap a game to read its newest update." The ring is not spoken, so
    /// it never says "this game".
    func announcement(emptyLibrary: Bool, bottomBar: Bool = false, counts: Bool = true, hasGame: Bool = true) -> String {
        let text = "\(spokenTitle(counts: counts)). \(body(emptyLibrary: emptyLibrary, hasGame: hasGame, pointed: false))"
        return place(bottomBar: bottomBar).map { "\(text) \($0)" } ?? text
    }
    /// On a game's own page the player has just opened one, so the step names where they are (Iris, 2 Jan).
    func title(onGamePage: Bool) -> String { self == .openGame && onGamePage ? "A game’s page" : title }
    /// "Tour, step 2 of 2. Everything new", or "Tour. Everything new" when it is the only step this tour shows (bug-319).
    func spokenTitle(counts: Bool, onGamePage: Bool = false) -> String {
        let t = title(onGamePage: onGamePage)
        return counts ? "Tour, step \(number) of \(Self.allCases.count). \(t)" : "Tour. \(t)"
    }
    /// The Updates tab's own glyph, as the tab bar and the rail draw it.
    static let updatesSymbol = "arrow.down.circle"
}

enum TourCopy {
    static let welcomeTitle = "Welcome to Playscribe"
    static let welcomeLine = "PS5 updates and patch notes for the games you play. When a game’s notes can’t be found, its page says\u{00A0}so."
    static let take = "Take the tour"
    static let skip = "Skip"
    static let skipTour = "Skip tour"
    static let replay = "Replay tour"
    static let replayFooter = "Walk through the main screens again."
    static let done = "That’s the tour. You can replay it in Settings."
    static let skipped = "Tour skipped. You can replay it in Settings."
}

// MARK: - Where the tabs are

/// The safe-area insets the tab content sees. The system tab bar adds its height to the bottom when it runs along the bottom.
nonisolated struct TabBarInsets: Equatable, Sendable { var bottom: CGFloat; var leading: CGFloat; var trailing: CGFloat }

extension View {
    /// Reports the tab content's safe-area insets to the model so the tour can say where the tabs are (bug-081). Put it behind the
    /// tab's content, inside the TabView.
    func reportsTabBarInsets(active: Bool = true) -> some View { modifier(TabBarInsetsReader(active: active)) }
}

private struct TabBarInsetsReader: ViewModifier {
    @Environment(AppModel.self) private var model
    /// Only the tab on screen reports: a hidden one keeps the pose it was last laid out in.
    var active: Bool
    func body(content: Content) -> some View {
        content.background {
            Color.clear.onGeometryChange(for: TabBarInsets.self) { g in
                TabBarInsets(bottom: g.safeAreaInsets.bottom, leading: g.safeAreaInsets.leading, trailing: g.safeAreaInsets.trailing)
            } action: { if active { model.tabBarInsets = $0 } }
        }
    }
}

// MARK: - Anchors

/// Frames of the views a step points at, in global space (a named space does not resolve the same way inside the system tab
/// view's pages: the Tabletop ring sat 88 pt low at c73186d2). The overlay converts them to its own space. Several views may offer the same step (every Library
/// tile offers step 1); the overlay picks the first one on screen.
/// The Library's own area in global space, while the tour shows: in landscape the system tab bar runs down one side, and a wide
/// AX card must stay clear of it (Iris, #583).
struct TourLaneKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = value ?? nextValue() }
}

extension View {
    /// Reports this view's frame as the tour card's lane, only while the tour or its welcome shows.
    func tourLane(_ active: Bool) -> some View {
        background {
            if active {
                GeometryReader { g in Color.clear.preference(key: TourLaneKey.self, value: g.frame(in: .global)) }
            }
        }
    }
}

struct TourAnchor {
    var rect: CGRect
    /// The game a tile opens, for "Open a game".
    var game: CatalogGame?
}

struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [TourStep: [TourAnchor]] = [:]
    static func reduce(value: inout [TourStep: [TourAnchor]], nextValue: () -> [TourStep: [TourAnchor]]) {
        value.merge(nextValue()) { $0 + $1 }
    }
}

private struct TourAnchorReporter: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.auditActive) private var active
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    var step: TourStep?
    var game: CatalogGame?

    func body(content: Content) -> some View {
        // Only while that step shows: a reader on every tile on each scroll frame made long pages lag (0.2.0).
        if let step, model.tourStep == step, active, game.map(model.tourOpens) ?? true {
            content.background {
                GeometryReader { g in
                    Color.clear.preference(key: TourAnchorKey.self, value: [step: [TourAnchor(rect: g.frame(in: .global), game: game)]])
                }
            }
            .background {
                if let game, TourSpots.shared.litGame == game.id {
                    TourTileIntoView(key: "\(duo.pose.rawValue) \(duo.isLandscape) \(typeSize)").accessibilityHidden(true)
                }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Offers this view as the target of a tour step (nil: none).
    func tourAnchor(_ step: TourStep?) -> some View { modifier(TourAnchorReporter(step: step)) }
    /// Offers this tile as the game to open in step 1, if its newest PS5 update has notes.
    func tourAnchor(opening game: CatalogGame) -> some View { modifier(TourAnchorReporter(step: .openGame, game: game)) }
}

// MARK: - Placement (pure, unit tested)

enum TourLayout {
    static let maxWidth: CGFloat = 320
    static let margin: CGFloat = 16
    static let gap: CGFloat = 12
    /// Room kept for the bottom tab bar in the portrait poses.
    static let tabBarReserve: CGFloat = 96
    /// The card goes wide at AX sizes when the free width is at least this (landscape, Tabletop, Book's page).
    static let wideFrom: CGFloat = 520

    /// At AX3 and above the tour's card takes the full content width in every pose (Nadia and Iris, #703), its
    /// type capped at AX2, growing to its text and scrolling inside past 60% of the screen with its buttons pinned.
    static func isLarge(_ size: DynamicTypeSize) -> Bool { size >= .accessibility3 }
    static let largeCardShare: CGFloat = 0.8

    /// Where the app's tabs are drawn, from the pose and not from a guess about the screen (bug-081): along the bottom only in
    /// Open portrait (one column on the inner display, held upright). Closed (both ways), Book, Open landscape and Tabletop draw
    /// them down the side.
    static func tabsAtBottom(pose: Pose, landscape: Bool) -> Bool { pose == .flat && !landscape }

    /// How much taller than the screen's own bottom inset the tab content's bottom inset must be before a bottom bar is
    /// there (a floating bar is about 83 pt; the home indicator alone is 0 to 34).
    static let bottomBarMinimum: CGFloat = 40

    /// Where the tabs are drawn, read from the tab content's own safe area (what the system bar takes from it) against the screen's
    /// (bug-081, Jun 29 Nov: pose names were the wrong thing to read). Bottom when the bar adds a bottom inset; a side bar takes the
    /// side, which is where the Closed pose already keeps its own strip. Before the Library has measured, the pose decides.
    static func tabsAtBottom(measured: TabBarInsets?, screenBottom: CGFloat, pose: Pose, landscape: Bool) -> Bool {
        guard let m = measured else { return tabsAtBottom(pose: pose, landscape: landscape) }
        return m.bottom - screenBottom >= bottomBarMinimum
    }

    /// The first candidate on screen: inside the container, the top-most, then the leading-most. In Tabletop only the lower half
    /// counts, since nothing above the fold is tappable or pointed at (G-4).
    static func target(_ rects: [CGRect], container: CGSize, pose: Pose, division: CGRect?) -> CGRect? {
        let bounds = CGRect(origin: .zero, size: container)
        let floor = pose == .tabletop ? (division?.maxY ?? 0) : 0
        return rects
            // On screen enough to point at: its top inside the container and at least 44 pt of it showing (a tile row whose
            // labels run under the tab bar still counts; c73186d2 Open portrait lost the ring to a wholly-inside rule).
            .filter { r in
                let shown = r.intersection(bounds)
                return !r.isEmpty && !shown.isNull && r.minY >= bounds.minY - 1 && shown.height >= min(r.height, 44)
                    && shown.width >= min(r.width, 44) && r.minY >= floor - 1
            }
            .min { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    /// The card's frame. Tabletop: a bottom card in the lower half, clear of the rail. Book: on the page that holds the target
    /// (the left page when there is none), 25 pt clear of the hinge. Elsewhere: below the target when it fits, else above it,
    /// else at the top; with no target (the text-only card), above the tab bar, or at the bottom where the tabs are down the side (Closed
    /// upright: room kept for a bar that isn't there put the card over the update's name at the largest text, bug-339).
    static func card(size: CGSize, target: CGRect?, container: CGSize, pose: Pose, division: CGRect?, safeArea: EdgeInsets,
                     landscape: Bool, railWidth: CGFloat, wide: Bool = false, lane: CGRect? = nil, rightPage: Bool? = nil,
                     sideTabs: Bool = false) -> CGRect {
        var minX = margin, maxX = container.width - margin
        if pose != .tabletop, let lane, lane.width > 2 * margin {
            minX = max(minX, lane.minX + margin); maxX = min(maxX, lane.maxX - margin)
        }
        if pose == .tabletop {
            maxX = container.width - railWidth - gap
        } else if pose == .book, let d = division {
            let right = rightPage ?? ((target?.midX ?? 0) > d.midX)
            if right { minX = d.maxX + DuoContext.hingeGap } else { maxX = d.minX - DuoContext.hingeGap }
        }
        // AX sizes in landscape (Iris, #583): most of the free width, so the body shows three lines or more before any fade.
        let width = min(wide ? .infinity : maxWidth, max(0, maxX - minX))
        let height = size.height
        if pose == .tabletop {
            let top = (division?.maxY ?? 0) + gap, bottom = container.height - safeArea.bottom - gap
            let w = max(0, maxX - minX)
            let y = max(top, bottom - height)
            // Never over its own target (Iris, #583): a tile in the lower half pushes the card below it, else above it.
            if let t = target, t.minX < maxX, CGRect(x: minX, y: y, width: w, height: height).intersects(t) {
                if t.maxY + gap + height <= bottom { return CGRect(x: minX, y: t.maxY + gap, width: w, height: height) }
                if t.minY - gap - height >= top { return CGRect(x: minX, y: t.minY - gap - height, width: w, height: height) }
                // No room above or below: beside it, on the wider side.
                let leftRoom = t.minX - gap - minX, rightRoom = maxX - (t.maxX + gap)
                return rightRoom >= leftRoom
                    ? CGRect(x: t.maxX + gap, y: y, width: max(0, rightRoom), height: height)
                    : CGRect(x: minX, y: y, width: max(0, leftRoom), height: height)
            }
            return CGRect(x: minX, y: y, width: w, height: height)
        }
        let x = min(max(minX, (target?.midX ?? (minX + maxX) / 2) - width / 2), maxX - width)
        let top = safeArea.top + 8
        let bottom = container.height - (landscape || sideTabs ? safeArea.bottom + margin : max(safeArea.bottom, 0) + tabBarReserve)
        guard let t = target else { return CGRect(x: x, y: max(top, bottom - height), width: width, height: height) }
        if t.maxY + gap + height <= bottom { return CGRect(x: x, y: t.maxY + gap, width: width, height: height) }
        if t.minY - gap - height >= top { return CGRect(x: x, y: t.minY - gap - height, width: width, height: height) }
        return CGRect(x: x, y: top, width: width, height: height)
    }
}

// MARK: - Overlay

/// The fade with the step's lit parts (TourSpotlight) and the step card (or the welcome). Lives over the whole app in RootView; hidden while any sheet or
/// panel is open, and back on the same step when it closes.
struct TourOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var duo: DuoContext
    var anchors: [TourStep: [TourAnchor]]
    /// The Library's area (global), or nil away from it.
    var lane: CGRect? = nil
    @State private var cardSize: CGSize = .zero
    @AccessibilityFocusState private var focused: Bool
    @AppStorage(ReadingSide.key) private var pageOnLeft = false

    /// Step 1's update (bug-339): the one the tour opened, while its page is open and it is still the game's newest.
    private var first: Release? { model.tourFirstRelease }
    /// The pose the card is placed in. On a game's page Open sideways is two pages, as Book is, so step 1's card sits on the update's page.
    private var place: DuoContext { first == nil ? duo : duo.gamePageContext() }
    private var firstLine: String {
        TourFirstUpdateCopy.line(oneColumn: duo.oneColumn, tabletop: duo.pose == .tabletop, pageOnLeft: pageOnLeft)
    }

    private var covered: Bool { model.tourCovered }
    private var cardUp: Bool { !covered && (model.tourWelcome || model.tourStep != nil || first != nil) }
    private var empty: Bool { model.data.collection.isEmpty }
    /// AX sizes with room for a wide card: Skip tour and Next sit side by side and the body gets the width.
    private var wide: Bool {
        let free = place.pose == .book
            ? (place.division.map { $0.minX - TourLayout.margin - DuoContext.hingeGap } ?? duo.size.width / 2)
            : duo.size.width - 2 * TourLayout.margin - (duo.pose == .tabletop ? TabletopRail.width : 0)
        return typeSize.isAccessibilitySize && free >= TourLayout.wideFrom
    }
    private var bottomBar: Bool {
        TourLayout.tabsAtBottom(measured: model.tabBarInsets, screenBottom: duo.safeArea.bottom, pose: duo.pose, landscape: duo.isLandscape)
    }
    private var large: Bool { TourLayout.isLarge(typeSize) }
    @State private var origin: CGPoint = .zero
    @State private var textHeight: CGFloat = 0
    @State private var buttonsHeight: CGFloat = 44
    @State private var moreAbove = false
    @State private var moreBelow = false

    private let spots = TourSpots.shared
    /// A reported part in the overlay's own space.
    private func local(_ part: TourSpots.Part) -> CGRect? { spots.rect(part)?.offsetBy(dx: -origin.x, dy: -origin.y) }
    private var litRow: CGRect? {
        let part: TourSpots.Part = duo.pose == .tabletop ? (large ? .outlineName : .outlineRow) : large ? .rowName : .row
        return local(part).flatMap { TourSpotLayout.lit($0, in: window, pad: large ? TourSpotLayout.pad : TourSpotLayout.rowPad) }
    }
    /// The whole screen: a lit part may run on under the home indicator, as the page does.
    private var window: CGSize { CGSize(width: duo.size.width, height: duo.size.height + duo.safeArea.bottom) }
    /// `duo.size` already ends above the home indicator, so the steps' card does not leave that room a second time. With the tabs along the
    /// bottom the reserve counts from the screen's edge, as before; the welcome keeps its place.
    private var insets: EdgeInsets {
        var i = duo.safeArea
        if model.tourFades, !bottomBar { i.bottom = 0 }
        return i
    }

    /// "Open a game": the tile it lights, and the game that tile opens.
    private var litTile: TourAnchor? {
        guard model.tourStep == .openGame, model.nav.gameID == nil else { return nil }
        let all = (anchors[.openGame] ?? []).map { TourAnchor(rect: $0.rect.offsetBy(dx: -origin.x, dy: -origin.y), game: $0.game) }
        let rect = TourLayout.target(all.map(\.rect), container: duo.size, pose: duo.pose, division: duo.division)
        return rect.flatMap { r in all.first { $0.rect == r } }
    }

    /// What the card is placed by: the game of "Open a game", or the first row of Updates (its name alone from AX3, or where the whole row
    /// leaves no room for the card under it).
    private func placed(by step: TourStep?) -> CGRect? {
        switch step {
        case .openGame:
            return litTile.flatMap { TourSpotLayout.lit($0.rect, in: window) }
        case .updates:
            guard let row = local(.feedRow), let name = local(.feedName) else { return nil }
            let fits = row.maxY + TourSpotLayout.pad + TourLayout.gap + cardSize.height <= duo.size.height - insets.bottom - TourLayout.gap
            return TourSpotLayout.lit(large || !fits ? name : row, in: window)
        case nil: return nil
        }
    }

    /// The lit parts of the step showing, and the line between them on two pages.
    private func lit(target: CGRect?, card: CGRect) -> (lit: [CGRect], link: [CGPoint]) {
        guard first != nil else { return ([target].compactMap { $0 }, []) }
        if duo.pose == .tabletop { return ([local(.plate).flatMap { TourSpotLayout.lit($0, in: window) }, litRow].compactMap { $0 }, []) }
        guard let name = local(.pageName) else { return ([], []) }
        let blocks = large ? [] : spots.rects(.pageBlock).map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
        guard let page = TourSpotLayout.page(name: name, blocks: blocks, cardTop: card.minY, in: window) else { return ([], []) }
        guard !duo.oneColumn, let row = litRow else { return ([page], []) }
        return ([row, page], large ? [] : TourSpotLayout.link(row: row, page: page, name: name, division: place.division))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if cardUp {
                let step = model.tourStep
                let aim = placed(by: step)
                let docked = TourLayout.card(size: cardSize, target: aim, container: duo.size, pose: place.pose,
                                            division: place.division, safeArea: insets, landscape: duo.isLandscape,
                                            railWidth: TabletopRail.width, wide: wide || large,
                                            lane: lane?.offsetBy(dx: -origin.x, dy: -origin.y), rightPage: first == nil ? nil : !pageOnLeft, sideTabs: !bottomBar)
                let frame = first != nil && duo.pose == .tabletop
                    ? TourSpotLayout.tabletopCard(docked, above: litRow, foldBottom: duo.division?.maxY ?? 0, bottom: duo.size.height - insets.bottom - TourLayout.gap)
                    : docked
                if model.tourFades {
                    let parts = lit(target: aim, card: frame)
                    TourFade(lit: parts.lit, link: parts.link, open: step == .openGame ? parts.lit.first : nil,
                             key: "\(step?.rawValue ?? -1) \(first?.id ?? "") \(duo.pose.rawValue) \(duo.isLandscape) \(pageOnLeft)",
                             ready: spots.moving == 0 && cardSize != .zero)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))   // TourFadeLeaving takes over
                    // VoiceOver: the faded page is hidden whole, so the lit game is offered here (Iris, 2 Jan). A tap still lands on its tile.
                    if let game = litTile?.game, let hole = parts.lit.first {
                        Color.clear.frame(width: hole.width, height: hole.height)
                            .allowsHitTesting(false)
                            .accessibilityElement()
                            .accessibilityLabel(game.name)
                            .accessibilityHint("Opens the game")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { model.browseGame(game) }
                            .accessibilityIdentifier("tourLitGame")
                            .offset(x: hole.minX, y: hole.minY)
                    }
                }
                TourCardPlace(frame: frame, placed: cardSize != .zero && !(aim == nil && step == .updates && !empty), onShown: { focused = true }) {
                    card(step: step, pointed: step == .openGame && aim != nil)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
                }
                .onChange(of: cardSize == .zero ? nil : frame.minY + origin.y, initial: true) { _, y in spots.cardTop = y }
                // The next step's card is up before this one has faded out, and keeps its own top.
                .onDisappear { if !cardUp { spots.cardTop = nil } }
                .id(step.map { "step \($0.rawValue)" } ?? (first == nil ? "welcome" : "first"))
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .frame(width: duo.size.width, height: duo.size.height, alignment: .topLeading)
        #if INTERNAL
        // QA: what step 2's wording was decided from, for the tour scenario's per-pose check (bug-081).
        .overlay(alignment: .topLeading) {
            if model.tourStep != nil {
                let m = model.tabBarInsets
                Text("tour-tabbar: \(bottomBar ? "bottom" : "side"); tab content insets bottom \(Int(m?.bottom ?? -1)) leading \(Int(m?.leading ?? -1)) trailing \(Int(m?.trailing ?? -1)); screen bottom \(Int(duo.safeArea.bottom)); pose \(duo.pose.rawValue)")
                    .font(.system(size: 1)).frame(width: 3, height: 1).clipped()
                    .accessibilityIdentifier("tourTabBar")
            }
        }
        #endif
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .onChange(of: origin.y + duo.size.height, initial: true) { _, y in spots.bottom = y }
        .onChange(of: model.tourFades ? litTile?.game?.id : nil, initial: true) { _, id in spots.litGame = id }
        .onDisappear { spots.litGame = nil }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .easeOut(duration: 0.25), value: model.tourStep)
        .animation(.easeInOut(duration: 0.2), value: covered)
        .background { TourFadeLeaving(up: model.tourFades) }   // outside the animations above: it is there in full at once
        .onChange(of: first?.id, initial: true) { _, id in
            guard id != nil else { return }
            AccessibilityNotification.Announcement("\(TourFirstUpdateCopy.spokenTitle(onPS5: TourFirstUpdateCopy.sayPS5(first))). \(firstLine)").post()
            focused = false   // the card takes it once it shows
        }
        // A history that loads late can move the game's newest update (bug-228b): the step follows it.
        .onChange(of: model.tourTipRelease.map { model.tourTipStillNewest($0) }) { _, still in if still == false { model.tourFollowsNewest() } }
        .onChange(of: model.tourStep, initial: true) { _, step in
            guard let step else { return }
            AccessibilityNotification.Announcement(step.announcement(emptyLibrary: empty, bottomBar: bottomBar, counts: model.tourCounts,
                                                                        hasGame: step != .openGame || model.tourHasGameToOpen)).post()
            focused = false
        }
    }

    @ViewBuilder private func card(step: TourStep?, pointed: Bool) -> some View {
        let hasGame = step != .openGame || model.tourHasGameToOpen
        let onGamePage = model.nav.gameID != nil
        let maxHeight = large
            ? duo.size.height * TourLayout.largeCardShare
            : duo.pose == .tabletop
            ? max(120, duo.size.height - (duo.division?.maxY ?? 0) - duo.safeArea.bottom - 2 * TourLayout.gap)
            : typeSize.isAccessibilitySize
                // AX5: the card may take the screen between the safe area and the tab bar, so the body is never cut to a
                // title (Closed landscape AX5 at c73186d2 showed only "2 of 3" and half a title).
                ? duo.size.height - duo.safeArea.top - (duo.isLandscape ? duo.safeArea.bottom + TourLayout.margin : TourLayout.tabBarReserve + duo.safeArea.bottom) - 8
                : duo.size.height * (duo.isLandscape ? 0.7 : 0.5)   // landscape is short: 0.5 cut the last line of step 3 (Quinn, 2eed0fa)
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let step {
                        if !wide, model.tourCounts {
                            Text(step.counter).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                                .accessibilityHidden(true)
                        }
                        Text(step.title(onGamePage: onGamePage)).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                            .accessibilityLabel(step.spokenTitle(counts: model.tourCounts, onGamePage: onGamePage))
                            .accessibilityFocused($focused)
                        // The same order at every size: the body, then where the tab lives (Iris, #703).
                        Text(step.body(emptyLibrary: empty, hasGame: hasGame, pointed: pointed)).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                            .accessibilityLabel(step.body(emptyLibrary: empty, hasGame: hasGame, pointed: false))
                        placeLine(step)
                    } else if let r = first {
                        let title = TourFirstUpdateCopy.sayPS5(r)
                        if !wide {
                            Text(TourFirstUpdateCopy.counter).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                                .accessibilityHidden(true)
                        }
                        Text(TourFirstUpdateCopy.title(onPS5: title)).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                            .accessibilityLabel(TourFirstUpdateCopy.spokenTitle(onPS5: title))
                            .accessibilityFocused($focused)
                        // From AX3 the title and its buttons are the card (Iris).
                        if !large { Text(firstLine).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary) }
                    } else {
                        Text(TourCopy.welcomeTitle).font(PlayscribeFont.title3).foregroundStyle(PlayscribeRole.textPrimary)
                            .accessibilityFocused($focused)
                        Text(TourCopy.welcomeLine).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(large ? .visible : .automatic)
            .scrollIndicatorsFlash(onAppear: large)
            .accessibilityIdentifier("tourText")
            // AX5: the text scrolls inside the card and fades at a cut edge so it reads as "more"; the buttons stay put below.
            .onScrollGeometryChange(for: [Bool].self) { g in
                [g.contentOffset.y > 1, g.contentSize.height - g.contentOffset.y > g.containerSize.height + 1]
            } action: { _, v in moreAbove = v[0]; moreBelow = v[1] }
            // Large text: no fade, the scroll indicator says "more" (Iris, #703).
            .mask(LinearGradient(stops: [.init(color: moreAbove && !large ? .clear : .black, location: 0),
                                         .init(color: .black, location: moreAbove && !large ? 0.15 : 0),
                                         .init(color: .black, location: moreBelow && !large ? 0.85 : 1),
                                         .init(color: moreBelow && !large ? .clear : .black, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            // Exactly the text's height, up to what the card has left after its padding and the measured buttons; only past
            // that does it scroll (a max-height frame let the scroll view settle shorter than its room: e399276e AX5).
            .frame(height: min(max(textHeight, 1), max(60, maxHeight - buttonsHeight - 12 - 32)))
            buttons(step: step)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
        }
        // Tabletop's lower half is under 500 pt: at AX5 the words alone filled it and the last lines scrolled out of sight
        // (Quinn, a7abda6), so the card's type stops at AX2 there, as the stage plate's does.
        .dynamicTypeSize(...(large || duo.pose == .tabletop ? DynamicTypeSize.accessibility2 : DynamicTypeSize.accessibility5))
        .padding(16)
        // The shape's own shadow, so the words cast none (bug-275).
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PlayscribeRole.card)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PlayscribeColor.vellum300.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(model.tourWelcome ? "tourWelcome" : "tourCard")
        .accessibilityAction(.escape) { if step?.isLast == true { model.advanceTour() } else if !model.tourWelcome { model.skipTour() } }
    }

    /// Points by word and picture: the tab's own glyph and label, and where it is in this pose.
    @ViewBuilder private func placeLine(_ step: TourStep) -> some View {
        if let place = step.place(bottomBar: bottomBar) {
            Text("\(Text(Image(systemName: TourStep.updatesSymbol)).foregroundStyle(PlayscribeRole.action)) \(place)")
                .foregroundStyle(PlayscribeRole.textPrimary)
                .font(PlayscribeFont.headline)
                .padding(.vertical, 2)
                .accessibilityLabel(place)
        }
    }

    @ViewBuilder private func buttons(step: TourStep?) -> some View {
        let stacked = typeSize.isAccessibilitySize && !wide
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        // Stacked, the filled button leads; side by side it trails (Iris, tour-082 spec).
        layout {
            if let counter = step?.counter ?? (first == nil ? nil : TourFirstUpdateCopy.counter), wide, model.tourCounts {
                // Wide AX card: the step count joins the button row, so the text keeps its height for the body.
                Text(counter).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize().accessibilityHidden(true)
            }
            if let step {
                if stacked { next(step) }
                // Step 2 has Done alone: Skip tour there would do the same thing (bug-339).
                if step.isLast { if !stacked { Spacer(minLength: 0) } } else { skip }
                if !stacked { next(step) }
            } else if first != nil {
                if stacked { nextFromFirst }
                skip
                if !stacked { nextFromFirst }
            } else {
                secondary(TourCopy.skip) { model.endTour() }
                    .accessibilityHint("Goes to your Library. You can replay the tour in Settings")
                primary(TourCopy.take) { model.startTour() }
                    .accessibilityHint("Shows two short tips")
            }
        }
    }

    /// "Skip tour" at every size (Iris, #703); the AX card is full width, so the label has the room.
    private var skip: some View {
        secondary(TourCopy.skipTour) { model.skipTour() }
            .accessibilityHint("Ends the tour. You can replay it in Settings")
            .accessibilityIdentifier("tourSkipTour")
    }
    private func next(_ step: TourStep) -> some View {
        primary(step.primary) { if model.tourStep == step { model.advanceTour() } }   // not from a card on its way out
            .accessibilityHint(step.isLast ? "Finishes the tour" : "Shows the next tip")
            .accessibilityIdentifier(step.isLast ? "tourDone" : "tourNext")
    }
    private var nextFromFirst: some View {
        primary(TourStep.openGame.primary) { if first != nil { model.tourTipNext() } }
            .accessibilityHint("Shows the next tip")
            .accessibilityIdentifier("tourNext")
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.onAction)
                .padding(.horizontal, 14)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                .background(PlayscribeRole.action, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .tappableFrame()
    }

    private func secondary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.action)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: typeSize.isAccessibilitySize ? .center : .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
    }
}
