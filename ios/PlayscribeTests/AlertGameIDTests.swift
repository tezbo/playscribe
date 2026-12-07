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

    @Test("A release the history doesn't hold yet shows no pill until it is fetched (no pill for an update the page can't open)")
    func unknownReleaseWaits() {
        let m = model()
        m.feedIndexGames = [.init(id: "apex-legends", igdbId: 114795)]
        m.releaseArrivedInForeground(gameID: "apex-legends", releaseID: "apex-legends@not-fetched-yet")
        #expect(m.pill == nil)
    }
}
