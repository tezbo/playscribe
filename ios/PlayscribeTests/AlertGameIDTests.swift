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
}
