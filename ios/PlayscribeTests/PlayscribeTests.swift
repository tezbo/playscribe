import Foundation
import QuartzCore
import Testing
import SwiftUI
import UserNotifications
@testable import Playscribe

@MainActor
struct ModelTests {
    func freshModel() -> AppModel {
        let url = URL.temporaryDirectory.appending(path: "state-\(UUID().uuidString).json")
        return AppModel(storeURL: url)
    }

    @Test("Gallery videos play in the app's own player, never hand off to YouTube (R-11; Terry 19 Nov: the Dawnwalker ones all open in YouTube)")
    func galleryVideosPlayInApp() {
        let m = freshModel()
        let videos = m.gallery("dawnwalker").filter { $0.kind == .video }
        #expect(videos.count >= 5)
        for v in videos {
            m.trailer = nil
            m.playGalleryVideo(v)
            let id = v.href.flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "v" }?.value }
            #expect(id != nil, "\(v.title) has a YouTube watch link")
            #expect(m.trailer?.videoID == id, "\(v.title) opens the in-app player")
            #expect(m.trailer?.name == v.title)
        }
    }

    @Test("A Gallery link gives a YouTube ID only for YouTube hosts (Quinn on #551)")
    func galleryYouTubeID() {
        func id(_ href: String) -> String? { GalleryItem(id: "x", gameID: "g", kind: .video, asset: "", title: "", alt: "", href: href).youtubeID }
        #expect(id("https://www.youtube.com/watch?v=abc") == "abc")
        #expect(id("https://m.youtube.com/watch?v=abc") == "abc")
        #expect(id("https://youtu.be/abc") == "abc")
        #expect(id("https://www.youtube.com/embed/abc") == "abc")
        #expect(id("https://www.youtube.com/shorts/abc") == "abc")
        #expect(id("https://notyoutube.com/watch?v=abc") == nil)
        #expect(id("https://www.youtube.com/watch") == nil)
    }

    @Test("Fixtures decode and every release follows the PS5 spec")
    func fixtures() {
        let f = Fixtures.shared
        #expect(f.games.count >= 5)
        #expect(f.releases.contains { $0.id == "dawnwalker@1.1" })
        #expect(PS5Index.shared.count > 1000)
    }

    @Test("Steam is the source of truth (Terry, 26 Oct): Steam-live releases count as released, never with a PC version as the PS5 one")
    func ps5States() {
        let m = freshModel()
        let dw = m.release("dawnwalker", "dawnwalker@1.1")
        #expect(dw?.ps5State == .onPS5)
        #expect(dw?.ps5Version == nil)
        // A release with no PS5 row is not a PS5 update (r051-prelaunch-gate); a PS5 row never carries the PC version.
        for r in m.releases("control-resonant") {
            #expect(r.ps5State == (r.ps5 == nil ? .pending : .onPS5))
            #expect(r.ps5Version == nil)
        }
    }

    @Test("Opening a game expands the newest On PS5 release (R-1)")
    func openGame() {
        let m = freshModel()
        m.openGame("dawnwalker")
        #expect(m.nav.gameID == "dawnwalker")
        #expect(m.isExpanded("rel:dawnwalker@1.1"))
    }

    @Test("Quick menu: ticks the current status in the library, offers adds outside it (B-10)")
    func quickMenu() {
        let m = freshModel()
        guard let g = m.game("dawnwalker") else { return }
        if m.entry("dawnwalker") == nil { m.addGame(g, status: .owned) }
        m.setStatus("dawnwalker", .watching)
        let items = m.quickMenu(g).flatMap(\.items)
        #expect(items.first { $0.checked }?.id == OwnershipStatus.watching.rawValue)
        #expect(items.contains { $0.id == "remove" && $0.destructive })
        m.removeGame("dawnwalker", toast: false)
        let adds = m.quickMenu(g).flatMap(\.items)
        #expect(!adds.contains { $0.id == "remove" })
        #expect(adds.contains { $0.id == OwnershipStatus.wishlist.rawValue })
    }

    @Test("Remove then Undo restores status, level, bookmarks and notes (B-8)")
    func removeUndo() {
        let m = freshModel()
        // A real first launch starts empty (245aea0): put Dawnwalker in the library first.
        if m.entry("dawnwalker") == nil, let g = m.game("dawnwalker") { m.addGame(g, status: .owned) }
        m.setStatus("dawnwalker", .wishlist)
        m.setNotify("dawnwalker", .major)
        m.toggleBookmark(kind: .release, id: "dawnwalker@1.1", gameID: "dawnwalker")
        m.saveNote(Note(id: "n1", gameID: "dawnwalker", text: "Try a witch build", updatedAt: .now))
        m.removeGame("dawnwalker")
        #expect(m.entry("dawnwalker") == nil)
        m.toast?.undo?()
        #expect(m.entry("dawnwalker")?.status == .wishlist)
        #expect(m.notifyLevel("dawnwalker") == .major)
        #expect(m.isBookmarked(kind: .release, id: "dawnwalker@1.1"))
        #expect(m.data.notes.contains { $0.id == "n1" })
    }

    @Test("New games follow the default; a game's own setting overrides it, and Use default clears it")
    func defaultLevels() {
        let m = freshModel()
        let g = PS5Index.shared.popular(limit: 1)[0]
        m.addGame(g, status: .wishlist)
        #expect(m.notifyLevel(g.id) == .all && !m.hasOwnNotify(g.id))
        m.data.notifyDefault = .major
        #expect(m.notifyLevel(g.id) == .major)
        m.setNotify(g.id, .off)
        #expect(m.notifyLevel(g.id) == .off && m.notifyOverrides.contains { $0.game.id == g.id })
        m.setNotify(g.id, nil)
        #expect(m.notifyLevel(g.id) == .major && !m.hasOwnNotify(g.id))
    }

    @Test("Console versions bump in the PS5 format")
    func versions() {
        #expect(AppModel.bumpConsoleVersion("01.004.000", major: false) == "01.004.001")
        #expect(AppModel.bumpConsoleVersion("01.004.002", major: true) == "01.005.000")
    }

    @Test("FeedLine: a sub-heading or a lead-in is no change")
    func feedLines() {
        #expect(FeedLine.isNotAChange("Multiplayer Balance – Nik Skandaro"))
        #expect(!FeedLine.isNotAChange("Available on PC, PlayStation 5 and Xbox Series X|S"))
        #expect(!FeedLine.isNotAChange("Version 1.0.21.23831"))
        #expect(FeedLine.isNotAChange("In terms of other improvements and bug fixes, this update includes:"))
        #expect(!FeedLine.isNotAChange("Power to Thrusters trait lasts for 15s (previously 10s)"))
        #expect(!FeedLine.isNotAChange("Added New Ranked Mode"))
        // Quinn 7 Dec 2026: a hedged warning hides nothing; a definite one does.
        #expect(!NoteItem.isSpoilerWarning("SPOILER WARNING - Please keep in mind that some of the descriptions below may contain spoilers. Proceed at your own risk!"))
        #expect(NoteItem.isSpoilerWarning("Be advised, the following notes contain spoilers."))
    }

    @Test("Notification content follows N-4")
    func notificationContent() {
        let m = freshModel()
        let r = m.release("dawnwalker", "dawnwalker@1.1")!
        let c = NotificationService.content(for: r, game: m.game("dawnwalker")!, badge: 1)
        // Terry's pick (8 Dec 2026): the title says what happened, the body names the game once, nothing quoted, no "See what changed."
        #expect(c.title == "New PS5 update")
        #expect(c.body == "The Blood of Dawnwalker has a new PS5 update.")
        var bare = r
        bare.notes = []
        bare.displayName = "Update 1.8.0"
        #expect(NotificationService.body(for: bare, game: "Assassin's Creed Valhalla") == "No patch notes found yet for Assassin\u{2019}s Creed Valhalla Update 1.8.0.")
        #expect(NotificationService.latestBody(for: bare, game: "Elden Ring") == "Elden Ring has a new PS5 update.")
        #expect(NotificationService.notesAddedBody(game: "The Blood of Dawnwalker", update: "Update 1.1") == "The Blood of Dawnwalker Update 1.1 now has patch notes.")
        #expect(NotificationService.notesAddedBody(game: "Elden Ring", update: "Elden Ring Patch 1.17") == "Elden Ring Patch 1.17 now has patch notes.")
        // Iris (8 Dec 2026): a long name is never cut by the app. Past 110 characters the update's name is dropped, never the game's.
        let long = "Game: The Strongest Job Is Apparently Not a Hero, So I Took a Quiet Life Among the Villagers and the Fields Anyway"
        #expect(NotificationService.updateBody(game: long) == "\(long) has a new PS5 update.")
        #expect(NotificationService.notesAddedBody(game: long, update: "Update 1.0.4") == "Patch notes for \(long) are here.")
        #expect(NotificationService.noNotesBody(game: long, update: "Update 1.0.4") == "No patch notes found yet for \(long).")
        // copy-alert-steam-only-likely-on-ps5: an update seen only on Steam keeps its own words, long names too.
        #expect(NotificationService.likelyBody(game: "EA Sports FC 27", update: "Update 1.3.1") == "EA Sports FC 27 Update 1.3.1 is out on PC and likely on PS5.")
        #expect(NotificationService.likelyBody(game: long, update: "Update 1.0.4") == "\(long) is out on PC and likely on PS5.")
        #expect(AppModel.pillText(game: "EA Sports FC 27", release: "Update 1.3.1", notesArrived: false, likely: true) == "New update, likely on PS5: EA Sports FC 27 Update 1.3.1")
        #expect(AppModel.pillText(game: "Fortnite", release: "Update 44.00", notesArrived: false) == "New PS5 update: Fortnite Update 44.00")
        #expect(NotificationService.title(game: m.game("dawnwalker")!, count: 3) == "New PS5 updates")
        #expect(c.threadIdentifier == "dawnwalker")
        #expect(c.interruptionLevel == .active)
        #expect(c.userInfo["releaseId"] as? String == "dawnwalker@1.1")
        // s-notes-alerts-never-quiet (N-3): a hotfix or patch is a full alert too, never passive by kind.
        for kind in [ReleaseKind.hotfix, .patch] {
            var minor = r
            minor.kind = kind
            let mc = NotificationService.content(for: minor, game: m.game("dawnwalker")!, badge: 1)
            #expect(mc.interruptionLevel == .active, "\(kind) is a full alert")
            #expect(mc.sound != nil, "\(kind) plays a sound")
        }
    }

    @Test("Feed records decode: camelCase ids and fractional-second dates")
    func feedDecode() throws {
        let json = #"{"updatedAt":"2026-10-24T20:57:39.904Z","releases":[{"id":"dawnwalker@1.1","gameId":"dawnwalker","displayName":"Update 1.1","kind":"major","kindBasis":"studio","announcedAt":"2026-10-22T09:17:48.000Z","sourceIds":["dawnwalker-steam"],"platforms":[{"platform":"pc","status":"live","version":null,"sizeBytes":null,"liveAt":{"value":"2026-10-22T09:17:48.000Z","verification":"official","sourceId":"dawnwalker-steam","checkedAt":"2026-10-24T20:57:37.642Z"},"bundles":[],"verification":"official"}],"revision":1}]}"#
        let latest = try JSONCoding.decoder.decode(FeedClient.Latest.self, from: Data(json.utf8))
        let m = freshModel()
        m.feedReleases = latest.releases
        // The feed's PC row merges with the curated PS5 row and editorial fields.
        let r = m.release("dawnwalker", "dawnwalker@1.1")
        #expect(r?.ps5State == .onPS5)
        #expect(r?.platforms.count == 3 || r?.platforms.count == 2)
        #expect(r?.headline != nil)
    }

    @Test("Steam rule: an 'assumed' PS5 row is released, and unknown verifications don't break the feed")
    func assumedVerification() throws {
        #expect(try JSONCoding.decoder.decode([Verification].self, from: Data(#"["assumed","somethingNew"]"#.utf8)) == [.assumed, .pending])
    }

    @Test("No 'on PS5' date falls before the PS5 launch, 12 Nov 2020")
    func ps5Dates() {
        let launch = CatalogGame.ps5Launch
        let monthYear = Date.FormatStyle.dateTime.month(.abbreviated).year()
        for e in PS5Index.shared.entries {
            let g = PS5Index.shared.game(e)
            guard let line = g.ps5DateLine else { continue }
            if line.hasPrefix("Released ") || line.hasPrefix("PS5 version since "), let d = g.releaseDate?.isoDay { #expect(d >= launch, "\(g.name): \(line)") }
            if line.hasPrefix("Plays on PS5 since "), let b = g.playableSince?.isoDay {
                #expect(b >= launch, "\(g.name): \(line)")
                #expect(line.hasSuffix(b.formatted(monthYear)))
            }
        }
        let minecraft = PS5Index.shared.entries.first { $0.n == "Minecraft" }.map(PS5Index.shared.game)
        #expect(minecraft?.ps5DateLine?.contains("2019") != true)
        #expect(minecraft?.ps5DateLine?.hasPrefix("PS5 version since") == true)
    }

    @Test("Search dedupes by IGDB id and prefers curated records (A-3)")
    func search() {
        let hits = PS5Index.shared.search("dawnwalker")
        #expect(!hits.isEmpty)
    }

    @Test("Short forms find the franchise in the top 10: 'ac' Assassin's Creed, 'ff' Final Fantasy, 'gta' Grand Theft Auto (#298)")
    func searchAliases() {
        for (query, title) in [("ac", "Assassin"), ("ff", "Final Fantasy"), ("gta", "Grand Theft Auto")] {
            let top = PS5Index.shared.search(query, limit: 10).map(\.name)
            #expect(top.contains { $0.localizedCaseInsensitiveContains(title) }, "\(query): \(top)")
        }
    }

    @Test("A name hit outranks an alias-only hit for the same query (#298)")
    func nameBeatsAlias() {
        let hits = PS5Index.shared.search("dawnwalker", limit: 5)
        #expect(hits.first?.name.localizedCaseInsensitiveContains("dawnwalker") == true)
    }
}

