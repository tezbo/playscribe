import Foundation
import Testing
@testable import Playscribe

/// bug-319 (Jun's 0.8.1 replay): three small things that did not match what was on screen.
@MainActor
struct SmallWordsTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "small-\(UUID().uuidString).json"))
    }

    @Test("The step card counts only in a tour that showed its first step")
    func noTwoOfTwoWithoutAOne() {
        let m = model()
        m.tourStep = .updates
        #expect(!m.tourCounts, "Dome Keeper alone goes straight to Everything new")
        #expect(TourStep.updates.announcement(emptyLibrary: false, counts: m.tourCounts).hasPrefix("Tour. Everything new. "))
        m.tourStep = nil
        m.startTour(picking: false)
        #expect(m.tourStep == .openGame && m.tourCounts)
        m.advanceTour()
        #expect(m.tourStep == .updates && m.tourCounts)
        #expect(TourStep.updates.spokenTitle(counts: m.tourCounts) == "Tour, step 2 of 2. Everything new")
        m.endTour()
        #expect(!m.tourCounts)
    }

    private func onFirstUpdate() -> AppModel {
        let m = model()
        m.startTour(picking: false)
        m.tourStep = nil
        m.nav.gameID = "dawnwalker"
        m.tourTipRelease = "r1"
        m.tourResumeUpdates = true
        return m
    }

    @Test("bug-339: Next goes straight on to 2 of 2, on the Updates tab, and opening that tab ends nothing")
    func nextGoesOn() {
        let m = onFirstUpdate()
        #expect(m.tourCounts && m.tourActive)
        m.tourTipNext()
        #expect(m.nav.gameID == nil && m.nav.tab == .updates)
        #expect(m.tourStep == .updates && m.tourCounts && m.tourTipRelease == nil)
        m.tourNoticed(tab: .updates)
        #expect(m.tourStep == .updates)
        m.tourBackInLibrary()
        #expect(m.tourStep == .updates, "the page closing behind it changes nothing")
        #expect(TourFirstUpdateCopy.counter == TourStep.openGame.counter)
    }

    @Test("bug-339: Back from step 1 goes on to 2 of 2 too")
    func backGoesOn() {
        let m = onFirstUpdate()
        m.nav.gameID = nil
        m.tourBackInLibrary()
        #expect(m.tourStep == .updates && m.nav.tab == .updates && m.tourCounts)
    }

    @Test("Step 1 as Open a game: one with no notes leaves the player on its page, still on step 1")
    func openingAGameWithNoNotesStays() {
        let m = model()
        m.startTour(picking: false)
        m.nav.gameID = "no-such-game"
        m.tourNoticed(openedGame: true)
        #expect(m.nav.gameID == "no-such-game" && m.tourStep == .openGame && m.tourTipRelease == nil)
    }

    /// Theo, 2 Jan: with the feed loaded "Open a game" lit nothing. The row offers a game by the feed's id, the tile carries "igdb-N".
    @Test("bug-339: a Popular game outside the catalogue can be opened, and step 1 goes on when its history arrives")
    func openGameOutsideTheCatalogue() throws {
        let m = model()
        let taken = Set(m.games.values.compactMap(\.igdbID))
        let tile = try #require(PS5Index.shared.popular(limit: 200).first { g in g.igdbID.map { !taken.contains($0) } ?? false })
        let day = Date.now.addingTimeInterval(-86_400)
        func release(_ gameID: String) -> Release {
            Release(id: "\(gameID)@1", gameID: gameID, displayName: "Update 1", kind: .patch, kindBasis: .studio, announcedAt: day,
                    notes: [NoteSection(title: "Fixed", items: [NoteItem(text: "Fixed a crash", spoiler: nil)])], sourceIDs: [],
                    platforms: [PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: day, verification: .official, sourceID: "s", checkedAt: day),
                                                verification: .official)], headline: nil)
        }
        m.feedIndexGames = [.init(id: "feed-name", igdbId: tile.igdbID)]
        #expect(!m.tourOpens(tile))
        m.data.simulated = [release("feed-name")]
        #expect(m.tourOpens(tile))

        m.data.collection = []
        m.startTour(picking: false)
        #expect(m.tourHasGameToOpen)
        m.nav.gameID = tile.id
        #expect(!m.tourHasGameToOpen, "on a game's own page there is no game to tap")
        m.tourNoticed(openedGame: true)
        #expect(m.tourStep == .openGame && !m.tourOpenedGameReady)
        m.data.simulated.append(release(tile.id))
        #expect(m.tourOpenedGameReady)
        m.tourNoticed(openedGame: true)
        #expect(m.tourStep == nil && m.tourTipRelease == "\(tile.id)@1" && !m.tourOpenedGameReady)
    }

    @Test("bug-339: Done says the tour is over, in the Library, before the outer cover notice")
    func doneSaysSo() {
        let m = onFirstUpdate()
        m.tourTipNext()
        m.advanceTour()
        #expect(!m.tourActive && m.nav.tab == .library && m.nav.gameID == nil)
        #expect(m.toast?.text == "That’s the tour. You can replay it in Settings." && m.outerNotice == nil)
    }

    @Test("bug-339: the outer cover notice waits for the message, and for the player to be on the Library with nothing open")
    func noticeWaits() {
        let m = onFirstUpdate()
        m.tourTipNext()
        m.advanceTour()
        m.outerNoticeOwed = true   // where the system offers the outer display
        #expect(!m.outerNoticeReady, "one at a time")
        m.toast = nil
        #expect(m.outerNoticeReady && !m.showsEarlyAlertsOffer && !m.bookPromptReady)
        let away: [(AppModel) -> Void] = [{ $0.nav.tab = .updates }, { $0.nav.gameID = "dawnwalker" }, { $0.addSheetOpen = true }, { $0.settingsOpen = true }]
        let back: [(AppModel) -> Void] = [{ $0.nav.tab = .library }, { $0.nav.gameID = nil }, { $0.addSheetOpen = false }, { $0.settingsOpen = false }]
        for (leave, comeBack) in zip(away, back) {
            leave(m)
            #expect(!m.outerNoticeReady)
            m.showOwedOuterNotice()
            #expect(m.outerNotice == nil && m.outerNoticeOwed, "it waits for the player to be back")
            comeBack(m)
            #expect(m.outerNoticeReady)
        }
        m.showOwedOuterNotice()
        #expect(m.outerNotice == .tour && !m.outerNoticeOwed && !m.showsEarlyAlertsOffer)
        m.dismissOuterNotice()
        #expect(!m.outerNoticeReady, "once")
    }

    @Test("bug-339: Skip tour leaves the player on the page and says where the tour is")
    func skipStays() {
        let m = onFirstUpdate()
        m.skipTour()
        #expect(m.nav.gameID == "dawnwalker" && !m.tourActive && m.toast?.text == "Tour skipped. You can replay it in Settings.")
        m.nav.gameID = nil
        m.tourBackInLibrary()
        #expect(m.tourStep == nil, "no step comes back after Skip tour")
    }

    @Test("bug-338: a replay with games in the Library asks for none, adds none and leaves the update unread")
    func replayUsesTheLibrary() throws {
        let m = model()
        m.data.collection = []
        m.startTour()
        #expect(m.tourPicking, "an empty Library still gets the pick-games screen")
        m.endTour()
        m.addGames([try #require(m.game("dawnwalker")), try #require(m.game("bg3"))], status: .owned)
        let before = m.data.collection.map(\.gameID)
        m.startTour()
        #expect(!m.tourPicking && m.tourOpening && m.tourActive)
        #expect(m.data.collection.map(\.gameID) == before)
        m.tourOpening = false
        let r = try #require(m.ps5Releases("dawnwalker").first)
        m.nav.gameID = "dawnwalker"
        m.markRead(r.id)   // opening the page reads it
        m.tourKeepsUnread = r.id
        m.tourTipRelease = r.id
        m.tourResumeUpdates = true
        m.tourTipNext()
        #expect(m.data.read[r.id] == nil && m.tourKeepsUnread == nil)
    }

    @Test("Book's words speak of an update only with one open")
    func bookWordsNeedAnUpdate() {
        for tip in [PoseTip.bookPrompt, .book] {
            #expect(!tip.line(onUpdate: false).contains("update"))
            #expect(tip.line(onUpdate: true).contains("its update opens on the other"))
        }
        let m = model()
        m.nav.gameID = nil
        #expect(!m.poseTipOnUpdate, "the Library")
        m.nav.gameID = "no-such-game"
        #expect(!m.poseTipOnUpdate, "a game with no update")
        m.handle(url: URL(string: "playscribe://no-notes-update/dawnwalker/page")!)
        #expect(m.nav.gameID == "dawnwalker" && m.poseTipOnUpdate)
    }

    @Test("A game whose updates all lack notes has nothing to search")
    func nothingToSearch() {
        let m = model()
        let day = Date.now.addingTimeInterval(-86_400)
        func release(_ id: String, _ notes: [NoteSection]) -> Release {
            Release(id: id, gameID: "t", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: day, notes: notes, sourceIDs: [],
                    platforms: [PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: day, verification: .reported, sourceID: "s", checkedAt: day),
                                                verification: .reported)], headline: nil)
        }
        m.data.simulated = [release("Update 1.71", []), release("Update 1.70", [NoteSection(title: "Changes", items: [])])]
        #expect(!m.hasNotesToSearch("t"))
        var keyOnly = release("Update 1.69.1", [])
        keyOnly.keyChanges = ["New Jester quest"]
        m.data.simulated.append(keyOnly)
        #expect(m.hasNotesToSearch("t"), "Key changes are on the page and search finds them")
        m.data.simulated.removeLast()
        m.data.simulated.append(release("Update 1.69", [NoteSection(title: "Changes", items: [NoteItem(text: "Fixed a crash", spoiler: nil)])]))
        #expect(m.hasNotesToSearch("t"))
    }
}
