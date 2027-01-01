import SwiftUI
import UIKit

/// s-081-page-turn-back-animation (Terry, 29 Dec: "a shelf mode and book mode ... with whole page swipe being the other one"). How a
/// page goes back, chosen in Settings (Iris's spec: design/motion/page-turn-back.md, "Setting"). Only choices built into this build are
/// offered; Page turn joins later (s-082-going-back-book) as one more case, chosen per push like these.
enum GoingBack: String, Codable, CaseIterable, Identifiable {
    case shelf, slide
    var id: String { rawValue }
    static let `default` = GoingBack.shelf

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .slide: "Slide"
        }
    }
    var detail: String {
        switch self {
        case .shelf: "The page shrinks back into its game on your shelf."
        case .slide: "The page slides away."
        }
    }

    /// The motion one push gets, from the setting and the page's rules: Shelf zooms only from a Library tile the player tapped (so a
    /// tile they can see), and never in Tabletop, where the zoom would scale the view-only stage too. Everything else slides, so
    /// nothing zooms from nowhere. Both keep bug-261's rule: the pages never re-lay out while they move.
    static func zooms(setting: GoingBack, pose: Pose, openedFromTile: Bool) -> Bool {
        setting == .shelf && pose != .tabletop && openedFromTile
    }
}

extension EnvironmentValues {
    /// The Library stack's namespace for the Shelf zoom: tiles are its sources, game pages its destinations.
    @Entry var shelfNamespace: Namespace.ID?
}

extension View {
    /// A Library tile: the place a Shelf page shrinks back into.
    @ViewBuilder func shelfSource(_ gameID: String, in namespace: Namespace.ID?) -> some View {
        if let namespace { matchedTransitionSource(id: gameID, in: namespace) } else { self }
    }

    /// A game page pushed in the Library stack: the zoom when this push gets it, else the stack's own slide.
    @ViewBuilder func shelfDestination(_ gameID: String, in namespace: Namespace.ID?, zooms: Bool) -> some View {
        if zooms, let namespace {
            background { PullStaysOpen().allowsHitTesting(false).accessibilityHidden(true) }
                .background { ShelfTrace().allowsHitTesting(false).accessibilityHidden(true) }
                .navigationTransition(.zoom(sourceID: gameID, in: namespace))
        } else { self }
    }
}

/// Pulling down at the top of a page never closes it (Iris, 1 Jan). The system zoom also goes back on a pull down and SwiftUI has no
/// switch for that, so a downward pan of our own sits on the pushed page and the zoom's pull waits for it to fail. It does nothing
/// itself: scrolling runs alongside it, and the left-edge swipe never waits. Filmed in Open, run 53089603930.
struct PullStaysOpen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ c: Finder, context: Context) {}

    final class Finder: UIViewController, UIGestureRecognizerDelegate {
        private(set) lazy var pull: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer()
            pan.cancelsTouchesInView = false
            pan.delegate = self
            return pan
        }()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if pull.view == nil { stackPage?.view.addGestureRecognizer(pull) }
        }

        static func isPullDown(_ v: CGPoint) -> Bool { v.y > abs(v.x) }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { Self.isPullDown(pull.velocity(in: pull.view)) }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        /// Only the page's own pans wait: not the edge swipe, and not a scroll view's (those sit on their own views).
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view === g.view && other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }
}

/// The page colour behind the Library. Shelf shrinks the Library a little while a page is out, and the white behind its own view showed
/// as a grey border (Iris, 1 Jan; the view listing in run 53095546311 names it: the stack's root hosting view, filled white).
struct StackGround: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ c: Finder, context: Context) {}

    final class Finder: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            stackPage?.view.backgroundColor = PlayscribeRole.uiColor(PlayscribeRole.bgSpec)
        }
    }
}

extension UIViewController {
    /// The page of the navigation stack this one sits in, if it sits in one.
    var stackPage: UIViewController? {
        var page = self
        while let up = page.parent, !(up is UINavigationController) { page = up }
        return page.parent is UINavigationController ? page : nil
    }
}

extension AppModel {
    /// The setting, default Shelf.
    var goingBack: GoingBack {
        get { data.goingBack ?? .default }
        set { data.goingBack = newValue == .default ? nil : newValue }
    }

    /// A Library tile's tap: the game opens with its tile as the place Shelf returns to. Any other way in (search, an alert, the deck,
    /// a link inside another game) goes through openGame alone, so that page slides.
    func openFromTile(_ gameID: String) {
        // EVIDENCE ONLY: a later opening, so the recorder's swipe (about 4 s after its tap) lands while the page still grows.
        if UserDefaults.standard.bool(forKey: "qaShelfTrace") {
            ShelfTaps.n += 1
            let wait = [0, 0, 1.2, 1.5, 1.8, 2.1, 2.4][min(ShelfTaps.n, 6)]
            ShelfTrace.Probe.note("tap \(ShelfTaps.n) opens after \(wait)")
            if wait > 0 { Task { @MainActor in try? await Task.sleep(for: .seconds(wait)); openNow(gameID) }; return }
        }
        openNow(gameID)
    }
    private func openNow(_ gameID: String) {
        openGame(gameID)
        shelfGameID = GoingBack.zooms(setting: goingBack, pose: livePose, openedFromTile: true) ? nav.gameID : nil
    }

    /// Whether this game page moves with the Shelf zoom.
    func shelfZooms(_ gameID: String) -> Bool { shelfGameID == gameID }
}

@MainActor enum ShelfTaps { static var n = 0 }
