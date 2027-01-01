import SwiftUI
import UIKit
import os

/// bug-064 (Iris's rule): in light mode the status bar content is light wherever art or the player is under it, and dark only
/// over the cream page. In dark mode it is always light. The page's scheme is read from the app window's own trait, so it follows
/// a runtime change (Settings > Appearance, or the phone's own setting under System, G-11) without a relaunch.
///
/// The app's window belongs to SwiftUI, whose root controller cannot be told a status bar style, and setting a dark style on that
/// window recolours the page (Mac at 867d42d5: preferredColorScheme leaked to the window and left it half dark). So the style comes
/// from a separate, clear window above the app's that takes no touches and is hidden from VoiceOver: iOS asks the frontmost
/// full-screen window's root controller for the status bar style, and that controller answers from the state here. The app's own
/// window, its colours and its presentations are never touched.
@MainActor
final class StatusBarTone {
    static let shared = StatusBarTone()

    /// The app window's scheme is light. Kept current by `StatusBarToneAnchor`, which sits in the app's window.
    private(set) var pageLight = false

    /// How far the art's bottom edge must come back past the bar's bottom before the bar turns light again (Iris: 8 pt).
    nonisolated static let hysteresis: CGFloat = 8

    private weak var scene: UIWindowScene?
    private var window: ToneWindow?
    private let controller = ToneController()
    private var art: [UUID: CGRect] = [:]
    private var labels: [UUID: String] = [:]
    /// s-081: the Shelf page each art sits on, and the page that is landing back in its tile. Its art stops counting as the landing starts:
    /// SwiftUI says it is gone only when the motion has ended, which left the clock white on cream for about half a second.
    private var pages: [UUID: String] = [:]
    private(set) var landing: String?
    /// bug-137: the window-size change each frame was reported in. A view that was rebuilt for the old size and never told it is gone
    /// (a hero from the Closed layout, 678 x 466 after a fold to flat) keeps reporting a frame that nothing draws; live art re-reports
    /// after a resize, so a frame still stamped with an earlier size shortly afterwards is dropped.
    private var stamps: [UUID: Int] = [:]
    private var sizeEpoch = 0
    private var lastSize: CGSize = .zero
    private var coverUp = false
    private var tourUp = false
    private var sheets = 0
    private(set) var light = false

    /// The status bar's bottom edge in window coordinates.
    var barBottom: CGFloat {
        scene?.statusBarManager?.statusBarFrame.maxY ?? 0
    }

    /// Whether the tone window exists. Never while the page has only been dark (Quinn's gate on #567).
    var hasWindow: Bool { window != nil }
    /// The style the tone controller answers with.
    var style: UIStatusBarStyle { controller.preferredStatusBarStyle }
    /// Whether the tone window is on screen.
    var windowShown: Bool { window.map { !$0.isHidden } ?? false }

    /// Remembers the scene. No window is made here: it is made the first time the page is light (`setPageLight`), so a run that
    /// stays dark never has one and its status bar comes from the app's own window exactly as before (Quinn's gate on #567).
    func attach(to scene: UIWindowScene) {
        guard self.scene !== scene else { return }
        self.scene = scene
        if window != nil {
            window?.isHidden = true
            window = nil
        }
        if pageLight { showWindow() }
        recompute()
    }

    /// The app window's scheme changed (or was first read). Light shows the tone window, making it the first time; dark hides it.
    /// Its own interface style doesn't matter (G-11 sets one on every window): the controller names an explicit style, never
    /// `.default`.
    func setPageLight(_ isLight: Bool) {
        guard pageLight != isLight else { return }
        pageLight = isLight
        if isLight { showWindow() } else { window?.isHidden = true }
        recompute()
    }

