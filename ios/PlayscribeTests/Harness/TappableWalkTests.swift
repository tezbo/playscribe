import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// t-081-test-no-two-tappable-frames-overlap: six screens in six poses at three text sizes. Fails when two tappable frames cross, or when
/// one is cut by a side edge. Vertical cuts are scrolling, not faults.
///
/// What it can't see: text drawn outside its own button (bug-264 was that kind; TappableOverlapTests measures it), and Tabletop's rail, which
/// the system places differently offscreen, so Tabletop is printed and not asserted (as HarnessRules.reportOverlap).
@MainActor
@Suite(.serialized)
struct TappableWalkTests {
    enum Screen: String, CaseIterable, CustomTestStringConvertible {
        case library, game, update, breakPage, add, settings
        var testDescription: String { rawValue }

        /// Nil: the Library as it opens, or a view hosted on its own (the app shows it as a system sheet, whose frames never reach the root).
        var route: String? {
            switch self {
            case .game: "game/dawnwalker"
            case .update: "release/dawnwalker/dawnwalker@1.1"
            case .breakPage: "comeback/dawnwalker/bug"
            case .library, .add, .settings: nil
            }
        }
    }

    @Test(.timeLimit(.minutes(6)), arguments: Screen.allCases, ["std", "ax3", "ax5"])
    func noTwoTappableFramesCross(_ screen: Screen, _ size: String) async throws {
        let type = try #require(HarnessStillsTests.sizes.first { $0.0 == size }?.1)
        for pose in HarnessPose.catalog {
            let model = FoldHost.demoModel()
            let place = "\(screen.rawValue) \(pose.id) \(size)"
            let frames: [CGRect]
            switch screen {
            case .add, .settings:
                let sheet = DuoReader { _ in
                    if screen == .add { AddGameSheet() } else { SettingsView() }
                }
                let r = try #require(await FoldHost.renderView(sheet, pose: pose, type: type, model: model), "\(place): no scene to host in")
                frames = Self.buttons(in: r)
                FoldHost.dispose(r)
            default:
                if let route = screen.route {
                    model.handle(url: try #require(URL(string: "playscribe://\(route)")))
                    try #require(model.nav.gameID == "dawnwalker", "SETUP \(place): the route opened \(model.nav.gameID ?? "no game")")
                    if screen == .breakPage { try #require(model.nav.comebackOpen == true, "SETUP \(place): no break page is due, so nothing was tested") }
                }
                let r = try #require(await FoldHost.render(pose, type: type, model: model), "\(place): no scene to host in")
                try #require(r.livePose == pose.expected, "SETUP \(place): the app reads \(r.livePose)")
                frames = r.frames
                FoldHost.dispose(r)
            }
            // A screen that reports nothing has not been tested, so it must not pass.
            HarnessRules.require(frames.count >= 2, "SETUP \(place): only \(frames.count) tappable frames found")

            var problems = Self.crossings(frames, pose: pose).map { "cross \($0)" }
            // Offscreen, Book's right page starts 20 pt early and runs 23 pt past the container (HarnessRules.reportOverflow).
            let right = pose.container.width + 20 + (pose.expected == .book ? 23 : 0)
            problems += frames.filter { $0.minX < -1 || $0.maxX > right }.map { "cut by the side edge \(HarnessRules.brief($0))" }
            guard !problems.isEmpty else { continue }
            let message = "t-081 \(place): \(problems.count) found: \(problems.prefix(6).joined(separator: "; "))"
            if pose.expected == .tabletop { print("harness error: [info, not asserted] \(message)") } else { HarnessRules.fail(message) }
        }
    }

    /// Book's right page is drawn about 20 pt too far left offscreen, so a pair with one frame on each page says nothing: each page is
    /// read on its own.
    static func crossings(_ frames: [CGRect], pose: HarnessPose) -> [String] {
        guard pose.expected == .book, let fold = pose.division else { return HarnessRules.overlappingPairs(frames) }
        return HarnessRules.overlappingPairs(frames.filter { $0.midX < fold.midX }) + HarnessRules.overlappingPairs(frames.filter { $0.midX >= fold.midX })
    }

    /// Every button and switch in a hosted view's accessibility tree, in container points.
    static func buttons(in r: Rendered) -> [CGRect] {
        var out: [CGRect] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ o: NSObject, _ depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted else { return }
            if let v = o as? UIView, v.isHidden || v.alpha < 0.01 { return }
            if o.isAccessibilityElement, !o.accessibilityTraits.isDisjoint(with: [.button, .link, .toggleButton]) {
                let f = r.window.convert(o.accessibilityFrame, from: r.window.screen.coordinateSpace)
                if f.width > 1, f.height > 1 { out.append(f.offsetBy(dx: -r.pose.safeArea.left, dy: -r.pose.safeArea.top)) }
                return
            }
            var kids: [NSObject] = (o as? UIView)?.subviews ?? []
            kids += (o.accessibilityElements as? [NSObject]) ?? []
            let n = o.accessibilityElementCount()
            if n != NSNotFound, n > 0 { kids += (0..<min(n, 300)).compactMap { o.accessibilityElement(at: $0) as? NSObject } }
            kids.forEach { walk($0, depth + 1) }
        }
        walk(r.controller.view, 0)
        return out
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
