import Foundation
import Testing
@testable import Playscribe

/// jun-alert-test-push (run 47742824058): a push names its game by the feed id ("apex-legends"), but a game added from search is
/// kept as "igdb-N". The foreground pill looked the game up by the feed id, found nothing and never showed, for every game added
/// from search. Every alert path now resolves the id the way openGame does.
struct AlertGameIDTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "agid-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test("A feed id resolves to the id the app keeps the game under; a catalogue id stays as it is")
    func resolves() {
        let m = model()
        m.feedIndexGames = [.init(id: "apex-legends", igdbId: 114795)]
        #expect(m.alertGameID("apex-legends") == "igdb-114795")
        #expect(m.game(m.alertGameID("apex-legends"))?.name == "Apex Legends")
        #expect(m.alertGameID("dawnwalker") == "dawnwalker")
        #expect(m.alertGameID("no-such-game") == "no-such-game", "nothing known: the id stands")
    }

    @Test("A release alert in the foreground shows its pill under the kept id, so the pill finds its game (N-7)")
    func pillUsesTheKeptID() throws {
        let m = model()
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.releaseArrivedInForeground(gameID: "dawnwalker", releaseID: r.id)
        #expect(m.pill?.gameID == "dawnwalker")
        #expect(m.pill?.releaseID == r.id)
        #expect(m.game(m.pill!.gameID) != nil && m.release(m.pill!.gameID, r.id) != nil, "the pill's view resolves both")
    }

    @Test("Red first (bug-108): a searched game's alert in the foreground shows a pill the Library can draw (N-7)")
    func searchedGamePill() throws {
        let m = model()
        m.feedIndexGames = [.init(id: "apex-legends", igdbId: 114795)]
        let apex = try #require(PS5Index.shared.entry(igdb: 114795).map { PS5Index.shared.game($0) })
        m.addGames([apex], status: .owned)
        #expect(m.entry("igdb-114795") != nil, "a game added from search is kept as igdb-N")
        let r = m.simulatedRelease(gameID: "igdb-114795", kind: .major, arrives: .now.addingTimeInterval(-60))
        m.data.simulated.insert(r, at: 0)
        // The push names the feed id, as the relay sends it.
        m.releaseArrivedInForeground(gameID: "apex-legends", releaseID: r.id)
        let pill = try #require(m.pill, "no pill at all")
        #expect(m.game(pill.gameID) != nil, "the pill's game resolves (on main it was apex-legends, which the app doesn't keep)")
        #expect(m.release(pill.gameID, pill.releaseID) != nil, "the pill's update resolves")
    }

    @Test("A shared link from a device that kept the game as igdb-N opens that game, not a blank page (bug-108)")
    func sharedIgdbLink() {
        let m = model()
        let id = m.alertGameID("igdb-114795")
        #expect(m.game(id)?.name == "Apex Legends")
    }

    @Test("A release the history doesn't hold yet shows no pill until it is fetched (no pill for an update the page can't open)")
    func unknownReleaseWaits() {
        let m = model()
        m.feedIndexGames = [.init(id: "apex-legends", igdbId: 114795)]
        m.releaseArrivedInForeground(gameID: "apex-legends", releaseID: "apex-legends@not-fetched-yet")
        #expect(m.pill == nil)
    }
}
