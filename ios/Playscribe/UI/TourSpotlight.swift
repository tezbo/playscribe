import SwiftUI

// The intro tour's look (Iris, design/tour-082/spec.md, 2 Jan; the product owner on build 34: "I can't see what I'm meant to be looking at"): each step fades the
// whole window and leaves lit only what its card is about. On two pages a line joins the update's row to its notes.

// MARK: - Where the lit parts are

/// The frames of the parts a step can light, in global space. Views report only while their step shows (a reader on every row made long
/// pages lag, 0.2.0). A plain store, not a preference: the Updates tab's rows are List cells.
@MainActor @Observable final class TourSpots {
    static let shared = TourSpots()

    enum Part: Hashable {
        /// Step 1: the update's row in the list, and the name in it.
        case row, rowName
        /// Step 1, Tabletop: the first heading of the outline in the lower half, which is the update itself, and the name in it.
        case outlineRow, outlineName
        /// Step 1: the update's page: its name, then each block under it (a paragraph, a heading, a list row).
        case pageName, pageBlock
        /// Step 1, Tabletop: the text plate on the stage.
        case plate
        /// Step 2: the first row of the Updates tab, and the name in it.
        case feedRow, feedName
    }
    private struct Spot { var part: Part; var rect: CGRect; var order: Int }
    private var spots: [UUID: Spot] = [:]
    @ObservationIgnored private var order = 0
    /// How many scrolls are still bringing a lit part into view. The lit parts come in once they have landed.
    private(set) var moving = 0
    /// The card's top edge (global), so a page can bring the update's name clear of it. Nil while no card shows.
    var cardTop: CGFloat?
    /// The game "Open a game" lights.
    var litGame: String?
    /// Where the tour's layer ends, above the home indicator (global).
    var bottom: CGFloat?

    func set(_ id: UUID, _ part: Part, _ rect: CGRect) {
        if spots[id] == nil { order += 1 }
        let new = spots[id]?.order ?? order
        if spots[id]?.rect != rect || spots[id]?.part != part { spots[id] = Spot(part: part, rect: rect, order: new) }
    }
    func remove(_ id: UUID) { if spots[id] != nil { spots[id] = nil } }
    /// The part's frame: the view that appeared last, as a pushed page sits over the one it came from.
    func rect(_ part: Part) -> CGRect? { spots.values.filter { $0.part == part && !$0.rect.isEmpty }.max { $0.order < $1.order }?.rect }
    func rects(_ part: Part) -> [CGRect] { spots.values.filter { $0.part == part && !$0.rect.isEmpty }.map(\.rect) }
    func beginMove() { moving += 1 }
    func endMove() { moving = max(0, moving - 1) }
}

private struct TourSpotReader: View {
    var part: TourSpots.Part
    /// A page under a pushed one is laid out again by a fold while nobody sees it, so a frame counts only between appear and disappear.
    private final class Seen { let id = UUID(); var rect: CGRect?; var onScreen = false }
    @State private var seen = Seen()
    var body: some View {
        Color.clear
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { seen.rect = $0; if seen.onScreen { TourSpots.shared.set(seen.id, part, $0) } }
            .onAppear { seen.onScreen = true; if let r = seen.rect { TourSpots.shared.set(seen.id, part, r) } }
            .onDisappear { seen.onScreen = false; TourSpots.shared.remove(seen.id) }
    }
}

private struct TourPageSpot: ViewModifier {
    @Environment(AppModel.self) private var model
    var part: TourSpots.Part
    var releaseID: String
    func body(content: Content) -> some View { content.tourSpot(part, when: model.tourTipShowing(for: releaseID)) }
}

extension View {
    /// Reports this view's frame as a part the tour can light. The view keeps its identity whether or not it reports.
    func tourSpot(_ part: TourSpots.Part, when active: Bool) -> some View {
        background { if active { TourSpotReader(part: part).accessibilityHidden(true) } }
    }
    /// The same, while step 1 is about this update.
    func tourSpot(_ part: TourSpots.Part, update releaseID: String) -> some View { modifier(TourPageSpot(part: part, releaseID: releaseID)) }
}

// MARK: - Geometry (pure, unit tested)