    private func showWindow() {
        guard let scene else { return }
        if window == nil {
            let w = ToneWindow(windowScene: scene)
            w.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 1)
            w.backgroundColor = .clear
            w.rootViewController = controller
            w.accessibilityElementsHidden = true
            window = w
        }
        window?.isHidden = false
    }

    /// The intro tour's welcome or a step is showing.
    func setTour(_ up: Bool) {
        guard tourUp != up else { return }
        tourUp = up
        recompute()
    }

    /// A full-screen cover (the update player or a trailer) is up: always light over the player.
    func setCover(_ up: Bool) {
        guard coverUp != up else { return }
        coverUp = up
        recompute()
    }

    /// bug-137 (Jun, beta 3, still 03): a full-height sheet (Add, Settings) is up. Its pale surface sits under the clock, and the art
    /// behind it (the Library's cover) still reports its frame, so the glyphs stayed white on it. While a sheet is up the art under it
    /// does not count; a player or trailer over it still holds the glyphs light.
    func setSheet(_ up: Bool) {
        sheets = max(0, sheets + (up ? 1 : -1))
        recompute()
    }

    func setLanding(_ page: String?) {
        guard landing != page else { return }
        landing = page
        recompute()
    }

    /// The art that counts: all but the landing page's.
    nonisolated static func counted(_ art: [UUID: CGRect], pages: [UUID: String], landing: String?) -> [CGRect] {
        guard let landing else { return Array(art.values) }
        return art.filter { pages[$0.key] != landing }.map(\.value)
    }

    /// Wide art reports its frame in window coordinates; nil when it leaves the screen.
    func report(_ id: UUID, frame: CGRect?, label: String = "art", page: String? = nil) {
        if let size = scene?.coordinateSpace.bounds.size { windowResized(to: size) }
        if let frame { art[id] = frame; labels[id] = label; stamps[id] = sizeEpoch; pages[id] = page } else { art[id] = nil; labels[id] = nil; stamps[id] = nil; pages[id] = nil }
        recompute()
    }

    /// Art reported before the latest window size change and not since.
    nonisolated static func staleArt(stamps: [UUID: Int], epoch: Int) -> [UUID] { stamps.filter { $0.value != epoch }.map(\.key) }

    /// The app window changed size (a fold, a rotation). Art that does not report again within a moment is not on screen.
    func windowResized(to size: CGSize) {
        guard size != lastSize else { return }
        let first = lastSize == .zero
        lastSize = size
        guard !first else { return }
        sizeEpoch += 1
        let epoch = sizeEpoch
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, self.sizeEpoch == epoch else { return }
            let stale = Self.staleArt(stamps: self.stamps, epoch: epoch)
            guard !stale.isEmpty else { return }
            for id in stale { self.art[id] = nil; self.labels[id] = nil; self.stamps[id] = nil; self.pages[id] = nil }
            self.recompute()
        }
    }

    /// Where the clock and Wi-Fi are: the trailing 110 pt of the status bar (the Duo's pocket on the cover display, the trailing corner on
    /// the inner display).
    /// Art is under the glyphs only when it reaches past their middle, 48 pt from the trailing edge in the Closed pocket and in Book
    /// (71 pt in Tabletop and Open portrait). bug-273: with the whole 110 pt zone, the empty Library's card, which ends 100 pt from the
    /// edge, held the clock white over cream on the first two screens of a fresh install.
    nonisolated static let clockReach: CGFloat = 48
    var clockMinX: CGFloat { width > 0 ? width - Self.clockReach : -.infinity }

    /// The clock's band on the Closed cover display (a portrait window under 500 pt wide); nil everywhere else, where the status bar frame is the clock's.
    var clockBand: ClosedRange<CGFloat>? {
        guard let size = scene?.coordinateSpace.bounds.size, size.width < 500, size.height > size.width else { return nil }
        return Self.closedClockBand
    }

    /// The window's width, for telling wide art from a tile.
    var width: CGFloat { scene?.coordinateSpace.bounds.width ?? 0 }

    /// Art is under the bar when its top edge is above the bar's bottom (a header that starts part way down the bar counts: Mac at
    /// d7656024, Closed portrait: art starting under the clock drew dark glyphs at 3.4:1) and its bottom edge is below the bar's bottom. Going dark needs the edge
    /// above the bar's bottom; coming back to light needs it a further 8 pt down, so a scroll resting on the edge never flickers.
    /// While the intro tour shows (bug-087): art that is only a sliver past the bar is the hero scrolled nearly away, and does not
    /// hold the glyphs light over the cream page (Quinn and Iris, #703: near-white clock on cream at step 2). A real hero covers far more.
    nonisolated static let tourSliver: CGFloat = 24

    /// bug-147 (Jun, beta 4, stills 31, 40, 41): on the Closed cover display the status bar frame is 2 pt tall but the clock and Wi-Fi
    /// sit in a trailing pocket 90 to 140 pt down (CI cover: clock at 92, Wi-Fi arc to 139, game header art 24 to 154). Art that ends or starts above them is not under them, and art that starts below
    /// the bar but covers them (a game page's header, 41 to 171 pt) is. The Library's cover leaving the screen turned the glyphs dark
    /// only once it was gone (about a second late) because the test looked at the 2 pt bar.
    nonisolated static let closedClockBand: ClosedRange<CGFloat> = 90...140

    /// Open portrait keeps a solid navigation bar under the clock.
    static func hasSolidBar(pose: Pose, landscape: Bool) -> Bool { pose == .flat && !landscape }

    /// Closed upright has no title bar and its clock sits over the rail's column, so pages run to the top edge (Iris, bug-311). The system
    /// fills the bar once a page is scrolled, and there that fill was a strip across the covers 13 to 24 pt down, art above and below it.
    static func runsToTopEdge(pose: Pose, landscape: Bool) -> Bool { pose == .closed && !landscape }

    /// The tail under the pocket's shade: smoothstep from full to clear, so neither end shows an edge.
    nonisolated static let pocketFadeHeight: CGFloat = 64
    nonisolated static let pocketFade: [Gradient.Stop] = easeOut(from: 1, startingAt: 0)

    /// The shade across the pocket, from the trailing edge: level behind the glyphs (they end 76 pt in), then eased to clear. A straight
    /// ramp from 0.5 was down to a third under the clock, 3:1 on near-white art (Quinn on #1179). 0.55 holds 4.5:1 on pure white.
    nonisolated static let pocketStrength = 0.55
    nonisolated static let pocketLevelWidth: CGFloat = 80
    nonisolated static let pocketShadeWidth: CGFloat = 210
    nonisolated static let pocketShade: [Gradient.Stop] = [Gradient.Stop(color: .black.opacity(pocketStrength), location: 0)]
        + easeOut(from: pocketStrength, startingAt: Double(pocketLevelWidth / pocketShadeWidth))

    /// Smoothstep from `opacity` at `start` to clear at 1.
    nonisolated private static func easeOut(from opacity: Double, startingAt start: Double) -> [Gradient.Stop] {
        (0...16).map { i in
            let t = Double(i) / 16
            return Gradient.Stop(color: .black.opacity(opacity * (1 - t * t * (3 - 2 * t))), location: start + (1 - start) * t)
        }
    }

    /// `frame` (in the window) cut sideways to `pager`, the visible part of the pager it sits in, given in the art's own coordinates;
    /// all of it with no pager. Zero width when the pager shows none of it. The height is never cut.
    nonisolated static func shown(_ frame: CGRect, pager: CGRect?) -> CGRect {
        guard let pager else { return frame }
        let minX = max(frame.minX, frame.minX + pager.minX), maxX = min(frame.maxX, frame.minX + pager.maxX)
        return CGRect(x: minX, y: frame.minY, width: max(0, maxX - minX), height: frame.height)
    }

    nonisolated static func isLight(current: Bool, barBottom bar: CGFloat, art: [CGRect], coverUp: Bool, pageLight: Bool = true,
                                    tour: Bool = false, sheetUp: Bool = false, clockMinX: CGFloat = -.infinity,
                                    clockBand: ClosedRange<CGFloat>? = nil) -> Bool {
        if coverUp || !pageLight { return true }
        if sheetUp { return false }
        if let band = clockBand {
            let art = art.filter { $0.maxX > clockMinX }
            let needed = (current ? band.upperBound : band.upperBound + hysteresis) + (tour ? tourSliver : 0)
            return art.contains { $0.minY < band.lowerBound && $0.maxY > needed }
        }
        guard bar > 0 else { return false }
        // bug-137 (still 21): the clock sits at the trailing edge, over the trailing page. Art on the leading page (Open, Book) is
        // not under it, so it cannot hold the glyphs light over the cream page beside it.
        let art = art.filter { $0.maxX > clockMinX }
        let needed = (current ? bar : bar + hysteresis) + (tour ? tourSliver : 0)
        return art.contains { $0.minY < bar && $0.maxY > needed }
    }

    /// Internal runs only: `-qaToneLog YES` prints every decision.
    private static let logDecisions = ProcessInfo.processInfo.arguments.contains("-qaToneLog")

    private func recompute() {
        let next = Self.isLight(current: light, barBottom: barBottom, art: Self.counted(art, pages: pages, landing: landing), coverUp: coverUp, pageLight: pageLight, tour: tourUp, sheetUp: sheets > 0, clockMinX: clockMinX, clockBand: clockBand)
        // bug-137 diagnostic (Jun's white clock on pale pages): every decision with the art frames that drove it.
        if Self.logDecisions {
        let frames = art.map { "\(labels[$0.key] ?? "?"):x\(Int($0.value.minX))..\(Int($0.value.maxX)) y\(Int($0.value.minY))..\(Int($0.value.maxY))" }.sorted().joined(separator: ", ")
        Logger(subsystem: "co.codeconnectors.playscribe", category: "tone").info("tone: light=\(next, privacy: .public) was=\(self.light, privacy: .public) bar=\(Int(self.barBottom), privacy: .public) pageLight=\(self.pageLight, privacy: .public) cover=\(self.coverUp, privacy: .public) sheets=\(self.sheets, privacy: .public) tour=\(self.tourUp, privacy: .public) art=[\(frames, privacy: .public)]")
        }
        guard next != light else { return }
        light = next
        controller.light = next
    }
}

