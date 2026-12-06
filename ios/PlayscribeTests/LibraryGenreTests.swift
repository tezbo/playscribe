import Testing
import Foundation
@testable import Playscribe

/// s-08-library-genre-filter (design/library-sorts/spec.md, "Genre menu"): only the genres in view, A to Z, with counts; one genre
/// at a time, a game matching on any of its genres; the choice saved in the nav state.
@MainActor
struct LibraryGenreTests {
    private func row(_ id: String, _ status: OwnershipStatus = .owned) -> AppModel.LibraryRow {
        let game = CatalogGame(id: id, name: id, platforms: [.ps5], releaseDate: nil, releasePrecision: .day, igdbID: nil, coverage: .none)
        return AppModel.LibraryRow(game: game, status: status, addedAt: .now, unread: 0, latest: nil)
    }

    private let table = ["a": ["Racing", "Adventure"], "b": ["Racing"], "c": ["Role-playing (RPG)", "Adventure"], "d": []]

    @Test("The menu lists each genre in view once, A to Z, with how many games have it; a game with several counts under each")
    func counts() {
        let rows = ["a", "b", "c", "d"].map { row($0) }
        let c = AppModel.genreCounts(rows) { table[$0.id] ?? [] }
        #expect(c.map(\.genre) == ["Adventure", "Racing", "Role-playing (RPG)"])
        #expect(c.map(\.count) == [2, 2, 1])
    }

    @Test("Only the genres of the games in view are listed")
    func inViewOnly() {
        let c = AppModel.genreCounts([row("b"), row("c")]) { table[$0.id] ?? [] }
        #expect(c.map(\.genre) == ["Adventure", "Racing", "Role-playing (RPG)"])
        #expect(AppModel.genreCounts([row("b")]) { table[$0.id] ?? [] }.map(\.genre) == ["Racing"])
        #expect(AppModel.genreCounts([row("d")]) { table[$0.id] ?? [] }.isEmpty)
    }

    @Test("No genre is chosen by default, and the choice is part of the saved state; state saved before it still decodes")
    func persistence() throws {
        #expect(NavState().genre == nil)
        var nav = NavState(); nav.genre = "Racing"
        let back = try JSONDecoder().decode(NavState.self, from: JSONEncoder().encode(nav))
        #expect(back.genre == "Racing")
        var raw = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(NavState())) as? [String: Any])
        raw["genre"] = nil
        #expect(try JSONDecoder().decode(NavState.self, from: JSONSerialization.data(withJSONObject: raw)).genre == nil)
    }

    @Test("A genre capsule on a game page leaves the game and opens the Library on Playing, status All, with that genre set")
    func capsuleOpensLibrary() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "genre-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        m.openGame(id, chapter: .updates, releaseID: nil)
        #expect(m.nav.gameID == id)
        m.nav.filter = .owned
        m.showLibrary(genre: "Adventure")
        #expect(m.nav.gameID == nil && m.nav.tab == .library)
        #expect(m.nav.genre == "Adventure" && m.nav.filter == .all && m.libraryTab == .playing)
    }

    @Test("Genre names show curly apostrophes everywhere, and the filter key matches what is shown")
    func curlyApostrophe() {
        #expect(GameBasics.displayGenre("Hack and slash/Beat 'em up") == "Hack and slash/Beat \u{2019}em up")
        #expect(GameBasics.displayGenre("Racing") == "Racing")
        var b = GameBasics(); b.genres = ["Hack and slash/Beat 'em up", "Adventure"]
        #expect(b.curlyGenres().genres == ["Hack and slash/Beat \u{2019}em up", "Adventure"])
    }
}
