import SwiftUI

/// The pose the app is presented in, derived from the container and its reserved regions rather
/// than device or screen checks (Preparing your app for iPhone Duo: base layout on the scene's
/// or containing view's bounds; never use userInterfaceIdiom or interface orientation).
enum Pose: String {
    /// Outer display, or any compact-width container.
    case closed
    /// Inner display, no active fold.
    case flat
    /// Partly folded with a vertical division: left page, right page.
    case book
    /// Partly folded with a horizontal division: upper stage, lower controls.
    case tabletop

    /// The name QA and the gate use for this pose (Closed, Open, Book, Tabletop), not the enum's own.
    var label: String {
        switch self {
        case .closed: "Closed"
        case .flat: "Open"
        case .book: "Book"
        case .tabletop: "Tabletop"
        }
    }
}

struct DuoContext: Equatable {
    /// The named coordinate space of `DuoReader`'s container, the one `division` is in.
    static let space = "duoContainer"
    var pose: Pose = .closed
    var size: CGSize = .zero
    /// The active fold, in the root container's coordinates.
    var division: CGRect?
    /// Active occlusions (cameras), in the root container's coordinates.
    var occlusions: [CGRect] = []
    /// The container's safe-area insets, as the system reports them (fold harness calibration).
    var safeArea = EdgeInsets()
    /// The container's size with the keyboard's safe area ignored. Zero until measured.
    var stableSize: CGSize = .zero
    /// Landscape of the container, not of what the keyboard leaves of it: on the near-square inner display the keyboard takes
    /// enough height to turn portrait into "landscape", which moved the Add sheet between forms and dropped its keyboard
    /// (probe log bc6bd42: wide flipped about 1.2 s after each presentation change).
    var isLandscape: Bool {
        // stableSize is measured a frame later than size. It is used only when it is the same container with the keyboard's
        // height added back (same width, at least as tall); after a rotation or resize it is stale, so the live size wins.
        let useStable = stableSize != .zero && stableSize.width == size.width && stableSize.height >= size.height
        let s = useStable ? stableSize : size
        return s.width > s.height
    }
    /// bug-246 (Quinn, tabadd on c689dd1, 2 of 2 from Closed): the container's height with any keyboard frame added back. `size`
    /// is what a keyboard leaves, and after a fold from Closed with the keyboard up the system can keep a frame for a while (304 pt
    /// on CI), so a panel sized from `size` came out 304 pt tall. Same rule as `isLandscape`: the stable size only while it is the
    /// same container (same width, at least as tall).
    var fullHeight: CGFloat {
        stableSize != .zero && stableSize.width == size.width && stableSize.height >= size.height ? stableSize.height : size.height
    }
    var isFolded: Bool { division != nil }
    /// R-7: the game page is one column, with the section bar pinned and updates pushed, in Closed and in Open portrait. Book,
    /// Open held upright (wide, bug-125) and Tabletop split on the fold.
    var oneColumn: Bool { pose == .closed || (pose == .flat && !isLandscape) }
    /// bug-125 (Iris, 9 Dec): Open held upright, the inner display wider than tall with no fold, reads as Book: the game on the
    /// left page, the open update on the right. Jun (beta 2) found one 600 pt column with about 134 pt empty on each side.
    var openTwoPage: Bool { pose == .flat && isLandscape }
    /// The hinge band of the open, unfolded inner display. No division is reported there, so the band sits where Book's does:
    /// 40 pt wide around the centre of the whole window (container plus the trailing rail), as RightPagePanel already places
    /// its edge in Open (Iris, #306). Container-based, no device checks.
    var openHinge: CGRect {
        let centre = (size.width + safeArea.leading + safeArea.trailing) / 2
        return CGRect(x: centre - Self.hingeBand / 2, y: 0, width: Self.hingeBand, height: size.height)
    }
    /// Book's division band on the Duo is 40 pt (455 to 495).
    static let hingeBand: CGFloat = 40
    /// The game page's context in Open held upright: Book's, split at `openHinge`, so its pages, hinge insets and fold audit
    /// behave as Book's and folding between the two moves nothing (Iris: no reflow jump). Unchanged in every other pose.
    func gamePageContext() -> DuoContext {
        guard openTwoPage else { return self }
        var c = self
        c.pose = .book
        c.division = openHinge
        return c
    }
    func withStableSize(_ s: CGSize) -> DuoContext { var c = self; c.stableSize = s; return c }