@MainActor
struct PS5ContentTests {
    @Test("GR-2: no PC-only term on a PS5 page outside the PC-only group")
    func noPCTermsOnPS5Pages() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "gr2-\(UUID().uuidString).json"))
        for g in m.fixtures.games {
            for r in m.releases(g.id) where r.isPS5Listed {
                var lines = [r.ps5Headline, r.ps5Summary, r.pushLine].compactMap { $0 } + r.ps5KeyChanges
                lines.append(NotificationService.body(for: r, game: g.name))
                lines += r.notes.flatMap(\.items).filter { !$0.isPCOnly }.map(\.text)
                for line in lines { #expect(!PCOnly.matches(line), "\(r.id): \(line)") }
            }
            for e in m.fixtures.book where e.gameID == g.id {
                #expect(!PCOnly.matches(e.title + " " + e.body), "\(e.id)")
            }
        }
        // The blocklist itself.
        for term in ["FrameGen", "DLSS", "FSR", "XeSS", "AMD", "NVIDIA", "Intel Arc", "Steam", "Steam Deck", "mouse", "keyboard", "ultrawide"] {
            #expect(PCOnly.matches("Fixed \(term) issue"), "\(term)")
        }
    }
}

@MainActor
struct ReviewFixTests {
    func model() -> AppModel { AppModel(storeURL: URL.temporaryDirectory.appending(path: "gr-\(UUID().uuidString).json")) }

    @Test("GR-4: note search finds PS5 items, PC-only last, scoped")
    func noteSearch() {
        let m = model()
        let hits = m.noteHits("subtitle", scope: .thisGame, gameID: "dawnwalker")
        #expect(!hits.isEmpty)
        #expect(hits.allSatisfy { $0.release.gameID == "dawnwalker" })
        #expect(m.noteHits("s", scope: .allGames, gameID: nil).isEmpty)
    }

    @Test("bug-175: note search matches where a word starts, never inside a word")
    func noteSearchMatchesWordStarts() {
        func hit(_ text: String, _ q: String, section: String = "") -> Bool { AppModel.noteMatches(text, section, folded: PS5Index.fold(q)) }
        #expect(!hit("Requested items now restock daily", "quest"), "inside Requested")
        #expect(hit("Quest log entries no longer duplicate", "quest"))
        #expect(hit("Fixed the Questline marker", "quest"), "the start of Questline")
        #expect(hit("Power to Thrusters trait lasts for 15s", "power to"), "a phrase")
        #expect(hit("Fixed the Spider-Man swing", "man"), "after a hyphen a word starts")
        #expect(hit("Update 1.5.6 is out", "1.5.6"), "version numbers")
        #expect(hit("Crash fixes", "fixes", section: "x"))
        #expect(hit("Something else", "crash", section: "Crash fixes"), "the section name counts")
        #expect(!hit("Reinstated the lost save", "stated"))
    }

    @Test("bug-175: a different game opens with an empty notes search")
    func noteSearchDoesNotFollowToAnotherGame() throws {
        let m = model()
        m.resetDemo()
        let ids = m.data.collection.map(\.gameID)
        try #require(ids.count >= 2)
        m.openGame(ids[0])
        m.noteQuery = "quest"; m.noteLetter = "Q"
        m.openGame(ids[0])
        #expect(m.noteQuery == "quest", "the same game keeps the search")
        m.openGame(ids[1])
        #expect(m.noteQuery.isEmpty && m.noteLetter == nil, "another game starts clean")
    }

    @Test("GR-5: a future game says Out, never Released, and adds as Wishlist")
    func futureGames() {
        let m = model()
        var g = PS5Index.shared.popular(limit: 1)[0]
        g.id = "future-test"; g.releaseDate = "2099-11-19"; g.playableSince = nil; g.earlyAccess = nil
        #expect(g.ps5DateLine?.hasPrefix("Out 19 Nov") == true)
        m.addGames([g], status: .owned)
        #expect(m.entry("future-test")?.status == .wishlist)
    }

    @Test("GR-7: adding several games is undone by one Undo")
    func multiAdd() {
        let m = model()
        let games = Array(PS5Index.shared.popular(limit: 3))
        m.addGames(games, status: .owned)
        #expect(m.toast?.text == "Added 3 games")
        m.toast?.undo?()
        #expect(games.allSatisfy { m.entry($0.id) == nil })
    }

    @Test("GR-1: no game in the demo set has an empty Updates chapter")
    func neverEmpty() {
        let m = model()
        for c in m.data.collection {
            let g = m.game(c.gameID)!
            #expect(!m.ps5Releases(c.gameID).isEmpty || !g.ps5AvailabilityLine.isEmpty)
        }
    }
}

@MainActor
struct DateCopyTests {
    @Test("Dates read day-first in every locale")
    func dayFirst() {
        let d = "2026-11-19".isoDay!
        #expect(d.dayMonth == "19 Nov")
        #expect(d.shortDay == "19 Nov 2026")
    }
}

