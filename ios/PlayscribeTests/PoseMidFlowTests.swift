import Foundation
import Testing
@testable import Playscribe

/// 0.5.7 gate, Mac walk on main 74b15ab (step 5, "pose mid-flow"): Cyberpunk's Update 2.5 held through Open landscape, Book and
/// Tabletop, but back in Closed the game page's list showed instead. Every pose shows the same content: an update pushed in one
/// column, moved onto the Page by folding, is pushed again when the reader is back in one column (J-1, T-5).
@MainActor
struct PoseMidFlowTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "midflow-\(UUID().uuidString).json"))
        m.livePose = .closed
        return m
    }

    /// The bundled game with the longest PS5 history (the walk used Cyberpunk, which comes from the live feed), in the library.
    private func history(_ m: AppModel) throws -> [Release] {
        let id = try #require(m.games.keys.sorted()
            .filter { m.ps5Releases($0).count >= 2 }
            .max { m.ps5Releases($0).count < m.ps5Releases($1).count }, "no bundled game has two PS5 updates")
        if m.entry(id) == nil, let g = m.game(id) { m.addGame(g, status: .owned) }
        return m.ps5Releases(id)
    }

    /// The Updates tab push (the walk's path): Closed, then Book or Tabletop, then Closed again.
    @Test func anUpdatesTabPushSurvivesAFoldAndBack() throws {
        let m = model()
        let r = try history(m)[0]
        m.nav.tab = .updates
        m.openFromUpdates(r)
        #expect(m.nav.updatesRelease == ReleaseRef(gameID: r.gameID, releaseID: r.id))

        m.livePose = .tabletop
        m.leaveOneColumn()
        #expect(m.nav.tab == .library)
        #expect(m.nav.gameID == r.gameID)
        #expect(m.selectedRelease(r.gameID)?.id == r.id, "Book and Tabletop show the update on the Page")

        m.livePose = .closed
        m.enterOneColumn()
        #expect(m.nav.tab == .updates && m.nav.gameID == nil, "back on the Updates tab")
        #expect(m.nav.updatesRelease == nil, "the push waits for the tab to be on screen (Mac at 22ad66b: pushed at once, it drew blank)")
        m.applyPendingUpdatesPush()
        #expect(m.isViewing(r.gameID, r.id), "back in Closed the same update shows, not the game page's list")
        #expect(m.nav.updatesRelease == ReleaseRef(gameID: r.gameID, releaseID: r.id),
                "and it is the Updates tab's push again, so Back returns to the Updates list")
    }

    /// The Library push: an All updates row in Closed, then a fold and back.
    @Test func aLibraryPushSurvivesAFoldAndBack() throws {
        let m = model()
        let rs = try history(m)
        let r = rs[1]
        m.openGame(r.gameID, chapter: .updates)
        m.listTap(r.gameID, releaseID: r.id, pushes: true)
        #expect(m.nav.detailReleaseID == r.id)

        m.livePose = .book
        m.leaveOneColumn()
        #expect(m.nav.detailReleaseID == nil)
        #expect(m.selectedRelease(r.gameID)?.id == r.id)

        m.livePose = .closed
        m.enterOneColumn()
        #expect(m.nav.detailReleaseID == r.id, "back in Closed the pushed update shows again")
    }

    /// bug-075 (Jun): an update read between its title and its first section has no section to return to; its place goes with it as a
    /// pixel offset, onto the Page in Book and back onto the pushed page (once) in Closed.
    @Test func aReadingPlaceBetweenTitleAndFirstSectionSurvivesAFoldAndBack() throws {
        let m = model()
        let r = try history(m)[1]
        m.openGame(r.gameID, chapter: .updates)
        m.listTap(r.gameID, releaseID: r.id, pushes: true)
        m.nav.anchors[ReleaseDetailView.anchorKey(r.id)] = "420"

        m.livePose = .book
        m.leaveOneColumn()
        let pageKey = "page-\(r.gameID)-\(Chapter.updates.rawValue)"
        #expect(m.nav.anchors[pageKey] == "420", "the Page takes the place the pushed update was read at")

        m.livePose = .closed
        m.enterOneColumn()
        #expect(m.nav.detailReleaseID == r.id)
        #expect(m.nav.anchors[ReleaseDetailView.restoreKey(r.id)] == "420", "and the pushed page is told where to come up")
    }

    /// bug-099 (Jun, 0.7.0 beta 1, third build running): Tabletop's stage pages through sections, it does not scroll, so a place
    /// read in the notes has to pick the section. Two-page kept its place; Tabletop opened on the overview.
    @Test func aPlaceInTheNotesUnfoldsToTabletopsFixesSection() throws {
        let ids = ["overview", "key-0", "fixes", "facts"]
        #expect(AppModel.readerSectionIndex(forAnchor: "mark:mark-r1-fixed-2", sections: ids) == 2)
        #expect(AppModel.readerSectionIndex(forAnchor: "mark:mark-about", sections: ids) == 3)
        #expect(AppModel.readerSectionIndex(forAnchor: "420", sections: ids) == 0, "a pixel offset above the groups: the overview")
        #expect(AppModel.readerSectionIndex(forAnchor: nil, sections: ids) == 0)
        #expect(AppModel.readerSectionIndex(forAnchor: "mark:mark-r1-fixed", sections: ["overview", "facts"]) == 0, "no Fixes section: overview")
        // bug-156: scrolled into the body with a group in view but none at the top yet: that group, not the overview.
        #expect(AppModel.readerPlace(anchor: "460", seen: "mark:mark-r1-fixed-0") == "mark:mark-r1-fixed-0")
        #expect(AppModel.readerPlace(anchor: nil, seen: "mark:mark-r1-fixed-0") == nil, "at the top: unchanged")
        #expect(AppModel.readerPlace(anchor: "mark:mark-about", seen: "mark:mark-r1-fixed-0") == "mark:mark-about", "a section at the top wins")
        #expect(AppModel.readerPlace(anchor: "460", seen: nil) == "460")
        #expect(ReadingPlace.firstVisible(["mark-r1-fixed-0": 300, "mark-r1-fixed-1": 900, "row-x": 100], within: 600) == "mark-r1-fixed-0")

        let m = model()
        let r = try history(m).first { m.readerSections($0).contains { $0.id == "fixes" } }
        let release = try #require(r, "no bundled update has grouped notes")
        m.openGame(release.gameID, chapter: .updates)
        m.listTap(release.gameID, releaseID: release.id, pushes: true)
        m.nav.anchors[ReleaseDetailView.anchorKey(release.id)] = ReadingPlace.encode("mark-\(release.id)-fixed")
        m.livePose = .tabletop
        m.leaveOneColumn()
        let sections = m.readerSections(release)
        #expect(sections[m.readerIndex[release.gameID] ?? 0].id == "fixes")
    }

    /// A tab change before the waiting push lands wins: the push is dropped.
    @Test func aWaitingUpdatesPushIsDroppedIfTheReaderLeavesTheTab() throws {
        let m = model()
        let r = try history(m)[0]
        m.nav.tab = .updates
        m.openFromUpdates(r)
        m.livePose = .tabletop
        m.leaveOneColumn()
        m.livePose = .closed
        m.enterOneColumn()
        m.nav.tab = .news
        m.applyPendingUpdatesPush()
        #expect(m.nav.updatesRelease == nil)
    }

    /// What the reader did in Book or Tabletop wins: another pick, another section or Back drops the old push.
    @Test func aPickInBookIsNotUndoneByFoldingBack() throws {
        let m = model()
        let rs = try history(m)
        m.openGame(rs[0].gameID, chapter: .updates)
        m.listTap(rs[0].gameID, releaseID: rs[1].id, pushes: true)
        m.livePose = .book
        m.leaveOneColumn()
        m.nav.chapter = .news
        m.livePose = .closed
        m.enterOneColumn()
        #expect(m.nav.detailReleaseID == nil, "the reader moved to News in Book; Closed shows News, not the old update")

        m.livePose = .book
        m.leaveOneColumn()
        m.closeGame()
        m.livePose = .closed
        m.enterOneColumn()
        #expect(m.nav.gameID == nil && m.nav.detailReleaseID == nil && m.nav.updatesRelease == nil, "Back in Book stays Back")
    }
}
