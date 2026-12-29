import Foundation

/// Each library game's full history (docs/api.md `games/<id>.json`). `latest.json` only holds the
/// newest 100 releases across every game, so a quieter game's updates (Blue Prince, 17 of them)
/// never appeared. `index.json` maps catalogue ids to feed ids and says when a game last changed.
extension FeedClient {
    /// Honest-miss state 3: when every source of a game was last read well; nil when one never was.
    nonisolated struct Unreachable: Equatable, Sendable { var since: Date? }

    nonisolated struct Index: Decodable {
        struct Game: Decodable, Equatable {
            var id: String; var igdbId: Int?; var name: String?; var updatedAt: Date?
            /// false: listed for its basics, but the feed has no patch source for it (docs/api.md), so the app does not track it.
            var patchSource: Bool?
            /// Honest-miss state 3 (docs/api.md "Couldn't check"): present only while the latest read of one of the game's own
            /// sources failed. `since` is when all of them were last read well, nil when one never was.
            var unreachable: Unreachable?
            /// bug-169 (Priya, #1031): false when the feed knows the game's PS5 versions but no allowed source carries their notes
            /// (Fortnite, Spider-Man 2). Present only when false; it goes by itself once the newest live PS5 update has notes.
            var notesReadable: Bool?
            /// s-notes-link-row-in-app (Priya, #1033): the game's own news page, present only while its newest live PS5 update has no
            /// notes. Always a general page, never this update's own.
            var notesLink: URL?
            /// bug-221 (Priya, #1109): true when PS5 updates cannot be read for this game though its PC rows are served (God of War,
            /// The Last of Us Part I: only the PC port's posts). Only ever true; the feed drops it the day the game has a live PS5 row.
            var ps5Unreadable: Bool?
            /// mf-07: how many releases the feed serves for the game. A `patchSource: false` game with some (Astro Bot's press-reported
            /// PS5 versions) is not one Playscribe "can't get" updates for, so search, tile, card and page all read it the same way.
            var releaseCount: Int?

            enum CodingKeys: String, CodingKey { case id, igdbId, name, updatedAt, patchSource, lastSuccessfulCheck, notesReadable, notesLink, ps5Unreadable, releaseCount }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                igdbId = try c.decodeIfPresent(Int.self, forKey: .igdbId)
                name = try c.decodeIfPresent(String.self, forKey: .name)
                updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
                patchSource = try c.decodeIfPresent(Bool.self, forKey: .patchSource)
                notesReadable = try c.decodeIfPresent(Bool.self, forKey: .notesReadable)
                ps5Unreadable = try c.decodeIfPresent(Bool.self, forKey: .ps5Unreadable)
                releaseCount = try c.decodeIfPresent(Int.self, forKey: .releaseCount)
                // https only; anything else is dropped rather than shown.
                let link: URL? = (try? c.decodeIfPresent(URL.self, forKey: .notesLink)) ?? nil
                notesLink = link?.scheme == "https" ? link : nil
                // The key's presence is the signal: a null value means a source was never read.
                unreachable = c.contains(.lastSuccessfulCheck)
                    ? Unreachable(since: try? c.decodeIfPresent(Date.self, forKey: .lastSuccessfulCheck)) : nil
            }
            init(id: String, igdbId: Int? = nil, name: String? = nil, updatedAt: Date? = nil, patchSource: Bool? = nil, unreachable: Unreachable? = nil,
                 notesReadable: Bool? = nil, ps5Unreadable: Bool? = nil, releaseCount: Int? = nil) {
                self.ps5Unreadable = ps5Unreadable; self.releaseCount = releaseCount
                self.id = id; self.igdbId = igdbId; self.name = name; self.updatedAt = updatedAt
                self.patchSource = patchSource; self.unreachable = unreachable; self.notesReadable = notesReadable
            }
        }
        var updatedAt: Date
        var games: [Game]
    }
    nonisolated struct GameHistory: Decodable {
        var releases: [Release]
        var issues: [KnownIssue]
        /// Companion tips (s-07-tips-app-wire); absent for most games.
        var tips: [CompanionTip]
        /// 0.9: big content launches the feed names, filed as news or patch posts; absent for most games.
        var contentLaunches: [ContentLaunch]
        enum CodingKeys: String, CodingKey { case releases, issues, tips, contentLaunches }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            releases = try c.decode([Release].self, forKey: .releases)
            // Additive: a bad or missing issues or tips list never costs the history.
            issues = (try? c.decodeIfPresent([KnownIssue].self, forKey: .issues)) ?? []
            tips = (try? c.decodeIfPresent([CompanionTip].self, forKey: .tips)) ?? []
            contentLaunches = (try? c.decodeIfPresent([ContentLaunch].self, forKey: .contentLaunches)) ?? []
        }
    }

    static func fetch<T: Decodable>(_ path: String, as: T.Type) async throws -> (T, Data) {
        guard let url = baseURL?.appending(path: path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadRevalidatingCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return (try JSONCoding.decoder.decode(T.self, from: data), data)
    }

    /// The same as `fetch`, but the download and the decode run off the main actor: index.json is 2.5 MB, and decoding it on the main
    /// actor held the page for a quarter second during a back swipe (bug-pop-start-stall). `base` is read on the caller's actor.
    @concurrent private static func rawOffMain(_ path: String, base: URL?) async throws -> Data {
        guard let url = base?.appending(path: path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadRevalidatingCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
    @concurrent static func fetchIndexOffMain(base: URL?) async throws -> (Index, Data) {
        let data = try await rawOffMain("index.json", base: base)
        return (try JSONCoding.decoder.decode(Index.self, from: data), data)
    }
    @concurrent static func fetchHistoryOffMain(_ feedID: String, base: URL?) async throws -> (GameHistory, Data) {
        let data = try await rawOffMain("games/\(feedID).json", base: base)
        return (try JSONCoding.decoder.decode(GameHistory.self, from: data), data)
    }

    static func historyCacheURL(_ gameID: String) -> URL { URL.applicationSupportDirectory.appending(path: "feed-game-\(gameID).json") }
    static var indexCacheURL: URL { URL.applicationSupportDirectory.appending(path: "feed-index.json") }
}

/// bug-pop-start-stall (Theo, 10 Dec): opening a game fetched and decoded index.json (2.5 MB) three times, and its page task asked
/// again on every reappear, including at the start of a back swipe. A fetch less than a minute old is reused; the periodic feed
/// refresh and More > Check for updates still read the network (`force`).
struct FeedIndexGate {
    static let maxAge: TimeInterval = 60
    private var seen: (at: Date, index: FeedClient.Index)?
    func reusable(now: Date = .now, force: Bool = false) -> FeedClient.Index? {
        guard !force, let seen, now.timeIntervalSince(seen.at) >= 0, now.timeIntervalSince(seen.at) < Self.maxAge else { return nil }
        return seen.index
    }
    mutating func record(_ index: FeedClient.Index, at now: Date = .now) { seen = (now, index) }
}

extension AppModel {
    /// The cached histories, at launch.
    func loadCachedHistories() {
        #if INTERNAL
        if UserDefaults.standard.bool(forKey: "qaNoFeed") { return }   // as on a first launch with no feed yet
        #endif
        if let raw = try? Data(contentsOf: FeedClient.indexCacheURL), let idx = try? JSONCoding.decoder.decode(FeedClient.Index.self, from: raw) {
            feedIndexGames = idx.games
        }
        var out: [String: [Release]] = [:]
        for c in data.collection {
            if let raw = try? Data(contentsOf: FeedClient.historyCacheURL(c.gameID)),
               let h = try? JSONCoding.decoder.decode(FeedClient.GameHistory.self, from: raw) {
                out[c.gameID] = h.releases.map { $0.reassigned(to: c.gameID).shownFor(game: game(c.gameID)?.name) }
                gameIssues[c.gameID] = h.issues
                gameTips[c.gameID] = h.tips
                gameLaunches[c.gameID] = h.contentLaunches
                markPastAsRead(out[c.gameID] ?? [])
            }
        }
        gameReleases = out
    }

    /// Fetches the full history of these library games (all of them when nil), skipping any whose
    /// index entry hasn't changed since the last fetch.
    func refreshHistories(_ gameIDs: [String]? = nil, reuseRecentIndex: Bool = false) async {
        let index: FeedClient.Index
        if let reused = indexGate.reusable(force: !reuseRecentIndex) {
            index = reused
        } else {
            guard let (fetched, rawIndex) = try? await FeedClient.fetchIndexOffMain(base: FeedClient.baseURL) else { return }
            try? rawIndex.write(to: FeedClient.indexCacheURL, options: .atomic)
            indexGate.record(fetched)
            index = fetched
        }
        if feedIndexGames != index.games { feedIndexGames = index.games }
        let ids = gameIDs ?? data.collection.map(\.gameID)
        for gameID in ids {
            let igdb = game(gameID)?.igdbID
            guard let entry = index.games.first(where: { $0.id == gameID }) ?? index.games.first(where: { igdb != nil && $0.igdbId == igdb }) else { continue }
            let stamp = entry.updatedAt.map { String($0.timeIntervalSince1970) } ?? ""
            if gameReleases[gameID] != nil, historyStamps[gameID] == stamp { continue }
            guard let (history, raw) = try? await FeedClient.fetchHistoryOffMain(entry.id, base: FeedClient.baseURL) else { continue }
            try? raw.write(to: FeedClient.historyCacheURL(gameID), options: .atomic)
            let fresh = history.releases.map { $0.reassigned(to: gameID).shownFor(game: game(gameID)?.name) }
            // A history seen for the first time is the past, not news: anything that went live
            // more than 72 hours ago is read and never alerts (docs/api.md).
            markPastAsRead(fresh, backCatalogue: true)
            historyStamps[gameID] = stamp
            gameReleases[gameID] = fresh
            gameIssues[gameID] = history.issues
            gameTips[gameID] = history.tips
            gameLaunches[gameID] = history.contentLaunches
        }
        alertAddressedIssues()
        notifyNewlyOnPS5()
    }
}

extension AppModel {
    /// Whether the feed follows this game's patch notes at all (it is in index.json). A game outside the tracked set has no
    /// history to wait for, so its page must not say "No updates yet". Until an index has been seen the answer is yes, so the
    /// app never claims a game is untracked on a guess.
    func feedTracksGame(_ gameID: String) -> Bool {
        if qaUntracked { return false }
        let igdb = game(gameID)?.igdbID
        let entry = feedIndexGames?.first { $0.id == gameID || (igdb != nil && $0.igdbId == igdb) }
        // bug-221: PC rows are served but PS5 updates cannot be read, so "No PS5 updates found yet" would claim a look that found nothing.
        if ps5UpdatesUnreadable(gameID, entry: entry) { return false }
        // A game the feed has no patch source for (Astro Bot) is listed with an empty history: that history is not a check, so
        // it reads as untracked, never "No updates yet. Checked…" (copy-untracked-no-updates-yet). A served release still wins.
        if entry?.patchSource == false { return !(gameReleases[gameID] ?? []).isEmpty }
        // Any history the feed has served for this game settles it, whatever a cached index says: a game the feed added today
        // can be missing from an index cached yesterday.
        if gameReleases[gameID] != nil { return true }
        guard feedIndexGames != nil else { return true }
        return entry != nil
    }

    /// bug-150: no update source Playscribe can read: a game the player added by hand (bug-148), or a feed game with
    /// `patchSource: false` and nothing served (the Call of Duty games, UFC 6, Roblox). Both say the plain fact, "can’t get",
    /// never "isn’t tracking … yet", which reads as a promise.
    func hasNoPatchSource(_ gameID: String) -> Bool {
        if game(gameID)?.isAddedByYou == true { return true }
        if qaNoSource { return true }
        let igdb = game(gameID)?.igdbID
        let entry = feedIndexGames?.first { $0.id == gameID || (igdb != nil && $0.igdbId == igdb) }
        if ps5UpdatesUnreadable(gameID, entry: entry) { return true }
        guard (gameReleases[gameID] ?? []).isEmpty else { return false }
        return entry?.patchSource == false && (entry?.releaseCount ?? 0) == 0
    }

    /// bug-221: the feed flags the game (`ps5Unreadable`) and serves no PS5 row for it. The flag goes by itself the day a PS5 row is live.
    func ps5UpdatesUnreadable(_ gameID: String, entry: FeedClient.Index.Game?) -> Bool {
        let flagged = entry?.ps5Unreadable == true || qaPS5Unreadable.contains(gameID)
        return flagged && ps5Releases(gameID).isEmpty
    }

    /// bug-169: the feed knows this game's PS5 versions but can never read their notes, so its pages say so plainly, never "yet".
    /// bug-178: a game with no notes source (patchSource false) whose PS5 updates the press reports (Astro Bot, GT7, Genshin) is the
    /// same case: its rows show, and their notes can never be read.
    func notesUnreadable(_ gameID: String) -> Bool {
        if qaNotesUnreadable.contains(gameID) { return true }
        let igdb = game(gameID)?.igdbID
        guard let entry = feedIndexGames?.first(where: { $0.id == gameID || (igdb != nil && $0.igdbId == igdb) }) else { return false }
        return entry.notesReadable == false || (entry.patchSource == false && !(gameReleases[gameID] ?? []).isEmpty)
    }

    /// s-notes-link-row-in-app: the game's own news page when the feed gives one (no notes on its newest PS5 update).
    func notesLink(_ gameID: String) -> URL? {
        if let q = qaNotesLink[gameID] { return q }
        let igdb = game(gameID)?.igdbID
        return feedIndexGames?.first { $0.id == gameID || (igdb != nil && $0.igdbId == igdb) }?.notesLink
    }

    /// bug-165: a game in a search or the Library that Playscribe can't get PS5 updates for (no patch source, nothing served).
    /// Same rule as hasNoPatchSource, for a catalogue game that may not be in the Library yet.
    /// It matches the index by the game's own igdb id: a search result is not in the catalogue yet, so `game(id)` finds nothing and
    /// an id-only match missed Call of Duty: Modern Warfare 4's index entry (honestfix still at 54a3e49 read "Released 23 Oct 2026").
    func cantGetUpdates(_ game: CatalogGame) -> Bool {
        if hasNoPatchSource(game.id) { return true }
        guard game.isAddedByYou != true, let igdb = game.igdbID, let entry = feedIndexGames?.first(where: { $0.igdbId == igdb }) else { return false }
        // mf-07: the flag counts here too (God of War Ragnarök was warned on its tile and not in search), and a game whose feed serves
        // releases is not one we can't get (Astro Bot was warned in search and showed its updates once added).
        if ps5UpdatesUnreadable(game.id, entry: entry) { return true }
        guard (gameReleases[game.id] ?? []).isEmpty else { return false }
        return entry.patchSource == false && (entry.releaseCount ?? 0) == 0
    }

    /// Honest-miss state 3: the feed says one of this game's sources could not be read last time, so what shows may be behind.
    func feedUnreachable(_ gameID: String) -> FeedClient.Unreachable? {
        if let q = qaUnreachable[gameID] { return q }
        let igdb = game(gameID)?.igdbID
        return feedIndexGames?.first { $0.id == gameID || (igdb != nil && $0.igdbId == igdb) }?.unreachable
    }

    /// The one time line a screen shows for this game (spec precedence: unreachable first, then Checked).
    func timeLine(_ gameID: String, now: Date = .now) -> String {
        if let u = feedUnreachable(gameID) { return HonestMiss.unreachableLine(since: u.since) }
        return Self.checkedSentence(lastChecked, now: now)
    }
    func timeLineSpoken(_ gameID: String, now: Date = .now) -> String {
        if let u = feedUnreachable(gameID) { return HonestMiss.unreachableLine(since: u.since, spoken: true) }
        return Self.checkedSentenceSpoken(lastChecked, now: now)
    }

    /// The name to show for a game: the catalogue's, else the feed index's (a game the app does not know, such as one the
    /// feed onboarded, still has a name there), else empty. Never a blank title with only the update name ("Patch 5.01").
    func gameDisplayName(_ gameID: String) -> String {
        if let name = game(gameID)?.name, !name.isEmpty { return name }
        return feedIndexGames?.first { $0.id == gameID }?.name ?? ""
    }
}

extension AppModel {
    /// A release first seen more than 72 hours after it went live is the past: read, no alert.
    /// `force`: after a reset, everything is newly seen.
    /// `backCatalogue`: a game's history seen for the first time (just added, or a cold cache). A patch that is
    /// itself older than 72 hours is the past for this player even when the feed's alert date is recent (a
    /// consoles-later port folds years of patches under the console launch date), so it never counts as news.
    /// `justAdded`: the games were added to the Library this moment, so nothing in `releases` was ever theirs to read. "Known"
    /// only means the app saw the release before (the first run marks every On PS5 release in the bundle and latest.json known,
    /// without reading it), so it must not keep an old update unread here: Dawnwalker's 22 Oct update stayed "New update" when
    /// added on 12 Dec, with a badge of 1 (bug-138), while index games, whose histories load after the add, came in read.
    func markPastAsRead(_ releases: [Release], force: Bool = false, backCatalogue: Bool = false, justAdded: Bool = false) {
        let cutoff = Date.now.addingTimeInterval(-72 * 3600)
        var known = data.knownOnPS5 ?? []
        // Recent ones stay unknown so notifyNewlyOnPS5 can alert for them.
        for r in releases where (force || justAdded || !known.contains(r.id)) && (r.alertDate < cutoff || (backCatalogue && r.ps5Date < cutoff)) {
            known.insert(r.id)
            if data.read[r.id] == nil { data.read[r.id] = .now }
        }
        // A game seen for the first time shows at most its latest update as unread: a few patches inside the 72 hours are
        // still its back catalogue, not news (Terry, 12 Nov). The older ones are read and never alert.
        if backCatalogue {
            let recent = releases.filter { $0.ps5State == .onPS5 && data.read[$0.id] == nil && (justAdded || !known.contains($0.id)) }
            for (_, group) in Dictionary(grouping: recent, by: \.gameID) {
                for r in group.sorted(by: { $0.ps5Date > $1.ps5Date }).dropFirst() {
                    known.insert(r.id)
                    data.read[r.id] = .now
                }
            }
        }
        if data.knownOnPS5 != known { data.knownOnPS5 = known }   // see notifyNewlyOnPS5
    }
}

extension Release {
    /// N-3: news only when both the alert date and the patch itself are inside the last 72 hours. A patch older than that is
    /// the past even under a recent alert date (a port's folded history).
    func isAlertWorthy(now: Date = .now) -> Bool {
        let cutoff = now.addingTimeInterval(-72 * 3600)
        return alertDate > cutoff && ps5Date > cutoff
    }

    /// Feed releases carry the feed's game id; a game added from the catalogue has its own.
    func reassigned(to gameID: String) -> Release { var r = self; r.gameID = gameID; return r }

    /// bug-156 item 21: a title that repeats the game's name before a colon or dash ("Apex Legends: Latest Update - 14 Dec 2026")
    /// is shown without it, since every place that shows an update already names its game; at AX5 the repeat was all that fit.
    /// The separator is required, so a name that only starts the same ("Hades II" under Hades) is kept. Same rule as the relay's
    /// alert label (backend/src/push/notify.ts updateLabel).
    static func nameWithoutGame(_ name: String, game: String?) -> String {
        guard let game, !game.isEmpty, name.count > game.count,
              name.lowercased().hasPrefix(game.lowercased()) else { return name }
        let rest = name.dropFirst(game.count)
        guard let sep = rest.first(where: { !$0.isWhitespace }), ":-–—|".contains(sep) else { return name }
        let trimmed = rest.drop { $0.isWhitespace || ":-–—|".contains($0) }
        // Iris: never strip when nothing, or only a version number, would be left; capitalise what remains.
        guard trimmed.contains(where: \.isLetter), !trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == "v" || $0 == "V" || $0.isWhitespace })
        else { return name }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    func shownFor(game: String?) -> Release {
        var r = self; r.displayName = Self.nameWithoutGame(displayName, game: game); return r
    }
}