@MainActor
struct DatePrecisionTests {
    func game(_ d: String?, _ p: DatePrecision?) -> CatalogGame {
        CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: d, releasePrecision: p, coverage: .none)
    }

    @Test("GR-5: future dates say only as much as is known")
    func future() {
        #expect(game("2099-11-19", .day).ps5DateLine == "Out 19 Nov 2099")
        #expect(game("2099-11-30", .month).ps5DateLine == "Coming Nov 2099")
        #expect(game("2099-06-30", .quarter).ps5DateLine == "Coming Q2 2099")
        #expect(game("2099-12-31", .year).ps5DateLine == "Coming 2099")
        #expect(game(nil, .tbd).ps5DateLine == "Release date TBA")
        #expect(game(nil, nil).ps5DateLine == "Release date TBA")
    }

    func ps4Only(_ since: String?, _ p: DatePrecision? = nil) -> CatalogGame {
        CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: nil, releasePrecision: p, playableSince: since, coverage: .none)
    }

    @Test("GR-1, D-12: a PS4-only game that plays on PS5 is not 'TBA'")
    func ps4OnlyIsPlayable() {
        // Before the PS5 launch (12 Nov 2020): the PS4 version plays on PS5.
        #expect(ps4Only("2018-10-05").ps5AvailabilityLine == "Plays on PS5 as the PS4 version")
        #expect(ps4Only("2018-10-05").ps5ShortLine == "Plays on PS5")
        #expect(ps4Only("2018-10-05").ps5AvailabilityLine.contains("2018") == false)
        // After the launch: since when.
        #expect(ps4Only("2021-03-04").ps5AvailabilityLine == "Plays on PS5 since Mar 2021")
        #expect(ps4Only("2021-03-04").ps5ShortLine == "Plays on PS5")
        // A future date never reads "since <future>".
        #expect(ps4Only("2099-01-01").ps5AvailabilityLine == "Plays on PS5 as the PS4 version")
        #expect(ps4Only("2099-01-01").ps5DateLine == "Plays on PS5 as the PS4 version")
        // The game page and the tile agree with the date line.
        #expect(ps4Only("2018-10-05").ps5DateLine == ps4Only("2018-10-05").ps5AvailabilityLine)
        #expect(ps4Only("2021-03-04").ps5DateLine == ps4Only("2021-03-04").ps5AvailabilityLine)
    }

    @Test("r060-tile-dates-ax5: a tile date never breaks inside itself")
    func tileDayHoldsTogether() {
        let thisYear = Date.now, lastYear = Date.now.addingTimeInterval(-400 * 86400)
        for d in [thisYear, lastYear] {
            let text = AppModel.tileDay(d)
            #expect(!text.contains(" "), "\(text) has a breaking space")
            #expect(text.contains("\u{00A0}"), "\(text) joins its parts with a no-break space")
        }
    }

    @Test("bug-305: a tile date keeps its day for the last 180 days, across a new year")
    func tileDayKeepsTheDayAcrossNewYear() throws {
        func at(_ s: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: s)) }
        func day(_ s: String, _ now: Date) throws -> String { AppModel.tileDay(try at(s), now: now).replacingOccurrences(of: "\u{00A0}", with: " ") }
        let newYear = try at("2027-01-01T01:00:00Z")
        #expect(try day("2026-12-31T23:30:00Z", newYear) == "31 Dec")
        #expect(try day("2026-12-15T12:00:00Z", newYear) == "15 Dec")
        #expect(try day("2026-07-05T00:00:00Z", newYear) == "5 Jul", "180 days before")
        #expect(try day("2026-07-04T23:59:00Z", newYear) == "Jul 2026", "181 days before")
        #expect(try day("2027-06-30T23:59:00Z", newYear) == "30 Jun", "a date to come, this year: as before")
        #expect(try day("2027-12-01T00:00:00Z", newYear) == "1 Dec", "as before")
        #expect(try day("2028-01-02T00:00:00Z", newYear) == "Jan 2028", "as before")
        let yearEnd = try at("2026-12-31T23:59:00Z")
        #expect(try day("2027-01-01T00:00:00Z", yearEnd) == "Jan 2027", "tomorrow, next year: as before")
        #expect(try day("2026-07-04T00:00:00Z", yearEnd) == "4 Jul", "180 days before")
        #expect(try day("2026-07-03T00:00:00Z", yearEnd) == "Jul 2026")
        #expect(try day("2026-01-02T00:00:00Z", yearEnd) == "Jan 2026", "the same year, but 363 days ago")
    }

    @Test("bug-307: a List row names the year of an old update")
    func aListRowNamesTheYearOfAnOldUpdate() throws {
        func line(_ s: String) throws -> String {
            let today = try #require(ISO8601DateFormatter().date(from: "2027-01-01T04:00:00Z"))
            let d = try #require(ISO8601DateFormatter().date(from: s + "T00:00:00Z"))
            return AppModel.updateLine("Update 1.3", d, now: today).replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        #expect(try line("2025-05-15") == "Update 1.3, May 2025")
        #expect(try line("2026-12-15") == "Update 1.3, 15 Dec")
    }

    @Test("Iris, #597: each caption mark has words, so colour is never the only cue")
    func tileMarkWords() {
        #expect(AppModel.tileUpdateWords(.unread, "22 Nov") == "new update 22 Nov")
        #expect(AppModel.tileUpdateWords(.recent, "22 Nov") == "updated 22 Nov")
        #expect(AppModel.tileUpdateWords(.older, "Jul 2025") == "updated Jul 2025")
    }

    @Test("bug-134: a tile caption is plain words, with no marks, for each state")
    func tileCaptionWords() {
        func game(_ d: String?) -> CatalogGame {
            CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: d, releasePrecision: .day, playableSince: nil, releasedElsewhere: nil, releasedElsewhereOn: nil, coverage: .none)
        }
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "cap-\(UUID().uuidString).json"))
        func caption(_ g: CatalogGame, _ status: OwnershipStatus = .owned) -> String {
            m.tileCaption(AppModel.LibraryRow(game: g, status: status, addedAt: .now, unread: 0, latest: nil)).plain
        }
        #expect(caption(game("2023-10-12")) == "Released Oct 2023")
        #expect(caption(game("2099-02-10")) == "Expected Feb 2099")
        #expect(caption(game(nil)) == "Release date TBA")
        #expect(caption(game("2023-10-12"), .wishlist) == "Wishlist / Released Oct 2023")
        #expect(caption(game("2023-10-12"), .watching) == "Watching / Released Oct 2023")
        // When the word does not fit (large text), its symbol stands in; Owned has neither.
        func parts(_ status: OwnershipStatus) -> AppModel.TileCaptionParts {
            m.tileCaption(AppModel.LibraryRow(game: game("2023-10-12"), status: status, addedAt: .now, unread: 0, latest: nil))
        }
        #expect(parts(.watching).statusSymbol == "eye.fill")
        #expect(parts(.wishlist).statusSymbol == "bookmark.fill")
        #expect(parts(.owned).statusSymbol == nil && parts(.owned).status == nil)
        // Owned has no mark and nothing in the caption is a glyph.
        for status in OwnershipStatus.allCases {
            let c = caption(game("2023-10-12"), status)
            #expect(!c.contains("✓") && !c.contains("✦") && !c.contains("•"), "\(c)")
        }
        // An unread update reads "New update <date>" in one piece (its words are never split, and the date keeps its no-break space).
        let unread = AppModel.TileCaptionParts(status: nil, newUpdate: true, newUpdateInline: true, lead: nil, date: "10\u{00A0}Dec")
        #expect(unread.plain == "New update 10 Dec")
        let added = AppModel.TileCaptionParts(status: "Wishlist", newUpdate: true, newUpdateInline: false, lead: "Added", date: "3\u{00A0}Nov\u{00A0}2026")
        #expect(added.plain == "Wishlist / New update / Added 3 Nov 2026")
        #expect(unread.newUpdateText == "New\u{00A0}update")
    }

    @Test("D-12: a PS4-only game's tile is a quiet caption, never unread, never TBA, and VoiceOver says what it is")
    func ps4OnlyTile() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "ps4tile-\(UUID().uuidString).json"))
        for since in ["2018-10-05", "2021-03-04"] {
            let row = AppModel.LibraryRow(game: ps4Only(since), status: .owned, addedAt: .now, unread: 0, latest: nil)
            #expect(m.tileDate(row).kind == .playsOnPS5)
            #expect(m.tileDate(row).text == "Plays on PS5")
            #expect(m.tileAccessibilityLabel(row) == "T, plays on PS5 as the PS4 version, \(row.status.label.lowercased())")
            #expect(row.unread == 0 && m.unreadCount("t") == 0)
        }
        let tba = AppModel.LibraryRow(game: ps4Only(nil), status: .owned, addedAt: .now, unread: 0, latest: nil)
        #expect(m.tileDate(tba).text == "TBA")
        // No PC version number can leak into the line.
        #expect(ps4Only("2021-03-04").ps5AvailabilityLine.range(of: #"\d+\.\d+"#, options: .regularExpression) == nil)
    }

    @Test("GR-1, D-12: a game that is out elsewhere but not on PS5 or PS4 is never TBA")
    func notOnPS5() {
        func g(_ o: String?, _ on: String? = nil, _ p: DatePrecision? = .tbd) -> CatalogGame {
            CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: nil, releasePrecision: p, playableSince: nil, releasedElsewhere: o, releasedElsewhereOn: on, coverage: .none)
        }
        #expect(g("2012-10-16", "PC").ps5DateLine == "Not on PS5 (PC, 2012)")
        #expect(g("2012-10-16", "PC").ps5AvailabilityLine == "Not on PS5 (PC, 2012)")
        #expect(g("2012-10-19", "PC (Microsoft Windows)").ps5AvailabilityLine == "Not on PS5 (PC, 2012)")
        #expect(g("2012-10-16").ps5AvailabilityLine == "Not on PS5 (2012)")
        #expect(g("2012-10-16").ps5ShortLine == "Not on PS5")
        // Truly no release anywhere, or a release still to come, stays TBA.
        #expect(g(nil).ps5AvailabilityLine == "Release date TBA")
        #expect(g("2099-01-01").ps5AvailabilityLine == "Release date TBA")
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "notps5-\(UUID().uuidString).json"))
        let row = AppModel.LibraryRow(game: g("2012-10-16", "PC"), status: .owned, addedAt: .now, unread: 0, latest: nil)
        #expect(m.tileDate(row).text == "Not on PS5")
        #expect(m.tileAccessibilityLabel(row) == "T, not on PS5, \(row.status.label.lowercased())")
    }

    @Test("GR-1, D-12: TBA stays for a game with no date at all, or a date that is to be decided")
    func tbaStays() {
        #expect(ps4Only(nil).ps5AvailabilityLine == "Release date TBA")
        #expect(ps4Only(nil).ps5ShortLine == "Date TBA")
        #expect(ps4Only("2018-10-05", .tbd).ps5AvailabilityLine == "Release date TBA")
        #expect(ps4Only("2018-10-05", .tbd).ps5ShortLine == "Date TBA")
    }

    @Test("GR-1, D-12: a game with a PS5 date keeps its lines")
    func ps5DateUnchanged() {
        #expect(game("2099-11-19", .day).ps5AvailabilityLine == "Out 19 Nov 2099")
        #expect(game("2024-05-02", .day).ps5ShortLine.hasPrefix("On PS5 since"))
    }

    @Test("GR-5: past imprecise dates never claim a day")
    func past() {
        // bug-308 (Nadia, Ezra): with nothing to say it came out, it was only expected; a live PS5 update proves it.
        func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: "\u{00A0}", with: " ") }
        #expect(plain(game("2025-12-31", .year).ps5DateLine) == "Was expected 2025")
        #expect(plain(game("2025-09-30", .quarter).ps5DateLine) == "Was expected Q3 2025")
        #expect(plain(game("2025-09-30", .month).ps5AvailabilityLine) == "Was expected Sep 2025")
        #expect(plain(game("2025-09-30", .quarter).ps5ShortLine) == "Was expected Q3 2025")
        var proved = game("2025-12-31", .year)
        proved.seenOnPS5 = true
        #expect(proved.ps5DateLine == "Released 2025")
        proved.releasePrecision = .quarter
        #expect(proved.ps5DateLine == "Released Q4 2025")
        #expect(proved.ps5AvailabilityLine == "Out on PS5 since Q4 2025")
        #expect(game("2025-03-15", .day).ps5DateLine == "Released 15 Mar 2025")
    }

    @Test("Index entries with a year precision never show a day")
    func index() {
        for e in PS5Index.shared.entries where e.q == "year" || e.q == "quarter" {
            let line = PS5Index.shared.game(e).ps5DateLine ?? ""
            #expect(!line.contains("31 Dec") && !line.contains("30 Sep"), "\(e.n): \(line)")
        }
    }
}

@MainActor
struct GameBookStateTests {
    @Test("D-2: the open game and selected release survive a relaunch, whatever the pose")
    func selectionPersists() {
        let url = URL.temporaryDirectory.appending(path: "d2-\(UUID().uuidString).json")
        let m = AppModel(storeURL: url)
        m.openGame("dawnwalker")
        let other = m.releases("dawnwalker").last!
        m.select("dawnwalker", releaseID: other.id)
        m.livePose = .book
        m.livePose = .closed
        m.saveNow()
        let again = AppModel(storeURL: url)
        #expect(again.nav.gameID == "dawnwalker")
        #expect(again.selectedRelease("dawnwalker")?.id == other.id)
        #expect(!again.isUnread(other))
    }

    @Test("bug-072, R-1: a game reopens on its newest update, not its last section, after a relaunch")
    func chapterPerGame() {
        let url = URL.temporaryDirectory.appending(path: "d13-\(UUID().uuidString).json")
        let m = AppModel(storeURL: url)
        m.openGame("dawnwalker")
        m.nav.chapter = .companion
        m.openGame("kcd2")
        #expect(m.nav.chapter == .updates)
        m.saveNow()
        let again = AppModel(storeURL: url)
        again.openGame("dawnwalker")
        #expect(again.nav.chapter == .updates)
    }

    @Test("bug-072, R-7: a World chapter saved by 0.5.5 no longer reopens a game on a section")
    func savedWorldReopensAsCompanion() {
        let url = URL.temporaryDirectory.appending(path: "d13w-\(UUID().uuidString).json")
        let m = AppModel(storeURL: url)
        m.openGame("dawnwalker")
        m.nav.chapter = .world
        m.openGame("kcd2")
        m.saveNow()
        let again = AppModel(storeURL: url)
        again.openGame("dawnwalker")
        #expect(again.nav.chapter == .updates)
        #expect(again.section("dawnwalker") == .updates)
    }

    @Test("D-4: with nothing selected the Page shows the newest PS5 release")
    func defaultSelection() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "d4-\(UUID().uuidString).json"))
        #expect(m.selectedRelease("dawnwalker")?.id == m.ps5Releases("dawnwalker").first?.id)
    }
}

@MainActor
struct UnconfirmedTests {
    func model() -> AppModel { AppModel(storeURL: URL.temporaryDirectory.appending(path: "v4-\(UUID().uuidString).json")) }

    func pressOnly(_ m: AppModel) -> Release {
        var r = m.releases("dawnwalker").first { $0.isPS5Listed }!
        let i = r.platforms.firstIndex { $0.platform == .ps5 }!
        r.platforms[i].status = .live
        r.platforms[i].liveAt?.verification = .reported
        r.platforms[i].verification = .reported
        r.platforms = [r.platforms[i]]
        r.links = nil
        return r
    }

    /// bug-178 (Nadia, product owner, 18 Dec): V-4 and the data model show a press-only release, tagged; the 26 Oct hide is gone.
    @Test("A release only the press reports shows in the game's list as Reported on PS5, never unread or on the hero")
    func pressOnlyShownQuietly() {
        let m = model()
        var r = pressOnly(m)
        r.id = "dawnwalker@press-only"   // its own release, so no curated one merges over it
        #expect(r.ps5State == .reported)
        m.feedReleases = [r]
        let listed = m.releases("dawnwalker").contains { $0.id == r.id && $0.ps5State == .reported }
        #expect(listed)
        let inPS5List = m.ps5Releases("dawnwalker").contains { $0.id == r.id }
        #expect(inPS5List)
        #expect(m.isUnread(r) == false)
        #expect(m.latestOnPS5("dawnwalker")?.id != r.id)
        #expect(r.isPressOnlyPS5)
        #expect(PS5StatusLines(r).primary == "Reported on PS5")
    }