    /// bug-247: in Tabletop, the keyboard-free size (`fullHeight`): a keyboard frame left from the pose before the fold must not shrink
    /// the stage or the Add panel. Other poses keep the live size, which the keyboard shapes. RootView uses it only while Add (not
    /// its custom-game form) is open, because Library search, the tour's pick screen and that form can still raise a keyboard (Max).
    /// bug-257 (Quinn, tabclose3 on cba0f9a and f3990e6): after a fold from Closed with Add open, Close can leave a bottom inset the
    /// system counts as keyboard with no keyboard up and nothing focused (230 pt at AX5). The split and the rail laid out in what it
    /// left: side by side, controls above the fold. In Tabletop the whole shell keeps the keyboard-free size unless something that
    /// raises the keyboard is in use: Add's custom-game form, or a focused field (Library search, the tour's pick screen).
    static func tabletopKeyboardFree(pose: Pose, addCustomOpen: Bool, fieldFocused: Bool) -> Bool {
        pose == .tabletop && !addCustomOpen && !fieldFocused
    }

    func keyboardFreeInTabletop() -> DuoContext {
        guard pose == .tabletop, fullHeight > size.height else { return self }
        var c = self; c.size.height = fullHeight; return c
    }

    /// Tabletop: how far content whose bottom edge is at `bottom` (screen coordinates) must be
    /// lifted so it ends `gap` pt above the division band. Zero in every other pose.
    func clearance(forBottom bottom: CGFloat, gap: CGFloat = 24) -> CGFloat {
        guard pose == .tabletop, let d = division, bottom > 0 else { return 0 }
        return max(0, bottom - (d.minY - gap))
    }

    /// Book: how far a page's text and controls stay clear of the division band: the 24 pt keep-out used everywhere else, plus 1 pt
    /// because the band starts at a half point (455.5 on the Duo) and a pane's frame is reported rounded up (456), so 24 from the
    /// pane edge read as 432 against a limit of 431 (Mac frame dump on 12f0b47).
    static let hingeGap: CGFloat = 25

    /// The inset for the edge of a page that faces the hinge in Book: the page's own inset, or the keep-out if that is more.
    /// The two panes meet the band exactly (the left one ends where it starts, the right one starts where it ends), so the
    /// band's width is not part of the inset. Every other pose, and the edges that face the screen, keep `base`.
    func hingeInset(_ base: CGFloat, facingHinge: Bool) -> CGFloat {
        guard pose == .book, division != nil, facingHinge else { return base }
        return max(base, Self.hingeGap)
    }
}

private struct DuoKey: EnvironmentKey {
    static let defaultValue = DuoContext()
}

extension EnvironmentValues {
    var duo: DuoContext {
        get { self[DuoKey.self] }
        set { self[DuoKey.self] = newValue }
    }
}

/// Reserved regions a test supplies in place of the system's, in the root container's coordinates
/// (fold harness, docs/fold-harness.md). Nil in the app: the real regions are read from the proxy.
struct InjectedRegions: Equatable {
    var division: CGRect?
    var occlusions: [CGRect] = []
}

private struct InjectedRegionsKey: EnvironmentKey {
    static let defaultValue: InjectedRegions? = nil
}

extension EnvironmentValues {
    var injectedRegions: InjectedRegions? {
        get { self[InjectedRegionsKey.self] }
        set { self[InjectedRegionsKey.self] = newValue }
    }
}

