import Foundation
import Testing
@testable import Playscribe

/// bug-169 (notes no allowed source carries: Fortnite) and bug-165 (no source at all: the Call of Duty games), Jun (Takashi, beta 5).
@MainActor
struct HonestSourceLinesTests {
    private func release(_ i: Int, gameID: String = "g") -> Release {
        let at = Date(timeIntervalSince1970: 1_797_000_000 - Double(i) * 86_400)
        let live = Field(value: at, verification: Verification.official, sourceID: "t", checkedAt: at)
        return Release(id: "r\(i)", gameID: gameID, displayName: "Update \(i)", kind: .patch, kindBasis: .studio, announcedAt: at, notes: [],
                       sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)],
                       headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: at)
    }

    @Test("the index decodes notesReadable only when present; a missing key reads as readable")
    func decodesFlag() throws {
        let json = #"{"id":"fortnite","notesReadable":false}"#
        let flagged = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(json.utf8))
        #expect(flagged.notesReadable == false)
        let plain = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"apex"}"#.utf8))
        #expect(plain.notesReadable == nil)
        #expect(plain.notesLink == nil)
    }

    @Test("notesLink decodes an https page and drops anything else; the row's words are the card's")
    func notesLink() throws {
        let https = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"fortnite","notesLink":"https://www.fortnite.com/news"}"#.utf8))
        #expect(https.notesLink?.absoluteString == "https://www.fortnite.com/news")
        let http = try JSONDecoder().decode(FeedClient.Index.Game.self, from: Data(#"{"id":"x","notesLink":"http://example.com"}"#.utf8))
        #expect(http.notesLink == nil)
        #expect(HonestMiss.notesLinkLabel == "Official news page")
        #expect(HonestMiss.notesLinkCaption == "Opens the game’s own site. It may not list this update.")
    }

    @Test("the unreadable run line says it from one update up, in Ezra's words, never 'yet'")
    func runLine() {
        #expect(HonestMiss.unreadableRunLine([release(0)]) == "Playscribe can’t show what changed in the latest PS5 update.")
        #expect(HonestMiss.unreadableRunLine((0..<12).map { release($0) }) == "Playscribe can’t show what changed in the last 12 PS5 updates.")
        #expect(HonestMiss.unreadableRunLine([]) == nil)
        #expect(HonestMiss.pageUnreadable == "Patch notes aren’t available for this game.")
        #expect(HonestMiss.pageUnreadableDetail == "Playscribe shows that a new version is out, but not what changed.")
    }

    @Test("a game Playscribe can't get updates for has no alert levels, only the plain line")
    func bellHasNoLevels() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        #expect(m.notifyMenu(id).count >= 1)
        let levels = m.notifyMenu(id).flatMap(\.items).count
        #expect(levels > 0)
        m.qaNoSource = true
        let menu = m.notifyMenu(id)
        #expect(menu.count == 1)
        #expect(menu.first?.title == "Playscribe can’t get PS5 updates for this game, so there are no alerts.")
        #expect(menu.first?.items.isEmpty == true)
        #expect(AppModel.cantGetCaption == "Can’t get PS5 updates")
        #expect(AppModel.cantGetSearchLine == "Can’t get PS5 updates for this game")
        // Iris on #1038: the bar shows that line as a note (primary text in a popover), never a greyed menu row.
        #expect(menu.isNoteOnly)
        let levelsMenu = m.notifyMenu(id, header: "Notify me about")
        #expect(levelsMenu.isNoteOnly)
        m.qaNoSource = false
        let normal = m.notifyMenu(id)
        #expect(!normal.isNoteOnly)
    }

    @Test("bug-178: a no-source game the press reports PS5 updates for (Astro Bot) shows them, and its notes read as unreadable")
    func noSourceWithPressRows() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest178-\(UUID().uuidString).json"))
        m.feedIndexGames = [.init(id: "astro-bot", igdbId: 303811, name: "Astro Bot", patchSource: false)]
        #expect(m.notesUnreadable("astro-bot") == false)
        #expect(m.hasNoPatchSource("astro-bot"))
        var r = release(1, gameID: "astro-bot")
        let i = r.platforms.indices.first ?? 0
        r.platforms[i].verification = .reported
        r.platforms[i].liveAt?.verification = .reported
        m.gameReleases["astro-bot"] = [r]
        #expect(r.ps5State == .reported)
        #expect(m.ps5Releases("astro-bot").map(\.id) == ["r1"])
        #expect(m.notesUnreadable("astro-bot"))
        #expect(m.hasNoPatchSource("astro-bot") == false)
        #expect(m.feedTracksGame("astro-bot"))
    }

    @Test("bug-199: a listed no-source game with no history held is fetched on add, so its tile never says can’t get over reported rows")
    func noSourceGameLoadsHistoryOnAdd() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest199-\(UUID().uuidString).json"))
        m.feedIndexGames = [.init(id: "gran-turismo-7", igdbId: 7348, name: "Gran Turismo 7", patchSource: false)]
        let gt7 = CatalogGame(id: "gran-turismo-7", name: "Gran Turismo 7", platforms: [.ps5], igdbID: 7348, coverage: .none)
        #expect(m.needsHistoryLoad(gt7))
        var r = release(1, gameID: "gran-turismo-7")
        r.platforms[0].verification = .reported
        r.platforms[0].liveAt?.verification = .reported
        m.gameReleases["gran-turismo-7"] = [r]
        #expect(!m.needsHistoryLoad(gt7))
        #expect(!m.cantGetUpdates(gt7))
    }

    @Test("bug-178: the comeback page and its alert never count a press-only PS5 update")
    func comebackSkipsPressRows() {
        var pressed = release(1, gameID: "astro-bot")
        pressed.platforms[0].verification = .reported
        pressed.platforms[0].liveAt?.verification = .reported
        #expect(pressed.isPressOnlyPS5)
        let official = release(2, gameID: "astro-bot")
        let since = Date(timeIntervalSince1970: 1_797_000_000 - 10 * 86_400)
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let summary = ComebackSummary(releases: [pressed, official], since: since, now: now)
        #expect(summary.updates.map(\.id) == ["r2"])
        #expect(summary.confirmed == 1)
        #expect(ComebackSummary(releases: [pressed], since: since, now: now).updates.isEmpty)
    }

    @Test("bug-178: a press-only PS5 update gives the press's number once, unconfirmed, and none when the press gave none (Ezra)")
    func pressVersion() {
        var r = release(2, gameID: "astro-bot")
        r.platforms[0].verification = .reported
        r.platforms[0].liveAt?.verification = .reported
        #expect(PS5StatusLines(r).version == nil)
        let at = Date(timeIntervalSince1970: 1_797_000_000)
        r.platforms[0].version = Field(value: "01.019.000", verification: .reported, sourceID: "pushsquare", checkedAt: at)
        let lines = PS5StatusLines(r)
        #expect(lines.primary == "Reported on PS5")
        #expect(lines.version?.replacingOccurrences(of: "\u{2060}", with: "") == "Version 01.019.000, not confirmed by the publisher.")
        #expect(lines.spoken == "Reported on PS5. Version 01.019.000, not confirmed by the publisher.")
        #expect(lines.versionIsSentence)
        #expect(PS5StatusLines(release(3, gameID: "astro-bot")).versionIsSentence == false)
    }

    @Test("the alerts card holds back while every Library game is one Playscribe can't get PS5 updates for")
    func noAlertsOfferForSourcelessLibrary() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest-offer-\(UUID().uuidString).json"))
        m.resetDemo()
        let withSources = m.showsNotificationCard
        let expected = NotificationAsk.shows(hasGames: true, status: NotificationService.shared.authorization,
                                             asks: m.data.notificationAsks ?? 0, snoozedUntil: m.data.notificationSnoozedUntil)
        #expect(withSources == expected)
        m.qaNoSource = true
        #expect(m.showsNotificationCard == false)
    }

    @Test("a search result not yet in the catalogue matches the index by its igdb id (Call of Duty: Modern Warfare 4)")
    func searchRowMatchesByIGDB() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest-search-\(UUID().uuidString).json"))
        m.feedIndexGames = [.init(id: "call-of-duty-modern-warfare-4-403310", igdbId: 403310, name: "Call of Duty: Modern Warfare 4", patchSource: false)]
        let found = CatalogGame(id: "igdb-403310", name: "Call of Duty: Modern Warfare 4", platforms: [.ps5], igdbID: 403310, coverage: .none)
        #expect(m.cantGetUpdates(found))
        let other = CatalogGame(id: "igdb-1", name: "Other", platforms: [.ps5], igdbID: 1, coverage: .none)
        #expect(m.cantGetUpdates(other) == false)
    }

    @Test("a no-release hero for a game Playscribe can't get updates for says so, as its tile does, never 'Released'")
    func heroChipMatchesTile() {
        let g = CatalogGame(id: "cod-mw4", name: "Call of Duty: Modern Warfare 4", platforms: [.ps5], igdbID: 403310, coverage: .none)
        let day = Date(timeIntervalSince1970: 1_792_713_600)
        let cant = DeckCard(game: g, release: nil, unread: false, date: day, cantGet: true)
        #expect(cant.noReleaseWhen == "Can’t get PS5 updates")
        #expect(FrontCoverPlate.chips(cant).map(\.text) == ["Can’t get PS5 updates"])
        #expect(WideDeckCard.lines(cant).sub == "Can’t get PS5 updates")
        let plain = DeckCard(game: g, release: nil, unread: false, date: day)
        #expect(plain.noReleaseWhen == "Released " + AppModel.tileDay(day))
        #expect(cant != plain)
    }

    @Test("a lone tile caption may step down from the reader's AX size to AX1 so no word breaks, and never changes a standard size")
    func captionSizesStepDown() {
        #expect(TileCaption.captionSizes(.accessibility5) == [.accessibility5, .accessibility4, .accessibility3, .accessibility2, .accessibility1])
        #expect(TileCaption.captionSizes(.accessibility2) == [.accessibility2, .accessibility1])
        #expect(TileCaption.captionSizes(.large) == [.large])
        #expect(TileCaption.captionSizes(.xxxLarge) == [.xxxLarge])
    }

    @Test("Jun's Leah, c689dd1a: a game with bundled releases and no feed history is fetched on add, so its cover never leads with a stale update")
    func bundledGameLoadsHistoryOnAdd() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "leah-\(UUID().uuidString).json"))
        let g = try #require(m.fixtures.games.first { $0.id == "dawnwalker" })
        m.feedIndexGames = [.init(id: "dawnwalker", igdbId: g.igdbID ?? 0, name: g.name, patchSource: true)]
        #expect(!m.ps5Releases("dawnwalker").isEmpty, "the bundled Update 1.1 is held")
        #expect(m.needsHistoryLoad(g))
        m.gameReleases["dawnwalker"] = []
        #expect(!m.needsHistoryLoad(g), "once the feed's history is held it is not fetched again")
    }

    @Test("Jun's Leah, c689dd1a: when the history can't load for a bundled game, it says it could not look, with Retry, and never No PS5 updates found yet")
    func failedHistoryLoadSaysSo() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "leahfail-\(UUID().uuidString).json"))
        #expect(AppModel.historyLoadResult(historyHeld: false) == .requestFailed, "a fetch that returns no history is a failed look")
        #expect(SourceSearchLine.words(.requestFailed, showsChecked: true) == "Couldn’t look for PS5 updates.")
        #expect(m.deadlinePhase("dawnwalker") == .requestFailed, "bundled releases held, no feed history: the deadline is a failed look")
        #expect(m.deadlinePhase("no-such-game") != .requestFailed, "nothing held at all keeps the honest nothing-found ending")
        m.gameReleases["dawnwalker"] = []
        #expect(m.deadlinePhase("dawnwalker") != .requestFailed, "a held history, even empty, was a successful look")
    }
}