private final class ToneWindow: UIWindow {
    /// Never takes a touch: every touch goes on to the app's window below.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

private final class ToneController: UIViewController {
    var light = false {
        didSet { setNeedsStatusBarAppearanceUpdate() }
    }
    override func loadView() {
        view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { light ? .lightContent : .darkContent }
    override var prefersStatusBarHidden: Bool { false }
}

/// Reports wide art to `StatusBarTone`, and where the art runs under the status bar in light mode, lays a scrim over that part so
/// the light clock holds 4.5:1 and the glyphs 3:1 over bright art too (Iris, bug-064).
private struct StatusBarArt: ViewModifier {
    let label: String
    /// False for art drawn on another display: its frame is in that window's coordinates and says nothing about this clock.
    let reports: Bool
    /// False where the art inside carries its own shade (the Library's front cover): this view then only reports. A second shade
    /// here sat in the cover's layout frame, 16 pt short of the art on each side, and showed as a dark box with a hard edge.
    let shades: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.duo) private var duo
    @Environment(\.shelfPage) private var page
    @State private var id = UUID()
    @State private var scrim: CGFloat = 0
    /// The height of the Closed pocket's trailing scrim, from the art's top edge down past the clock and Wi-Fi.
    @State private var pocketScrim: CGFloat = 0
    /// bug-137 (Jun, still 21): art whose page is covered (the Library under a pushed update page) still gets geometry updates when
    /// the window changes size, and re-reported itself after a fold, so a hidden cover held the clock white over the cream update
    /// page. Art counts only while its view is on screen.
    @State private var onScreen = false
    @State private var frame: CGRect = .zero
    /// bug-286: the part of `frame` a sideways pager shows. The Library's next update card waits past the pager's trailing edge, still reporting
    /// its frame there; where one card fills the pager (Open at the largest text) that frame reached the clock and held it white on cream.
    @State private var shown: CGRect = .zero

