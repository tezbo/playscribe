import Foundation
import Testing
@testable import Playscribe

/// bug-072 (Terry, 25 Nov: Control Resonant opened on its Gallery from an earlier session): opening a game always lands on its
/// newest update (R-1), whatever section it was left on, in this launch or an earlier one. Back within a visit still returns to
/// the section the reader was on (bug-070).
@MainActor
struct GameOpensOnNewestTests {
    private func url() -> URL { URL.temporaryDirectory.appending(path: "opens-newest-\(UUID().uuidString).json") }
    private let game = "dawnwalker"
    private func seeded(_ u: URL) -> AppModel {
        let m = AppModel(storeURL: u)
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test func openingAfterRelaunchLandsOnTheNewestUpdate() throws {
        let u = url()
        let first = seeded(u)
        first.openGame(game)
        first.nav.chapter = .gallery
        first.closeGame()
        first.saveNow()
        let second = AppModel(storeURL: u)
        second.openGame(game)
        #expect(second.nav.chapter == .updates)
    }

    @Test func relaunchOnAnOpenGameResumesOnTheUpdatesSection() throws {
        let u = url()
        let first = seeded(u)
        first.openGame(game)
        first.nav.chapter = .gallery
        first.saveNow()
        let second = AppModel(storeURL: u)
        #expect(second.nav.chapter == .updates)
    }

    @Test func reopeningInTheSameLaunchLandsOnTheNewestUpdate() {
        let m = seeded(url())
        m.openGame(game)
        m.nav.chapter = .gallery
        m.closeGame()
        m.openGame(game)
        #expect(m.nav.chapter == .updates)
    }

    @Test func backFromASecondGameReturnsToTheSectionItWasLeftOn() throws {
        let m = seeded(url())
        let other = try #require(m.data.collection.map(\.gameID).first { $0 != game })
        m.openGame(game)
        m.nav.chapter = .gallery
        m.openGame(other)
        m.closeGame()
        #expect(m.nav.gameID == game)
        #expect(m.nav.chapter == .gallery)
    }

    /// bug-106 (Jun as Takashi, 6 Dec; Iris: "each opening lands at the top of that update, so the game page doesn't keep its old
    /// scroll; only the Library keeps its place"): a game opened afresh leaves no reading place from the earlier visit, in the one
    /// column page, the Book and Tabletop page, the update list or a pushed update, so a tap lands on the newest update at the top.
    @Test func reopeningAGameDropsItsOldReadingPlace() {
        let m = seeded(url())
        let other = "other-game"
        m.openGame(game)
        let rid = m.releases(game).first?.id ?? "\(game)@none"
        var kept = ["list-\(game)", "detail-\(rid)", "detail-restore-\(rid)"]
        // Every section keeps its own place (R-7), so every section's keys go, not only the Updates ones (Quinn, #846).
        for c in Chapter.allCases {
            kept += ["column-\(game)-\(c.rawValue)", "page-\(game)-\(c.rawValue)", "page-\(game)-\(c.rawValue)#y", AppModel.bookKey(game, c)]
        }
        let elsewhere = ["library", "column-\(other)-updates", "list-\(other)"]
        for k in kept + elsewhere { m.nav.anchors[k] = "120" }
        m.closeGame()
        m.openGame(game)
        for k in kept { #expect(m.nav.anchors[k] == nil, "\(k) from the earlier visit is gone") }
        for k in elsewhere { #expect(m.nav.anchors[k] == "120", "\(k) is not this game's and stays") }
    }

    @Test func backInsideAVisitKeepsTheReadingPlace() {
        let m = seeded(url())
        m.openGame(game)
        m.nav.anchors["column-\(game)-updates"] = "120"
        m.openGame(game)
        #expect(m.nav.anchors["column-\(game)-updates"] == "120", "the same open game keeps its place")
    }
}