nonisolated enum TourSpotLayout {
    static let pad: CGFloat = 8
    /// A row with its own filled ground brings its own room; 8 pt more cut the line above it (run 53244870760).
    static let rowPad: CGFloat = 3
    static let corner: CGFloat = 14
    static let line: CGFloat = 2
    /// Between a lit part and the card.
    static let cardGap: CGFloat = 12
    /// Between the line's upright part and the hinge band.
    static let hingeClear: CGFloat = 8
    /// The line meets a long name at its first line.
    static let nameLine: CGFloat = 22

    /// A lit part: 8 pt around its content, inside the window.
    static func lit(_ r: CGRect, in size: CGSize, pad: CGFloat = pad) -> CGRect? {
        let out = r.insetBy(dx: -pad, dy: -pad).intersection(CGRect(origin: .zero, size: size).insetBy(dx: line, dy: line))
        return out.isNull || out.width < 8 || out.height < 8 ? nil : out
    }

    /// The lit part of the update's page: from its name down to the last whole block that ends clear of the card, never through a line of
    /// text. The name alone when nothing under it fits.
    static func page(name: CGRect, blocks: [CGRect], cardTop: CGFloat, in size: CGSize) -> CGRect? {
        let limit = cardTop - cardGap - pad
        var out = name
        for b in blocks.filter({ $0.minY >= name.minY - 1 && $0.maxX > name.minX && $0.minX < max(name.maxX, name.minX + 1) })
            .sorted(by: { $0.maxY < $1.maxY }) where b.maxY <= limit { out = out.union(b) }
        // A block that starts inside what is lit is cut by its edge: stop above it.
        guard let r = lit(out, in: size) else { return nil }
        let next = blocks.filter { $0.minY >= out.maxY - 1 }.map(\.minY).min() ?? .infinity
        return CGRect(x: r.minX, y: r.minY, width: r.width, height: min(r.maxY, max(out.maxY, next - 2)) - r.minY)
    }

    /// The line from the row to the update's name: out of the row's edge, up (or down) the list page's side of the gap, then across to the
    /// name. Mirrored with the sides swapped. `row` and `page` are the lit parts; `name` is the update's name on the page.
    static func link(row: CGRect, page: CGRect, name: CGRect, division: CGRect?) -> [CGPoint] {
        let right = page.midX > row.midX
        let startX = right ? row.maxX : row.minX, endX = right ? page.minX : page.maxX
        guard right ? endX > startX : endX < startX else { return [] }
        let clear = hingeClear + line / 2
        // Clear of the band where the page leaves the room; in the middle of a smaller gap.
        var x = division.map { right ? $0.minX - clear : $0.maxX + clear } ?? (startX + endX) / 2
        if right ? x < startX + line : x > startX - line {
            let edge = division.map { right ? $0.minX : $0.maxX } ?? endX
            x = (startX + edge) / 2
        }
        let y = name.minY + min(name.height / 2, nameLine)
        if abs(y - row.midY) < 1 { return [CGPoint(x: startX, y: y), CGPoint(x: endX, y: y)] }
        // The row's edge is level with the name somewhere (they overlap): a straight line there, with no step.
        if row.minY + corner <= y, y <= row.maxY - corner { return [CGPoint(x: startX, y: y), CGPoint(x: endX, y: y)] }
        return [CGPoint(x: startX, y: row.midY), CGPoint(x: x, y: row.midY), CGPoint(x: x, y: y), CGPoint(x: endX, y: y)]
    }

    /// Tabletop, step 1: the card directly above the lit row, in the lower half; under it where there is no room above.
    static func tabletopCard(_ card: CGRect, above lit: CGRect?, foldBottom: CGFloat, bottom: CGFloat) -> CGRect {
        guard let lit else { return card }
        var out = card
        let over = lit.minY - cardGap - card.height
        if over >= foldBottom + cardGap { out.origin.y = over }
        else if lit.maxY + cardGap + card.height <= bottom { out.origin.y = lit.maxY + cardGap }
        else { out.origin.y = foldBottom + cardGap }
        return out
    }

    /// The scroll offset that brings `part` whole above `bottom`, given its frame with the page at its top. The page stays at its top when the
    /// part already fits, and the part's own top never goes above `top`.
    static func place(_ part: CGRect, top: CGFloat, bottom: CGFloat) -> CGFloat {
        max(0, min(part.maxY - bottom, part.minY - top))
    }
}

// MARK: - The fade

/// Everything but the lit parts, even-odd. It runs past its own frame so it covers the rail, the tabs and the area under the clock.
nonisolated struct TourFadeShape: Shape {
    var holes: [CGRect]
    func path(in rect: CGRect) -> Path {
        var p = Path(rect.insetBy(dx: -400, dy: -400))
        for h in holes { p.addRoundedRect(in: h, cornerSize: CGSize(width: TourSpotLayout.corner, height: TourSpotLayout.corner), style: .continuous) }
        return p
    }
}

