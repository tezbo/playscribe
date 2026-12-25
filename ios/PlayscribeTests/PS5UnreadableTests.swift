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