/// QA (internal builds only): `-qaPose book` or `-qaPose tabletop` gives DuoReader a synthetic fold in the container it is
/// already in, so a pose can be set at launch with no Device Hub clicks and no focus change (docs/ci.md item 6). The fold
/// sits where the real one did in the Mac stills (its leading edge at 0.525 of the width for Book and its top edge at 0.447 of the height for Tabletop, 40 pt thick, the PoseCatalog numbers; the real device may differ by a few percent until the calibration pair is read).
/// Launch on the inner display, landscape for book and portrait for tabletop. Closed and Open need no fold, so they are not
/// arguments. Ignored in a distribution build, like `-qaRoute`.
enum QAPose {
    /// Tests only: stands in for the launch argument.
    nonisolated(unsafe) static var overrideName: String?

    static var name: String? {
        #if INTERNAL
        guard BuildChannel.showsInternalTools else { return nil }
        return overrideName ?? UserDefaults.standard.string(forKey: "qaPose")
        #else
        return nil
        #endif
    }

    static func injected(size: CGSize) -> InjectedRegions? {
        regions(named: name, size: size)
    }

    static func regions(named name: String?, size: CGSize) -> InjectedRegions? {
        switch name {
        case "book": InjectedRegions(division: CGRect(x: size.width * 0.525, y: 0, width: 40, height: size.height))
        case "tabletop": InjectedRegions(division: CGRect(x: 0, y: size.height * 0.447, width: size.width, height: 40))
        default: nil
        }
    }
}

/// Reads the scene-level container and its reserved regions, and publishes the pose.
struct DuoReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.injectedRegions) private var injected
    @ViewBuilder var content: (DuoContext) -> Content
    @State private var stableSize: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let ctx = Self.context(proxy: proxy, compact: hSize == .compact, injected: injected).withStableSize(stableSize)
            content(ctx)
                .environment(\.duo, ctx)
        }
        // The space the division is reported in, so a view can measure itself against the fold.
        .coordinateSpace(.named(DuoContext.space))
        .background {
            GeometryReader { p in
                Color.clear.onChange(of: p.size, initial: true) { _, new in stableSize = new }
            }
            .ignoresSafeArea(.keyboard)
        }
    }

    static func context(proxy: GeometryProxy, compact: Bool, injected: InjectedRegions? = nil) -> DuoContext {
        var ctx: DuoContext
        if let injected {
            ctx = context(size: proxy.size, compact: compact, division: injected.division, occlusions: injected.occlusions)
        } else {
            if let qa = QAPose.injected(size: proxy.size) {
                var ctx = context(size: proxy.size, compact: compact, division: qa.division, occlusions: qa.occlusions)
                ctx.safeArea = proxy.safeAreaInsets
                return ctx
            }
            let divisions = proxy.reservedRegions(kind: .division).filter(\.isActive)
            let occlusions = proxy.reservedRegions(kind: .occlusion).filter(\.isActive).map(\.frame)
            ctx = context(size: proxy.size, compact: compact, division: divisions.first?.frame, occlusions: occlusions)
        }
        ctx.safeArea = proxy.safeAreaInsets
        return ctx
    }

    /// The pose from a container size and its active fold. Pure, so the whole pose catalog is unit-testable.
    static func context(size: CGSize, compact: Bool, division: CGRect?, occlusions: [CGRect]) -> DuoContext {
        var ctx = DuoContext(size: size, occlusions: occlusions)
        if let fold = division {
            ctx.division = fold
            ctx.pose = fold.height > fold.width ? .book : .tabletop
        } else {
            ctx.pose = compact ? .closed : .flat
        }
        return ctx
    }
}

// MARK: - Debug overlay (internal builds): tappable frames and reserved regions (QA method §9)

struct TappableFrameKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    /// Reports this control's frame to the debug overlay. Apply to tappable elements.
    func tappableFrame() -> some View { modifier(TappableFrameReporter()) }
}

