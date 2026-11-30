import Foundation
import Testing
@testable import Playscribe

/// bug-085: a relaunch landed on a pushed update page whose release the launch did not hold (Minecraft 26.60, a game outside the
/// Library, so no cached history), and the page drew only its header art. The page now fetches the history, and when the update
/// still is not there it goes back to the game's page with a note: never a blank page.
@MainActor
struct PushedReleaseResolveTests {
    private func model() throws -> (AppModel, String) {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "pushedresolve-\(UUID().uuidString).json"))
        m.livePose = .closed
        let id = try #require(m.games.keys.sorted().first { !m.ps5Releases($0).isEmpty }, "no bundled game has a PS5 update")
        return (m, id)
    }

    @Test func anUpdateThatCannotBeFoundFallsBackToTheGamePage() async throws {
        let (m, gameID) = try model()
        m.openGame(gameID, chapter: .updates)
        let missing = "\(gameID)@no-such-update"
        m.nav.detailReleaseID = missing   // as a restored or routed push does before the history is in
        await m.resolvePushedRelease(gameID: gameID, releaseID: missing)
        #expect(m.nav.detailReleaseID == nil, "back to the game's page, not a blank update page")
        #expect(m.nav.gameID == gameID)
        #expect(m.toast?.text == "That update is no longer available")
    }

    @Test func anUpdateThatResolvesStaysOpen() async throws {
        let (m, gameID) = try model()
        let r = try #require(m.ps5Releases(gameID).first)
        m.openGame(gameID, chapter: .updates, releaseID: r.id)
        m.nav.detailReleaseID = r.id
        await m.resolvePushedRelease(gameID: gameID, releaseID: r.id)
        #expect(m.nav.detailReleaseID == r.id)
        #expect(m.toast == nil)
    }

    @Test func aDifferentPushIsLeftAlone() async throws {
        let (m, gameID) = try model()
        let r = try #require(m.ps5Releases(gameID).first)
        m.openGame(gameID, chapter: .updates)
        m.nav.detailReleaseID = r.id   // the reader already moved on to another update while the fetch ran
        await m.resolvePushedRelease(gameID: gameID, releaseID: "\(gameID)@no-such-update")
        #expect(m.nav.detailReleaseID == r.id)
    }
}
