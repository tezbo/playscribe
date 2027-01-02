import Foundation
import Testing
@testable import Playscribe

/// bug-338 (Terry, build 34): one game is in the library once, whichever way it is added, and a library saved with two copies is mended.
@MainActor
struct LibraryDuplicatesTests {
    private func url() -> URL { URL.temporaryDirectory.appending(path: "dup-\(UUID().uuidString).json") }
    private func model(_ url: URL? = nil) -> AppModel {
        let m = AppModel(storeURL: url ?? self.url())
        if url == nil { m.data = PersistedState(collection: []) }
        return m
    }
    /// The PS5 index's copy of a bundled game: what the tour, the letter strip, Upcoming and PS Plus hand over.
    private func indexCopy(_ bundledID: String) throws -> CatalogGame {
        let n = try #require(Fixtures.shared.games.first { $0.id == bundledID }?.igdbID)
        let g = PS5Index.shared.game(try #require(PS5Index.shared.entry(igdb: n)))
        #expect(g.id != bundledID, "the two copies have different ids: that is the fault")
        return g
    }
    private func ids(_ m: AppModel) -> [String] { m.data.collection.map(\.gameID) }

    @Test("Replaying the tour with a game the library has adds nothing", arguments: ["dawnwalker", "kcd2", "control-resonant", "wukong", "bg3", "astro-bot", "yotei"])
    func replayAddsNothing(id: String) throws {
        let m = model()
        m.addGame(try #require(m.fixtures.games.first { $0.id == id }), status: .watching)
        m.finishTourPicking(adding: [try indexCopy(id)])
        #expect(ids(m) == [id])
        #expect(m.entry(id)?.status == .watching, "its status stands")
        m.endTour()
    }

    @Test("The index copy and the bundled copy are one game in either order, and in one go")
    func everyOrder() throws {
        let copy = try indexCopy("dawnwalker")
        let bundled = try #require(Fixtures.shared.games.first { $0.id == "dawnwalker" })
        for list in [[copy, bundled], [bundled, copy]] {
            let one = model(); one.addGames(list, status: .owned)
            #expect(ids(one) == ["dawnwalker"])
            let two = model(); list.forEach { two.addGame($0, status: .owned) }
            #expect(ids(two) == ["dawnwalker"])
        }
        let m = model(); m.addGame(copy, status: .owned)
        #expect(m.entry(copy.id)?.gameID == "dawnwalker", "a search row for the index copy shows as added")
        m.browseGame(copy)
        #expect(m.nav.gameID == "dawnwalker")
    }

    @Test("The tour does not offer games the library has")
    func tourOffersNewGames() {
        let m = model()
        for g in m.tourPickGames().prefix(2) { m.addGame(g, status: .owned) }
        let held = Set(m.data.collection.compactMap { m.game($0.gameID)?.igdbID })
        #expect(held.count == 2)
        #expect(!m.tourPickGames().contains { held.contains($0.igdbID ?? -1) })
    }

    @Test("A saved library with two copies opens with one, and keeps what the player told us")
    func mendsTwoCopies() throws {
        let file = url(), copy = try indexCopy("dawnwalker"), other = try indexCopy("control-resonant")
        let early = Date(timeIntervalSince1970: 1_780_000_000), late = early.addingTimeInterval(86_400 * 30)
        let rest = PlayStatus.onBreak(reason: .bug, since: early)
        var s = PersistedState(collection: [
            CollectionEntry(gameID: copy.id, status: .owned, addedAt: late),
            CollectionEntry(gameID: other.id, status: .owned, addedAt: late),
            CollectionEntry(gameID: "control-resonant", status: .wishlist, addedAt: early),
            CollectionEntry(gameID: "dawnwalker", status: .owned, addedAt: early, play: rest, playDated: true),
        ])
        s.customGames = [copy, other]
        s.notify = ["dawnwalker": NotifyPref(level: .major), other.id: NotifyPref(level: .off)]
        s.read = ["some-update": late]
        s.bookmarks = [Bookmark(kind: .release, id: "r1", gameID: copy.id, at: late), Bookmark(kind: .release, id: "r1", gameID: "dawnwalker", at: early)]
        s.notes = [Note(id: "n1", gameID: copy.id, text: "x", updatedAt: late)]
        s.nav.gameID = copy.id
        try JSONCoding.encoder.encode(s).write(to: file)

        let m = model(file)
        #expect(ids(m) == ["control-resonant", "dawnwalker"])
        let kept = try #require(m.entry("dawnwalker"))
        #expect(kept.play == rest && kept.playDated == true && kept.addedAt == early)
        #expect(m.entry("control-resonant")?.status == .wishlist, "the second add never replaces the player's status")
        #expect(m.data.notify["dawnwalker"]?.level == .major)
        #expect(m.data.notify["control-resonant"] == nil && m.notifyDefault == .all, "Off on the extra copy never silences the game")
        #expect(m.data.read["some-update"] != nil)
        #expect(m.data.bookmarks.map(\.gameID) == ["dawnwalker"])
        #expect(m.data.notes.map(\.gameID) == ["dawnwalker"])
        #expect(m.data.customGames.isEmpty && m.data.notify[copy.id] == nil)
        #expect(m.nav.gameID == "dawnwalker")
    }

    @Test("Alerts: the kept copy's own choice, then the other's unless it is Off", arguments: [
        (NotifyLevel?.some(.off), NotifyLevel?.some(.all), NotifyLevel?.some(.off)), (.off, nil, .off), (.major, .off, .major),
        (nil, .major, .major), (nil, .off, nil), (nil, nil, nil)])
    func alertsCarry(kept: NotifyLevel?, other: NotifyLevel?, ends: NotifyLevel?) throws {
        let copy = try indexCopy("dawnwalker"), early = Date(timeIntervalSince1970: 1_780_000_000)
        var s = PersistedState(collection: [
            CollectionEntry(gameID: "dawnwalker", status: .owned, addedAt: early),
            CollectionEntry(gameID: copy.id, status: .owned, addedAt: early.addingTimeInterval(86_400)),
        ])
        s.customGames = [copy]
        if let kept { s.notify["dawnwalker"] = NotifyPref(level: kept) }
        if let other { s.notify[copy.id] = NotifyPref(level: other) }
        LibraryDuplicates.mend(&s)
        #expect(s.notify["dawnwalker"]?.level == ends)
        #expect(s.notify[copy.id] == nil)
    }

    @Test("A break told to the newer copy is kept over an older copy with no answer")
    func theAnswerWins() throws {
        let copy = try indexCopy("dawnwalker")
        let early = Date(timeIntervalSince1970: 1_780_000_000), late = early.addingTimeInterval(86_400)
        var s = PersistedState(collection: [
            CollectionEntry(gameID: "dawnwalker", status: .watching, addedAt: early),
            CollectionEntry(gameID: copy.id, status: .owned, addedAt: late, play: .onBreak(reason: .stuck, since: late)),
        ])
        s.customGames = [copy]
        LibraryDuplicates.mend(&s)
        #expect(s.collection.count == 1)
        #expect(s.collection.first?.status == .owned && s.collection.first?.play == .onBreak(reason: .stuck, since: late))
        #expect(s.collection.first?.addedAt == early)
    }

    @Test("A library with no doubles is left exactly as it was, and mending twice changes nothing more")
    func leavesTheRestAlone() throws {
        var clean = PersistedState(collection: Fixtures.shared.seedCollection)
        let before = clean.collection
        #expect(LibraryDuplicates.mend(&clean).isEmpty && clean.collection == before)
        let copy = try indexCopy("dawnwalker")
        var lone = PersistedState(collection: [CollectionEntry(gameID: copy.id, status: .owned, addedAt: .now)])
        lone.customGames = [copy]
        #expect(LibraryDuplicates.mend(&lone) == [copy.id: "dawnwalker"])
        #expect(LibraryDuplicates.mend(&lone).isEmpty)
        // Updates from before the game was added never come back as new.
        let past = Fixtures.shared.releases.filter { $0.gameID == "dawnwalker" && $0.ps5Date < .now }
        #expect(!past.isEmpty && past.allSatisfy { lone.read[$0.id] != nil })
    }
}
