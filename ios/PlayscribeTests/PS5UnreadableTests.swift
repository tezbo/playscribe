import Testing
import Foundation
@testable import Playscribe

/// bug-221 (Priya, #1109): a game whose PS5 updates cannot be read but whose PC rows are served says so, never "No PS5 updates
/// found yet". An indie Steam-only game without the flag keeps the checked line.
struct PS5UnreadableTests {
    private static func pcOnly(_ gameID: String) -> Release {
        let d = Date(timeIntervalSince1970: 1_780_000_000)
        let live = Field(value: d, verification: .official, sourceID: "s", checkedAt: d)
        return Release(id: "pc-\(gameID)", gameID: gameID, displayName: "Patch 1", kind: .patch, kindBasis: .studio, announcedAt: d,
                       notes: [], sourceIDs: [],
                       platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official)])
    }

    @Test func theFlagDecodesAndIsOptional() throws {
        let on = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"god-of-war-19560","ps5Unreadable":true}"#.utf8))
        let off = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"indie"}"#.utf8))
        #expect(on.ps5Unreadable == true)
        #expect(off.ps5Unreadable == nil)
    }

    @Test func aFlaggedGameWithOnlyPCRowsCannotGetPS5UpdatesAndAnIndieGameStillSaysNoneFound() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "ps5-unreadable-\(UUID().uuidString).json"))
        m.feedIndexGames = [.init(id: "flagged", ps5Unreadable: true), .init(id: "indie")]
        m.gameReleases["flagged"] = [Self.pcOnly("flagged")]
        m.gameReleases["indie"] = [Self.pcOnly("indie")]
        #expect(m.hasNoPatchSource("flagged"), "the can’t-get line shows")
        #expect(!m.feedTracksGame("flagged"))
        #expect(!m.hasNoPatchSource("indie"))
        #expect(m.feedTracksGame("indie"), "an unflagged game reads \"No PS5 updates found yet\"")
        #expect(m.allReleasesMerged.contains { $0.gameID == "flagged" }, "its PC update is still held, so the PC list shows it")
    }
}

/// mf-07 (Jun as Leah): Astro Bot was warned about in search but not on its tile, and God of War Ragnarök the other way round. One rule
/// now answers for a search result and a Library game alike.
struct CantGetAgreesTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "cantget-\(UUID().uuidString).json"))
        m.feedIndexGames = [
            .init(id: "astro", igdbId: 1, patchSource: false, releaseCount: 3),
            .init(id: "gow", igdbId: 2, ps5Unreadable: true, releaseCount: 2),
            .init(id: "cod", igdbId: 3, patchSource: false, releaseCount: 0),
            .init(id: "plain", igdbId: 4, releaseCount: 5),
        ]
        return m
    }
    private func search(_ id: String, igdb: Int) -> CatalogGame { CatalogGame(id: "search-\(id)", name: id, platforms: [.ps5], igdbID: igdb, coverage: .none) }

    @Test func aFlaggedGameIsWarnedInSearchAsOnItsTile() {
        #expect(model().cantGetUpdates(search("gow", igdb: 2)))
    }
    @Test func aGameWhoseFeedServesReleasesIsNotWarnedInSearch() {
        let m = model()
        #expect(!m.cantGetUpdates(search("astro", igdb: 1)), "Astro Bot shows its press-reported PS5 updates once added")
        #expect(!m.hasNoPatchSource("astro"))
    }
    @Test func aGameWithNothingServedAndNoSourceIsWarnedEverywhere() {
        let m = model()
        #expect(m.cantGetUpdates(search("cod", igdb: 3)))
        #expect(m.hasNoPatchSource("cod"))
        #expect(!m.cantGetUpdates(search("plain", igdb: 4)))
    }
}