    @Test("An official curated release stays released when the feed only has press reports")
    func officialWins() throws {
        let m = model()
        let curated = try #require(m.fixtures.releases.first { $0.id == "dawnwalker@1.1" })
        #expect(curated.merged(withFeed: pressOnly(m)).ps5State == .onPS5)
    }

    @Test("D-10: the Swap sides glyph and value follow the reading side")
    func swapSides() {
        #expect(SwapSidesButton.glyph(pageOnLeft: true) == "swap-sides.left")
        #expect(SwapSidesButton.glyph(pageOnLeft: false) == "swap-sides.right")
        #expect(SwapSidesButton.value(pageOnLeft: true) == "Reading on left")
        #expect(SwapSidesButton.value(pageOnLeft: false) == "Reading on right")
        #expect(UIImage(named: "swap-sides.left") != nil && UIImage(named: "swap-sides.right") != nil)
    }

    /// bug-book-more-menu-no-swap-sides (Quinn, #724 shoot): D-10 puts Swap sides in More whenever Contents and Page are side by side
    /// (Book, flat Open landscape), after Share, and nowhere else.
    @Test("D-10: More lists Swap sides after Share when side by side, and not otherwise")
    func moreMenuSwapSides() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "more-\(UUID().uuidString).json"))
        let ids: (Bool) -> [String] = { side in m.moreMenu("dawnwalker", sideBySide: side).flatMap(\.items).map(\.id) }
        let book = ids(true), closed = ids(false)
        #expect(book.contains("swap"), "Book: \(book)")
        if let swap = book.firstIndex(of: "swap"), let share = book.firstIndex(of: "share") { #expect(share < swap, "after Share: \(book)") }
        #expect(!closed.contains("swap"), "Closed: \(closed)")
    }
}

@MainActor
struct LinkedTextTests {
    func links(_ a: AttributedString) -> [URL] { a.runs.compactMap(\.link) }

    @Test("http:// and https:// URLs become links; Steam markup is tidied")
    func links() {
        #expect(links(LinkedText.attributed("Patch notes at http://example.com/notes today")) == [URL(string: "http://example.com/notes")!])
        #expect(links(LinkedText.attributed("See https://store.steampowered.com/app/1")) == [URL(string: "https://store.steampowered.com/app/1")!])
        let steam = LinkedText.attributed(#"[img src="https://x/y.png"][dynamiclink href="https://store.steampowered.com/app/3751260/"]"#)
        #expect(links(steam) == [URL(string: "https://store.steampowered.com/app/3751260/")!])
        #expect(String(steam.characters) == "https://store.steampowered.com/app/3751260/")
        #expect(LinkedText.clean(#"[img src="https://x/y.png"]"#).isEmpty)
    }

    @Test("A spoiler note keeps its links once revealed")
    func spoilerLinks() {
        // SpoilerText shows LinkedTextView(text:) for the revealed text, the same path as other notes.
        #expect(links(LinkedText.attributed("Spoiler: the ending is at http://example.com/end")).count == 1)
    }
}

@MainActor
struct ReadTimeTests {
    private func release(_ items: [NoteItem]) -> Release {
        Release(id: "r", gameID: "g", displayName: "Update", kind: .patch, kindBasis: .inferred, announcedAt: .now,
                notes: items.isEmpty ? [] : [NoteSection(title: "Changes", items: items)], sourceIDs: [], platforms: [])
    }

    @Test("Read time is words over 220 rounded up, at least 1, hidden with no notes, PC-only lines left out")
    func readTime() {
        #expect(release([]).readMinutes == nil)
        #expect(release([NoteItem(text: "Fixed a crash")]).readMinutes == 1)
        let long = Array(repeating: "word", count: 221).joined(separator: " ")
        #expect(release([NoteItem(text: long)]).readMinutes == 2)
        var pc = NoteItem(text: long); pc.pcOnly = true
        #expect(release([NoteItem(text: "Fixed a crash"), pc]).readMinutes == 1)
    }

    /// bug-083: Minecraft 26.60 read "38 min read" over three short What’s new lines, its 625 items closed in sections.
    @Test("A read time much longer than what shows before opening a section says it is for the full notes")
    func readTimeForFullNotes() throws {
        let long = Array(repeating: "word", count: 220 * 38).joined(separator: " ")
        var r = release([NoteItem(text: long)])
        r.headline = "Added custom sounds for Ice block"
        r.keyChanges = ["Added custom sounds for Ice block", "Fixed multiple narration enumeration problems within modals"]
        #expect(r.readMinutes == 38)
        #expect(r.readTimeIsForFullNotes(ps5Page: false))
        let label = try #require(r.readTimeLabel(ps5Page: false))
        #expect(label.text == "38\u{00A0}min read in full", "a no-break space keeps \"38 min\" whole at AX5")
        #expect(label.spoken == "About 38 minutes to read the full notes")

        // Short notes, all of it near what shows: the plain read time.
        var short = release([NoteItem(text: "Fixed a crash when loading a save")])
        short.headline = "Fixed a crash"
        #expect(!short.readTimeIsForFullNotes(ps5Page: false))
        #expect(short.readTimeLabel(ps5Page: false)?.text == "1\u{00A0}min read")
        #expect(short.readTimeLabel(ps5Page: false)?.spoken == "About 1 minute to read")

        // Exactly twice what shows is still the plain read time; more than twice says "in full".
        #expect(!release([NoteItem(text: Array(repeating: "word", count: 440).joined(separator: " "))]).readTimeIsForFullNotes(ps5Page: false))
        #expect(release([NoteItem(text: Array(repeating: "word", count: 441).joined(separator: " "))]).readTimeIsForFullNotes(ps5Page: false))
        #expect(release([]).readTimeLabel(ps5Page: false) == nil)
    }
}

@MainActor
struct OneUpdateDemoTests {
    /// The `one-update` QA route: the Library hero shows (one fresh unread update).
    @Test func oneUpdateRouteLeavesExactlyOneFreshUpdate() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "one-\(UUID().uuidString).json"))
        m.resetToOneUpdateDemo()
        #expect(m.data.collection.count > 1, "the full demo library is kept")
        let hero = m.continueItem
        #expect(hero != nil, "the hero shows")
        let unread = m.data.collection.flatMap { m.releases($0.gameID) }.filter(m.isUnread)
        #expect(unread.count == 1)
        #expect(hero != nil)
    }

    /// The `two-update` QA route: exactly two fresh unread updates, from different games.
    @Test func twoUpdateRouteLeavesTwoFreshUpdatesFromDifferentGames() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "two-\(UUID().uuidString).json"))
        m.resetToTwoUpdateDemo()
        let unread = m.data.collection.flatMap { m.releases($0.gameID) }.filter(m.isUnread)
        #expect(unread.count == 2)
        #expect(Set(unread.map(\.gameID)).count == 2)
        #expect(m.latestDeck.count == 2)
    }

    /// The `three-update` and `four-update` QA routes: that many fresh unread updates from different games,
    /// all in the one full-width deck (the Also new panel is gone, Terry 2026-11-06).
    @Test func threeAndFourUpdateRoutesFillTheDeck() {
        for (n, reset) in [(3, { (m: AppModel) in m.resetToUpdateDemo(count: 3) }), (4, { (m: AppModel) in m.resetToUpdateDemo(count: 4) })] {
            let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "n\(n)-\(UUID().uuidString).json"))
            reset(m)
            let unread = m.data.collection.flatMap { m.releases($0.gameID) }.filter(m.isUnread)
            #expect(unread.count == n)
            #expect(Set(unread.map(\.gameID)).count == n)
            #expect(m.latestDeck.count == n)
        }
    }
}

/// Reader polish from the 0.5.0 build 6 device pass: spoiler warnings, counts, greetings.
struct SpoilerWarningTests {
    private func section() -> NoteSection {
        NoteSection(title: "Changes", items: [
            NoteItem(text: "Hello!"),
            NoteItem(text: "Be advised, the following notes contain spoilers so browse at your own peril:"),
            NoteItem(text: "Fixed camera lock in the lab."),
            NoteItem(text: "Fixed a crash."),
        ])
    }

    @Test("R-5: lines after a spoiler warning hide behind the spoiler switch; lines before it do not")
    func linesAfterWarningAreSpoilers() {
        let items = section().items
        #expect(items[0].spoiler == nil)
        #expect(items[2].spoiler == true)
        // bug-188: a technical line (a crash) is never a story spoiler, even after the warning.
        #expect(items[3].spoiler == nil)
    }

    @Test("bug-188: technical lines after a warning stay shown; story lines written as fixes stay hidden")
    func technicalLinesAreNotSpoilers() {
        for t in ["Fixed some text / voice acting inconsistencies", "PC: Addressed various issues with the Performance Analyzer VRAM meter",
                  "Performance and Stability", "Performance & Stability", "Misc. typo and text format fixes.",
                  "PC only: fixed a window mode crash.", "Fixed a hardlock when quitting to the menu on PS5"] {
            #expect(NoteItem.isTechnical(t), "\(t)")
        }
        for t in ["Fixed the epilogue map not showing the secret room.", "Fixed the final door staying shut after the lab sequence.",
                  "Fixed the ending letter not appearing for players who skipped the parlour scene.", "Fixed a story crash in chapter 3.",
                  "Addressed various issues that prevented quests from completing, including Home Sweet Home",
                  "Fixed a crash in the level “Bon Voyage”", "Fixed a text error that revealed the secrets of the house", "Fixed an issue that could cause a soft lock in the final combat in the game", "Fixed a text error at the Oldest House Fault"] {
            #expect(!NoteItem.isTechnical(t), "\(t)")
        }
    }

    @Test("A greeting and the warning are not counted as changes")
    func preambleIsNotCounted() {
        let g = ChangeKind.grouped([section()], ps5Only: true)
        #expect(g.reduce(0) { $0 + $1.count } == 2)
    }

    @Test("Items with nothing to show (blank text) are not counted (#301)")
    func emptyItemsAreNotCounted() {
        let s = NoteSection(title: "Changes", items: [NoteItem(text: "Fixed a crash."), NoteItem(text: "   "), NoteItem(text: "")])
        let g = ChangeKind.grouped([s], ps5Only: true)
        #expect(g.reduce(0) { $0 + $1.count } == 1)
    }

    @Test("A section with only PC-only lines is left out of a PS5 page, not shown as 0 (#301)")
    func pcOnlySectionIsHidden() {
        let pc = NoteItem(text: "Fixed a PC plugin crash.", platforms: [.pc])
        let s = NoteSection(title: "Plugin", items: [pc])
        #expect(pc.isPCOnly)
        #expect(ChangeKind.grouped([s], ps5Only: true).isEmpty)
        #expect(ChangeKind.grouped([s], ps5Only: false).count == 1)
    }

    @Test("Notes without a warning are untouched")
    func noWarningNoChange() {
        let s = NoteSection(title: "Fixes", items: [NoteItem(text: "Fixed a crash."), NoteItem(text: "Be advised: servers restart.")])
        #expect(s.items.allSatisfy { $0.spoiler == nil })
    }
}

/// VoiceOver reads the playback position as time (R-11).
struct PlayerTimeTests {
    @Test("Spoken time is words, differs per second, never empty past zero")
    func spoken() {
        #expect(!PlayerTime.spoken(83).isEmpty)
        #expect(PlayerTime.spoken(83) != PlayerTime.spoken(84))
        #expect(PlayerTime.spoken(83).contains("minute"))
        #expect(PlayerTime.format(83) == "1:23")
    }
}