nonisolated struct TourLinkShape: Shape {
    var points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = points.first, let last = points.last else { return p }
        p.move(to: first)
        for i in points.indices.dropFirst().dropLast() {
            let a = points[i - 1], b = points[i], c = points[i + 1]
            let r = min(6, hypot(b.x - a.x, b.y - a.y) / 2, hypot(c.x - b.x, c.y - b.y) / 2)
            p.addArc(tangent1End: b, tangent2End: c, radius: r)
        }
        p.addLine(to: last)
        return p
    }
}

nonisolated struct TourArrowhead: Shape {
    var tip: CGPoint
    var pointsRight: Bool
    func path(in rect: CGRect) -> Path {
        let back = tip.x + (pointsRight ? -7 : 7)
        var p = Path()
        p.move(to: CGPoint(x: back, y: tip.y - 6))
        p.addLine(to: tip)
        p.addLine(to: CGPoint(x: back, y: tip.y + 6))
        return p
    }
}

/// The fade with its lit parts and, on two pages, the line between them. It takes every touch, so nothing behind it can be tapped or
/// scrolled, except through `open`: the lit game of "Open a game".
struct TourFade: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || FrontCoverPage.qaReduceMotion }
    var lit: [CGRect]
    var link: [CGPoint] = []
    var open: CGRect?
    /// The step and the pose: a change brings the lit parts in again.
    var key: String
    /// False while a page is still scrolling its part into view.
    var ready: Bool
    @State private var shown = false
    @State private var drawn = false

    /// On a faded cream page the brown ring is lost, so the light outline is the page's own cream.
    private var ink: Color { scheme == .dark ? PlayscribeRole.tourRing : PlayscribeRole.bg }
    private var fade: Color { Self.ground(scheme, contrast) }
    static func ground(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> Color {
        let strength = contrast == .increased ? 0.8 : scheme == .dark ? 0.66 : 0.6
        return (scheme == .dark ? Color.black : Color(red: 9 / 255, green: 8 / 255, blue: 12 / 255)).opacity(strength)
    }
    private struct Ready: Equatable { var key: String; var ready: Bool }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TourFadeShape(holes: lit).fill(fade, style: FillStyle(eoFill: true))
            ForEach(Array(lit.enumerated()), id: \.offset) { _, r in
                let shape = RoundedRectangle(cornerRadius: TourSpotLayout.corner, style: .continuous)
                // Until the part is in place it is faded with the rest.
                shape.fill(fade).opacity(shown ? 0 : 1)
                    .overlay(shape.strokeBorder(ink, lineWidth: TourSpotLayout.line).opacity(shown ? 1 : 0))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
            if let tip = link.last, let before = link.dropLast().last {
                TourLinkShape(points: link).trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(ink, style: StrokeStyle(lineWidth: TourSpotLayout.line, lineCap: .round, lineJoin: .round))
                    .opacity(shown ? 1 : 0)
                TourArrowhead(tip: tip, pointsRight: tip.x > before.x)
                    .stroke(ink, style: StrokeStyle(lineWidth: TourSpotLayout.line, lineCap: .round, lineJoin: .round))
                    .opacity(drawn && shown ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .background {
            Color.clear
                .contentShape(TourFadeShape(holes: open.map { [$0] } ?? []), eoFill: true)
                .onTapGesture {}
        }
        .accessibilityHidden(true)
        .task(id: Ready(key: key, ready: ready)) {
            shown = false
            drawn = reduceMotion
            guard ready else { return }
            // One beat for the frames of a page that has just opened.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { shown = true }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) { drawn = true }
        }
    }
}

/// How the fade leaves (Iris, #1244): the fade with its lit parts goes at once, and this plain one, already in its place in the same frame,
/// fades out. A closing that was animated came a frame late, and that frame lasts as long as the Library takes to build (run 53295024129:
/// its Playing and Upcoming row was lit). It also holds the clock light until the page under it is light again.
struct TourFadeLeaving: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    /// The tour's own fade shows.
    var up: Bool
    @State private var gone = true
    @State private var holdsClock = false

    nonisolated static func opacity(up: Bool, gone: Bool) -> Double { up || gone ? 0 : 1 }

    var body: some View {
        TourFadeShape(holes: []).fill(TourFade.ground(scheme, contrast))
            .opacity(Self.opacity(up: up, gone: gone))
            .transaction(value: up) { $0.animation = nil }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: up) {
                if up { gone = false; hold(true); return }
                guard !gone else { return }
                withAnimation(.easeOut(duration: 0.25)) { gone = true }
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                hold(false)
            }
            .onDisappear { hold(false) }
    }

    private func hold(_ on: Bool) {
        guard holdsClock != on else { return }
        holdsClock = on
        StatusBarTone.shared.setFaded(on)
    }
}

