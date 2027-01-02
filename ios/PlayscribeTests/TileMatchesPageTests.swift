import Foundation
import Testing
@testable import Playscribe

/// Marcus (Jun's 0.8 candidate 2, c689dd1a): Minecraft's tile said "Updated 8 Dec" while its page said "Likely on PS5", and Gran Turismo 7's
/// tile said "Released Mar 2022" while its page led with an August press-reported PS5 update. The tile reads the page's newest PS5 update,
/// in the page's words (R-1, J-5f).
@MainActor
struct TileMatchesPageTests {
    private func game() -> CatalogGame {
        CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: "2022-03-04", releasePrecision: .day, playableSince: nil,
                    releasedElsewhere: nil, releasedElsewhereOn: nil, coverage: .none)
    }

    private func release(_ id: String, daysAgo: Int, _ verification: Verification) -> Release {
        let day = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let live = Field(value: day, verification: verification, sourceID: "s", checkedAt: day)
        return Release(id: id, gameID: "t", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: day, notes: [], sourceIDs: [],
                       platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official),
                                   PlatformRelease(platform: .ps5, status: .live, liveAt: live, verification: verification)], headline: nil)
    }

    private func row(latest: Release?, reported: Release? = nil) -> AppModel.LibraryRow {
        AppModel.LibraryRow(game: game(), status: .owned, addedAt: .now, unread: 0, latest: latest, reported: reported)
    }

    @Test("a likely update reads Likely on PS5 on the tile, never Updated")
    func likelyTile() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-likely-\(UUID().uuidString).json"))
        let r = release("Update 26.70", daysAgo: 12, .assumed)
        let official = release("Update 1", daysAgo: 12, .official)
        m.markRead(r.id); m.markRead(official.id)
        #expect(r.isLikelyOnPS5)
        let p = m.tileCaption(row(latest: r))
        #expect(p.lead == "Likely on PS5" && p.statusLead)
        #expect(p.plain.hasPrefix("Likely on PS5 ") && !p.plain.contains("Updated"))
        #expect(m.tileAccessibilityLabel(row(latest: r)).contains("likely on PS5"))
        // An official update keeps the plain words.
        #expect(m.tileCaption(row(latest: official)).lead == "Updated")
    }

    @Test("bug-308: a wishlisted game whose year ended stays in Upcoming; only a live PS5 update, not a likely one, makes it out")
    func onlyAnUpdateProvesAGameOut() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "period-\(UUID().uuidString).json"))
        m.addGame(CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: "2025-12-31", releasePrecision: .year, coverage: .none), status: .wishlist)
        #expect(m.game("t")?.releaseState() == .periodPassed)
        m.addGame(CatalogGame(id: "ahead", name: "Ahead", platforms: [.ps5], releaseDate: "2099-12-31", releasePrecision: .year, coverage: .none), status: .wishlist)
        #expect(m.upcomingWatched.map(\.id) == ["ahead", "t"], "after the games still ahead")
        m.data.simulated = [release("Likely", daysAgo: 2, .assumed)]
        #expect(m.game("t")?.releaseState() == .periodPassed, "seen on PC only")
        m.data.simulated = [release("Update 1", daysAgo: 2, .official)]
        #expect(m.game("t")?.releaseState() == .out)
        #expect(m.game("t")?.ps5DateLine == "Released 2025")
        #expect(m.upcomingWatched.map(\.id) == ["ahead"])
    }

    @Test("a newer press-reported PS5 update leads the tile as Reported on PS5, and the sort reads its date")
    func reportedTile() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-rep-\(UUID().uuidString).json"))
        let rep = release("Update 1.71", daysAgo: 130, .reported)
        let p = m.tileCaption(row(latest: nil, reported: rep))
        #expect(p.lead == "Reported on PS5" && p.statusLead && p.plain.hasPrefix("Reported on PS5 "))
        #expect(row(latest: nil, reported: rep).updatedKey.latest == rep.ps5Date, "the order follows the date the tile shows")
        let older = release("Update 1.5", daysAgo: 300, .official)
        #expect(m.newestReportedPS5("t", after: older) == nil, "no history is held for this id: nothing to report")
    }

    private func pcPatch(_ id: String, daysAgo: Int) -> Release {
        let day = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        return Release(id: id, gameID: "t", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: day, notes: [], sourceIDs: [],
                       platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: Field(value: day, verification: .official, sourceID: "s", checkedAt: day),
                                                   verification: .official)], headline: nil)
    }

    @Test("bug-318: a tile seen on PC only speaks of the newest PC update, one with no PS5 row included")
    func pcOnlyTileSpeaksOfTheNewest() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-pc-\(UUID().uuidString).json"))
        let old = release("Post", daysAgo: 400, .assumed), newest = pcPatch("PC Patch", daysAgo: 31)
        m.data.simulated = [old, newest]
        #expect(m.tileCaption(row(latest: nil)).plain == "Seen on PC only")
        let label = m.tileAccessibilityLabel(row(latest: nil))
        #expect(label == "T, PC update, \(newest.latestDate.spokenDay), not confirmed on PS5, owned")
        // The listed update when it is the newer one, and a PC patch alone never takes over a confirmed PS5 update's tile.
        m.data.simulated = [release("Post", daysAgo: 40, .assumed), pcPatch("PC Patch", daysAgo: 300)]
        #expect(m.tileAccessibilityLabel(row(latest: nil)).contains(m.data.simulated[0].latestDate.spokenDay))
        let confirmed = release("Update 1", daysAgo: 60, .official)
        m.markRead(confirmed.id)
        m.data.simulated = [confirmed, newest]
        #expect(m.tileCaption(row(latest: confirmed)).lead == "Updated")
    }

    /// bug-318: in every state that shows a date, the spoken label carries the same date as the tile's words.
    @Test("the tile's words and its spoken label come from the same update, in every state")
    func wordsAndLabelAgree() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-same-\(UUID().uuidString).json"))
        let recent = release("Recent", daysAgo: 3, .official), older = release("Older", daysAgo: 60, .official)
        let unread = release("Unread", daysAgo: 2, .official), likely = release("Likely", daysAgo: 12, .assumed)
        for r in [recent, older, likely] { m.markRead(r.id) }
        let states: [(AppModel.LibraryRow, AppModel.TileDateKind, String, String)] = [
            (row(latest: unread), .unread, "New update", "new update"),
            (row(latest: recent), .recent, "Updated", "updated"),
            (row(latest: older), .older, "Updated", "updated"),
            (row(latest: likely), .likely, "Likely on PS5", "likely on PS5"),
            (row(latest: nil, reported: release("Rep", daysAgo: 130, .reported)), .reported, "Reported on PS5", "reported on PS5"),
            (row(latest: nil), .none, "Released", "released"),
        ]
        for (row, kind, shown, spoken) in states {
            #expect(m.tileDate(row).kind == kind)
            let caption = m.tileCaption(row), label = m.tileAccessibilityLabel(row)
            #expect(!caption.date.isEmpty && caption.plain.contains(shown), "\(kind): \(caption.plain)")
            #expect(label == "T, \(spoken) \(caption.date), owned", "\(kind): \(label)")
        }
    }
}
