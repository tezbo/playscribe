import Foundation
import Testing
@testable import Playscribe

/// The 0.5.0 feed contract (handoff/0.5.0-feed-contract.md, docs/api.md) against what the app
/// decodes. Samples are the contract's own examples plus the extra fields the feed adds; the feed's
/// dates carry fractional seconds. Every field is additive: a missing key is absent, never an error.
@MainActor
struct FeedContractTests {
    let decoder = JSONCoding.decoder

    @Test("alert.from is decoded and drives the 72 hour guard")
    func alertFrom() throws {
        let json = #"{ "style": "standard", "from": "2026-11-03T20:00:00.000Z" }"#
        let alert = try decoder.decode(PlatformRelease.Alert.self, from: Data(json.utf8))
        #expect(alert.style == "standard")
        #expect(alert.from == ISO8601DateFormatter().date(from: "2026-11-03T20:00:00Z"))
        let old = try decoder.decode(PlatformRelease.Alert.self, from: Data(#"{ "style": "standard" }"#.utf8))
        #expect(old.from == nil)
    }

    @Test("Note lines carry pcOnly and category; missing keys mean absent")
    func noteLines() throws {
        let json = #"{ "text": "Steam Deck: fixed stutter", "platforms": ["pc"], "ps5ProOnly": false, "pcOnly": true, "category": "fixed" }"#
        let item = try decoder.decode(NoteItem.self, from: Data(json.utf8))
        #expect(item.pcOnly && item.category == "fixed" && item.isPCOnly)
        let bare = try decoder.decode(NoteItem.self, from: Data(#"{ "text": "Fixed a door" }"#.utf8))
        #expect(!bare.pcOnly && bare.category == nil)
    }

    @Test("Known issues decode with a stable id and an addressedAt with fractional seconds")
    func issues() throws {
        let json = #"[{ "id": "3f9a1c0b7d2e", "text": "Saves may fail to load after fast travel", "status": "addressed", "firstReleaseId": "g@1.0", "addressedBy": "g@1.1", "addressedAt": "2026-10-10T00:00:00.000Z" }, { "id": "a1", "text": "Open one", "status": "open" }]"#
        let list = try decoder.decode([KnownIssue].self, from: Data(json.utf8))
        #expect(list.count == 2 && list[0].isAddressed && list[0].addressedAt != nil)
        #expect(!list[1].isAddressed && list[1].addressedBy == nil)
    }

    @Test("News is { items: [...] } with headline, date and url; a bad item is skipped, not fatal")
    func news() throws {
        let item = #"{ "title": "Dawnwalker roadmap", "date": "2026-11-01T10:00:00.000Z", "url": "https://store.steampowered.com/news/app/3751260/view/1" }"#
        let one = try decoder.decode(NewsItem.self, from: Data(item.utf8))
        #expect(one.title == "Dawnwalker roadmap" && one.date != nil)
        let undated = try decoder.decode(NewsItem.self, from: Data(#"{ "title": "No date", "url": "https://example.com/a" }"#.utf8))
        #expect(undated.date == nil)
    }

    @Test("News tab: newest first, no game takes the page, the same story once per game, Reported vs Official")
    @MainActor func newsMerge() throws {
        func item(_ title: String, _ day: Int, _ v: String? = nil) -> NewsItem {
            NewsItem(title: title, date: Date(timeIntervalSince1970: Double(day) * 86400), url: URL(string: "https://example.com/\(title.hashValue)-\(day)")!, verification: v)
        }
        let ac = (1...8).map { item("Assassin's Creed story \($0)", 100 + $0) }
        let other = [item("Control Resonant patch", 50, "reported"), item("Control  resonant PATCH!", 49, "reported")]
        let merged = NewsView.merge([("ac", ac), ("control", other)])
        #expect(merged.filter { $0.game == "ac" }.count == NewsView.perGameCap)
        #expect(merged.filter { $0.game == "control" }.count == 1, "a repeated headline is listed once")
        #expect(merged.first?.game == "ac" && merged.last?.game == "control")
        #expect(merged.last?.item.tagText == "Reported" && merged.first?.item.tagText == "Official")
    }

    @Test("Similar games decode with an optional cover id")
    func similar() throws {
        let json = #"[{ "igdbId": 1020, "name": "Grand Theft Auto V", "coverId": "co2lbd" }, { "igdbId": 7, "name": "No cover" }]"#
        let list = try decoder.decode([GameBasics.Similar].self, from: Data(json.utf8))
        #expect(list.count == 2 && list[0].coverId == "co2lbd" && list[1].coverId == nil)
    }

    @Test("Digest is optional and tolerates missing counts")
    func digest() throws {
        let full = try decoder.decode(Release.Digest.self, from: Data(#"{ "new": 3, "fixed": 5, "balance": 1, "other": 0, "ps5": 9, "topNew": ["A", "B"] }"#.utf8))
        #expect(full.new == 3 && full.fixed == 5 && full.topNew == ["A", "B"])
        let partial = try decoder.decode(Release.Digest.self, from: Data(#"{ "new": 2 }"#.utf8))
        #expect(partial.new == 2 && partial.fixed == 0 && partial.topNew == nil)
    }

    @Test("An external link says where it goes, from its host")
    func linkHost() {
        let steam = URL(string: "https://store.steampowered.com/news/app/3751260/view/1")!
        let community = URL(string: "https://steamcommunity.com/games/1/announcements/detail/2")!
        let studio = URL(string: "https://www.ubisoft.com/en-us/game/assassins-creed/news")!
        #expect(LinkHost.label("Read full notes", steam) == "Read full notes on Steam")
        #expect(LinkHost.label("Read full notes", community) == "Read full notes on Steam")
        #expect(LinkHost.label("All patch notes", studio) == "All patch notes on Ubisoft")
        #expect(LinkHost.label("PS5 update page", URL(string: "https://www.playstation.com/en-gb/games/x")!) == "PS5 update page on PlayStation")
        // Known studio hosts map to brands; an unknown host never shows as a raw domain word.
        #expect(LinkHost.label("All patch notes", URL(string: "https://www.remedygames.com/news")!) == "All patch notes on Remedy")
        // bug-126 (Iris and Ezra, 9 Dec): Steam is named as the PC port's news unless one of the game's PS5 updates links a Steam post.
        #expect(LinkHost.patchNotesLabel(steam, steamHasPS5Notes: false) == "PC patch notes on Steam")
        #expect(LinkHost.patchNotesLabel(community, steamHasPS5Notes: false) == "PC patch notes on Steam")
        #expect(LinkHost.patchNotesLabel(steam, steamHasPS5Notes: true) == "All patch notes on Steam")
        #expect(LinkHost.patchNotesLabel(studio, steamHasPS5Notes: false) == "All patch notes on Ubisoft")
        #expect(LinkHost.patchNotesLabel(studio, steamHasPS5Notes: true) == "All patch notes on Ubisoft")
        #expect(LinkHost.label("All patch notes", URL(string: "https://deepsilver.com/x")!) == "All patch notes on Deep Silver")
        #expect(LinkHost.label("All patch notes", URL(string: "https://www.gamesci.cn/x")!) == "All patch notes on Game Science")
        #expect(LinkHost.label("All patch notes", URL(string: "https://www.example.co.uk/a")!) == "All patch notes on the developer’s site")
        #expect(LinkHost.label("Read", URL(string: "mailto:x")!) == "Read")
    }

    @Test("bug-126: both game-page link rows (inline and Tabletop's sheet) label patch notes with the Steam rule")
    func patchNotesRowsUseSteamRule() throws {
        let src = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Playscribe/UI/GameBookParts.swift"), encoding: .utf8)
        #expect(!src.contains("LinkHost.label(\"All patch notes\""))
        #expect(src.components(separatedBy: "LinkHost.patchNotesLabel(").count - 1 == 2)
    }

    @Test("R-2: a PS4 patch decodes with ps4 and is labelled 'PS4 update', never with a version")
    func ps4Release() throws {
        func release(_ extra: String) -> String {
            #"{ "id": "r1", "gameId": "g", "displayName": "Patch 1.2", "kind": "patch", "announcedAt": "2021-03-04T10:00:00.000Z" \#(extra) }"#
        }
        let ps4 = try decoder.decode(Release.self, from: Data(release(#", "ps4": true"#).utf8))
        #expect(ps4.ps4 == true && ps4.ps4Label == "PS4 update" && ps4.ps5Version == nil)
        let plain = try decoder.decode(Release.self, from: Data(release("").utf8))
        #expect(plain.ps4 == nil && plain.ps4Label == nil)
        let off = try decoder.decode(Release.self, from: Data(release(#", "ps4": false"#).utf8))
        #expect(off.ps4Label == nil)
    }

    @Test("R-2: a press-reported PS4 patch shows (read, no alert); bug-178: a press-only PS5 release shows too, never unread")
    func ps4ReportedShows() throws {
        func release(_ id: String, _ extra: String) throws -> Release {
            let json = #"{ "id": "\#(id)", "gameId": "zz-ps4-test", "displayName": "Patch", "kind": "patch", "announcedAt": "2019-05-01T10:00:00.000Z", "platforms": [{ "platform": "ps5", "status": "live", "verification": "reported", "liveAt": { "value": "2019-05-01T10:00:00.000Z", "verification": "reported", "sourceId": "pushsquare", "checkedAt": "2026-11-06T00:00:00.000Z" } }] \#(extra) }"#
            return try decoder.decode(Release.self, from: Data(json.utf8))
        }
        let ps4 = try release("a", #", "ps4": true"#), plain = try release("b", "")
        #expect(ps4.ps5State == .reported && plain.ps5State == .reported)
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "ps4rep-\(UUID().uuidString).json"))
        m.data.simulated = [ps4, plain]
        #expect(m.releases("zz-ps4-test").map(\.id).sorted() == ["a", "b"])
        #expect(m.isUnread(ps4) == false)
        #expect(m.isUnread(plain) == false)
    }

    @Test("Upcoming shards decode every precision, ignore richer fields, and keep tbd undated")
    func upcoming() throws {
        let json = """
        { "games": {
          "12345": { "igdbId": 12345, "name": "Example Game", "date": "2027-03-05", "datePrecision": "day", "status": "dated", "coverId": "co1abc",
                     "summary": "A short summary", "genres": ["RPG"], "trailerId": "abc", "hypes": 12,
                     "move": { "kind": "delayed", "previousDate": "2027-01-01", "previousPrecision": "day", "movedAt": "2026-11-01T00:00:00.000Z" } },
          "2": { "igdbId": 2, "name": "Vague", "date": "2027-12-31", "datePrecision": "year", "status": "announced" },
          "3": { "igdbId": 3, "name": "Undated", "datePrecision": "tbd", "status": "announced" }
        } }
        """
        let shard = try JSONDecoder().decode(UpcomingStore.Shard.self, from: Data(json.utf8))
        #expect(shard.games.count == 3)
        #expect(shard.games["2"]?.datePrecision == "year")
        #expect(shard.games["3"]?.date == nil)
    }

    /// UX share: a game the app does not know still shares under its name, taken from the feed index.
    @Test("gameDisplayName: catalogue name, else the feed index name, else empty")
    func gameDisplayName() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "share-name-\(UUID().uuidString).json"))
        m.feedIndexGames = nil
        #expect(m.gameDisplayName("witcher-3") == "")
        let idx = try decoder.decode(FeedClient.Index.self, from: Data(#"{ "updatedAt": "2026-11-08T00:00:00.000Z", "games": [ { "id": "witcher-3", "igdbId": 1942, "name": "The Witcher 3: Wild Hunt" } ] }"#.utf8))
        m.feedIndexGames = idx.games
        #expect(m.gameDisplayName("witcher-3") == "The Witcher 3: Wild Hunt")
        #expect(m.gameDisplayName("not-in-the-feed") == "")
    }

    /// GR-1: a game the feed does not follow never says "No updates yet"; with no index seen yet it is treated as followed.
    @Test("feedTracksGame: unknown until an index is seen, then by feed id or IGDB id")
    func feedTracksGame() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tracked-\(UUID().uuidString).json"))
        m.feedIndexGames = nil
        #expect(m.feedTracksGame("anything"))
        let idx = try decoder.decode(FeedClient.Index.self, from: Data(#"{ "updatedAt": "2026-11-08T00:00:00.000Z", "games": [ { "id": "ninja-gaiden-4", "igdbId": 329130 } ] }"#.utf8))
        m.feedIndexGames = idx.games
        #expect(m.feedTracksGame("ninja-gaiden-4"))
        #expect(!m.feedTracksGame("not-in-the-feed"))
        // The IGDB branch: a catalogue game with a different local id, matched through its IGDB id.
        m.data.customGames.append(CatalogGame(id: "local-ng4", name: "Ninja Gaiden 4", platforms: [.ps5], igdbID: 329130, coverage: .none))
        #expect(m.feedTracksGame("local-ng4"))
        m.data.customGames.append(CatalogGame(id: "local-other", name: "Other", platforms: [.ps5], igdbID: 1, coverage: .none))
        #expect(!m.feedTracksGame("local-other"))
        // A history the feed has served wins over a stale index that does not list the game yet.
        m.gameReleases["local-other"] = []
        #expect(m.feedTracksGame("local-other"))
    }

    /// copy-untracked-no-updates-yet (Terry's Astro Bot, beta 3): the index lists a game with no patch source for its basics, and
    /// serves it an empty history, but nothing fetches its patches. `patchSource: false` makes it untracked, whatever the empty
    /// history says, so its page never reads "No updates yet. Checked…". A served release still wins.
    @Test("feedTracksGame: a game the index marks patchSource false is untracked")
    func noPatchSourceIsUntracked() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "nosource-\(UUID().uuidString).json"))
        let idx = try decoder.decode(FeedClient.Index.self, from: Data(#"{ "updatedAt": "2026-11-22T00:00:00.000Z", "games": [ { "id": "astro-bot", "igdbId": 303811, "patchSource": false }, { "id": "ninja-gaiden-4", "igdbId": 329130 } ] }"#.utf8))
        m.feedIndexGames = idx.games
        m.gameReleases["astro-bot"] = []
        #expect(!m.feedTracksGame("astro-bot"))
        #expect(m.feedTracksGame("ninja-gaiden-4"))
    }

    /// bug-150: a sourceless game (the Call of Duty games, UFC 6, Roblox) says the plain fact, "can’t get", like a game added by
    /// hand; a tracked game with nothing found (Resident Evil 4) and a game the index doesn't list at all keep their own lines.
    @Test("hasNoPatchSource: patchSource false with nothing served reads as can't get")
    func sourcelessSaysCantGet() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "nosource150-\(UUID().uuidString).json"))
        let idx = try decoder.decode(FeedClient.Index.self, from: Data(#"{ "updatedAt": "2026-12-16T00:00:00.000Z", "games": [ { "id": "cod-mw4", "igdbId": 403310, "patchSource": false }, { "id": "re4", "igdbId": 1 } ] }"#.utf8))
        m.feedIndexGames = idx.games
        m.gameReleases["cod-mw4"] = []
        m.gameReleases["re4"] = []
        #expect(m.hasNoPatchSource("cod-mw4"))
        #expect(!m.hasNoPatchSource("re4"), "a game with a source and nothing found says No PS5 updates found yet")
        #expect(!m.hasNoPatchSource("not-in-index"), "outside the index keeps isn't tracking")
        #expect(!m.needsSourceSearch(CatalogGame(id: "cod-mw4", name: "Call of Duty: Modern Warfare 4", platforms: [.ps5], igdbID: 403310, coverage: .none)),
                "a sourceless game never shows Looking for PS5 updates")
        #expect(DeckCard.noReleaseLine(tracked: false, addedByYou: m.hasNoPatchSource("cod-mw4")) == "Playscribe can’t get PS5 updates for this game, so none show here")
    }
}

/// bug-156 item 21: an update title that repeats its game's name is shown without it (Iris's three guards).
struct TitleWithoutGameNameTests {
    @Test("A title that repeats the game name before a colon or dash drops it")
    func dropsRepeat() {
        #expect(Release.nameWithoutGame("Apex Legends: Latest Update - 14 Dec 2026", game: "Apex Legends") == "Latest Update - 14 Dec 2026")
        #expect(Release.nameWithoutGame("apex legends - season 27 patch", game: "Apex Legends") == "Season 27 patch", "first letter capitalised")
        #expect(Release.nameWithoutGame("EA SPORTS FC 27 – Title Update 3", game: "EA Sports FC 27") == "Title Update 3")
    }

    @Test("Kept: no separator, nothing or only a version left, or no game")
    func keeps() {
        #expect(Release.nameWithoutGame("Hades II Patch 3", game: "Hades") == "Hades II Patch 3")
        #expect(Release.nameWithoutGame("Hades II: Patch 3", game: "Hades") == "Hades II: Patch 3", "a longer name that starts the same is kept")
        #expect(Release.nameWithoutGame("Apex Legends", game: "Apex Legends") == "Apex Legends")
        #expect(Release.nameWithoutGame("Apex Legends: 1.21", game: "Apex Legends") == "Apex Legends: 1.21")
        #expect(Release.nameWithoutGame("Apex Legends - v2.0.1", game: "Apex Legends") == "Apex Legends - v2.0.1")
        #expect(Release.nameWithoutGame("Update 1.3.1", game: "Dawnwalker") == "Update 1.3.1")
        #expect(Release.nameWithoutGame("Apex Legends: Latest", game: nil) == "Apex Legends: Latest")
    }
}

@MainActor
struct UpcomingMoveTests {
    @Test("Upcoming moves read as plain lines (0.5.0)")
    func moveLines() {
        typealias M = UpcomingStore.Move
        #expect(M(kind: "dated").line == "Now dated")
        #expect(M(kind: "earlier").line == "Moved earlier")
        #expect(M(kind: "delayed").line == "Delayed")
        #expect(M(kind: "delayed", previousDate: "2027-03-31", previousPrecision: "month").line == "Delayed from March 2027")
        #expect(M(kind: "delayed", previousDate: "2026-12-31", previousPrecision: "quarter").line == "Delayed from Q4 2026")
        // Day first on a US phone too, as the CI simulator is (bug-274).
        let today = ISO8601DateFormatter().date(from: "2027-01-01T04:00:00Z")!
        #expect(M(kind: "delayed", previousDate: "2027-01-04", previousPrecision: "day").words(now: today) == "Delayed from 4 January")
        #expect(M(kind: "delayed", previousDate: "2026-12-28", previousPrecision: "day").words(now: today) == "Delayed from 28 December")
        #expect(M(kind: "delayed", previousDate: "2028-01-04", previousPrecision: "day").words(now: today) == "Delayed from 4 January 2028", "bug-307")
        #expect(M(kind: "other").line == nil)
    }
}

@MainActor
struct DateMoveAlertTests {
    @Test("A date move alerts only within 72 hours and only for a real kind")
    func freshness() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func move(_ kind: String, hoursAgo: Double) -> UpcomingStore.Move {
            let at = Date(timeIntervalSince1970: now.timeIntervalSince1970 - hoursAgo * 3600)
            return UpcomingStore.Move(kind: kind, movedAt: at.formatted(.iso8601))
        }
        #expect(move("delayed", hoursAgo: 5).isFresh(now: now))
        #expect(move("dated", hoursAgo: 71).isFresh(now: now))
        #expect(!move("delayed", hoursAgo: 80).isFresh(now: now))
        #expect(!move("other", hoursAgo: 1).isFresh(now: now))
        #expect(!UpcomingStore.Move(kind: "delayed").isFresh(now: now))
    }
}

@MainActor
struct ForYouTests {
    @Test("For you lists only followed, fixed issues and says nothing otherwise")
    func lines() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "foryou-\(UUID().uuidString).json"))
        let r = Release(id: "g@1.2", gameID: "g", displayName: "Update 1.2", kind: .patch, kindBasis: .inferred, announcedAt: .now,
                        notes: [], sourceIDs: [], platforms: [])
        #expect(model.forYouLines(for: r).isEmpty)
        model.gameIssues["g"] = [KnownIssue(id: "i1", text: "Crash on load", status: "addressed", addressedBy: "g@1.2"),
                                 KnownIssue(id: "i2", text: "Audio pops", status: "addressed", addressedBy: "g@1.2")]
        #expect(model.forYouLines(for: r).isEmpty)
        model.data.followedIssues = ["i1"]
        #expect(model.forYouLines(for: r) == ["Fixes an issue you follow: Crash on load"])
    }
}