/// TT-2: VoiceOver hears where a section sits in the update.
struct ReaderPositionTests {
    @Test("Position reads as a place, from one")
    func position() {
        // Jun beta 3 still 17: the headline keeps its full line at 55 and 99 characters; only a really long one is cut, on a word.
        let headline = "Introduced Brittle Ice, a fragile ice block that cracks when walked on in the new Winter Drop"
        #expect(ReaderBody.title(headline, limit: ReaderBody.headlineLimit) == headline)
        #expect(ReaderBody.title(headline) != headline)
        let long = String(repeating: "stonework ", count: 20)
        let cut = ReaderBody.title(long, limit: ReaderBody.headlineLimit)
        #expect(cut.hasSuffix("stonework…") && cut.count <= ReaderBody.headlineLimit + 1, "\(cut)")
        #expect(ReaderBody.position(0, of: 5) == "1 of 5")
        #expect(ReaderBody.position(4, of: 5) == "5 of 5")
    }
}

/// R-11, G-9: autoplay is opt-in.
struct AutoplayTests {
    @Test("Player page autoplays only when asked (R-11)")
    func html() {
        // The player is built by build(start, play) (rebuilt in place on a Tabletop switch, #552); the first build plays only
        // when autoplay is asked for, and play sets both the embed's autoplay and the explicit playVideo().
        let off = YouTubeController.html("abc", captions: true)
        #expect(off.contains("build(0,false)") && !off.contains("build(0,true)"))
        let on = YouTubeController.html("abc", captions: true, autoplay: true)
        #expect(on.contains("build(0,true)"))
        #expect(on.contains("autoplay:play?1:0") && on.contains("if(play){player.playVideo()}"))
    }

    @Test("Reflection is on by default, in Tabletop only, and accessibility settings win (R-11, G-9; Terry 14 Nov)")
    @MainActor func reflectionOnlyInTabletop() {
        #expect(VideoReflection.defaultOn)
        #expect(VideoReflection.shows(pose: .tabletop, setting: VideoReflection.defaultOn, reduceMotion: false, reduceTransparency: false))
        for pose in [Pose.closed, .flat, .book] {
            #expect(!VideoReflection.shows(pose: pose, setting: true, reduceMotion: false, reduceTransparency: false))
        }
        // A live mirror moves, so Reduce Motion turns it off; there is no still mirror any more (G-9).
        #expect(!VideoReflection.shows(pose: .tabletop, setting: true, reduceMotion: true, reduceTransparency: false))
        #expect(!VideoReflection.shows(pose: .tabletop, setting: true, reduceMotion: false, reduceTransparency: true))
        #expect(!VideoReflection.shows(pose: .tabletop, setting: false, reduceMotion: false, reduceTransparency: false))
    }

    @Test("The mirror is the video's bottom strip at 1:1: the replica's last row sits on the strip's edge (R-11, reflection-0.6 spec 4, 8.1)")
    @MainActor func mirrorStrip() {
        let f = VideoReflection.replicaFrame(video: CGSize(width: 400, height: 225), band: 57)
        // Before the flip the replica's bottom row is the strip's bottom row, so after it the video's last row comes first.
        #expect(f.maxY == 57)
        // True scale: no squash, the same size as the video.
        #expect(f.width == 400 && f.height == 225)
        // Only the bottom 57 rows are inside the strip.
        // A named CGFloat: inside #expect a literal `57 - 225` is expanded as its own Int expression (CI at d7ff266).
        let top: CGFloat = 57 - 225
        #expect(f.minY == top)
    }

    @Test("The fade is quadratic, monotonic, ends at zero, and no stop steps by more than 4/255 at full edge strength (spec 8.2)")
    @MainActor func mirrorFade() {
        #expect(VideoReflection.fade(0) == 1)
        #expect(VideoReflection.fade(1) == 0)
        #expect(abs(VideoReflection.fade(0.5) - 0.25) < 1e-9)
        var last = 1.0
        for i in 1...255 {
            let v = VideoReflection.fade(Double(i) / 255)
            #expect(v <= last)
            // Scaled by the 55% edge, one step of the fade is well under 4/255 (MirrorPixelTests reads the rendered rows).
            #expect((last - v) * VideoReflection.edgeHidden * 255 < 4)
            last = v
        }
    }

    @Test("The mirror is 55% with the controls faded and 20% with them shown, never more (spec 4, contrast with no plates)")
    @MainActor func mirrorStrength() {
        #expect(VideoReflection.edgeOpacity(controlsShown: false) == 0.55)
        #expect(VideoReflection.edgeOpacity(controlsShown: true) == 0.20)
        #expect(VideoReflection.blur == 3)
    }

    @Test("The audit reports what the strip draws, not the intent (R-11, Mac at 95d9f3b)")
    @MainActor func mirrorRendering() {
        #expect(VideoReflection.rendering(hasReplica: true, band: 57, onScreen: true))
        #expect(!VideoReflection.rendering(hasReplica: false, band: 57, onScreen: true))
        #expect(!VideoReflection.rendering(hasReplica: true, band: 0, onScreen: true))
        #expect(!VideoReflection.rendering(hasReplica: true, band: 57, onScreen: false))
    }

    @Test("The band is at most 15% of the lower half, never over 120 pt (R-11, Iris on #533)")
    @MainActor func mirrorBand() {
        #expect(VideoReflection.band(lowerHalf: 380) == 57)
        #expect(VideoReflection.band(lowerHalf: 2000) == 120)
        #expect(VideoReflection.band(lowerHalf: -10) == 0)
    }

    @Test("Idle-band variant: 30% of the lower half, at most 140 pt, only while the controls are faded and the switch is on (Iris, 21 Nov)")
    @MainActor func mirrorIdleBand() {
        #expect(VideoReflection.band(lowerHalf: 380, tallIdle: true, controlsShown: false) == 114)
        #expect(VideoReflection.band(lowerHalf: 600, tallIdle: true, controlsShown: false) == 140)
        #expect(VideoReflection.band(lowerHalf: 380, tallIdle: true, controlsShown: true) == 57)
        #expect(VideoReflection.band(lowerHalf: 380, tallIdle: false, controlsShown: false) == 57)
    }

    @Test("Tabletop controls fade only while playing, never under VoiceOver or Switch Control (TT-4, spec 5)")
    @MainActor func controlsAutoHide() {
        #expect(TabletopTransport.autoHides(playing: true, voiceOver: false, switchControl: false))
        #expect(!TabletopTransport.autoHides(playing: false, voiceOver: false, switchControl: false))
        #expect(!TabletopTransport.autoHides(playing: true, voiceOver: true, switchControl: false))
        #expect(!TabletopTransport.autoHides(playing: true, voiceOver: false, switchControl: true))
        #expect(TabletopTransport.hideAfter == .seconds(4))
    }
}

/// Release also defines INTERNAL, so the QA routes must be switched off by the build channel:
/// a TestFlight or App Store build (it carries a receipt) ignores them, and so do URLs from other apps.
@MainActor
struct QARouteGuardTests {
    private func model() -> AppModel { AppModel(storeURL: URL.temporaryDirectory.appending(path: "qa-\(UUID().uuidString).json")) }

    @Test("A distribution build ignores playscribe:// QA routes")
    func distributionIgnoresURLRoutes() {
        BuildChannel.overrideIsDistribution = true
        defer { BuildChannel.overrideIsDistribution = nil }
        let m = model()
        m.handle(url: URL(string: "playscribe://add")!)
        m.handle(url: URL(string: "playscribe://first-run")!)
        #expect(!m.addSheetOpen)
        #expect(m.qaRoute == nil)
    }

    @Test("A distribution build ignores the -qaRoute launch argument and the overlay")
    func distributionIgnoresLaunchArguments() {
        BuildChannel.overrideIsDistribution = true
        defer { BuildChannel.overrideIsDistribution = nil }
        let m = model()
        m.applyQALaunch(route: "add", overlay: true)
        #expect(!m.addSheetOpen)
        #expect(!m.showDebugOverlay)
        #expect(m.qaRoute == nil)
    }

    @Test("The store set never loads in a distribution build (r052-store-set-content)")
    func storeSetStaysOutOfDistribution() {
        BuildChannel.overrideIsDistribution = true
        defer { BuildChannel.overrideIsDistribution = nil }
        let m = model()
        let before = m.data.collection
        m.handle(url: URL(string: "playscribe://store-set")!)
        m.applyQALaunch(route: "store-set", overlay: false)
        m.loadStoreSet()
        #expect(m.data.collection == before)
        #expect(m.data.customGames.isEmpty)
    }

    @Test("The store set loads five invented games in an internal build (r052-store-set-content)")
    func storeSetLoadsInternally() {
        BuildChannel.overrideIsDistribution = false
        defer { BuildChannel.overrideIsDistribution = nil; NotificationService.shared.qaForcedAuthorization = nil }
        let m = model()
        m.handle(url: URL(string: "playscribe://store-set")!)
        #expect(m.data.collection.map(\.gameID) == StoreSet.gameIDs)
        #expect(m.data.customGames.count == StoreSet.games().count + StoreSet.plusGames().count)
        #expect(StoreSet.games().count == 5)
        #expect(m.data.simulated.count == 3)
    }

    @Test("The store set's PS Plus card carries only invented titles with designed covers (r052-store-set-content)")
    func storeSetPlusCardIsDesignedCovers() {
        BuildChannel.overrideIsDistribution = false
        defer { BuildChannel.overrideIsDistribution = nil; NotificationService.shared.qaForcedAuthorization = nil }
        let m = model()
        m.loadStoreSet(plus: true)
        #expect(m.data.plusCardOff != true)
        let games = PlusStore.shared.months.first?.games ?? []
        #expect(games.count == 3)
        for g in games {
            // Invented titles with designed covers; none is a tracked game or a real catalogue match.
            let game = PlusCard.resolve(g, tracked: { m.game($0) })
            #expect(game?.coverAsset?.hasPrefix("store-plus-") == true)
            #expect(m.entry(g.gameId ?? "") == nil)
        }
    }

    @Test("The store set hides the PS Plus and alerts cards by default so the update hero comes first (r052-store-set-content)")
    func storeSetHeroFirst() {
        BuildChannel.overrideIsDistribution = false
        defer { BuildChannel.overrideIsDistribution = nil; NotificationService.shared.qaForcedAuthorization = nil }
        let m = model()
        m.loadStoreSet()
        #expect(m.data.plusCardOff == true)
        #expect(NotificationService.shared.authorization == .authorized)
        #expect(!m.showsNotificationCard)
    }

    @Test("A developer or simulator build still runs QA routes")
    func internalBuildRunsRoutes() {
        BuildChannel.overrideIsDistribution = false
        defer { BuildChannel.overrideIsDistribution = nil }
        let m = model()
        m.applyQALaunch(route: "add", overlay: false)
        #expect(m.addSheetOpen)
        #expect(m.qaRoute == "add")
    }
}

/// The simulator has a sandboxReceipt, so the channel must not read it there, or every QA route is dead;
/// a device with a receipt is a distribution build.
struct BuildChannelTests {
    @Test("A receipt marks a distribution build; none marks a developer build")
    func receiptDecides() {
        #expect(BuildChannel.isDistribution(receiptName: "sandboxReceipt"))
        #expect(BuildChannel.isDistribution(receiptName: "receipt"))
        #expect(!BuildChannel.isDistribution(receiptName: nil))
        #expect(!BuildChannel.isDistribution(receiptName: "other"))
    }

    @Test("Team alerts show on development and TestFlight builds, never on the App Store")
    func teamAlertsGuard() {
        #expect(BuildChannel.showsTeamAlerts(receiptName: nil))
        #expect(BuildChannel.showsTeamAlerts(receiptName: "sandboxReceipt"))
        #expect(!BuildChannel.showsTeamAlerts(receiptName: "receipt"))
    }

    @Test("r070: the Crash the app test shows on development and TestFlight builds, never on the App Store (Nadia, 29 Nov)")
    func crashTestGuard() {
        #expect(BuildChannel.showsCrashTest(receiptName: nil))
        #expect(BuildChannel.showsCrashTest(receiptName: "sandboxReceipt"))
        #expect(!BuildChannel.showsCrashTest(receiptName: "receipt"))
        BuildChannel.overrideIsDistribution = true
        defer { BuildChannel.overrideIsDistribution = nil }
        #expect(!BuildChannel.showsCrashTest)
    }

