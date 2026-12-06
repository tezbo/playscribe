import CoreGraphics
import Foundation
import Testing
@testable import Playscribe

/// s-07-cover-go-live (0.7.0 beta 2, Iris's cover-wrap spec): the front cover is live for everyone, in the Library by size class.
struct CoverGoLiveTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test("The Settings section is no longer an internal preview, and uses Ezra's shipping words")
    func settingsIsLive() throws {
        let s = try source("FrontCover.swift")
        let section = try #require(s.components(separatedBy: "struct CoverMotionSection").last)
        #expect(!section.contains("internal preview"))
        #expect(!section.contains("if FrontCoverPreview.available {"), "the motion choice is not behind the internal gate")
        #expect(section.contains("Text(\"Front cover\")"))
        #expect(section.contains("Key-art motion pauses in Low Power Mode. Reduce Motion keeps the cover still."))
        #expect(!section.contains("Autoplay"), "Trailer loop is not shipping, so the footer does not mention it")
    }

    @Test("The Library shows the cover by size class only: compact width with regular height, never by pose name or device")
    func coverBySizeClass() throws {
        let s = try source("LibraryView.swift")
        #expect(s.contains("hSize == .compact && vSize == .regular && duo.pose != .tabletop"))
        #expect(s.contains("FrontCover(cards: model.latestDeck"), "the cover's pages are exactly the deck's cards")
        #expect(s.contains("&& !closedWide && !coverShown"), "the deck is not drawn twice under the cover")
    }

    @Test("Reduce Motion forces Still and the motion row says so")
    func reduceMotionIsStill() {
        #expect(CoverMotion.keyArt.resolved(reduceMotion: true, autoplay: true) == .still)
        #expect(CoverMotion.keyArt.resolved(reduceMotion: false, autoplay: false) == .keyArt)
    }
}

/// Iris, cover-wrap spec 4: the settle behaviour only decides between the cover and the Library.
struct CoverSettleTests {
    @Test func aReleaseInsideTheCoverSettlesOnTheNearerEnd() {
        #expect(CoverSettle.rest(100, coverEnd: 500) == 0)
        #expect(CoverSettle.rest(300, coverEnd: 500) == 500)
    }
    @Test func pastTheCoverOrOffIsLeftAlone() {
        #expect(CoverSettle.rest(700, coverEnd: 500) == 700)
        #expect(CoverSettle.rest(300, coverEnd: 0) == 300)
        #expect(CoverSettle.rest(0, coverEnd: 500) == 0)
    }
}