/// False for screens that are in the hierarchy but not on screen: a tab not selected, the Library
/// under a pushed game book, everything under a sheet. Their frames aren't tappable.
private struct AuditActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var auditActive: Bool {
        get { self[AuditActiveKey.self] }
        set { self[AuditActiveKey.self] = newValue }
    }
}

extension View {
    func auditActive(_ active: Bool) -> some View { transformEnvironment(\.auditActive) { $0 = $0 && active } }
}

/// Reports the part of a control that can be touched: clipped to the nearest scroll view, so a
/// chip scrolled out of sight doesn't count.
/// Frame tracking for the fold audit and debug overlay. Off in normal use: a geometry reader on
/// every control, reporting up to the root on each scroll frame, made long pages lag (0.2.0).
enum FoldAuditSwitch {
    nonisolated(unsafe) static var enabled = ProcessInfo.processInfo.arguments.contains("-qaRoute")
}

private struct TappableFrameReporter: ViewModifier {
    @Environment(\.auditActive) private var active
    func body(content: Content) -> some View {
        if FoldAuditSwitch.enabled { tracked(content) } else { content }
    }

    private func tracked(_ content: Content) -> some View {
        content.background {
            GeometryReader { g in
                let local = CGRect(origin: .zero, size: g.size)
                let visible = g.bounds(of: .scrollView).map { local.intersection($0) } ?? local
                let global = g.frame(in: .global)
                Color.clear.preference(key: TappableFrameKey.self,
                                       value: active && !visible.isNull && !visible.isEmpty
                                           ? [visible.offsetBy(dx: global.minX, dy: global.minY)] : [])
            }
        }
    }
}

/// Frames of named containers (the Library deck, the toolbar) for the fold harness and its sim calibration.
struct NamedFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this view's frame (global coordinates) under a name. Audit builds only, like `tappableFrame`.
    @ViewBuilder func namedFrame(_ name: String) -> some View {
        if FoldAuditSwitch.enabled {
            background {
                GeometryReader { g in
                    Color.clear.preference(key: NamedFrameKey.self, value: [name: g.frame(in: .global)])
                }
            }
        } else {
            self
        }
    }
}

extension View {
    /// Reports a layout container's frame to the fold audit (TT-0), without marking it tappable.
    func foldAudited() -> some View { tappableFrame() }
}

/// TT-0: counts reported frames that intersect the active division. Always present (internal
/// builds) as a hidden element the UI test reads: "fold-crossings: N".
struct FoldAudit: View {
    var frames: [CGRect]
    var duo: DuoContext
    var named: [String: CGRect] = [:]