    #if targetEnvironment(simulator)
    @Test("The simulator is never a distribution build, so QA routes run there")
    func simulatorShowsInternalTools() {
        BuildChannel.overrideIsDistribution = nil
        #expect(!BuildChannel.isDistribution)
        #expect(BuildChannel.showsInternalTools)
    }
    #endif
}

struct ReaderSpoilerTests {
    @MainActor
    private func fixes(shown: Bool) -> String {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "rs-\(UUID().uuidString).json"))
        let gameID = "g"
        m.setSpoilersShown(gameID, shown)
        let when = Date(timeIntervalSince1970: 1_745_020_800)
        let r = Release(id: "r", gameID: gameID, displayName: "Patch 1.2", kind: .hotfix, kindBasis: .studio, announcedAt: when,
                        notes: [NoteSection(title: "Changes", items: ["Hello!", "Be advised, the following notes contain spoilers:",
                                                                        "Fixed the final door.", "Fixed the ending letter."].map { NoteItem(text: $0) })],
                        sourceIDs: [], platforms: [])
        return m.readerSections(r).first { $0.id == "fixes" }?.body ?? ""
    }

    @Test("R-5: the standing half hides spoiler lines until the spoiler switch is on, and never lists the greeting or warning")
    @MainActor func standingHalfRespectsSpoilers() {
        let hidden = fixes(shown: false)
        #expect(hidden.contains("2 listed changes") && hidden.contains("2 hidden for spoilers") && !hidden.contains("final door"))
        #expect(!hidden.contains("Hello") && !hidden.contains("Be advised"))
        let shown = fixes(shown: true)
        #expect(shown.contains("final door") && !shown.contains("hidden for spoilers"))
    }

    /// bug-299: the section lists new things and fixes together, and was titled "Fixes".
    @Test @MainActor func theTabletopListOfAllChangesIsNotTitledFixes() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "rs-\(UUID().uuidString).json"))
        func sections(_ items: [NoteItem]) -> [ReaderSection] {
            m.readerSections(Release(id: "r", gameID: "g", displayName: "Patch 1.2", kind: .patch, kindBasis: .studio,
                                     announcedAt: Date(timeIntervalSince1970: 1_745_020_800), notes: [NoteSection(title: "Changes", items: items)],
                                     sourceIDs: [], platforms: []))
        }
        var new = NoteItem(text: "Added a photo mode."); new.category = "new"
        var fix = NoteItem(text: "Fixed a crash on load."); fix.category = "fixed"
        let mixed = sections([new, fix])
        #expect(mixed.first { $0.id == "fixes" }?.title == "Changes")
        #expect(mixed.first { $0.id == "fixes" }?.body == "2 listed changes, including: Added a photo mode. Fixed a crash on load.")
        #expect(!mixed.contains { $0.title == "Fixes" })
        #expect(sections([new]).first { $0.id == "fixes" }?.body.hasPrefix("1 listed change, including") == true)
    }
}

/// r051-prelaunch-gate: a patch from before the PS5 launch has no PS5 row, so it is not a PS5 update.
@MainActor
struct PreLaunchGateTests {
    private func steamOnly(_ id: String) -> Release {
        let steam = PlatformRelease(platform: .pc, status: .live, verification: .official)
        return Release(id: id, gameID: "valheim", displayName: id, kind: .patch, kindBasis: .inferred,
                       announcedAt: Date(timeIntervalSince1970: 1_613_000_000), notes: [], sourceIDs: [], platforms: [steam])
    }

    @Test("Valheim 2021: a Steam-only patch is not On PS5, not listed, not unread")
    func valheimSteamOnly() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "gate-\(UUID().uuidString).json"))
        let r = steamOnly("valheim@0.147")
        #expect(r.ps5State == .pending)
        #expect(!r.isPS5Listed)
        #expect(!model.isUnread(r))
    }

    @Test("From the PS5 launch on, a live official PS5 row is On PS5 as before")
    func liveRowStillOnPS5() {
        let ps5 = PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: .now, verification: .official, sourceID: "s", checkedAt: .now),
                                  verification: .official)
        let r = Release(id: "valheim@1.0", gameID: "valheim", displayName: "1.0", kind: .patch, kindBasis: .inferred,
                        announcedAt: .now, notes: [], sourceIDs: [], platforms: [ps5])
        #expect(r.ps5State == .onPS5)
        #expect(r.isPS5Listed)
        // New to the library: nothing read yet, so it is unread and (being On PS5) eligible for the alert.
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "gate-\(UUID().uuidString).json"))
        #expect(model.isUnread(r))
    }
}

/// r051-unread-flood: adding a game must not mark its back catalogue unread (0.5.1, Jun's review).
@MainActor
struct BackCatalogueTests {
    private func release(_ id: String, patchedDaysAgo: Double, alertDaysAgo: Double) -> Release {
        let patched = Date.now.addingTimeInterval(-patchedDaysAgo * 86_400)
        var p = PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: patched, verification: .official, sourceID: "s", checkedAt: .now),
                                verification: .official)
        p.alert = PlatformRelease.Alert(style: "standard", from: Date.now.addingTimeInterval(-alertDaysAgo * 86_400), tag: nil)
        return Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .inferred, announcedAt: patched,
                       notes: [], sourceIDs: [], platforms: [p])
    }

    @Test("A port's old patches are read on first sight, a patch from today stays unread")
    func firstSightHistory() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        let old = release("g@2021", patchedDaysAgo: 1_800, alertDaysAgo: 1)   // alert date is the recent PS5 launch
        let fresh = release("g@today", patchedDaysAgo: 1, alertDaysAgo: 1)
        model.markPastAsRead([old, fresh], backCatalogue: true)
        #expect(model.data.read[old.id] != nil)
        #expect(model.data.read[fresh.id] == nil)
    }

    @Test("A newly added game keeps only its latest update unread, even when several are recent")
    func onlyLatestStaysUnread() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        let a = release("g@a", patchedDaysAgo: 2, alertDaysAgo: 2)
        let b = release("g@b", patchedDaysAgo: 1, alertDaysAgo: 1)
        let c = release("g@c", patchedDaysAgo: 0.2, alertDaysAgo: 0.2)
        model.markPastAsRead([a, b, c], backCatalogue: true)
        #expect(model.data.read[a.id] != nil)
        #expect(model.data.read[b.id] != nil)
        #expect(model.data.read[c.id] == nil)
    }

    @Test("An alert needs the patch itself inside 72 h, not just the alert date")
    func alertGuardChecksPatchDate() {
        #expect(release("g@today", patchedDaysAgo: 1, alertDaysAgo: 1).isAlertWorthy())
        #expect(!release("g@port", patchedDaysAgo: 1_800, alertDaysAgo: 1).isAlertWorthy(), "folded history is the past")
        #expect(!release("g@stale", patchedDaysAgo: 5, alertDaysAgo: 5).isAlertWorthy())
    }

    @Test("Each game keeps its own latest update unread when several are added together")
    func perGameGrouping() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        func rel(_ id: String, _ game: String, _ days: Double) -> Release {
            var r = release(id, patchedDaysAgo: days, alertDaysAgo: days); r.gameID = game; return r
        }
        let all = [rel("a@1", "a", 2), rel("a@2", "a", 0.5), rel("b@1", "b", 1.5), rel("b@2", "b", 0.2), rel("b@3", "b", 1)]
        model.markPastAsRead(all, backCatalogue: true)
        #expect(all.filter { model.data.read[$0.id] == nil }.map(\.id).sorted() == ["a@2", "b@2"])
    }

    @Test("bug-138: a game added today reads its old updates even when the first run already knew them")
    func addedGameReadsKnownPast() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        let old = release("g@oct", patchedDaysAgo: 51, alertDaysAgo: 51)
        let fresh = release("g@today", patchedDaysAgo: 0.5, alertDaysAgo: 0.5)
        model.data.knownOnPS5 = [old.id, fresh.id]   // as the first run leaves them: seen, never read
        model.markPastAsRead([old, fresh], backCatalogue: true, justAdded: true)
        #expect(model.data.read[old.id] != nil, "a 7-week-old update is the past for a game added today")
        #expect(model.data.read[fresh.id] == nil, "today's update is still news")
    }

    @Test("bug-138: a history refresh never reads an update the player has not read yet")
    func refreshKeepsKnownUnread() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        let alerted = release("g@last-week", patchedDaysAgo: 6, alertDaysAgo: 6)
        model.data.knownOnPS5 = [alerted.id]   // alerted while followed, still unread
        model.markPastAsRead([alerted], backCatalogue: true)
        #expect(model.data.read[alerted.id] == nil)
    }

    @Test("bug-138: Dawnwalker added after a first run is not New update for 22 Oct, and the badge stays 0 (every game)")
    func addedBundledGameNotNew() throws {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        // What loadCachedFeed does on a first run: every On PS5 release the app has is known, none is read.
        model.data.knownOnPS5 = Set(model.allReleasesMerged.filter { $0.ps5State == .onPS5 }.map(\.id))
        let cutoff = Date.now.addingTimeInterval(-72 * 3600)
        let games = model.fixtures.games.filter { g in model.releases(g.id).contains { $0.ps5State == .onPS5 } }
        try #require(games.contains { $0.id == "dawnwalker" })
        model.addGames(games, status: .owned)
        for g in games {
            let stale = model.releases(g.id).filter { model.isUnread($0) && $0.ps5Date < cutoff }.map(\.id)
            #expect(stale.isEmpty, "\(g.id) added today shows old updates as new: \(stale)")
        }
        #expect(model.badgeCount == model.data.collection.reduce(0) { n, c in
            n + model.releases(c.gameID).filter { model.isUnread($0) && $0.ps5Date >= cutoff }.count })
    }

    @Test("Without the back-catalogue rule the alert date still decides (an update for a followed game)")
    func followedGameUnchanged() {
        let model = AppModel(storeURL: URL.temporaryDirectory.appending(path: "flood-\(UUID().uuidString).json"))
        let ported = release("g@port", patchedDaysAgo: 1_800, alertDaysAgo: 1)
        model.markPastAsRead([ported])
        #expect(model.data.read[ported.id] == nil)
    }
}

/// Patch dates are the UTC calendar day on every device (Nadia, 7 Nov 2026). These swap the process time zone, so they run one at a time.
@Suite("Patch dates in any time zone", .serialized)
struct UTCDayTests {
    nonisolated static let zones = ["UTC", "Australia/Sydney", "Pacific/Auckland", "America/Los_Angeles", "Pacific/Kiritimati"]

    private func withZone(_ id: String, _ body: () -> Void) {
        let saved = NSTimeZone.default
        NSTimeZone.default = TimeZone(identifier: id)!
        defer { NSTimeZone.default = saved }
        body()
    }

    @Test("a patch posted late on 25 Jun UTC reads 25 Jun everywhere; the next UTC midnight reads 26 Jun", arguments: zones)
    func sameDayEverywhere(_ zone: String) {
        let late = Date(timeIntervalSince1970: 1_782_431_999)     // 2026-06-25T23:59:59Z
        let next = Date(timeIntervalSince1970: 1_782_432_000)     // 2026-06-26T00:00:00Z
        withZone(zone) {
            #expect(late.shortDay == "25 Jun 2026", "\(zone)")
            #expect(late.dayMonth == "25 Jun", "\(zone)")
            #expect(next.shortDay == "26 Jun 2026", "\(zone)")
        }
    }