    // Frames are reported in both schemes, so a switch to light finds the art already known; the scrim draws in light only.
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if shades && scrim > 0 && scheme == .light {
                    LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0),
                                           .init(color: .black.opacity(0.45), location: 0.6),
                                           .init(color: .black.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: scrim)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if shades && pocketScrim > 0 && scheme == .light {
                    LinearGradient(stops: StatusBarTone.pocketShade, startPoint: .trailing, endPoint: .leading)
                        // Full strength past the clock and Wi-Fi, then eased out: cut square, its bottom drew a line across bright art.
                        .mask {
                            VStack(spacing: 0) {
                                Color.black
                                LinearGradient(stops: StatusBarTone.pocketFade, startPoint: .top, endPoint: .bottom)
                                    .frame(height: StatusBarTone.pocketFadeHeight)
                            }
                        }
                        .frame(width: StatusBarTone.pocketShadeWidth, height: pocketScrim + StatusBarTone.pocketFadeHeight)
                        // Never past the art: a game header can end right under the Wi-Fi, with the pale page below it.
                        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: [CGRect].self) { g in
                let frame = g.frame(in: .global)
                return [frame, StatusBarTone.shown(frame, pager: g.bounds(of: .scrollView(axis: .horizontal)))]
            } action: { new in
                frame = new[0]
                shown = new[1]
                publish()
            }
            .onChange(of: underSolidBar) { publish() }
            .onAppear { onScreen = true; publish() }
            .onDisappear { onScreen = false; if reports { StatusBarTone.shared.report(id, frame: nil) } }
    }

