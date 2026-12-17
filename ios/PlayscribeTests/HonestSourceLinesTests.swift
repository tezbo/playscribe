import Foundation
import Testing
@testable import Playscribe

/// bug-169 (notes no allowed source carries: Fortnite) and bug-165 (no source at all: the Call of Duty games), Jun (Takashi, beta 5).
@MainActor
struct HonestSourceLinesTests {
    private func release(_ i: Int, gameID: String = "g") -> Release {
        let at = Date(timeIntervalSince1970: 1_797_000_000 - Double(i) * 86_400)
        let live = Field(value: at, verification: Verification.official, sourceID: "t", checkedAt: at)
        return Release(id: "r\(i)", gameID: gameID, displayName: "Update \(i)", kind: .patch, kindBasis: .studio, announcedAt: at, notes: [],
                       sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)],
                       headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: at)
    }

    @Test("the index decodes notesReadable only when present; a missing key reads as readable")
    func decodesFlag() throws {
        let json = #"{"id":"fortnite","notesReadable":false}"#
        let flagged = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(json.utf8))
        #expect(flagged.notesReadable == false)
        let plain = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"apex"}"#.utf8))
        #expect(plain.notesReadable == nil)
        #expect(plain.notesLink == nil)
    }

    @Test("notesLink decodes an https page and drops anything else; the row's words are the card's")
    func notesLink() throws {
        let https = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"fortnite","notesLink":"https://www.fortnite.com/news"}"#.utf8))
        #expect(https.notesLink?.absoluteString == "https://www.fortnite.com/news")
        let http = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"x","notesLink":"http://example.com"}"#.utf8))
        #expect(http.notesLink == nil)
        #expect(HonestMiss.notesLinkLabel == "Official news page")
        #expect(HonestMiss.notesLinkCaption == "Opens the game’s own site. It may not list this update.")
    }

    @Test("the unreadable run line says it from one update up, in Ezra's words, never 'yet'")
    func runLine() {
        #expect(HonestMiss.unreadableRunLine([release(0)]) == "Playscribe can’t show what changed in the latest PS5 update.")
        #expect(HonestMiss.unreadableRunLine((0..<12).map { release($0) }) == "Playscribe can’t show what changed in the last 12 PS5 updates.")
        #expect(HonestMiss.unreadableRunLine([]) == nil)
        #expect(HonestMiss.pageUnreadable == "Patch notes aren’t available for this game.")
        #expect(HonestMiss.pageUnreadableDetail == "Playscribe shows that a new version is out, but not what changed.")
    }

    @Test("a game Playscribe can't get updates for has no alert levels, only the plain line")
    func bellHasNoLevels() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        #expect(m.notifyMenu(id).count >= 1)
        let levels = m.notifyMenu(id).flatMap(\.items).count
        #expect(levels > 0)
        m.qaNoSource = true
        let menu = m.notifyMenu(id)
        #expect(menu.count == 1)
        #expect(menu.first?.title == "Playscribe can’t get PS5 updates for this game, so there are no alerts.")
        #expect(menu.first?.items.isEmpty == true)
        #expect(AppModel.cantGetCaption == "Can’t get PS5 updates")
        #expect(AppModel.cantGetSearchLine == "Can’t get PS5 updates for this game")
    }
}
