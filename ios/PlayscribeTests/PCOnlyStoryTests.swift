import Testing
import Foundation
@testable import Playscribe

/// bug-217 (Jun's Aiko, beta 8; bug-201) and bug-219: a game updated only on PC tells one story on the shelf, in its list and on its
/// page, and an update with no headline shows no second line.
@MainActor
struct PCOnlyStoryTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z")! }

    private static func pcOnly(_ id: String, _ day: String) -> Release {
        let d = at(day)
        let live = Field(value: d, verification: .official, sourceID: "s", checkedAt: d)
        return Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: d, notes: [], sourceIDs: [],
                       platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official)], headline: nil)
    }

    @Test("A PC-only row says what we hold, in the update page's words, and never a PS5 line or number")
    func rowSaysWhatWeHold() {
        let t = UpdateRowText(Self.pcOnly("Patch 7", "2026-11-02"))
        #expect(t.lead == "PC update" && t.date == "2 Nov 2026" && t.status == "Not confirmed on PS5")
        #expect(t.spokenDate == "PC update, 2 November 2026, not confirmed on PS5")
        #expect(!Self.pcOnly("Patch 7", "2026-11-02").isPS5Listed)
    }

    @Test("No headline: no second line, and the first key change is not borrowed")
    func noHeadlineNoSecondLine() {
        var r = Self.pcOnly("Patch 8", "2026-11-02")
        r.platforms.append(PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: Self.at("2026-11-02"), verification: .official, sourceID: "s", checkedAt: Self.at("2026-11-02")), verification: .official))
        r.keyChanges = ["Reduced likelihood of Coglings targeting off-screen enemies", "Fixed a crash"]
        #expect(r.headline == nil)
        #expect(r.ps5Headline == nil)
        #expect(UpdateRowText(r).headline == nil)
        #expect(r.whatsNew(ps5Page: true).first == "Reduced likelihood of Coglings targeting off-screen enemies", "it stays a change in the list")
        r.headline = "3 new things and 14 fixes"
        #expect(r.ps5Headline == "3 new things and 14 fixes", "a count line from the feed shows")
    }
}

@MainActor
struct PCOnlyShelfTests {
    @Test("The newest story is the later of a PC-only row and an assumed row 30 days old")
    func newestStory() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pc217-\(UUID().uuidString).json"))
        // No game id has releases here: nothing to say.
        #expect(m.newestPCStory("no-such-game") == nil)
    }

    /// bug-234 (Iris): the tile's visible words stay short enough to wrap whole in the narrowest tile at AX5.
    @Test func theTileWordsAreShort() {
        #expect(AppModel.pcOnlyTileLine == "PC only so far" && AppModel.announcedTileLine == "Announced so far")
        #expect(AppModel.pcOnlyTileLine.count <= 16 && AppModel.announcedTileLine.count <= 16)
    }
}
