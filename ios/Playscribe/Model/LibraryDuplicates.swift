import Foundation

/// bug-338 (Terry, build 34: replaying the tour added CONTROL Resonant and The Blood of Dawnwalker a second time).
/// Cause: the games bundled with the app have their own id ("dawnwalker") while the same game from the PS5 index, which the tour, the
/// letter strip, Upcoming and PS Plus hand over, is "igdb-<n>". Adding compared ids only, so the two never met. One game is one IGDB id:
/// the bundled game's id always wins, and every way of adding goes through `AppModel.addGames`, which asks here first.
enum LibraryDuplicates {
    /// IGDB id to the bundled game that has it.
    static let bundled: [Int: CatalogGame] = Dictionary(Fixtures.shared.games.compactMap { g in g.igdbID.map { ($0, g) } }, uniquingKeysWith: { a, _ in a })

    /// The bundled id behind an "igdb-<n>" id, when the app bundles that game.
    static func bundledID(_ gameID: String) -> String? {
        guard gameID.hasPrefix("igdb-"), let n = Int(gameID.dropFirst(5)) else { return nil }
        return bundled[n]?.id
    }

    /// Mends a saved Library: each game once, under the bundled id where there is one. Returns the ids that changed, old to kept.
    ///
    /// Of two copies the one the player answered for ("Taking a break", "Finished") is kept, else the older one, so a status, a break and its
    /// reason are never replaced by what the second add put in. Alerts, notes, bookmarks and the rest follow the kept copy, and the
    /// other copy fills what it lacks. Read marks are per update, not per game, so they stand as they are.
    @discardableResult static func mend(_ data: inout PersistedState) -> [String: String] {
        let games = Dictionary((data.customGames + Fixtures.shared.games).map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        func igdb(_ id: String) -> Int? { games[id]?.igdbID ?? (id.hasPrefix("igdb-") ? Int(id.dropFirst(5)) : nil) }

        var copies: [Int: [CollectionEntry]] = [:]
        for e in data.collection { if let n = igdb(e.gameID) { copies[n, default: []].append(e) } }

        var moved: [String: String] = [:]
        for (n, list) in copies {
            let first = list.min { $0.addedAt < $1.addedAt }!
            let keptID = bundled[n]?.id ?? first.gameID
            guard list.count > 1 || first.gameID != keptID else { continue }
            func answered(_ e: CollectionEntry) -> Bool { e.playStatus != .unset }
            let source = list.filter(answered).min { $0.addedAt < $1.addedAt } ?? first
            var kept = source
            kept.gameID = keptID
            kept.addedAt = first.addedAt
            if list.contains(where: { $0.stillPlayingAsked == true }) { kept.stillPlayingAsked = true }

            let place = data.collection.firstIndex { $0 == first }!
            data.collection[place] = kept
            let ids = Set(list.map(\.gameID))
            data.collection = data.collection.enumerated().filter { $0.offset == place || !ids.contains($0.element.gameID) }.map(\.element)

            // The kept copy's own settings first, then whatever only another copy has.
            let order = [source.gameID] + list.map(\.gameID).filter { $0 != source.gameID }
            func carry<V>(_ map: inout [String: V]) {
                var found: V?
                for id in order where found == nil { found = map[id] }
                guard let v = found else { return }
                for id in order { map[id] = nil }
                map[keptID] = v
            }
            func carry<V>(_ map: inout [String: V]?) { if var m = map { carry(&m); map = m } }
            // Alerts: Off counts only on the kept copy. Someone with two tiles may have turned the extra one Off to stop doubles, and
            // the game must not go silent for it (Quinn, #1240).
            for id in order where id != source.gameID && data.notify[id]?.level == .off { data.notify[id] = nil }
            carry(&data.notify); carry(&data.spoilersShown); carry(&data.selectedArtwork); carry(&data.comebackSeen)
            carry(&data.nav.noteDraft); carry(&data.nav.selected); carry(&data.nav.chapters); carry(&data.nav.companionKind)
            for id in order where id != keptID { moved[id] = keptID }
        }
        guard !moved.isEmpty else { return [:] }

        func now(_ id: String) -> String { moved[id] ?? id }
        for i in data.bookmarks.indices { data.bookmarks[i].gameID = now(data.bookmarks[i].gameID) }
        var marks = Set<String>()
        data.bookmarks = data.bookmarks.filter { marks.insert("\($0.kind.rawValue) \($0.gameID) \($0.id)").inserted }
        for i in data.notes.indices { data.notes[i].gameID = now(data.notes[i].gameID) }
        for i in data.simulated.indices { data.simulated[i].gameID = now(data.simulated[i].gameID) }
        data.customGames.removeAll { moved[$0.id] != nil }
        // The open game, the way back and the scroll place name games too.
        if let id = data.nav.gameID, moved[id] != nil { let trail = data.nav.gameTrail; data.nav.gameID = now(id); data.nav.gameTrail = trail }
        data.nav.gameTrail = data.nav.gameTrail?.map(now)
        data.nav.lastGameID = data.nav.lastGameID.map(now)
        if let a = data.nav.anchors["library"], a.hasPrefix("lib-") { data.nav.anchors["library"] = "lib-" + now(String(a.dropFirst(4))) }
        if let r = data.nav.updatesRelease { data.nav.updatesRelease = ReleaseRef(gameID: now(r.gameID), releaseID: r.releaseID) }
        if let p = data.nav.pagedPush { data.nav.pagedPush = PagedPush(ref: ReleaseRef(gameID: now(p.ref.gameID), releaseID: p.ref.releaseID), fromUpdates: p.fromUpdates) }

        // The bundled game brings updates the other id never held. Those from before the game was added are the past, not new.
        for id in Set(moved.values) {
            guard let added = data.collection.first(where: { $0.gameID == id })?.addedAt else { continue }
            for r in Fixtures.shared.releases where r.gameID == id && r.ps5Date < added && data.read[r.id] == nil { data.read[r.id] = added }
        }
        return moved
    }
}

extension AppModel {
    /// The game to add or open for `game`: the library's own copy of it, else the bundled one, else the game as given.
    func libraryGame(_ game: CatalogGame) -> CatalogGame {
        guard let n = game.igdbID else { return game }
        if let held = data.collection.lazy.compactMap({ self.data.customGames.first(withID: $0.gameID) }).first(where: { $0.igdbID == n }) { return held }
        return LibraryDuplicates.bundled[n] ?? game
    }
}

private extension [CatalogGame] {
    func first(withID id: String) -> CatalogGame? { first { $0.id == id } }
}