/// One step's card. Each step has its own (Iris, #1244: one card that slid and changed its words left its buttons behind on the page): it
/// waits unseen until its place has held, then fades in there, and fades out whole where it was. Nothing slides.
struct TourCardPlace<Card: View>: View {
    var frame: CGRect
    /// False while what the card points at has not been laid out yet.
    var placed: Bool
    var onShown: () -> Void
    @ViewBuilder var card: Card
    @State private var shown = false

    private struct Look: Equatable { var frame: CGRect; var placed: Bool }

    var body: some View {
        card
            .frame(width: frame.width)
            .offset(x: frame.minX, y: frame.minY)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .task(id: Look(frame: frame, placed: placed)) {
                guard !shown else { return }
                // A page with nothing to point at still gets its card, a little later.
                try? await Task.sleep(for: .milliseconds(placed ? 100 : 700))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { shown = true }
                onShown()
            }
    }
}

// MARK: - Bringing the lit part into view

/// Scrolls a page so the part step 1 lights is whole: the update's row in the list, or its name on its page. Again for each pose; the
/// page does not scroll by hand while it is faded.
private struct TourBringsIntoView: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    var part: TourSpots.Part
    var gameID: String
    @Binding var position: ScrollPosition
    @Binding var offset: CGFloat
    @State private var frame: CGRect = .zero

    private struct Key: Equatable { var release: String?; var pose: Pose; var landscape: Bool; var size: DynamicTypeSize; var cardTop: Int?; var frame: [Int] }
    /// The update step 1 is about, while this page is the one it is on.
    private var release: String? {
        guard model.nav.gameID == gameID, let id = model.tourTipRelease, model.tourTipShowing(for: id) else { return nil }
        return id
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .task(id: Key(release: release, pose: duo.pose, landscape: duo.isLandscape, size: typeSize,
                          cardTop: release == nil ? nil : TourSpots.shared.cardTop.map { Int($0) },
                          frame: release == nil ? [] : [frame.minY, frame.maxY].map { Int($0) })) {
                guard let release else { return }
                let spots = TourSpots.shared
                spots.beginMove()
                defer { spots.endMove() }
                // A fold lays the page out more than once and puts its old reading place back along the way, so one scroll after a wait could
                // be worked out from a pose it was only passing through (run 53259442804: Book kept Closed's 48 pt). The place is worked out
                // from the page's top each time, until it has held for three looks.
                var held = 0, last: (to: CGFloat, from: CGFloat)?
                for look in 0..<25 {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                    guard let r = target(spots) else {
                        held = 0
                        // Not built yet: Tabletop's outline is under the game's details, and a row can be far down a lazy list.
                        if part == .row, look >= 2, look.isMultiple(of: 2) {
                            if duo.pose == .tabletop { position.scrollTo(y: offset + frame.height * 0.6) }
                            else { position.scrollTo(id: "row-\(release)", anchor: .center) }
                        }
                        continue
                    }
                    let y = place(r.offsetBy(dx: 0, dy: offset), spots)
                    // There, or as far as the page goes.
                    if abs(y - offset) <= 1 || last.map({ $0.to == y && $0.from == offset }) == true { held += 1 } else {
                        held = 0
                        last = (y, offset)
                        position.scrollTo(y: y)
                    }
                    // Not before the reading place a fold puts back after 400 ms (ContentsView.restoreList).
                    guard held >= 3, look >= 5 else { continue }
                    log("held at \(Int(offset)) for \(Int(y)), look \(look)")
                    return
                }
                log("never held: offset \(Int(offset)), part \(target(spots).map { "\($0)" } ?? "none")")
            }
    }

    /// QA: where step 1 left the page, for the scenario's screen dump.
    private func log(_ text: String) {
        #if INTERNAL
        NotificationService.shared.qaScheduleLog += "; tour \(part) \(duo.pose) \(text)"
        #endif
    }
    private func target(_ spots: TourSpots) -> CGRect? {
        guard part == .row else { return spots.rect(part) }
        let name = TourLayout.isLarge(typeSize)
        return duo.pose == .tabletop ? spots.rect(name ? .outlineName : .outlineRow) : spots.rect(name ? .rowName : .row)
    }
    /// The scroll offset that shows the part, from where it sits with the page at its top.
    private func place(_ r: CGRect, _ spots: TourSpots) -> CGFloat {
        let margin = TourSpotLayout.pad + 4
        let foot = min(frame.maxY, spots.bottom ?? .infinity)
        if part == .row {
            // Tabletop: no lower than the foot of the lower half, so the card fits directly above it. Two pages: under the pinned section bar
            // and above the page's faded foot.
            return duo.pose == .tabletop ? TourSpotLayout.place(r, top: frame.minY + margin, bottom: foot - margin)
                : TourSpotLayout.place(r, top: frame.minY + 84, bottom: foot - 40)
        }
        guard let card = spots.cardTop else { return 0 }
        return TourSpotLayout.place(r, top: frame.minY + margin, bottom: card - TourSpotLayout.cardGap - margin)
    }
}

