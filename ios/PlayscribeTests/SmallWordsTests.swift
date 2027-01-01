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
        m.data.simulated.append(release("Update 1.69", [NoteSection(title: "Changes", items: [NoteItem(text: "Fixed a crash", spoiler: nil)])]))
        #expect(m.hasNotesToSearch("t"))
    }
}
