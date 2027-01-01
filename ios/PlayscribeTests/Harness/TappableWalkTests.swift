import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// t-081-test-no-two-tappable-frames-overlap: five screens in six poses at three text sizes, from the top of the page to its
/// end. Fails when two tappable frames cross.
///
/// What it can't see: text drawn outside its own button (bug-264 was that kind; TappableOverlapTests measures it), and Tabletop's rail, which
/// the system places differently offscreen, so Tabletop is printed and not asserted (as HarnessRules.reportOverlap). Settings is left out: it is a system list, which reports no
/// frames offscreen. Side edges belong to HarnessRules.reportOverflow.
@MainActor
@Suite(.serialized)
struct TappableWalkTests {
    enum Screen: String, CaseIterable, CustomTestStringConvertible {
        case library, game, update, breakPage, add
        var testDescription: String { rawValue }

        /// Nil: the Library as it opens, or Add, hosted on its own (the app shows it as a system sheet, whose frames never reach the root).
        var route: String? {
            switch self {
            case .game: "game/dawnwalker"
            case .update: "release/dawnwalker/dawnwalker@1.1"
            // `/yearormore` counts the updates the app holds. Without it the route reads the game's history from the live feed while the
            // page is being walked, so the page changed length between runs (run 53112702254: 12 screenfuls and no buttons, 25 before).
            case .breakPage: "comeback/dawnwalker/bug/yearormore"
            case .library, .add: nil
            }
        }
    }

    /// Every pose and size takes about 15 minutes, so a normal run reads Closed and Book at the largest text, and the whole walk runs when
    /// this suite is dispatched on its own (ios.yml, only_testing: PlayscribeTests/TappableWalkTests), which sets OVERLAP_WALK.
    nonisolated static let whole = ProcessInfo.processInfo.environment["OVERLAP_WALK"] == "1"