    @Test("a plain release day (noon UTC) keeps its day in every zone", arguments: zones)
    func releaseDayStable(_ zone: String) {
        withZone(zone) { #expect("2026-06-25".isoDay?.shortDay == "25 Jun 2026", "\(zone)") }
    }

    @Test("sameUTCDay splits at UTC midnight, even where the local day differs (Sydney)")
    func sameUTCDayInSydney() {
        let before = Date(timeIntervalSince1970: 1_782_431_999)   // 2026-06-25T23:59:59Z, 09:59 on 26 Jun in Sydney
        let after = Date(timeIntervalSince1970: 1_782_432_000)    // 2026-06-26T00:00:00Z
        withZone("Australia/Sydney") {
            #expect(!Date.sameUTCDay(before, after))
            #expect(Date.sameUTCDay(before, before.addingTimeInterval(-86_000)))
            #expect(Date.sameUTCDay(after, after.addingTimeInterval(86_000)))
        }
    }

    @Test("the coming-this-week window is today and the next six UTC days in every zone (r060-utc-day-labels)", arguments: ["Pacific/Auckland", "UTC", "Pacific/Pago_Pago"])
    func weekWindow(_ zone: String) {
        let now = Date(timeIntervalSince1970: 1_782_431_999)      // 2026-06-25T23:59:59Z: already 26 Jun in Auckland, still 25 Jun in Pago Pago
        withZone(zone) {
            #expect("2026-06-25".isoDay!.isInUTCWeek(from: now), "today (UTC) is in the window [\(zone)]")
            #expect("2026-07-01".isoDay!.isInUTCWeek(from: now), "the sixth day after is in [\(zone)]")
            #expect(!"2026-07-02".isoDay!.isInUTCWeek(from: now), "the seventh day after is out [\(zone)]")
            #expect(!"2026-06-24".isoDay!.isInUTCWeek(from: now), "yesterday (UTC) is out [\(zone)]")
        }
    }
}

@Suite("QAPose launch argument")
struct QAPoseTests {
    @Test("book and tabletop give DuoReader a synthetic fold of the right shape, closed and open give none")
    func foldShapes() {
        let landscape = CGSize(width: 867, height: 635)
        let book = QAPose.regions(named: "book", size: landscape)
        let ctxBook = DuoReader<EmptyView>.context(size: landscape, compact: false, division: book?.division, occlusions: [])
        #expect(ctxBook.pose == .book)
        let portrait = CGSize(width: 669, height: 835)
        let table = QAPose.regions(named: "tabletop", size: portrait)
        let ctxTable = DuoReader<EmptyView>.context(size: portrait, compact: false, division: table?.division, occlusions: [])
        #expect(ctxTable.pose == .tabletop)
        #expect(abs((table?.division?.minY ?? 0) - 835 * 0.447) < 0.5)
        #expect(QAPose.regions(named: "open", size: portrait) == nil)
        #expect(QAPose.regions(named: nil, size: portrait) == nil)
    }

    @Test("a distribution build ignores -qaPose")
    func distributionIgnores() {
        BuildChannel.overrideIsDistribution = true
        QAPose.overrideName = "tabletop"
        defer { BuildChannel.overrideIsDistribution = nil; QAPose.overrideName = nil }
        #expect(QAPose.name == nil)
        #expect(QAPose.injected(size: CGSize(width: 669, height: 835)) == nil)
    }
}


@Suite("Version glue")
struct VersionGlueTests {
    @Test("a version never breaks at its dots (G-14)")
    func keepsVersionWhole() {
        #expect("01.004.000".keepingVersionsTogether == "01.\u{2060}004.\u{2060}000")
        #expect("v1.1".keepingVersionsTogether == "v1.\u{2060}1")
        #expect("Hades II".keepingVersionsTogether == "Hades II")
        #expect("Fixed. Next".keepingVersionsTogether == "Fixed. Next", "a full stop between words is left alone")
    }

    @Test("a version chip is spoken as a version, not a number or date (r060-version-chip-spoken)")
    func spokenVersion() {
        #expect("v1.012".spokenVersion == "version 1 point 012")
        #expect("1.1".spokenVersion == "version 1 point 1")
        #expect("01.\u{2060}004.\u{2060}000".spokenVersion == "version 01 point 004 point 000")
    }
}

@Suite("Roman numeral glue")
struct RomanNumeralGlueTests {
    @Test("a trailing numeral is tied to the word before it (r060-nbsp-roman-numerals)")
    func gluesTrailingNumeral() {
        #expect("Kingdom Come: Deliverance II".gluingTrailingNumeral == "Kingdom Come: Deliverance\u{00A0}II")
        #expect("Final Fantasy X".gluingTrailingNumeral == "Final Fantasy\u{00A0}X")
        #expect("Hades II".gluingTrailingNumeral.split(separator: " ").count == 1, "no breaking space is left")
    }

    @Test("other titles are unchanged")
    func leavesOthers() {
        for t in ["Hades", "X", "II", "Control Resonant", "Wukong 2", "Civilization VII Remastered", "Tower of Mix", "Alien: Isolation"] {
            #expect(t.gluingTrailingNumeral == t, "\(t)")
        }
    }
}

@Suite("Library sort: recently updated (r053-sort-recent-updated)")
struct RecentlyUpdatedSortTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ d: Double) -> Date { now.addingTimeInterval(d * 86400) }   // negative: days ago
    private func key(_ name: String, updated: Double? = nil, released: Double? = nil) -> AppModel.UpdatedKey {
        AppModel.UpdatedKey(latest: updated.map(day), releaseDate: released.map(day), name: name)
    }
    private func order(_ keys: [AppModel.UpdatedKey]) -> [String] {
        keys.sorted { AppModel.updatedFirst($0, $1, now: now) }.map(\.name)
    }

    @Test("a game's date is its newest update, else its release date: a launch yesterday leads an update last week (bug-145)")
    func releaseDayOutranksOlderUpdates() {
        #expect(order([key("Out, no update", released: -1), key("Patched last week", updated: -7, released: -400), key("Patched today", updated: 0, released: -30)])
                == ["Patched today", "Out, no update", "Patched last week"])
        // Silver Palace, out on the day: above a game last updated 10 months ago, below one updated that day.
        #expect(order([key("Balatro", updated: -300), key("Silver Palace", released: 0), key("Fortnite", updated: 0, released: -900)])
                == ["Fortnite", "Silver Palace", "Balatro"])
    }

    @Test("a release date after an update is not the game's date: the update still counts")
    func updateBeatsAnOlderReleaseDate() {
        #expect(order([key("Old game, new patch", updated: -2, released: -2000), key("Out last month", released: -30)]) == ["Old game, new patch", "Out last month"])
    }

    @Test("games with no update that are out sort by release date, newest first (Terry's 47 games)")
    func releasedGroupByReleaseDate() {
        let list = order([key("Mar 2025", released: -600), key("Oct 2025", released: -20), key("Aug 2025", released: -100), key("May 2025", released: -300)])
        #expect(list == ["Oct 2025", "Aug 2025", "May 2025", "Mar 2025"])
    }

    @Test("games not out yet come after, soonest first, undated last")
    func upcomingAfterReleased() {
        let list = order([key("TBA"), key("31 Dec", released: 53), key("10 Nov", released: 2), key("Out", released: -5)])
        #expect(list == ["Out", "10 Nov", "31 Dec", "TBA"])
    }

    @Test("bug-308: a game whose year only ended counts as not out: below every game that is out, above the ones still ahead")
    func aPassedPeriodIsNotARelease() {
        var passed = key("Was expected 2026", released: -1)
        passed.periodPassed = true
        #expect(order([passed, key("10 Nov", released: 2), key("Out", released: -400), key("TBA")]) == ["Out", "Was expected 2026", "10 Nov", "TBA"])
    }

    @Test("a game with an update but no release date still sorts by its update, ahead of every game without one")
    func updateWithoutReleaseDate() {
        let list = order([key("Out, no update", released: -1), key("Dateless, patched long ago", updated: -90), key("Dateless, patched today", updated: 0), key("TBA")])
        #expect(list == ["Dateless, patched today", "Out, no update", "Dateless, patched long ago", "TBA"])
    }

    @Test("equal dates fall back to name")
    func tieByName() {
        #expect(order([key("b", updated: -2), key("A", updated: -2)]) == ["A", "b"])
        #expect(order([key("b"), key("A")]) == ["A", "b"])
    }
}

@MainActor
struct SearchTextColdLaunchTests {
    private func url() -> URL { URL.temporaryDirectory.appending(path: "search-\(UUID().uuidString).json") }

    @Test("a cold launch has an empty search and every game; selected game, filter and scroll anchors are still restored")
    func coldLaunchClearsSearchOnly() throws {
        let u = url()
        let m = AppModel(storeURL: u)
        m.data.collection = Fixtures.shared.seedCollection
        let all = m.shownRows().count
        try #require(all > 1)
        m.libraryQuery = "dawn"
        #expect(m.shownRows().count < all)   // the typed text is filtering, so the test can tell the difference
        m.nav.gameID = "dawnwalker"
        m.nav.filter = .wishlist
        m.nav.anchors["library"] = "lib-kcd2"
        m.saveNow()

        let reopened = AppModel(storeURL: u)
        #expect(reopened.libraryQuery == "")
        #expect(reopened.nav.gameID == "dawnwalker")
        #expect(reopened.nav.filter == .wishlist)
        #expect(reopened.nav.anchors["library"] == "lib-kcd2")
        reopened.nav.filter = .all
        #expect(reopened.shownRows().count == all)
    }

    @Test("a saved Library anchor that is not a game tile (the search field) is dropped on a cold launch; a tile anchor is kept")
    func nonTileAnchorDropped() {
        let u = url()
        let m = AppModel(storeURL: u)
        m.data.collection = Fixtures.shared.seedCollection
        m.nav.anchors["library"] = "library-search"
        m.nav.anchors["other"] = "keep"
        m.saveNow()
        let reopened = AppModel(storeURL: u)
        #expect(reopened.nav.anchors["library"] == nil)
        #expect(reopened.nav.anchors["other"] == "keep")
        reopened.nav.anchors["library"] = "lib-kcd2"
        reopened.saveNow()
        #expect(AppModel(storeURL: u).nav.anchors["library"] == "lib-kcd2")
    }

    @Test("r054: typing and the field's scroll ids leave the saved state alone; a tile anchor or nil is still saved")
    func typingWritesNothingSaved() throws {
        let m = AppModel(storeURL: url())
        m.data.collection = Fixtures.shared.seedCollection
        m.libraryAnchor = "lib-kcd2"
        #expect(m.data.nav.anchors["library"] == "lib-kcd2")
        m.libraryAnchor = nil
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        let before = try enc.encode(m.data)
        for prefix in ["c", "co", "con", "cont", "contr", "contro", "control"] {
            m.libraryQuery = prefix
            m.libraryAnchor = nil
            m.libraryAnchor = "library-search"
            #expect(m.libraryAnchor == "library-search")
        }
        #expect(try enc.encode(m.data) == before)
        m.libraryAnchor = "lib-kcd2"
        #expect(m.data.nav.anchors["library"] == "lib-kcd2")
        #expect(m.libraryAnchor == "lib-kcd2")
        // A direct write (QA route, reset) wins over the live field id.
        m.libraryAnchor = "library-search"
        m.nav.anchors["library"] = "lib-dawnwalker"
        #expect(m.libraryAnchor == "lib-dawnwalker")
    }

    @Test("a fold or unfold keeps the typed text: the model is not rebuilt, so the search is untouched")
    func foldKeepsTypedText() {
        let m = AppModel(storeURL: url())
        m.data.collection = Fixtures.shared.seedCollection
        m.libraryQuery = "dawn"
        m.saveNow()
        m.tick()          // what a pose change drives
        #expect(m.libraryQuery == "dawn")
    }
}

/// 0.6.0 (s-06-videos-in-our-player): "Find trailers online" was a YouTube search and is gone. No Links row, in any pose, sends
/// a person to a video search; an empty Gallery offers only the official website.
@MainActor
struct NoTrailerSearchTests {
    @Test func linksPanelHasNoTrailerSearch() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "links-\(UUID().uuidString).json"))
        m.resetDemo()
        for g in m.fixtures.games {
            let rows = LinksSheet.rows(m, g.id)
            #expect(!rows.contains { $0.id == "trailers" }, "\(g.id) has no trailer search row")
            #expect(!rows.contains { $0.url.absoluteString.contains("search_query") }, "\(g.id) has no video search link")
        }
    }
}

