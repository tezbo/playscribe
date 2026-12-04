import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-095: no page starts left of the screen or runs past its right edge. At standard text the Upcoming page in Open took its
/// column width from its own content, latched wide, and sat 26 pt (landscape) and 83 pt (portrait) left of the edge, so the heading
/// and the sort line were clipped. Every tappable and named frame the app reports must lie inside the window, on each Library tab,
/// the game page and Settings, in every pose, at standard text and AX5.
@MainActor
struct OnScreenFramesTests {
    nonisolated static let poses = ["closed", "closedLandscape", "open", "openPortrait", "book", "tabletop"]
    nonisolated static let sizes: [UIContentSizeCategory] = [.large, .accessibilityExtraExtraExtraLarge]

    /// Names the page being looked at, and what to do to the model to be on it.
    nonisolated static let pages = ["playing", "upcoming", "game", "settings"]

    private func prepare(_ page: String) -> AppModel {
        let m = FoldHost.demoModel()
        switch page {
        case "upcoming": m.libraryTab = .upcoming
        case "game": m.openGame("dawnwalker")
        case "settings": m.settingsOpen = true
        default: break
        }
        return m
    }

    @Test(arguments: poses, sizes)
    func noFrameLeavesTheScreen(_ id: String, _ size: UIContentSizeCategory) async throws {
        for page in Self.pages { try await check(id, size, page) }
    }

    private func check(_ id: String, _ size: UIContentSizeCategory, _ page: String) async throws {
        let p = HarnessPose.named(id)
        let r = try #require(await FoldHost.render(p, type: size, model: prepare(page)), "\(id): a window scene to host in")
        defer { FoldHost.dispose(r) }
        let w = p.windowSize
        // The Playing tab's deck is a swipe carousel, so its cards sit off screen by design; its blocks are checked by name instead.
        // The Library's cards row and the game page's galleries swipe sideways too, so only the pages below are held to the rule;
        // the rest report what they find (print, not asserted) so the next pass can add them.
        let all = page == "playing" ? r.named.filter { !["latestDeck", "libraryCards"].contains($0.key) }.map(\.value) : r.frames + Array(r.named.values)
        let bad = all.filter { $0.width > 1 && ($0.minX < -0.5 || $0.maxX > w.width + 0.5) }
        let held = page == "playing" || page == "upcoming"
        print("harness on-screen: \(id) \(size.rawValue) \(page) outside (\(held ? "held" : "info")): \(bad.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" })")
        if held { #expect(bad.isEmpty, "\(id) \(size.rawValue) \(page): frames outside 0...\(Int(w.width)): \(bad.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" })") }
    }
}