    @Test(.timeLimit(.minutes(15)), arguments: Screen.allCases, whole ? ["std", "ax3", "ax5"] : ["ax5"])
    func noTwoTappableFramesCross(_ screen: Screen, _ size: String) async throws {
        let type = try #require(HarnessStillsTests.sizes.first { $0.0 == size }?.1)
        for pose in HarnessPose.catalog where Self.whole || ["closed", "book"].contains(pose.id) {
            let model = FoldHost.demoModel()
            let place = "\(screen.rawValue) \(pose.id) \(size)"
            let r: Rendered
            if screen == .add {
                FoldAuditSwitch.enabled = true
                let box = FoldHost.Box()
                let sheet = DuoReader { _ in AddGameSheet() }.onPreferenceChange(TappableFrameKey.self) { box.frames = $0 }
                var hosted = try #require(await FoldHost.renderView(sheet, pose: pose, type: type, model: model), "\(place): no scene to host in")
                hosted.box = box
                r = hosted
            } else {
                if let route = screen.route {
                    model.handle(url: try #require(URL(string: "playscribe://\(route)")))
                    try #require(model.nav.gameID == "dawnwalker", "SETUP \(place): the route opened \(model.nav.gameID ?? "no game")")
                    if screen == .breakPage { try #require(model.nav.comebackOpen == true, "SETUP \(place): no break page is due, so nothing was tested") }
                }
                r = try #require(await FoldHost.render(pose, type: type, model: model), "\(place): no scene to host in")
                try #require(r.livePose == pose.expected, "SETUP \(place): the app reads \(r.livePose)")
            }
            let reads = await Self.readToTheEnd(r)
            let heights = Self.scrollViews(in: r.controller.view).map { Int($0.contentSize.height) }
            FoldHost.dispose(r)
            // A screen that reports nothing has not been tested, so it must not pass.
            let count = reads.map(\.count).reduce(0, +)
            HarnessRules.require(count >= 2, "SETUP \(place): only \(count) tappable frames found in \(reads.count) reads; comebackOpen \(String(describing: model.nav.comebackOpen)), page heights \(heights)")
            print("harness error: [info] t-081 \(place): \(reads.map(\.count)) frames read")
            HarnessRules.require(reads.count <= Self.cap, "SETUP \(place): the page did not end within \(Self.cap) scrolls, so it was not all read")

            let problems = reads.enumerated().flatMap { n, frames in Self.crossings(frames, pose: pose).map { "screenful \(n + 1): \($0)" } }
            guard !problems.isEmpty else { continue }
            let message = "t-081 \(place): \(problems.count) found: \(problems.prefix(6).joined(separator: "; "))"
            if pose.expected == .tabletop { print("harness error: [info, not asserted] \(message)") } else { HarnessRules.fail(message) }
        }
    }

    /// The frames at rest, then after each scroll of the page's vertical scroll views, up to `cap` scrolls. Each scrolled read is taken twice,
    /// 12 pt apart: a frame that has not moved is pinned (a bar, or a section header that has just stuck), the page is meant to run under
    /// it, so it is left out.
    static let cap = 40
    static func readToTheEnd(_ r: Rendered) async -> [[CGRect]] {
        let origin = r.pose.safeArea
        func now() -> [CGRect] { (r.box?.frames ?? []).map { $0.offsetBy(dx: -origin.left, dy: -origin.top) } }
        func settle() async { for _ in 0..<2 { r.window.layoutIfNeeded(); try? await Task.sleep(for: .milliseconds(100)) } }
        var reads = [now()]
        var ended = false
        for _ in 0..<cap {
            var moved: [UIScrollView] = []
            for s in scrollViews(in: r.controller.view) {
                let end = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
                let next = min(s.contentOffset.y + s.bounds.height * 0.8, end)
                // The end has been read once the step left is no more than the 12 pt nudge back below.
                guard next > s.contentOffset.y + 14 else { continue }
                s.setContentOffset(CGPoint(x: s.contentOffset.x, y: next), animated: false)
                moved.append(s)
            }
            if moved.isEmpty {
                // Look once more after a pause: a section that arrives late makes the page longer.
                if ended { break }
                ended = true
                try? await Task.sleep(for: .milliseconds(500))
                continue
            }
            ended = false
            await settle()
            let before = now()
            for s in moved { s.setContentOffset(CGPoint(x: s.contentOffset.x, y: s.contentOffset.y - 12), animated: false) }
            await settle()
            reads.append(now().filter { f in !before.contains { abs($0.minX - f.minX) < 1 && abs($0.minY - f.minY) < 1 && abs($0.width - f.width) < 1 } })
        }
        return reads
    }

    static func scrollViews(in view: UIView) -> [UIScrollView] {
        if view.isHidden { return [] }
        let own = (view as? UIScrollView).map { $0.bounds.height > 100 && $0.contentSize.height > $0.bounds.height + 1 ? [$0] : [] } ?? []
        return own + view.subviews.flatMap(scrollViews)
    }

    /// Book's right page is drawn about 20 pt too far left offscreen, so a pair with one frame on each page says nothing: each page is
    /// read on its own.
    static func crossings(_ frames: [CGRect], pose: HarnessPose) -> [String] {
        guard pose.expected == .book, let fold = pose.division else { return HarnessRules.overlappingPairs(frames) }
        return HarnessRules.overlappingPairs(frames.filter { $0.midX < fold.midX }) + HarnessRules.overlappingPairs(frames.filter { $0.midX >= fold.midX })
    }

    /// The rule itself, so a pass means it can fail.
    @Test func theRuleSeesTwoCrossingButtonsAndAllowsAButtonInsideACard() {
        let book = HarnessPose.named("book")
        let card = CGRect(x: 16, y: 100, width: 390, height: 300)
        let top = CGRect(x: 40, y: 200, width: 298, height: 80), low = CGRect(x: 40, y: 260, width: 298, height: 80)
        #expect(Self.crossings([card, top], pose: book).isEmpty)
        #expect(Self.crossings([card, top, low], pose: book).count == 1)
    }
}
