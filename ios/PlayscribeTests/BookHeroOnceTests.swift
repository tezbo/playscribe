import Foundation
import Testing
@testable import Playscribe

/// Terry, 1 Dec: in Book the same hero image showed on both pages. The Contents page (left) opens with the game's art; the
/// reading page (right) is the update, so it does not draw the band again. Every other pose has one page and keeps its band.
struct BookHeroOnceTests {
    private func source(_ name: String) throws -> String {
        let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI").appendingPathComponent(name)
        return try String(contentsOf: ui, encoding: .utf8)
    }

    @Test func theReadingPageDrawsNoBandInBookAndTheContentsPageDoes() throws {
        let s = try source("GameBookParts.swift")
        #expect(s.contains("if duo.pose != .book, !(viewOnly && chapter == .gallery"), "PageView's band is skipped in Book")
        #expect(s.contains("if duo.pose == .book { PageArtBand(gameID: gameID) }"), "the Contents page keeps its band in Book")
        #expect(s.contains("if duo.pose == .book { Color.clear.frame(height: 12)"), "the reading page keeps a top margin without the band")
    }
}