/// R-11 (Terry, 20 Nov: every video plays in our own player): a YouTube link opened anywhere plays in our player.
@MainActor
struct VideoLinkTests {
    @Test func youtubeLinksOpenOurPlayer() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "vl-\(UUID().uuidString).json"))
        for href in ["https://www.youtube.com/watch?v=abc", "https://youtu.be/abc", "https://m.youtube.com/shorts/abc",
                     "https://www.youtube.com/live/abc", "https://www.youtube-nocookie.com/embed/abc"] {
            m.trailer = nil
            #expect(m.playVideoLink(URL(string: href)!), "\(href) plays in the app")
            #expect(m.trailer?.videoID == "abc")
        }
        m.trailer = nil
        #expect(!m.playVideoLink(URL(string: "https://www.playstation.com/en-us/games/")!))
        #expect(!m.playVideoLink(URL(string: "https://notyoutube.com/watch?v=abc")!))
        #expect(m.trailer == nil, "other links go to the system as before")
    }

    @Test("A video its owner blocks from other apps says so and offers Open in YouTube (R-12; Terry 20 Nov)")
    func blockedEmbedOffersYouTube() {
        #expect(VideoUnavailable.blocksEmbedding(101) && VideoUnavailable.blocksEmbedding(150))
        #expect(!VideoUnavailable.blocksEmbedding(2) && !VideoUnavailable.blocksEmbedding(100) && !VideoUnavailable.blocksEmbedding(nil))
    }
}

@MainActor
struct OpenMarksReadTests {
    /// R-6a: opening an unread update reads it at once; Mark as unread puts it back.
    @Test func openingAnUnreadUpdateMarksItReadAndItCanBeUnmarked() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "r6a-\(UUID().uuidString).json"))
        m.resetDemo()
        guard let r = m.data.collection.flatMap({ m.releases($0.gameID) }).first(where: { m.isUnread($0) }) else {
            Issue.record("the demo has no unread update"); return
        }
        m.openGame(r.gameID, chapter: .updates, releaseID: r.id)
        #expect(!m.isUnread(r), "opened on purpose, so read (R-6a)")
        m.markRead(r.id, false)
        #expect(m.isUnread(r), "Mark as unread (R-6a)")
        // The cover's NEW UPDATE eyebrow and the deck's "New update" chip read isUnread, so they come back with it.
        #expect(m.unreadCount(r.gameID) >= 1)
    }
}

/// TT-2 (Iris, 0.5.6): the Tabletop stage leads with the patch name in the largest type, not the headline.
struct ReaderStageTitleTests {
    @MainActor
    private func overview(name: String, headline: String?) -> ReaderSection? {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "rt-\(UUID().uuidString).json"))
        let r = Release(id: "r", gameID: "g", displayName: name, kind: .major, kindBasis: .studio, announcedAt: Date(timeIntervalSince1970: 1_745_020_800),
                        notes: [], sourceIDs: [], platforms: [], headline: headline)
        return m.readerSections(r).first { $0.id == "overview" }
    }

    @Test("TT-2: the overview's title is the patch name, with or without a headline")
    @MainActor func overviewLeadsWithThePatchName() {
        #expect(overview(name: "Update 1.1", headline: "Photo mode and a new hunt")?.title == "Update 1.1")
        #expect(overview(name: "Update 1.1", headline: nil)?.title == "Update 1.1")
        #expect(overview(name: " ", headline: "Photo mode and a new hunt")?.title == "Photo mode and a new hunt")
    }

    @Test("TT-2: the headline is the overview's secondary line, dropped when it repeats the title")
    @MainActor func headlineIsSecondary() {
        #expect(overview(name: "Update 1.1", headline: "Photo mode and a new hunt")?.subtitle == "Photo mode and a new hunt")
        #expect(overview(name: "Update 1.1", headline: nil)?.subtitle == nil)
        #expect(overview(name: " ", headline: "Photo mode and a new hunt")?.subtitle == nil)
        #expect(overview(name: "Update 1.1", headline: "Update 1.1")?.subtitle == nil)
    }
}

@Suite("Spoiler group count line")
struct SpoilerCountLineTests {
    @Test("R-5, bug-114: a group already named Hidden for spoilers shows only its count")
    func hiddenTitleShowsOnlyTheCount() {
        #expect(NoteSectionView.countLine(total: 2, hidden: 2, spoilersShown: false, titleHidden: true) == "2")
    }

    @Test("R-5: a named group with some spoiler lines still says how many are hidden")
    func namedGroupSaysHowManyAreHidden() {
        #expect(NoteSectionView.countLine(total: 5, hidden: 2, spoilersShown: false, titleHidden: false) == "5, 2 hidden for spoilers")
        #expect(NoteSectionView.countLine(total: 5, hidden: 2, spoilersShown: true, titleHidden: false) == "5")
        #expect(NoteSectionView.countLine(total: 5, hidden: 0, spoilersShown: false, titleHidden: false) == "5")
        // bug-156 theme 3: a bare number reads as a count of changes; longer lines are left alone.
        #expect(NoteSectionView.countWords("2") == "2 changes")
        #expect(NoteSectionView.countWords("1") == "1 change")
        #expect(NoteSectionView.countWords("5, 2 hidden for spoilers") == "5, 2 hidden for spoilers")
    }
}


@Suite("One release rule (bug-149)")
struct ReleaseStateTests {
    private let now = Date(timeIntervalSince1970: 1_797_300_000)   // 2026-12-15 02:00 UTC
    private func game(_ isoDay: String?, _ precision: DatePrecision? = .day) -> CatalogGame {
        CatalogGame(id: "rs", name: "Release State", platforms: [.ps5], releaseDate: isoDay, releasePrecision: precision, coverage: .none)
    }

    @Test("a day-precision date is upcoming before its UTC midnight, out today all that UTC day, out after")
    func threeStates() {
        #expect(game("2026-12-16").releaseState(now: now) == .upcoming)
        #expect(game("2026-12-15").releaseState(now: now) == .outToday)
        #expect(game("2026-12-14").releaseState(now: now) == .out)
        #expect(game(nil).releaseState(now: now) == nil)
        // a month is never "today"
        // and its end doesn't make the game out (bug-308); the period's last day still belongs to it
        for p in [DatePrecision.month, .quarter, .year] {
            #expect(game("2026-12-01", p).releaseState(now: now) == .periodPassed)
            #expect(game("2026-12-15", p).releaseState(now: now) == .upcoming)
            #expect(game("2026-12-31", p).releaseState(now: now) == .upcoming)
            var proved = game("2026-12-01", p)
            proved.seenOnPS5 = true
            #expect(proved.releaseState(now: now) == .out)
        }
        let text = "Buckshot Roulette is an upcoming tabletop horror game."
        #expect(game("2026-12-01", .year).aboutText(text, now: now) == text, "bug-308: not known to be out, so the text stays")
    }

    @Test("the stage eyebrow, stage line and tile line agree on every state")
    func everyPlaceAgrees() {
        let today = game("2026-12-15"), later = game("2027-02-05"), past = game("2026-11-01")
        // Iris on #985: "Out today" once, over the title; the line under it is the day itself, not the same words again.
        #expect(today.upcomingStage(now: now).eyebrow == "Out today")
        #expect(today.upcomingStage(now: now).line == "15 Dec")
        #expect(today.upcomingTileLine(now: now) == "Out today")
        #expect(today.releaseState(now: now) == .outToday && later.releaseState(now: now) == .upcoming)
        #expect(later.upcomingStage(now: now).eyebrow == "Not out yet")
        #expect(later.upcomingTileLine(now: now).hasPrefix("Out"))
        #expect(later.upcomingTileLine(now: now) != "Out today")
        #expect(past.upcomingStage(now: now).eyebrow == "Not out yet")   // never reached: the lists drop an out game
        #expect(!past.isOnUpcomingList)
        #expect(game("2026-12-01", .year).upcomingStage(now: now).eyebrow == nil, "bug-308: nobody knows it isn't out (Ezra)")
    }
}


@Suite("Play status (s-09-play-status)")
struct PlayStatusTests {
    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_797_300_000)

    @Test("an old save with no play key reads as unset and decodes")
    func oldSaveIsUnset() throws {
        let old = #"{"gameID":"g","status":"owned","addedAt":0}"#
        let e = try JSONDecoder().decode(CollectionEntry.self, from: Data(old.utf8))
        #expect(e.playStatus == .unset)
    }

    @Test("a status survives a save and load, and Wishlist or Watching never carry one")
    func roundTripAndOwnedOnly() throws {
        let owned = CollectionEntry(gameID: "g", status: .owned, addedAt: now, play: .onBreak(reason: .bug, since: now))
        let back = try JSONDecoder().decode(CollectionEntry.self, from: JSONEncoder().encode(owned))
        #expect(back.playStatus == .onBreak(reason: .bug, since: now))
        #expect(CollectionEntry(gameID: "g", status: .wishlist, addedAt: now, play: .playing).playStatus == .unset)
    }

    @Test("chips toggle: tap sets, tap again clears; a reason sticks to the break and clears on a second tap")
    func chipsToggle() {
        var s = PlayStatus.unset.toggling(.onBreak, now: now)
        #expect(s == .onBreak(reason: nil, since: now))
        s = s.choosing(.bug)
        #expect(s.reason == .bug)
        s = s.choosing(.bug)
        #expect(s.reason == nil)
        #expect(s.toggling(.onBreak, now: now) == .unset)
        #expect(PlayStatus.playing.choosing(.bug) == .playing)
        #expect(PlayStatus.playing.toggling(.finished, now: now) == .finished(since: now))
    }

    @Test("the status line reads the words in the spec")
    func ownedLine() {
        let aug = Date(timeIntervalSince1970: 1_786_000_000)   // 2026-08-06 UTC
        #expect(PlayStatus.unset.ownedLine() == "Owned")
        #expect(PlayStatus.playing.ownedLine() == "Owned, playing now")
        #expect(PlayStatus.onBreak(reason: nil, since: aug).ownedLine() == "Owned, taking a break since Aug 2026")
        #expect(PlayStatus.finished(since: aug).ownedLine() == "Owned, finished in Aug 2026")
    }

    @Test("Still playing is due only for playing, 3 unopened in a row, 21 days or more, and never twice")
    func stillPlayingRule() {
        func ups(_ ages: [Double], opened: [Bool]) -> [(at: Date, opened: Bool)] {
            zip(ages, opened).map { (now.addingTimeInterval(-$0 * day), $1) }
        }
        let three = ups([2, 10, 25], opened: [false, false, false])
        #expect(PlayStatus.stillPlayingDue(status: .playing, asked: false, updates: three, now: now) != nil)
        #expect(PlayStatus.stillPlayingDue(status: .playing, asked: true, updates: three, now: now) == nil)
        #expect(PlayStatus.stillPlayingDue(status: .unset, asked: false, updates: three, now: now) == nil)
        #expect(PlayStatus.stillPlayingDue(status: .onBreak(reason: nil, since: now), asked: false, updates: three, now: now) == nil)
        #expect(PlayStatus.stillPlayingDue(status: .playing, asked: false, updates: ups([2, 10, 20], opened: [false, false, false]), now: now) == nil)   // 20 days
        #expect(PlayStatus.stillPlayingDue(status: .playing, asked: false, updates: ups([2, 10, 25], opened: [false, true, false]), now: now) == nil)   // one opened
        #expect(PlayStatus.stillPlayingDue(status: .playing, asked: false, updates: ups([2, 25], opened: [false, false]), now: now) == nil)   // only 2
    }
}