    /// One JSON object with everything the fold harness needs to be compared with the simulator: the container, the
    /// safe area, the reserved regions, every tappable frame and the named frames, all relative to the container
    /// origin and rounded to 0.5 pt. `tools/qa/compare_harness.py` diffs it against the harness's own dump.
    static func probeJSON(frames: [CGRect], duo: DuoContext, named: [String: CGRect], origin: CGPoint) -> String {
        func r(_ x: CGFloat) -> Double { (Double(x) * 2).rounded() / 2 }
        func box(_ c: CGRect) -> [Double] { [r(c.minX), r(c.minY), r(c.width), r(c.height)] }
        let rel: (CGRect) -> CGRect = { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
        var obj: [String: Any] = [
            "pose": duo.pose.rawValue,
            "size": [r(duo.size.width), r(duo.size.height)],
            "safeArea": [r(duo.safeArea.top), r(duo.safeArea.leading), r(duo.safeArea.bottom), r(duo.safeArea.trailing)],
            "occlusions": duo.occlusions.map(box),
            "frames": frames.map { box(rel($0)) }.sorted { ($0[1], $0[0]) < ($1[1], $1[0]) },
            "named": named.mapValues { box(rel($0)) },
        ]
        if let d = duo.division { obj["division"] = box(d) }
        // bug-125: Open held upright splits the game page at a stand-in band; dumped so a frame check can test it (Iris's sign).
        if duo.openTwoPage { obj["openHinge"] = box(duo.openHinge) }
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let crossing = duo.division.map { fold in
                frames.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
                    .filter { $0.width > 1 && $0.height > 1 && $0.intersects(fold.insetBy(dx: 0.5, dy: 0.5)) }
            } ?? []
            let detail = crossing.prefix(3).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }.joined(separator: " | ")
            let fold = duo.division.map { "fold \(Int($0.minX))-\(Int($0.maxX))" } ?? ""
            let label = "fold-crossings: \(crossing.count); pose: \(duo.pose.rawValue); \(fold) \(detail)"
            Text(label)
                .font(.system(size: 1))
                .opacity(0.01)
                .accessibilityIdentifier("foldAudit")
                .accessibilityLabel(label)
            Text("probe")
                .font(.system(size: 1))
                .opacity(0.01)
                .accessibilityIdentifier("poseProbe")
                .accessibilityLabel(Self.probeJSON(frames: frames, duo: duo, named: named, origin: origin))
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

struct DebugOverlay: View {
    var frames: [CGRect]
    var duo: DuoContext

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                if let fold = duo.division {
                    Rectangle().fill(.red.opacity(0.25))
                        .frame(width: fold.width, height: fold.height)
                        .offset(x: fold.minX, y: fold.minY)
                }
                ForEach(Array(duo.occlusions.enumerated()), id: \.offset) { _, r in
                    Rectangle().fill(.orange.opacity(0.3)).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                }
                ForEach(Array(frames.enumerated()), id: \.offset) { _, r in
                    let bad = duo.division.map { fold in
                        r.offsetBy(dx: -origin.x, dy: -origin.y).intersects(fold) || (duo.pose == .tabletop && r.minY - origin.y < fold.minY)
                    } ?? false
                    Rectangle().strokeBorder(bad ? .red : .green, lineWidth: 1)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX - origin.x, y: r.minY - origin.y)
                }
                Text("\(duo.pose.rawValue), \(Int(duo.size.width))×\(Int(duo.size.height)) pt")
                    .font(PlayscribeFont.caption2.monospaced())
                    .padding(4)
                    .background(.black.opacity(0.7))
                    .offset(x: 8, y: 8)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

private struct HarnessSplitKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Tests only (fold harness): lay out `SplitArrangement` by the injected division instead of the system's ArrangementView,
    /// which only splits against a real reserved region. Never set in the app. Triage, not a sign-off (r052-harness-book-split).
    var harnessSplit: Bool {
        get { self[HarnessSplitKey.self] }
        set { self[HarnessSplitKey.self] = newValue }
    }
}

/// `ArrangementView(.split)` in the app; under the harness a stand-in that gives the primary the area before the division and
/// the secondary the area after it, so a headless still can show the Book split.
struct SplitArrangement<Primary: View, Secondary: View>: View {
    @Environment(\.harnessSplit) private var standIn
    @Environment(\.injectedRegions) private var injected
    @Environment(\.openTwoPage) private var openTwoPage
    @Environment(\.duo) private var duo
    @ViewBuilder var primary: () -> Primary
    @ViewBuilder var secondary: () -> Secondary

    /// The Mac's right page is about 9 pt wider than the plain split gives (Quinn, KCD II Book AX5, e6fd747: the system reserves
    /// less for the side rail). Harness-only calibration; re-measure if the Mac still moves.
    private static var railReserveTrim: CGFloat { 9 }

    /// Where this view rests in the container, held while a navigation swipe moves it (SplitRest).
    @State private var rest: SplitRest?