    /// Open portrait: the navigation bar is always the solid page colour (`tabletopChrome`), so art that scrolls up goes behind it and is
    /// never under the clock (bug-273: the clock stayed white on that cream bar).
    private var underSolidBar: Bool { StatusBarTone.hasSolidBar(pose: duo.pose, landscape: duo.isLandscape) }

    private func publish() {
        let tone = StatusBarTone.shared
        guard reports else { return }
        guard onScreen, !underSolidBar else {
            tone.report(id, frame: nil)
            if scrim != 0 { scrim = 0 }
            if pocketScrim != 0 { pocketScrim = 0 }
            return
        }
        // Only art that spans most of the bar counts: a tile or thumbnail scrolled under it does not.
        let wide = tone.width > 0 && frame.width >= tone.width * 0.6
        tone.report(id, frame: wide && shown.width > 0 ? shown : nil, label: label, page: page)
        let bar = tone.barBottom
        let next = wide && frame.minY < bar && frame.maxY > bar ? max(0, bar - frame.minY + 24) : 0
        if abs(next - scrim) > 0.5 { scrim = next }
        // bug-147: art under the Closed pocket gets a soft trailing scrim so the light glyphs hold over bright art too.
        let band = tone.clockBand
        let pocket = wide && frame.maxX > tone.clockMinX && band != nil && frame.minY < band!.lowerBound && frame.maxY > band!.upperBound ? band!.upperBound + 24 - frame.minY : 0
        if abs(pocket - pocketScrim) > 0.5 { pocketScrim = pocket }
    }
}

extension View {
    /// Marks a full-height sheet whose pale surface sits under the clock (bug-137).
    func coversStatusBar() -> some View {
        onAppear { StatusBarTone.shared.setSheet(true) }.onDisappear { StatusBarTone.shared.setSheet(false) }
    }

    /// Marks art that can sit under the status bar (bug-064). The scrim draws in light mode only.
    func statusBarArt(_ label: String = "art", reports: Bool = true, shades: Bool = true) -> some View {
        modifier(StatusBarArt(label: label, reports: reports, shades: shades))
    }
}

/// Puts the tone window on this view's scene and tells it the app window's scheme, now and on every change. Used once, at the root.
struct StatusBarToneAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (probe: Probe, _: UITraitCollection) in probe.report() }
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { AppAppearance.paintGround(window) }   // bug-118: the page colour behind the page, from the first frame
            if let scene = window?.windowScene { StatusBarTone.shared.attach(to: scene) }
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let window { StatusBarTone.shared.windowResized(to: window.bounds.size) }
        }

        private func report() {
            guard window != nil else { return }
            StatusBarTone.shared.setPageLight(traitCollection.userInterfaceStyle == .light)
        }
    }
}