extension View {
    func tourBringsIntoView(_ part: TourSpots.Part, gameID: String, position: Binding<ScrollPosition>, offset: Binding<CGFloat>) -> some View {
        modifier(TourBringsIntoView(part: part, gameID: gameID, position: position, offset: offset))
    }
}

/// Step 2: the list comes up at its top. At the largest text the whole first row is taller than the screen leaves beside the card, so its update's name goes to the top of the
/// list. A List has no scroll offset to set, so this finds the scroll view it sits in. Put it behind the name.
struct TourNameToTop: UIViewRepresentable {
    /// The largest text: the name itself goes to the top, not the list's first line.
    var large: Bool
    func makeUIView(context: Context) -> Probe { let p = Probe(); p.large = large; return p }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        var large = false
        private var task: Task<Void, Never>?
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            task?.cancel()
            guard window != nil else { return }
            task = Task { @MainActor [weak self] in
                TourSpots.shared.beginMove()
                defer { TourSpots.shared.endMove() }
                // Twice: the large title folds away with the first scroll and takes its height out of the inset.
                for wait in [300, 200] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    guard !Task.isCancelled, let self, self.window != nil, let scroll = self.scrollView else { return }
                    let name = self.convert(self.bounds, to: scroll)
                    let y = self.large ? name.minY - scroll.adjustedContentInset.top - TourSpotLayout.pad - 4 : -scroll.adjustedContentInset.top
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(-scroll.adjustedContentInset.top, y)), animated: false)
                }
            }
        }
        private var scrollView: UIScrollView? {
            var v = superview
            while let s = v { if let s = s as? UIScrollView { return s }; v = s.superview }
            return nil
        }
    }
}

/// "Open a game": scrolls the Library up until the lit tile is whole, as far as the page goes (at the largest text in Closed the screen's foot
/// cut it). Put it behind the tile.
struct TourTileIntoView: UIViewRepresentable {
    /// The pose and the text size: a change looks again.
    var key: String
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { if view.key != key { view.key = key; view.look() } }

    final class Probe: UIView {
        var key = ""
        private var task: Task<Void, Never>?
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func didMoveToWindow() { super.didMoveToWindow(); look() }

        func look() {
            task?.cancel()
            guard window != nil else { return }
            task = Task { @MainActor [weak self] in
                TourSpots.shared.beginMove()
                defer { TourSpots.shared.endMove() }
                // A fold lays the page out more than once.
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled, let self, let window = self.window, let scroll = self.page else { return }
                    let over = self.convert(self.bounds, to: window).maxY + TourSpotLayout.pad + 4 - (window.bounds.maxY - window.safeAreaInsets.bottom)
                    let end = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
                    let y = min(scroll.contentOffset.y + over, end)
                    if over > 1, y > scroll.contentOffset.y { scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false) }
                }
            }
        }
        /// The page's own scroll view, past the row of covers the tile sits in.
        private var page: UIScrollView? {
            var v = superview
            while let s = v {
                if let s = s as? UIScrollView, s.contentSize.height > s.bounds.height + 1 { return s }
                v = s.superview
            }
            return nil
        }
    }
}

// MARK: - What shows

extension AppModel {
    /// Step 1's update, while its page is open and it is still the game's newest.
    var tourFirstRelease: Release? {
        guard tourStep == nil, let id = tourTipRelease, let gid = nav.gameID, tourTipStillNewest(id) else { return nil }
        return release(gid, id)
    }
    /// A sheet or panel is open over the tour: it waits behind it.
    var tourCovered: Bool {
        addSheetOpen || settingsOpen || linksSheetOpen || tagExplainer != nil
            || keepCurrentDetailsOpen || player != nil || trailer != nil || shareReleaseID != nil
    }
    var tourFades: Bool { !tourCovered && !tourWelcome && (tourStep != nil || tourFirstRelease != nil) }
    /// VoiceOver reads only the card while the page is faded, and the lit game of "Open a game", which TourOverlay offers itself.
    var tourHidesPage: Bool { tourFades }
}
