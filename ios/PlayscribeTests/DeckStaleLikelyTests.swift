import Foundation
import Testing
@testable import Playscribe

/// mf-03 (Jun's main faults, Nadia 29 Dec): the Library's tile, deck card and game page agree on a game's newest PS5 update.
/// A likely row 30+ days old reads "Out on PC" or "Announced" on the tile, the sort and the page (bug-167, bug-200), so the
/// "Latest updates" deck must not show it as a PS5 update with a bare date. The feed sweep found 289 games where it did
/// (ios/tools/qa/library_agreement_sweep.py, feed of 29 Dec).
@MainActor
struct DeckStaleLikelyTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "deckstale-\(UUID().uuidString).json"))
        m.resetDemo()
        return m
    }

    private func assumed(_ id: String, gameID: String, daysAgo: Double) -> Release {
        let day = Date.now.addingTimeInterval(-daysAgo * 86_400)
        let live = Field(value: day, verification: .official, sourceID: "s", checkedAt: day)
        return Release(id: id, gameID: gameID, displayName: "Update \(id)", kind: .patch, kindBasis: .studio, announcedAt: day,
                       notes: [], sourceIDs: [], platforms: [
                           PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official),
                           PlatformRelease(platform: .ps5, status: .live, liveAt: live, verification: .assumed),
                       ])
    }

    @Test("A likely row 30+ days old is never a deck card; one under 30 days still is")
    func staleLikelyLeavesTheDeck() throws {
        let m = model()
        let only = try #require(m.data.collection.first)
        m.data.collection = [only]          // one game, so the 5-card cap and other games' unread updates can't hide the card
        let gameID = only.gameID
        let stale = assumed("deck-stale", gameID: gameID, daysAgo: 40)
        let fresh = assumed("deck-fresh", gameID: gameID, daysAgo: 10)
        #expect(stale.staleLikely() != nil)
        #expect(fresh.staleLikely() == nil)

        m.data.simulated.insert(stale, at: 0)
        m.data.read[stale.id] = .now
        #expect(!m.latestDeck.contains { $0.release?.id == stale.id }, "the tile reads it as Out on PC, so the deck must not offer it")
        #expect(m.latestOnPS5(gameID)?.id != stale.id)
        let game = try #require(m.game(gameID))
        #expect(m.outerCoverCard(game).release?.id != stale.id, "the outer cover's plate follows the deck")

        m.data.simulated.insert(fresh, at: 0)
        let card = try #require(m.latestDeck.first { $0.game.id == gameID })
        #expect(card.release?.id != stale.id)
        #expect(card.release?.id == m.latestOnPS5(gameID)?.id, "deck card and tile name the same update")
        #expect((card.date ?? .distantPast) >= fresh.ps5Date)
    }
}