    var body: some View {
        if openTwoPage, let d = duo.division {
            // bug-125: Open held upright has no division for ArrangementView to split on, so the pages meet the stand-in hinge
            // band (DuoContext.openHinge) exactly as Book's meet the real one.
            // The band is in the container's space; this view may start right of its edge, so it is measured from here, at rest:
            // a swipe back slides the whole page right, and reading the live edge narrowed the left page (0.8.0 build 33:
            // "Contr / ol") and pushed the right column off screen while the finger moved.
            GeometryReader { proxy in
                let live = proxy.frame(in: .named(DuoContext.space)).minX
                let key = SplitRest.Key(width: proxy.size.width, height: proxy.size.height, division: d)
                let x0 = SplitRest.next(rest, live: live, key: key).x
                HStack(spacing: 0) {
                    primary().frame(width: max(0, d.minX - x0))
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { SwipeTrace.note("primary w=\($0) x0=\(x0)") }
                    Color.clear.frame(width: d.width).accessibilityHidden(true)
                    secondary().frame(width: max(0, proxy.size.width - (d.maxX - x0)))
                }
                .onChange(of: live, initial: true) { _, v in rest = SplitRest.next(rest, live: v, key: key) }
            }
        } else if standIn, let d = injected?.division {
            GeometryReader { proxy in
                if d.height > d.width { // vertical bar: primary left, secondary right (Book, Open landscape)
                    HStack(spacing: 0) {
                        primary().frame(width: max(0, d.minX))
                        Color.clear.frame(width: d.width)
                        secondary().frame(width: max(0, proxy.size.width - d.maxX + Self.railReserveTrim))
                    }
                } else { // horizontal bar: primary above, secondary below (Tabletop)
                    VStack(spacing: 0) {
                        primary().frame(height: max(0, d.minY))
                        Color.clear.frame(height: d.height)
                        secondary().frame(height: max(0, proxy.size.height - d.maxY))
                    }
                }
            }
        } else {
            ArrangementView { primary() } secondary: { secondary() }
                .arrangementViewStyle(.split)
        }
    }
}

/// The product owner's Duo (0.8.0 build 33): the two-page split's resting edge. A navigation push slides the page in from the trailing edge and a
/// swipe back slides it toward the trailing edge, so in left-to-right layouts the resting edge is the leftmost one seen for a size
/// and a hinge; a new size or hinge (a pose change) measures afresh. Pages never re-lay out while they move.
struct SplitRest: Equatable {
    struct Key: Equatable { var width: CGFloat; var height: CGFloat; var division: CGRect }
    var key: Key
    var x: CGFloat

    static func next(_ previous: SplitRest?, live: CGFloat, key: Key) -> SplitRest {
        // A page never rests left of its container. It reads negative only on the way: before its first layout, and while a page
        // pushed on top slides this one left. Kept, that would leave the left page too wide after coming back (Quinn, #1158).
        let edge = max(0, live)
        guard let previous, previous.key == key else { return SplitRest(key: key, x: edge) }
        return SplitRest(key: key, x: min(previous.x, edge))
    }
}

/// bug-125: true inside the game page while Open is held upright and read as two pages (DuoContext.gamePageContext).
private struct OpenTwoPageKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var openTwoPage: Bool {
        get { self[OpenTwoPageKey.self] }
        set { self[OpenTwoPageKey.self] = newValue }
    }
}

/// G-4, TT-1: true inside Tabletop's view-only standing half. Views there draw no controls at all (a dead glyph above the fold
/// invites taps, and XCUITest and VoiceOver still find a Button under allowsHitTesting(false)); the lower half carries them.
private struct ViewOnlyStageKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var viewOnlyStage: Bool {
        get { self[ViewOnlyStageKey.self] }
        set { self[ViewOnlyStageKey.self] = newValue }
    }
}

/// EVIDENCE ONLY (bug-261, never merged): `-qaSwipeTrace YES` appends the Open split's left page width to Documents/qa-swipe.txt.
enum SwipeTrace {
    static func note(_ line: String) {
        #if INTERNAL
        guard UserDefaults.standard.bool(forKey: "qaSwipeTrace"),
              let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("qa-swipe.txt")
        let text = "\(Date().timeIntervalSince1970) \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        else { try? text.write(to: url, atomically: true, encoding: .utf8) }
        #endif
    }
}
